-- Dedy Strobery Manager - initial database foundation
-- Documentation only: this migration has not been linked or applied to any Supabase project.
-- Asia/Jakarta is used when deriving business dates from timestamptz values.
-- TODOs below deliberately disable workflows whose business rules remain unresolved.

create extension if not exists pgcrypto with schema extensions;

create schema if not exists private authorization postgres;

set search_path = public, private;

create sequence if not exists public.stock_event_seq;

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'dsm_function_owner') then
    execute 'create role dsm_function_owner nologin noinherit nosuperuser nocreatedb nocreaterole noreplication';
  else
    if exists (
      select 1
      from pg_roles
      where rolname = current_user
        and (rolsuper or rolcreaterole)
    ) then
      execute 'alter role dsm_function_owner nologin noinherit nosuperuser nocreatedb nocreaterole noreplication';
    elsif exists (
      select 1
      from pg_roles
      where rolname = 'dsm_function_owner'
        and (rolcanlogin or rolinherit or rolsuper or rolcreatedb or rolcreaterole or rolreplication)
    ) then
      raise exception 'dsm_function_owner exists with unsafe attributes and current migration role cannot normalize it';
    end if;
  end if;

  -- PostgreSQL ownership transfers require SET ROLE on the target role.
  -- Grant membership to the role that is actually executing this migration.
  -- This works for local and hosted migrations because it uses current_user
  -- instead of assuming a fixed migration role name.
  if current_user <> 'dsm_function_owner' then
    execute format(
      'grant %I to %I',
      'dsm_function_owner',
      current_user
    );
  end if;

  -- PostgreSQL requires the new owner to have CREATE on each object schema.
  -- Supabase local/hosted `postgres` can execute this grant, and it grants
  -- DDL capability only to the dedicated NOLOGIN owner role, never PUBLIC,
  -- anon, or authenticated.
  grant usage, create on schema public, private to dsm_function_owner;
end;
$$;

create table public.user_profiles (
  user_id uuid primary key references auth.users(id),
  display_name text not null check (btrim(display_name) <> ''),
  role text not null check (btrim(role) <> ''),
  is_active boolean not null default true,
  is_bu_tuti boolean not null default false,
  is_pak_dedi boolean not null default false,
  can_confirm_sale_handoff boolean not null default false,
  can_authorize_payroll_correction boolean not null default false,
  can_authorize_farmer_payment_reversal boolean not null default false,
  can_approve_credit_sale boolean not null default false,
  can_approve_harvest_price_default_change boolean not null default false,
  can_correct_unpaid_harvest boolean not null default false,
  can_change_employee_salary boolean not null default false,
  created_at timestamptz not null default clock_timestamp()
  , check (not (is_bu_tuti = true and is_pak_dedi = true))
);

create table public.farmers (
  id uuid primary key default extensions.gen_random_uuid(),
  name text not null check (btrim(name) <> ''),
  phone text not null check (btrim(phone) <> ''),
  address text not null check (btrim(address) <> ''),
  is_active boolean not null default true,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp()
);

create table public.harvest_default_prices (
  id uuid primary key default extensions.gen_random_uuid(),
  singleton_key boolean not null default true,
  price_per_kg_idr bigint not null check (price_per_kg_idr >= 0),
  effective_at timestamptz not null default clock_timestamp(),
  updated_by_user_id uuid references public.user_profiles(user_id),
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  unique (singleton_key)
);

insert into public.harvest_default_prices(
  singleton_key, price_per_kg_idr, updated_by_user_id
)
values (true, 35000, null);

create table public.harvests (
  id uuid primary key default extensions.gen_random_uuid(),
  farmer_id uuid not null references public.farmers(id) on delete restrict,
  harvest_date date not null,
  weight_kg numeric(10,2) not null check (weight_kg > 0),
  price_per_kg_idr bigint not null check (price_per_kg_idr >= 0),
  zero_price_reason text,
  status text not null default 'recorded' check (status in ('recorded','voided')),
  stock_effective_at timestamptz,
  stock_event_order bigint unique,
  notes text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  check (
    (price_per_kg_idr = 0 and btrim(coalesce(zero_price_reason,'')) <> '')
    or (price_per_kg_idr <> 0)
  ),
  check (
    (status = 'recorded' and stock_effective_at is not null and stock_event_order is not null)
    or (status = 'voided')
  )
);

create table public.harvest_financial_adjustments (
  id uuid primary key default extensions.gen_random_uuid(),
  harvest_id uuid not null references public.harvests(id) on delete restrict,
  amount_delta_idr bigint not null check (amount_delta_idr <> 0),
  reason text not null check (btrim(reason) <> ''),
  recorded_by_user_id uuid not null references public.user_profiles(user_id),
  created_at timestamptz not null default clock_timestamp()
);

create table public.farmer_payments (
  id uuid primary key default extensions.gen_random_uuid(),
  farmer_id uuid not null references public.farmers(id) on delete restrict,
  payment_date date not null,
  amount_idr bigint not null check (amount_idr > 0),
  payment_method text not null check (payment_method in ('cash','bank_transfer','e_wallet')),
  status text not null default 'draft' check (status in ('draft','completed','voided')),
  idempotency_key uuid not null unique,
  notes text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp()
);

create table public.farmer_payment_allocations (
  id uuid primary key default extensions.gen_random_uuid(),
  payment_id uuid not null references public.farmer_payments(id) on delete restrict,
  harvest_id uuid not null references public.harvests(id) on delete restrict,
  amount_idr bigint not null check (amount_idr > 0),
  created_at timestamptz not null default clock_timestamp(),
  unique (payment_id, harvest_id)
);

create table public.farmer_payment_reversals (
  id uuid primary key default extensions.gen_random_uuid(),
  payment_id uuid not null references public.farmer_payments(id) on delete restrict,
  reversal_date date not null,
  amount_idr bigint not null check (amount_idr > 0),
  reversal_kind text not null check (reversal_kind in ('funds_returned','record_correction')),
  payment_method text check (payment_method in ('cash','bank_transfer','e_wallet')),
  reason text not null check (btrim(reason) <> ''),
  status text not null default 'draft' check (status in ('draft','completed','voided')),
  idempotency_key uuid not null unique,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  check (
    (reversal_kind = 'funds_returned' and payment_method is not null)
    or (reversal_kind = 'record_correction' and payment_method is null)
  )
);

create table public.farmer_payment_allocation_reversals (
  id uuid primary key default extensions.gen_random_uuid(),
  reversal_id uuid not null references public.farmer_payment_reversals(id) on delete restrict,
  allocation_id uuid not null references public.farmer_payment_allocations(id) on delete restrict,
  amount_idr bigint not null check (amount_idr > 0),
  created_at timestamptz not null default clock_timestamp(),
  unique (reversal_id, allocation_id)
);

create table public.sales (
  id uuid primary key default extensions.gen_random_uuid(),
  sale_date date not null,
  quantity_kg numeric(10,2) not null check (quantity_kg > 0),
  price_per_kg_idr bigint not null check (price_per_kg_idr >= 0),
  zero_price_reason text,
  buyer_name text not null check (btrim(buyer_name) <> ''),
  buyer_phone text not null check (btrim(buyer_phone) <> ''),
  payment_method text check (payment_method in ('cash','bank_transfer')),
  is_credit_sale boolean not null default false,
  credit_approved_by_user_id uuid references public.user_profiles(user_id),
  credit_approved_at timestamptz,
  status text not null default 'draft' check (status in ('draft','completed','voided')),
  stock_effective_at timestamptz,
  stock_event_order bigint unique,
  notes text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  check (
    (price_per_kg_idr = 0 and btrim(coalesce(zero_price_reason,'')) <> '')
    or (price_per_kg_idr <> 0)
  ),
  check (
    (is_credit_sale = false
      and price_per_kg_idr > 0
      and payment_method in ('cash','bank_transfer')
      and credit_approved_by_user_id is null
      and credit_approved_at is null)
    or (is_credit_sale = false
      and price_per_kg_idr = 0
      and payment_method is null
      and credit_approved_by_user_id is null
      and credit_approved_at is null)
    or (is_credit_sale = true
      and payment_method is null
      and (
        (status = 'draft'
          and (
            (credit_approved_by_user_id is null and credit_approved_at is null)
            or (credit_approved_by_user_id is not null and credit_approved_at is not null)
          ))
        or (status = 'voided')
        or (status = 'completed'
          and credit_approved_by_user_id is not null
          and credit_approved_at is not null)
      ))
  ),
  check (
    (status = 'draft' and stock_effective_at is null and stock_event_order is null)
    or (status = 'completed' and stock_effective_at is not null and stock_event_order is not null)
    or (status = 'voided')
  )
);

create table public.inventory_adjustments (
  id uuid primary key default extensions.gen_random_uuid(),
  movement_date date not null,
  direction text not null check (direction in ('in','out')),
  reason text not null check (reason in ('opening_balance','spoilage','damage','return','correction')),
  quantity_kg numeric(10,2) not null check (quantity_kg > 0),
  status text not null default 'draft' check (status in ('draft','posted','voided')),
  stock_effective_at timestamptz,
  stock_event_order bigint unique,
  notes text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  check (
    (reason = 'opening_balance' and direction = 'in')
    or (reason in ('spoilage','damage') and direction = 'out')
    or (reason = 'return' and direction = 'in')
    or (reason = 'correction')
  ),
  check (reason <> 'correction' or btrim(coalesce(notes,'')) <> ''),
  check (
    (status = 'draft' and stock_effective_at is null and stock_event_order is null)
    or (status = 'posted' and stock_effective_at is not null and stock_event_order is not null)
    or (status = 'voided')
  )
);

create unique index inventory_one_opening_balance
  on public.inventory_adjustments(reason)
  where reason = 'opening_balance' and status = 'posted';

create table public.employees (
  id uuid primary key default extensions.gen_random_uuid(),
  full_name text not null check (btrim(full_name) <> ''),
  phone text,
  position text,
  hire_date date,
  employment_end_date date,
  is_active boolean not null default true,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  check (employment_end_date is null or hire_date is null or employment_end_date >= hire_date),
  check (is_active = true or employment_end_date is not null)
);

create table public.employee_salary_history (
  id uuid primary key default extensions.gen_random_uuid(),
  employee_id uuid not null references public.employees(id) on delete restrict,
  effective_date date not null,
  monthly_salary_idr bigint not null check (monthly_salary_idr >= 0),
  changed_by_user_id uuid not null references public.user_profiles(user_id),
  reason text not null check (btrim(reason) <> ''),
  created_at timestamptz not null default clock_timestamp(),
  unique (employee_id, effective_date)
);

create index employee_salary_history_lookup_idx
  on public.employee_salary_history(employee_id, effective_date desc);

create table public.payroll (
  id uuid primary key default extensions.gen_random_uuid(),
  employee_id uuid not null references public.employees(id) on delete restrict,
  payroll_month date not null check (payroll_month = date_trunc('month', payroll_month)::date),
  gross_amount_idr bigint not null check (gross_amount_idr >= 0),
  deductions_idr bigint not null default 0 check (deductions_idr >= 0 and deductions_idr <= gross_amount_idr),
  status text not null default 'draft' check (status in ('draft','due','paid','voided')),
  paid_at timestamptz,
  notes text,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  check ((status = 'paid' and paid_at is not null) or (status <> 'paid' and paid_at is null))
);

create unique index payroll_one_active_per_month
  on public.payroll(employee_id, payroll_month)
  where status <> 'voided';

create table public.payroll_corrections (
  id uuid primary key default extensions.gen_random_uuid(),
  payroll_id uuid not null references public.payroll(id) on delete restrict,
  original_amount_idr bigint not null check (original_amount_idr >= 0),
  corrected_amount_idr bigint not null check (corrected_amount_idr >= 0),
  adjustment_delta_idr bigint not null check (adjustment_delta_idr <> 0),
  correction_reason text not null check (btrim(correction_reason) <> ''),
  authorized_by_user_id uuid not null references public.user_profiles(user_id),
  corrected_at timestamptz not null default clock_timestamp(),
  created_at timestamptz not null default clock_timestamp()
);

create table public.historical_transactions (
  id uuid primary key default extensions.gen_random_uuid(),
  transaction_type text not null check (btrim(transaction_type) <> ''),
  business_date date,
  actual_event_at timestamptz,
  unknown_actual_time boolean not null default false,
  amount_idr bigint,
  quantity_kg numeric(10,2),
  details jsonb not null default '{}'::jsonb,
  manager_reviewed_by uuid references public.user_profiles(user_id),
  manager_reviewed_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  check (
    (unknown_actual_time = true and actual_event_at is null)
    or (unknown_actual_time = false and actual_event_at is not null)
  ),
  check (
    (manager_reviewed_by is null and manager_reviewed_at is null)
    or (manager_reviewed_by is not null and manager_reviewed_at is not null)
  )
);

create table public.harvest_default_price_requests (
  id uuid primary key default extensions.gen_random_uuid(),
  requested_price_per_kg_idr bigint not null check (requested_price_per_kg_idr >= 0),
  reason text not null check (btrim(reason) <> ''),
  status text not null default 'pending'
    check (status in ('pending','approved','rejected','applied','cancelled')),
  requested_by_user_id uuid not null references public.user_profiles(user_id),
  bu_tuti_approved_by_user_id uuid references public.user_profiles(user_id),
  bu_tuti_approved_at timestamptz,
  pak_dedi_approved_by_user_id uuid references public.user_profiles(user_id),
  pak_dedi_approved_at timestamptz,
  applied_at timestamptz,
  created_at timestamptz not null default clock_timestamp(),
  updated_at timestamptz not null default clock_timestamp(),
  check (
    bu_tuti_approved_by_user_id is null
    and bu_tuti_approved_at is null
  or bu_tuti_approved_by_user_id is not null
    and bu_tuti_approved_at is not null
  ),
  check (
    pak_dedi_approved_by_user_id is null
    and pak_dedi_approved_at is null
  or pak_dedi_approved_by_user_id is not null
    and pak_dedi_approved_at is not null
  )
);

create table public.audit_logs (
  id uuid primary key default extensions.gen_random_uuid(),
  actor_type text not null check (actor_type in ('user','system')),
  actor_user_id uuid,
  actor_system text,
  action text not null check (action in ('INSERT','UPDATE','COMPLETE','VOID','ARCHIVE','POST','REVERSE')),
  table_name text not null check (
    table_name in (
      'user_profiles','farmers','harvests','harvest_financial_adjustments',
      'farmer_payments','farmer_payment_allocations','farmer_payment_reversals',
      'farmer_payment_allocation_reversals','sales','inventory_adjustments',
      'employees','employee_salary_history','payroll','payroll_corrections',
      'historical_transactions','harvest_default_price_requests',
      'harvest_default_prices'
    )
  ),
  record_id uuid not null,
  occurred_at timestamptz not null default clock_timestamp(),
  before_values jsonb,
  after_values jsonb,
  check (
    (actor_type = 'user' and actor_user_id is not null and actor_system is null)
    or (
      actor_type = 'system'
      and actor_user_id is null
      and actor_system in ('trusted_account_provisioning','trusted_database_maintenance')
    )
  )
);

create index farmers_active_idx on public.farmers(is_active);
create index harvests_farmer_date_idx on public.harvests(farmer_id, harvest_date);
create index harvests_status_date_idx on public.harvests(status, harvest_date);
create index harvest_adjustments_harvest_created_idx
  on public.harvest_financial_adjustments(harvest_id, created_at);
create index farmer_payments_farmer_date_idx
  on public.farmer_payments(farmer_id, payment_date);
create index farmer_payment_allocations_harvest_idx
  on public.farmer_payment_allocations(harvest_id);
create index farmer_payment_reversals_payment_date_idx
  on public.farmer_payment_reversals(payment_id, reversal_date);
create index farmer_payment_allocation_reversals_allocation_idx
  on public.farmer_payment_allocation_reversals(allocation_id);
create index sales_status_date_idx on public.sales(status, sale_date);
create index inventory_status_date_idx
  on public.inventory_adjustments(status, movement_date);
create index employees_active_idx on public.employees(is_active);
create index payroll_employee_month_idx on public.payroll(employee_id, payroll_month);
create index payroll_corrections_payroll_idx
  on public.payroll_corrections(payroll_id, corrected_at);
create index historical_transactions_date_idx
  on public.historical_transactions(business_date);
create index audit_logs_table_record_idx
  on public.audit_logs(table_name, record_id);
create index audit_logs_occurred_idx
  on public.audit_logs(occurred_at);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = clock_timestamp();
  return new;
end;
$$;

create trigger farmers_updated_at before update on public.farmers
for each row execute function public.set_updated_at();
create trigger harvests_updated_at before update on public.harvests
for each row execute function public.set_updated_at();
create trigger farmer_payments_updated_at before update on public.farmer_payments
for each row execute function public.set_updated_at();
create trigger farmer_payment_reversals_updated_at before update on public.farmer_payment_reversals
for each row execute function public.set_updated_at();
create trigger sales_updated_at before update on public.sales
for each row execute function public.set_updated_at();
create trigger inventory_updated_at before update on public.inventory_adjustments
for each row execute function public.set_updated_at();
create trigger employees_updated_at before update on public.employees
for each row execute function public.set_updated_at();
create trigger payroll_updated_at before update on public.payroll
for each row execute function public.set_updated_at();
create trigger historical_updated_at before update on public.historical_transactions
for each row execute function public.set_updated_at();
create trigger harvest_default_updated_at before update on public.harvest_default_price_requests
for each row execute function public.set_updated_at();

create or replace function private.wib_business_date(p_at timestamptz)
returns date
language sql
immutable
set search_path = ''
as $$
  select (p_at at time zone 'Asia/Jakarta')::date;
$$;

create or replace function private.current_active_profile()
returns public.user_profiles
language sql
stable
security definer
set search_path = ''
as $$
  select p.*
  from public.user_profiles p
  where p.user_id = auth.uid()
    and p.is_active = true;
$$;

create or replace function private.current_is_manager()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.user_profiles p
    where p.user_id = auth.uid()
      and p.is_active = true
      and p.role = 'manager'
  );
$$;

create or replace function private.current_has_capability(p_code text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.user_profiles p
    where p.user_id = auth.uid()
      and p.is_active = true
      and (
        (p_code = 'confirm_sale_handoff' and p.can_confirm_sale_handoff)
        or (p_code = 'authorize_payroll_correction' and p.can_authorize_payroll_correction)
        or (p_code = 'authorize_farmer_payment_reversal' and p.can_authorize_farmer_payment_reversal)
        or (p_code = 'approve_credit_sale' and p.can_approve_credit_sale)
        or (p_code = 'approve_harvest_price_default_change' and p.can_approve_harvest_price_default_change)
        or (p_code = 'correct_unpaid_harvest' and p.can_correct_unpaid_harvest)
        or (p_code = 'change_employee_salary' and p.can_change_employee_salary)
      )
  );
$$;

create or replace function private.require_active_profile()
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid;
begin
  v_user_id := auth.uid();
  if v_user_id is null then
    raise exception 'authentication required';
  end if;
  if not exists (
    select 1
    from public.user_profiles p
    where p.user_id = v_user_id
      and p.is_active = true
  ) then
    raise exception 'active application profile required';
  end if;
  return v_user_id;
end;
$$;

create or replace function private.require_manager()
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := private.require_active_profile();
begin
  if not exists (
    select 1
    from public.user_profiles p
    where p.user_id = v_user_id
      and p.role = 'manager'
  ) then
    raise exception 'manager permission required';
  end if;
  return v_user_id;
end;
$$;

create or replace function private.require_capability(p_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := private.require_active_profile();
begin
  if not private.current_has_capability(p_code) then
    raise exception 'required capability not granted: %', p_code;
  end if;
  return v_user_id;
end;
$$;

create or replace function private.append_audit(
  p_actor_user_id uuid,
  p_action text,
  p_table_name text,
  p_record_id uuid,
  p_before jsonb,
  p_after jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_actor_user_id is null then
    insert into public.audit_logs(
      actor_type, actor_user_id, actor_system, action, table_name,
      record_id, occurred_at, before_values, after_values
    )
    values(
      'system', null, 'trusted_database_maintenance', p_action, p_table_name,
      p_record_id, clock_timestamp(), p_before, p_after
    );
  else
    insert into public.audit_logs(
      actor_type, actor_user_id, actor_system, action, table_name,
      record_id, occurred_at, before_values, after_values
    )
    values(
      'user', p_actor_user_id, null, p_action, p_table_name,
      p_record_id, clock_timestamp(), p_before, p_after
    );
  end if;
end;
$$;

create or replace function public.audit_application_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := auth.uid();
  v_action text := 'UPDATE';
  v_record_id uuid;
  v_before jsonb := null;
  v_after jsonb := null;
  v_old_status text;
  v_new_status text;
begin
  if tg_op = 'DELETE' then
    raise exception 'direct delete is not allowed';
  end if;

  if tg_op = 'INSERT' then
    v_action := 'INSERT';
    if tg_table_name = 'farmer_payment_allocation_reversals' then
      v_action := 'REVERSE';
    end if;
  elsif tg_table_name in (
    'harvests','sales','inventory_adjustments','farmer_payments',
    'farmer_payment_reversals','payroll'
  ) then
    v_old_status := coalesce(old::jsonb ->> 'status', '');
    v_new_status := coalesce(new::jsonb ->> 'status', '');
    if v_new_status <> v_old_status then
      if v_new_status in ('voided') then
        v_action := 'VOID';
    elsif tg_table_name = 'farmer_payment_reversals' and v_new_status = 'completed' then
      v_action := 'REVERSE';
      elsif v_new_status = 'completed' then
        v_action := 'COMPLETE';
      elsif tg_table_name = 'inventory_adjustments' and v_new_status = 'posted' then
        v_action := 'POST';
      elsif tg_table_name = 'payroll' and v_new_status = 'paid' then
        v_action := 'COMPLETE';
      end if;
    end if;
  elsif tg_table_name in ('farmers','employees') then
    if (old::jsonb ->> 'is_active') = 'true'
      and (new::jsonb ->> 'is_active') = 'false' then
      v_action := 'ARCHIVE';
    end if;
  end if;

  if tg_table_name = 'user_profiles' then
    v_record_id := (new::jsonb ->> 'user_id')::uuid;
  else
    v_record_id := (new::jsonb ->> 'id')::uuid;
  end if;

  if tg_op = 'UPDATE' then
    v_before := to_jsonb(old);
    v_after := to_jsonb(new);
  elsif tg_op = 'INSERT' then
    v_after := to_jsonb(new);
  end if;

  perform private.append_audit(
    v_actor, v_action, tg_table_name, v_record_id, v_before, v_after
  );
  return new;
end;
$$;

create trigger audit_user_profiles after insert or update on public.user_profiles
for each row execute function public.audit_application_change();
create trigger audit_farmers after insert or update on public.farmers
for each row execute function public.audit_application_change();
create trigger audit_harvests after insert or update on public.harvests
for each row execute function public.audit_application_change();
create trigger audit_harvest_adjustments after insert or update on public.harvest_financial_adjustments
for each row execute function public.audit_application_change();
create trigger audit_farmer_payments after insert or update on public.farmer_payments
for each row execute function public.audit_application_change();
create trigger audit_farmer_payment_allocations after insert or update on public.farmer_payment_allocations
for each row execute function public.audit_application_change();
create trigger audit_farmer_payment_reversals after insert or update on public.farmer_payment_reversals
for each row execute function public.audit_application_change();
create trigger audit_farmer_allocation_reversals after insert or update on public.farmer_payment_allocation_reversals
for each row execute function public.audit_application_change();
create trigger audit_sales after insert or update on public.sales
for each row execute function public.audit_application_change();
create trigger audit_inventory after insert or update on public.inventory_adjustments
for each row execute function public.audit_application_change();
create trigger audit_employees after insert or update on public.employees
for each row execute function public.audit_application_change();
create trigger audit_employee_salary_history after insert or update on public.employee_salary_history
for each row execute function public.audit_application_change();
create trigger audit_payroll after insert or update on public.payroll
for each row execute function public.audit_application_change();
create trigger audit_payroll_corrections after insert or update on public.payroll_corrections
for each row execute function public.audit_application_change();
create trigger audit_historical after insert or update on public.historical_transactions
for each row execute function public.audit_application_change();
create trigger audit_default_request after insert or update on public.harvest_default_price_requests
for each row execute function public.audit_application_change();
create trigger audit_default_price after insert or update on public.harvest_default_prices
for each row execute function public.audit_application_change();

create view public.harvest_balances
with (security_invoker = true) as
select
  h.id as harvest_id,
  h.farmer_id,
  h.harvest_date,
  h.stock_effective_at,
  round(h.weight_kg * h.price_per_kg_idr::numeric)::bigint
    + coalesce(sum(fa.amount_delta_idr),0) as adjusted_payable_idr,
  coalesce((
    select sum(fpa.amount_idr)
    from public.farmer_payment_allocations fpa
    join public.farmer_payments fp on fp.id = fpa.payment_id
    where fpa.harvest_id = h.id and fp.status = 'completed'
  ),0)
  - coalesce((
    select sum(fpar.amount_idr)
    from public.farmer_payment_allocation_reversals fpar
    join public.farmer_payment_reversals fpr on fpr.id = fpar.reversal_id
    join public.farmer_payment_allocations fpa on fpa.id = fpar.allocation_id
    where fpa.harvest_id = h.id and fpr.status = 'completed'
  ),0) as net_paid_idr
from public.harvests h
left join public.harvest_financial_adjustments fa on fa.harvest_id = h.id
where h.status = 'recorded'
group by h.id;

create view public.harvest_balances_with_outstanding
with (security_invoker = true) as
select
  hb.*,
  greatest(hb.adjusted_payable_idr - hb.net_paid_idr, 0) as outstanding_idr
from public.harvest_balances hb;

create view public.sale_totals
with (security_invoker = true) as
select
  s.id as sale_id,
  round(s.quantity_kg * s.price_per_kg_idr::numeric)::bigint as sale_total_idr
from public.sales s;

create or replace function public.stock_as_of(p_business_date date)
returns numeric
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_opened_at timestamptz;
  v_boundary timestamptz;
  v_total numeric;
begin
  perform private.require_manager();

  select max(stock_effective_at)
  into v_opened_at
  from public.inventory_adjustments
  where reason = 'opening_balance'
    and status = 'posted';

  if v_opened_at is null then
    return null;
  end if;

  v_boundary := (p_business_date + 1)::timestamp at time zone 'Asia/Jakarta';
  if v_boundary <= v_opened_at then
    return null;
  end if;

  select sum(delta)
  into v_total
  from (
    select stock_effective_at, quantity_kg as delta
    from public.inventory_adjustments
    where status = 'posted'
      and reason = 'opening_balance'
    union all
    select stock_effective_at, quantity_kg as delta
    from public.inventory_adjustments
    where status = 'posted'
      and reason <> 'opening_balance'
      and direction = 'in'
    union all
    select stock_effective_at, -quantity_kg as delta
    from public.inventory_adjustments
    where status = 'posted'
      and reason <> 'opening_balance'
      and direction = 'out'
    union all
    select stock_effective_at, weight_kg as delta
    from public.harvests
    where status = 'recorded'
    union all
    select stock_effective_at, -quantity_kg as delta
    from public.sales
    where status = 'completed'
  ) ledger
  where stock_effective_at >= v_opened_at
    and stock_effective_at < v_boundary;

  return coalesce(v_total, 0);
end;
$$;

alter table public.user_profiles enable row level security;
alter table public.farmers enable row level security;
alter table public.harvests enable row level security;
alter table public.harvest_financial_adjustments enable row level security;
alter table public.farmer_payments enable row level security;
alter table public.farmer_payment_allocations enable row level security;
alter table public.farmer_payment_reversals enable row level security;
alter table public.farmer_payment_allocation_reversals enable row level security;
alter table public.sales enable row level security;
alter table public.inventory_adjustments enable row level security;
alter table public.employees enable row level security;
alter table public.employee_salary_history enable row level security;
alter table public.payroll enable row level security;
alter table public.payroll_corrections enable row level security;
alter table public.historical_transactions enable row level security;
alter table public.harvest_default_price_requests enable row level security;
alter table public.harvest_default_prices enable row level security;
alter table public.audit_logs enable row level security;

-- Force RLS even for table owners. The NOLOGIN dsm_function_owner receives
-- only one explicit all-operations policy. Authenticated/anon roles receive
-- only read policies or no table write policy.
do $$
declare
  r record;
  v_current_owner oid;
  v_dsm_owner oid;
  v_sequence_owner oid;
begin
  select oid
  into v_current_owner
  from pg_roles
  where rolname = current_user;
  select oid
  into v_dsm_owner
  from pg_roles
  where rolname = 'dsm_function_owner';
  select relowner
  into v_sequence_owner
  from pg_class
  where oid = 'public.stock_event_seq'::regclass;

  if not pg_has_role(current_user, 'dsm_function_owner', 'USAGE') then
    raise exception 'migration role % is not a member of dsm_function_owner',
      current_user;
  end if;

  for r in
    select c.oid::regclass as table_name
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relkind = 'r'
      and c.relowner = v_current_owner
      and c.relname in (
        'user_profiles','farmers','harvest_default_prices','harvests',
        'harvest_financial_adjustments','farmer_payments',
        'farmer_payment_allocations','farmer_payment_reversals',
        'farmer_payment_allocation_reversals','sales',
        'inventory_adjustments','employees','employee_salary_history',
        'payroll','payroll_corrections','historical_transactions',
        'harvest_default_price_requests','audit_logs'
      )
      and c.relname in (
        'user_profiles','farmers','harvest_default_prices','harvests',
        'harvest_financial_adjustments','farmer_payments',
        'farmer_payment_allocations','farmer_payment_reversals',
        'farmer_payment_allocation_reversals','sales',
        'inventory_adjustments','employees','employee_salary_history',
        'payroll','payroll_corrections','historical_transactions',
        'harvest_default_price_requests','audit_logs'
      )
      and c.relname not in ('spatial_ref_sys')
  loop
    execute format('alter table %s force row level security', r.table_name);
  end loop;
end;
$$;

do $$
declare
  r record;
  v_current_owner oid;
  v_dsm_owner oid;
  v_sequence_owner oid;
begin
  select oid
  into v_current_owner
  from pg_roles
  where rolname = current_user;
  select oid
  into v_dsm_owner
  from pg_roles
  where rolname = 'dsm_function_owner';
  select relowner
  into v_sequence_owner
  from pg_class
  where oid = 'public.stock_event_seq'::regclass;

  if not pg_has_role(current_user, 'dsm_function_owner', 'USAGE') then
    raise exception 'migration role % is not a member of dsm_function_owner',
      current_user;
  end if;

  for r in
    select c.oid::regclass as table_name,
           c.relname as table_relname
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relkind = 'r'
  loop
    if not exists (
      select 1
      from pg_policies
      where schemaname = 'public'
        and tablename = r.table_relname
        and policyname = 'dsm_owner_full'
    ) then
      execute format(
        'create policy dsm_owner_full on %s for all to dsm_function_owner using (true) with check (true)',
        r.table_name
      );
    end if;
  end loop;
end;
$$;

create policy user_profiles_self_read
  on public.user_profiles
  for select
  to authenticated
  using (user_id = auth.uid());

create policy audit_logs_manager_read
  on public.audit_logs
  for select
  to authenticated
  using (private.current_is_manager());

create policy farmers_manager_read
  on public.farmers for select to authenticated
  using (private.current_is_manager());
create policy harvests_manager_read
  on public.harvests for select to authenticated
  using (private.current_is_manager());
create policy harvest_adjustments_manager_read
  on public.harvest_financial_adjustments for select to authenticated
  using (private.current_is_manager());
create policy payments_manager_read
  on public.farmer_payments for select to authenticated
  using (private.current_is_manager());
create policy payment_allocations_manager_read
  on public.farmer_payment_allocations for select to authenticated
  using (private.current_is_manager());
create policy payment_reversals_manager_read
  on public.farmer_payment_reversals for select to authenticated
  using (
    private.current_is_manager()
    or private.current_has_capability('authorize_farmer_payment_reversal')
  );
create policy payment_allocation_reversals_manager_read
  on public.farmer_payment_allocation_reversals for select to authenticated
  using (
    private.current_is_manager()
    or private.current_has_capability('authorize_farmer_payment_reversal')
  );
create policy sales_manager_read
  on public.sales for select to authenticated
  using (private.current_is_manager());
create policy inventory_manager_read
  on public.inventory_adjustments for select to authenticated
  using (private.current_is_manager());
create policy employees_manager_read
  on public.employees for select to authenticated
  using (private.current_is_manager());
create policy employee_salary_history_manager_read
  on public.employee_salary_history for select to authenticated
  using (private.current_is_manager());
create policy payroll_manager_read
  on public.payroll for select to authenticated
  using (
    private.current_is_manager()
    or private.current_has_capability('authorize_payroll_correction')
  );
create policy payroll_corrections_manager_read
  on public.payroll_corrections for select to authenticated
  using (
    private.current_is_manager()
    or private.current_has_capability('authorize_payroll_correction')
  );
create policy historical_manager_read
  on public.historical_transactions for select to authenticated
  using (private.current_is_manager());
create policy harvest_default_manager_read
  on public.harvest_default_price_requests for select to authenticated
  using (
    private.current_is_manager()
    or private.current_has_capability('approve_harvest_price_default_change')
  );

create policy harvest_default_price_manager_read
  on public.harvest_default_prices for select to authenticated
  using (
    private.current_is_manager()
    or private.current_has_capability('approve_harvest_price_default_change')
  );

-- No application INSERT, UPDATE, or DELETE policy is created.
-- Public-table privileges are explicit: SELECT only, then controlled RPC EXECUTE.
revoke all on all tables in schema public from public;
revoke all on all tables in schema public from anon;
revoke all on all tables in schema public from authenticated;
revoke all on all sequences in schema public from public;
revoke all on all sequences in schema public from anon;
revoke all on all sequences in schema public from authenticated;
revoke all on all functions in schema public from public, anon;

grant usage on schema public to authenticated;
grant select on
  public.user_profiles,
  public.farmers,
  public.harvests,
  public.harvest_financial_adjustments,
  public.farmer_payments,
  public.farmer_payment_allocations,
  public.farmer_payment_reversals,
  public.farmer_payment_allocation_reversals,
  public.sales,
  public.inventory_adjustments,
  public.employees,
  public.employee_salary_history,
  public.payroll,
  public.payroll_corrections,
  public.historical_transactions,
  public.harvest_default_price_requests,
  public.harvest_default_prices,
  public.audit_logs
to authenticated;

grant select on
  public.harvest_balances,
  public.harvest_balances_with_outstanding,
  public.sale_totals
to authenticated;

revoke all on schema private from public, anon, authenticated;

create or replace function private.validate_stock_timeline()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_origin timestamptz;
  v_balance numeric(30,2) := 0;
  v_row record;
begin
  select max(stock_effective_at)
  into v_origin
  from public.inventory_adjustments
  where status = 'posted'
    and reason = 'opening_balance';

  if v_origin is null then
    raise exception 'opening stock balance is not posted';
  end if;

  for v_row in
    select stock_effective_at, stock_event_order, direction as delta
    from (
      select stock_effective_at, stock_event_order,
             quantity_kg as direction
      from public.inventory_adjustments
      where status = 'posted'
        and reason = 'opening_balance'
      union all
      select stock_effective_at, stock_event_order,
             quantity_kg as direction
      from public.inventory_adjustments
      where status = 'posted'
        and reason <> 'opening_balance'
        and direction = 'in'
      union all
      select stock_effective_at, stock_event_order,
             -quantity_kg as direction
      from public.inventory_adjustments
      where status = 'posted'
        and reason <> 'opening_balance'
        and direction = 'out'
      union all
      select stock_effective_at, stock_event_order, weight_kg as direction
      from public.harvests
      where status = 'recorded'
      union all
      select stock_effective_at, stock_event_order, -quantity_kg as direction
      from public.sales
      where status = 'completed'
    ) ledger
    where stock_effective_at >= v_origin
    order by stock_effective_at, stock_event_order
  loop
    v_balance := v_balance + v_row.delta;
    if v_balance < 0 then
      raise exception 'stock would become negative';
    end if;
  end loop;
end;
$$;

create or replace function public.request_harvest_default_price_change(
  p_requested_price_per_kg_idr bigint,
  p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_id uuid;
begin
  if p_requested_price_per_kg_idr is null
    or p_requested_price_per_kg_idr < 0 then
    raise exception 'requested default price must be nonnegative';
  end if;
  if btrim(coalesce(p_reason,'')) = '' then
    raise exception 'default price change reason is required';
  end if;
  insert into public.harvest_default_price_requests(
    requested_price_per_kg_idr, reason, status, requested_by_user_id
  )
  values(
    p_requested_price_per_kg_idr, btrim(p_reason), 'pending', v_actor
  )
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.approve_harvest_default_price_change(p_request_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_capability('approve_harvest_price_default_change');
  v_request public.harvest_default_price_requests%rowtype;
  v_profile public.user_profiles%rowtype;
begin
  select * into v_profile
  from public.user_profiles
  where user_id = v_actor;

  select * into v_request
  from public.harvest_default_price_requests
  where id = p_request_id
  for update;
  if not found or v_request.status <> 'pending' then
    raise exception 'pending harvest default price request not found';
  end if;

  if v_profile.is_bu_tuti = true then
    if v_request.bu_tuti_approved_by_user_id is not null then
      raise exception 'Bu Tuti has already approved this request';
    end if;
    update public.harvest_default_price_requests
    set bu_tuti_approved_by_user_id = v_actor,
        bu_tuti_approved_at = clock_timestamp()
    where id = p_request_id;
  elsif v_profile.is_pak_dedi = true then
    if v_request.pak_dedi_approved_by_user_id is not null then
      raise exception 'Pak Dedi has already approved this request';
    end if;
    update public.harvest_default_price_requests
    set pak_dedi_approved_by_user_id = v_actor,
        pak_dedi_approved_at = clock_timestamp()
    where id = p_request_id;
  else
    raise exception 'only Bu Tuti or Pak Dedi may approve this request';
  end if;

  select * into v_request
  from public.harvest_default_price_requests
  where id = p_request_id;

  if v_request.bu_tuti_approved_by_user_id is not null
    and v_request.pak_dedi_approved_by_user_id is not null then
    update public.harvest_default_prices
    set price_per_kg_idr = v_request.requested_price_per_kg_idr,
        effective_at = clock_timestamp(),
        updated_by_user_id = v_actor,
        updated_at = clock_timestamp()
    where singleton_key = true;
    update public.harvest_default_price_requests
    set status = 'applied',
        applied_at = clock_timestamp()
    where id = p_request_id;
  end if;
end;
$$;

create or replace function public.create_farmer(
  p_name text,
  p_phone text,
  p_address text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_id uuid;
begin
  if btrim(coalesce(p_name,'')) = ''
    or btrim(coalesce(p_phone,'')) = ''
    or btrim(coalesce(p_address,'')) = '' then
    raise exception 'name, phone, and address are required';
  end if;
  insert into public.farmers(name, phone, address)
  values(btrim(p_name), btrim(p_phone), btrim(p_address))
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.update_farmer(
  p_farmer_id uuid,
  p_name text,
  p_phone text,
  p_address text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
begin
  if btrim(coalesce(p_name,'')) = ''
    or btrim(coalesce(p_phone,'')) = ''
    or btrim(coalesce(p_address,'')) = '' then
    raise exception 'name, phone, and address are required';
  end if;
  update public.farmers
  set name = btrim(p_name),
      phone = btrim(p_phone),
      address = btrim(p_address)
  where id = p_farmer_id
    and is_active = true;
  if not found then
    raise exception 'active farmer not found';
  end if;
end;
$$;

create or replace function public.archive_farmer(p_farmer_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_harvest_ids uuid[];
  v_payment_ids uuid[];
  v_reversal_ids uuid[];
  v_allocation_ids uuid[];
  v_allocation_reversal_ids uuid[];
  v_id uuid;
begin
  update public.farmers
  set is_active = false
  where id = p_farmer_id
    and is_active = true;
  if not found then
    raise exception 'active farmer not found';
  end if;
end;
$$;

create or replace function public.record_harvest(
  p_farmer_id uuid,
  p_harvest_date date,
  p_weight_kg numeric,
  p_price_per_kg_idr bigint,
  p_zero_price_reason text,
  p_stock_effective_at timestamptz,
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_id uuid;
  v_order bigint;
  v_origin timestamptz;
  v_price bigint;
begin
  perform pg_advisory_xact_lock(710128001);

  v_price := p_price_per_kg_idr;
  if v_price is null then
    select price_per_kg_idr
    into v_price
    from public.harvest_default_prices
    where singleton_key = true;
  end if;
  if v_price is null then
    v_price := 35000;
  end if;

  if p_weight_kg is null or p_weight_kg <= 0 then
    raise exception 'weight must be greater than zero';
  end if;
  if v_price < 0 then
    raise exception 'price must be nonnegative';
  end if;
  if v_price = 0
    and btrim(coalesce(p_zero_price_reason,'')) = '' then
    raise exception 'zero-price reason is required';
  end if;
  if p_stock_effective_at is null
    or p_stock_effective_at > clock_timestamp()
    or private.wib_business_date(p_stock_effective_at) <> p_harvest_date then
    raise exception 'actual stock time is required and must match harvest date';
  end if;
  if not exists (
    select 1 from public.farmers
    where id = p_farmer_id and is_active = true
  ) then
    raise exception 'active farmer not found';
  end if;

  select max(stock_effective_at)
  into v_origin
  from public.inventory_adjustments
  where status = 'posted'
    and reason = 'opening_balance';
  if v_origin is null then
    raise exception 'opening stock balance must be posted before operational harvests';
  end if;
  if p_stock_effective_at < v_origin then
    raise exception 'operational harvest predates opening stock';
  end if;

  v_order := nextval('public.stock_event_seq');
  insert into public.harvests(
    farmer_id, harvest_date, weight_kg, price_per_kg_idr,
    zero_price_reason, status, stock_effective_at, stock_event_order, notes
  )
  values(
    p_farmer_id, p_harvest_date, p_weight_kg, v_price,
    case when v_price = 0 then btrim(p_zero_price_reason) else null end,
    'recorded', p_stock_effective_at, v_order, p_notes
  )
  returning id into v_id;
  perform private.validate_stock_timeline();
  return v_id;
end;
$$;

create or replace function public.correct_harvest_before_allocation(
  p_harvest_id uuid,
  p_weight_kg numeric,
  p_price_per_kg_idr bigint,
  p_zero_price_reason text,
  p_stock_effective_at timestamptz,
  p_notes text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_capability('correct_unpaid_harvest');
  v_harvest public.harvests%rowtype;
  v_origin timestamptz;
  v_payment_ids uuid[];
  v_reversal_ids uuid[];
  v_allocation_ids uuid[];
  v_reversal_allocation_ids uuid[];
  v_id uuid;
begin
  if not exists (
    select 1
    from public.user_profiles
    where user_id = v_actor
      and is_bu_tuti = true
  ) then
    raise exception 'only Bu Tuti may correct unpaid harvest records';
  end if;
  if p_weight_kg is null or p_weight_kg <= 0
    or p_price_per_kg_idr is null or p_price_per_kg_idr < 0 then
    raise exception 'weight and nonnegative price are required';
  end if;
  if p_price_per_kg_idr = 0
    and btrim(coalesce(p_zero_price_reason,'')) = '' then
    raise exception 'zero-price reason is required';
  end if;
  if p_stock_effective_at is null
    or p_stock_effective_at > clock_timestamp()
    or private.wib_business_date(p_stock_effective_at) <> (
      select harvest_date
      from public.harvests
      where id = p_harvest_id
    ) then
    raise exception 'actual stock time is required and must match harvest date';
  end if;
  perform pg_advisory_xact_lock(710128001);
  select * into v_harvest
  from public.harvests
  where id = p_harvest_id
  for update;
  if not found or v_harvest.status <> 'recorded' then
    raise exception 'recorded harvest not found';
  end if;
  select max(stock_effective_at)
  into v_origin
  from public.inventory_adjustments
  where status = 'posted'
    and reason = 'opening_balance';
  if v_origin is null then
    raise exception 'opening stock balance is not posted';
  end if;
  if p_stock_effective_at < v_origin then
    raise exception 'corrected harvest timestamp cannot precede opening stock';
  end if;

  select array_agg(distinct fp.id order by fp.id)
  into v_payment_ids
  from public.farmer_payment_allocations fpa
  join public.farmer_payments fp on fp.id = fpa.payment_id
  where fpa.harvest_id = p_harvest_id;
  if v_payment_ids is not null then
    foreach v_id in array v_payment_ids loop
      perform 1 from public.farmer_payments where id = v_id for update;
    end loop;
  end if;

  select array_agg(distinct fpr.id order by fpr.id)
  into v_reversal_ids
  from public.farmer_payment_allocations fpa
  join public.farmer_payment_allocation_reversals fpar on fpar.allocation_id = fpa.id
  join public.farmer_payment_reversals fpr on fpr.id = fpar.reversal_id
  where fpa.harvest_id = p_harvest_id;
  if v_reversal_ids is not null then
    foreach v_id in array v_reversal_ids loop
      perform 1 from public.farmer_payment_reversals where id = v_id for update;
    end loop;
  end if;

  select array_agg(distinct fpa.id order by fpa.id)
  into v_allocation_ids
  from public.farmer_payment_allocations fpa
  where fpa.harvest_id = p_harvest_id;
  if v_allocation_ids is not null then
    foreach v_id in array v_allocation_ids loop
      perform 1 from public.farmer_payment_allocations where id = v_id for update;
    end loop;
  end if;

  select array_agg(distinct fpar.id order by fpar.id)
  into v_reversal_allocation_ids
  from public.farmer_payment_allocations fpa
  join public.farmer_payment_allocation_reversals fpar on fpar.allocation_id = fpa.id
  where fpa.harvest_id = p_harvest_id;
  if v_reversal_allocation_ids is not null then
    foreach v_id in array v_reversal_allocation_ids loop
      perform 1 from public.farmer_payment_allocation_reversals where id = v_id for update;
    end loop;
  end if;

  if exists (
    select 1
    from public.farmer_payment_allocations fpa
    join public.farmer_payments fp on fp.id = fpa.payment_id
    where fpa.harvest_id = p_harvest_id
      and fp.status = 'completed'
  ) then
    raise exception 'paid harvest correction is not allowed; use financial adjustment';
  end if;

  update public.harvests
  set weight_kg = p_weight_kg,
      price_per_kg_idr = p_price_per_kg_idr,
      zero_price_reason =
        case when p_price_per_kg_idr = 0 then btrim(p_zero_price_reason) else null end,
      stock_effective_at = p_stock_effective_at,
      notes = p_notes
  where id = p_harvest_id;
  perform private.validate_stock_timeline();
end;
$$;

create or replace function public.void_harvest(p_harvest_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_harvest_ids uuid[];
  v_payment_ids uuid[];
  v_reversal_ids uuid[];
  v_allocation_ids uuid[];
  v_allocation_reversal_ids uuid[];
  v_id uuid;
begin
  if btrim(coalesce(p_reason,'')) = '' then
    raise exception 'void reason is required';
  end if;
  perform pg_advisory_xact_lock(710128001);

  select array_agg(id order by id)
  into v_harvest_ids
  from public.harvests
  where id = p_harvest_id;
  if v_harvest_ids is not null then
    foreach v_id in array v_harvest_ids loop
      perform 1 from public.harvests where id = v_id for update;
    end loop;
  end if;

  select array_agg(distinct fp.id order by fp.id)
  into v_payment_ids
  from public.farmer_payment_allocations fpa
  join public.farmer_payments fp on fp.id = fpa.payment_id
  where fpa.harvest_id = p_harvest_id;
  if v_payment_ids is not null then
    foreach v_id in array v_payment_ids loop
      perform 1 from public.farmer_payments where id = v_id for update;
    end loop;
  end if;

  select array_agg(distinct fpr.id order by fpr.id)
  into v_reversal_ids
  from public.farmer_payment_reversals fpr
  join public.farmer_payments fp on fp.id = fpr.payment_id
  join public.farmer_payment_allocations fpa on fpa.payment_id = fp.id
  where fpa.harvest_id = p_harvest_id;
  if v_reversal_ids is not null then
    foreach v_id in array v_reversal_ids loop
      perform 1 from public.farmer_payment_reversals where id = v_id for update;
    end loop;
  end if;

  select array_agg(distinct fpa.id order by fpa.id)
  into v_allocation_ids
  from public.farmer_payment_allocations fpa
  where fpa.harvest_id = p_harvest_id;
  if v_allocation_ids is not null then
    foreach v_id in array v_allocation_ids loop
      perform 1 from public.farmer_payment_allocations where id = v_id for update;
    end loop;
  end if;

  select array_agg(distinct fpar.id order by fpar.id)
  into v_allocation_reversal_ids
  from public.farmer_payment_allocation_reversals fpar
  join public.farmer_payment_allocations fpa on fpa.id = fpar.allocation_id
  where fpa.harvest_id = p_harvest_id;
  if v_allocation_reversal_ids is not null then
    foreach v_id in array v_allocation_reversal_ids loop
      perform 1 from public.farmer_payment_allocation_reversals where id = v_id for update;
    end loop;
  end if;

  if exists (
    select 1
    from public.harvests h
    join public.harvest_balances_with_outstanding hb
      on hb.harvest_id = h.id
    where h.id = p_harvest_id
      and hb.net_paid_idr <> 0
  ) then
    raise exception 'harvest cannot be voided while net paid';
  end if;

  update public.harvests
  set status = 'voided',
      notes = btrim(coalesce(p_reason,''))
  where id = p_harvest_id
    and status = 'recorded';
  if not found then
    raise exception 'recorded harvest not found';
  end if;
  perform private.validate_stock_timeline();
end;
$$;

create or replace function public.create_draft_farmer_payment(
  p_farmer_id uuid,
  p_payment_date date,
  p_amount_idr bigint,
  p_payment_method text,
  p_notes text,
  p_idempotency_key uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_existing public.farmer_payments%rowtype;
  v_outstanding bigint;
  v_id uuid;
begin
  if p_amount_idr is null or p_amount_idr <= 0 then
    raise exception 'payment amount must be greater than zero';
  end if;
  if p_payment_method not in ('cash','bank_transfer','e_wallet') then
    raise exception 'invalid payment method';
  end if;
  if p_idempotency_key is null then
    raise exception 'idempotency key is required';
  end if;

  select * into v_existing
  from public.farmer_payments
  where idempotency_key = p_idempotency_key;
  if found then
    if v_existing.farmer_id <> p_farmer_id
      or v_existing.payment_date <> p_payment_date
      or v_existing.amount_idr <> p_amount_idr
      or v_existing.payment_method <> p_payment_method
      or coalesce(btrim(v_existing.notes),'') <>
         coalesce(nullif(btrim(p_notes),''),'') then
      raise exception 'idempotency key conflict';
    end if;
    return v_existing.id;
  end if;

  select coalesce(sum(outstanding_idr),0)
  into v_outstanding
  from public.harvest_balances_with_outstanding
  where farmer_id = p_farmer_id;
  if p_amount_idr > v_outstanding then
    raise exception 'payment exceeds outstanding harvest debt';
  end if;

  insert into public.farmer_payments(
    farmer_id, payment_date, amount_idr, payment_method,
    status, idempotency_key, notes
  )
  values(
    p_farmer_id, p_payment_date, p_amount_idr, p_payment_method,
    'draft', p_idempotency_key,
    nullif(btrim(coalesce(p_notes,'')), '')
  )
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.complete_farmer_payment(p_payment_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_payment public.farmer_payments%rowtype;
  v_remaining bigint;
  v_allocated bigint := 0;
  v_harvest record;
  v_harvest_ids uuid[];
  v_harvest_id uuid;
  v_amount bigint;
begin
  select * into v_payment
  from public.farmer_payments
  where id = p_payment_id;
  if not found then
    raise exception 'payment not found';
  end if;
  if v_payment.status = 'completed' then
    if coalesce((
      select sum(amount_idr)
      from public.farmer_payment_allocations
      where payment_id = v_payment.id
    ),0) <> v_payment.amount_idr then
      raise exception 'completed payment allocations are inconsistent';
    end if;
    return v_payment.id;
  end if;
  if v_payment.status <> 'draft' then
    raise exception 'payment is not draft';
  end if;

  select array_agg(harvest_id order by harvest_id)
  into v_harvest_ids
  from public.harvest_balances_with_outstanding
  where farmer_id = v_payment.farmer_id
    and outstanding_idr > 0;

  if v_harvest_ids is not null then
    foreach v_harvest_id in array v_harvest_ids loop
      perform 1 from public.harvests where id = v_harvest_id for update;
    end loop;
  end if;
  perform 1 from public.farmer_payments where id = v_payment.id for update;
  select * into v_payment
  from public.farmer_payments
  where id = v_payment.id;
  if v_payment.status <> 'draft' then
    raise exception 'payment changed before completion';
  end if;

  if coalesce((
    select sum(hb.outstanding_idr)
    from public.harvest_balances_with_outstanding hb
    where hb.farmer_id = v_payment.farmer_id
  ),0) < v_payment.amount_idr then
    raise exception 'payment exceeds outstanding harvest debt';
  end if;

  v_remaining := v_payment.amount_idr;
  for v_harvest in
    select hb.*
    from public.harvest_balances_with_outstanding hb
    where hb.farmer_id = v_payment.farmer_id
      and hb.outstanding_idr > 0
    order by hb.harvest_date, hb.stock_effective_at, hb.harvest_id
  loop
    exit when v_remaining = 0;
    v_amount := least(v_remaining, v_harvest.outstanding_idr);
    insert into public.farmer_payment_allocations(
      payment_id, harvest_id, amount_idr
    )
    values(v_payment.id, v_harvest.harvest_id, v_amount);
    v_allocated := v_allocated + v_amount;
    v_remaining := v_remaining - v_amount;
  end loop;
  if v_remaining <> 0 then
    raise exception 'payment exceeds outstanding harvest debt';
  end if;

  update public.farmer_payments
  set status = 'completed'
  where id = v_payment.id;
  return v_payment.id;
end;
$$;

create or replace function public.create_draft_farmer_payment_reversal(
  p_payment_id uuid,
  p_reversal_date date,
  p_amount_idr bigint,
  p_reversal_kind text,
  p_payment_method text,
  p_reason text,
  p_idempotency_key uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_capability('authorize_farmer_payment_reversal');
  v_existing public.farmer_payment_reversals%rowtype;
  v_payment public.farmer_payments%rowtype;
  v_id uuid;
begin
  if not exists (
    select 1
    from public.user_profiles
    where user_id = v_actor
      and is_bu_tuti = true
  ) then
    raise exception 'only Bu Tuti may authorize farmer payment reversals';
  end if;
  if p_amount_idr is null or p_amount_idr <= 0 then
    raise exception 'reversal amount must be greater than zero';
  end if;
  if p_reversal_kind not in ('funds_returned','record_correction') then
    raise exception 'invalid reversal kind';
  end if;
  if btrim(coalesce(p_reason,'')) = '' then
    raise exception 'reversal reason is required';
  end if;
  if p_reversal_kind = 'funds_returned'
    and p_payment_method not in ('cash','bank_transfer','e_wallet') then
    raise exception 'funds-returned reversal requires a payment method';
  end if;
  if p_reversal_kind = 'record_correction' and p_payment_method is not null then
    raise exception 'record-correction reversal must not specify a payment method';
  end if;

  select * into v_existing
  from public.farmer_payment_reversals
  where idempotency_key = p_idempotency_key;
  if found then
    if v_existing.payment_id <> p_payment_id
      or v_existing.reversal_date <> p_reversal_date
      or v_existing.amount_idr <> p_amount_idr
      or v_existing.reversal_kind <> p_reversal_kind
      or v_existing.payment_method is distinct from p_payment_method
      or btrim(v_existing.reason) <> btrim(p_reason) then
      raise exception 'idempotency key conflict';
    end if;
    return v_existing.id;
  end if;

  select * into v_payment
  from public.farmer_payments
  where id = p_payment_id
    and status = 'completed';
  if not found then
    raise exception 'completed payment not found';
  end if;
  if p_amount_idr > v_payment.amount_idr then
    raise exception 'reversal exceeds original payment';
  end if;

  insert into public.farmer_payment_reversals(
    payment_id, reversal_date, amount_idr, reversal_kind,
    payment_method, reason, status, idempotency_key
  )
  values(
    p_payment_id, p_reversal_date, p_amount_idr, p_reversal_kind,
    case when p_reversal_kind = 'funds_returned' then p_payment_method else null end,
    btrim(p_reason), 'draft', p_idempotency_key
  )
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.complete_farmer_payment_reversal(
  p_reversal_id uuid,
  p_allocation_ids uuid[],
  p_amounts bigint[]
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_capability('authorize_farmer_payment_reversal');
  v_reversal public.farmer_payment_reversals%rowtype;
  v_payment public.farmer_payments%rowtype;
  v_allocation public.farmer_payment_allocations%rowtype;
  v_total bigint := 0;
  v_i integer;
  v_harvest_ids uuid[];
  v_harvest_id uuid;
  v_existing_ids uuid[];
  v_existing_amounts bigint[];
  v_existing_i integer;
  v_existing_id uuid;
  v_allocation_ids uuid[];
begin
  if not exists (
    select 1
    from public.user_profiles
    where user_id = v_actor
      and is_bu_tuti = true
  ) then
    raise exception 'only Bu Tuti may authorize farmer payment reversals';
  end if;
  if p_allocation_ids is null
    or p_amounts is null
    or array_length(p_allocation_ids,1) is distinct from array_length(p_amounts,1) then
    raise exception 'allocation reversal arrays are required';
  end if;

  select * into v_reversal
  from public.farmer_payment_reversals
  where id = p_reversal_id;
  if not found then
    raise exception 'reversal not found';
  end if;
  if v_reversal.status = 'completed' then
    select
      array_agg(allocation_id order by allocation_id),
      array_agg(amount_idr order by allocation_id)
    into v_existing_ids, v_existing_amounts
    from public.farmer_payment_allocation_reversals
    where reversal_id = v_reversal.id;
    if v_existing_ids is null
      or array_length(v_existing_ids,1) is distinct from array_length(p_allocation_ids,1) then
      raise exception 'reversal completion allocation set conflict';
    end if;
    for v_i in 1 .. array_length(p_allocation_ids,1) loop
      v_existing_i := array_position(v_existing_ids, p_allocation_ids[v_i]);
      if v_existing_i is null
        or v_existing_amounts[v_existing_i] is distinct from p_amounts[v_i] then
        raise exception 'reversal completion allocation set conflict';
      end if;
    end loop;
    return v_reversal.id;
  end if;
  if v_reversal.status <> 'draft' then
    raise exception 'reversal is not draft';
  end if;

  select array_agg(distinct fpa.harvest_id order by fpa.harvest_id)
  into v_harvest_ids
  from public.farmer_payment_allocations fpa
  where fpa.payment_id = v_reversal.payment_id;
  if v_harvest_ids is not null then
    foreach v_harvest_id in array v_harvest_ids loop
      perform 1 from public.harvests where id = v_harvest_id for update;
    end loop;
  end if;

  select array_agg(id order by id)
  into v_existing_ids
  from public.farmer_payments
  where id = v_reversal.payment_id;
  foreach v_existing_id in array v_existing_ids loop
    perform 1 from public.farmer_payments where id = v_existing_id for update;
  end loop;

  select array_agg(id order by id)
  into v_existing_ids
  from public.farmer_payment_reversals
  where payment_id = v_reversal.payment_id;
  if v_existing_ids is not null then
    foreach v_existing_id in array v_existing_ids loop
      perform 1 from public.farmer_payment_reversals where id = v_existing_id for update;
    end loop;
  end if;

  select array_agg(id order by id)
  into v_allocation_ids
  from public.farmer_payment_allocations
  where payment_id = v_reversal.payment_id;
  if v_allocation_ids is not null then
    foreach v_existing_id in array v_allocation_ids loop
      perform 1 from public.farmer_payment_allocations
      where id = v_existing_id
      for update;
    end loop;
  end if;

  select array_agg(fpar.id order by fpar.id)
  into v_existing_ids
  from public.farmer_payment_allocation_reversals fpar
  join public.farmer_payment_allocations fpa on fpa.id = fpar.allocation_id
  where fpa.payment_id = v_reversal.payment_id;
  if v_existing_ids is not null then
    foreach v_existing_id in array v_existing_ids loop
      perform 1 from public.farmer_payment_allocation_reversals
      where id = v_existing_id
      for update;
    end loop;
  end if;

  select * into v_reversal
  from public.farmer_payment_reversals
  where id = p_reversal_id;
  if v_reversal.status <> 'draft' then
    raise exception 'reversal changed before completion';
  end if;
  select * into v_payment
  from public.farmer_payments
  where id = v_reversal.payment_id;
  if v_payment.status <> 'completed' then
    raise exception 'reversed payment is not completed';
  end if;

  for v_i in 1 .. array_length(p_allocation_ids,1) loop
    if array_position(p_allocation_ids, p_allocation_ids[v_i]) <> v_i then
      raise exception 'duplicate allocation reversal target';
    end if;
    if p_amounts[v_i] is null or p_amounts[v_i] <= 0 then
      raise exception 'allocation reversal amounts must be greater than zero';
    end if;
    v_total := v_total + p_amounts[v_i];

    select * into v_allocation
    from public.farmer_payment_allocations
    where id = p_allocation_ids[v_i];
    if not found
      or v_allocation.payment_id <> v_reversal.payment_id then
      raise exception 'allocation does not belong to reversed payment';
    end if;
    if coalesce((
      select sum(fpar.amount_idr)
      from public.farmer_payment_allocation_reversals fpar
      join public.farmer_payment_reversals fpr
        on fpr.id = fpar.reversal_id
      where fpar.allocation_id = v_allocation.id
        and fpr.status = 'completed'
    ),0) + p_amounts[v_i] > v_allocation.amount_idr then
      raise exception 'allocation reversal exceeds original allocation';
    end if;
  end loop;
  if v_total <> v_reversal.amount_idr then
    raise exception 'allocation reversals must equal reversal amount';
  end if;

  for v_i in 1 .. array_length(p_allocation_ids,1) loop
    insert into public.farmer_payment_allocation_reversals(
      reversal_id, allocation_id, amount_idr
    )
    values(v_reversal.id, p_allocation_ids[v_i], p_amounts[v_i]);
  end loop;
  update public.farmer_payment_reversals
  set status = 'completed'
  where id = v_reversal.id;
  return v_reversal.id;
end;
$$;

create or replace function public.void_draft_farmer_payment(p_payment_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
begin
  update public.farmer_payments
  set status = 'voided'
  where id = p_payment_id
    and status = 'draft';
  if not found then
    raise exception 'draft payment cannot be voided';
  end if;
end;
$$;

create or replace function public.void_draft_farmer_payment_reversal(p_reversal_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_capability('authorize_farmer_payment_reversal');
begin
  update public.farmer_payment_reversals
  set status = 'voided'
  where id = p_reversal_id
    and status = 'draft';
  if not found then
    raise exception 'draft reversal cannot be voided';
  end if;
end;
$$;

create or replace function public.create_draft_sale(
  p_sale_date date,
  p_quantity_kg numeric,
  p_price_per_kg_idr bigint,
  p_zero_price_reason text,
  p_buyer_name text,
  p_buyer_phone text,
  p_payment_method text,
  p_is_credit_sale boolean,
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_id uuid;
begin
  if p_quantity_kg is null or p_quantity_kg <= 0 then
    raise exception 'sale quantity must be greater than zero';
  end if;
  if p_price_per_kg_idr is null or p_price_per_kg_idr < 0 then
    raise exception 'sale price must be nonnegative';
  end if;
  if p_price_per_kg_idr = 0
    and btrim(coalesce(p_zero_price_reason,'')) = '' then
    raise exception 'zero-price reason is required';
  end if;
  if btrim(coalesce(p_buyer_name,'')) = ''
    or btrim(coalesce(p_buyer_phone,'')) = '' then
    raise exception 'buyer name and phone are required';
  end if;
  if p_is_credit_sale then
    if p_payment_method is not null then
      raise exception 'credit sale draft must not specify an immediate payment method';
    end if;
  elsif p_price_per_kg_idr > 0
    and p_payment_method not in ('cash','bank_transfer') then
    raise exception 'non-credit sale requires cash or bank transfer';
  elsif p_price_per_kg_idr = 0
    and p_payment_method is not null then
    raise exception 'zero-price non-credit sale has no settlement method';
  end if;

  insert into public.sales(
    sale_date, quantity_kg, price_per_kg_idr, zero_price_reason,
    buyer_name, buyer_phone, payment_method, is_credit_sale,
    status, notes
  )
  values(
    p_sale_date, p_quantity_kg, p_price_per_kg_idr,
    case when p_price_per_kg_idr = 0 then btrim(p_zero_price_reason) else null end,
    btrim(p_buyer_name), btrim(p_buyer_phone),
    p_payment_method, p_is_credit_sale, 'draft', p_notes
  )
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.approve_credit_sale(p_sale_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_capability('approve_credit_sale');
begin
  if not exists (
    select 1
    from public.user_profiles
    where user_id = v_actor
      and is_bu_tuti = true
  ) then
    raise exception 'only Bu Tuti may approve credit sales';
  end if;
  update public.sales
  set credit_approved_by_user_id = v_actor,
      credit_approved_at = clock_timestamp()
  where id = p_sale_id
    and is_credit_sale = true
    and status = 'draft'
    and credit_approved_by_user_id is null;
  if not found then
    raise exception 'credit sale cannot be approved';
  end if;
end;
$$;

create or replace function public.complete_sale(
  p_sale_id uuid,
  p_confirmed_stock_effective_at timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_capability('confirm_sale_handoff');
  v_sale public.sales%rowtype;
  v_order bigint;
  v_origin timestamptz;
begin
  if not exists (
    select 1
    from public.user_profiles
    where user_id = v_actor
      and is_bu_tuti = true
  ) then
    raise exception 'only Bu Tuti may confirm physical sale handoff';
  end if;
  perform pg_advisory_xact_lock(710128001);
  select * into v_sale
  from public.sales
  where id = p_sale_id;
  if not found or v_sale.status <> 'draft' then
    raise exception 'draft sale not found';
  end if;
  if p_confirmed_stock_effective_at is null
    or p_confirmed_stock_effective_at > clock_timestamp()
    or private.wib_business_date(p_confirmed_stock_effective_at) <> v_sale.sale_date then
    raise exception 'actual handoff time is required and must match sale date';
  end if;
  if v_sale.is_credit_sale
    and v_sale.credit_approved_by_user_id is null then
    raise exception 'credit sale requires Bu Tuti approval';
  end if;
  if v_sale.is_credit_sale
    and not exists (
      select 1
      from public.user_profiles
      where user_id = v_sale.credit_approved_by_user_id
        and is_bu_tuti = true
        and can_approve_credit_sale = true
    ) then
    raise exception 'credit sale approval is not from Bu Tuti';
  end if;

  select max(stock_effective_at)
  into v_origin
  from public.inventory_adjustments
  where status = 'posted'
    and reason = 'opening_balance';
  if v_origin is null then
    raise exception 'opening stock balance is not posted';
  end if;
  if p_confirmed_stock_effective_at < v_origin then
    raise exception 'operational sale predates opening stock';
  end if;

  v_order := nextval('public.stock_event_seq');
  update public.sales
  set status = 'completed',
      stock_effective_at = p_confirmed_stock_effective_at,
      stock_event_order = v_order
  where id = p_sale_id
    and status = 'draft';
  perform private.validate_stock_timeline();
  return p_sale_id;
end;
$$;

create or replace function public.void_sale(p_sale_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_status text;
begin
  if btrim(coalesce(p_reason,'')) = '' then
    raise exception 'void reason is required';
  end if;
  perform pg_advisory_xact_lock(710128001);
  select status into v_status
  from public.sales
  where id = p_sale_id
  for update;
  update public.sales
  set status = 'voided',
      notes = btrim(p_reason)
  where id = p_sale_id
    and status in ('draft','completed');
  if not found then
    raise exception 'sale cannot be voided';
  end if;
  if v_status = 'completed' then
    perform private.validate_stock_timeline();
  end if;
end;
$$;

create or replace function public.create_draft_inventory_adjustment(
  p_movement_date date,
  p_direction text,
  p_reason text,
  p_quantity_kg numeric,
  p_stock_effective_at timestamptz,
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_id uuid;
begin
  if p_direction not in ('in','out') then
    raise exception 'invalid inventory direction';
  end if;
  if p_reason not in ('opening_balance','spoilage','damage','return','correction') then
    raise exception 'invalid inventory reason';
  end if;
  if p_quantity_kg is null or p_quantity_kg <= 0 then
    raise exception 'inventory quantity must be greater than zero';
  end if;
  if p_reason = 'correction' and btrim(coalesce(p_notes,'')) = '' then
    raise exception 'correction notes are required';
  end if;
  if p_reason = 'opening_balance'
    and p_direction <> 'in' then
    raise exception 'opening balance must be an in movement';
  end if;
  if p_reason in ('spoilage','damage')
    and p_direction <> 'out' then
    raise exception 'spoilage and damage must be out movements';
  end if;
  if p_reason = 'return'
    and p_direction <> 'in' then
    raise exception 'physical return must be an in movement';
  end if;

  insert into public.inventory_adjustments(
    movement_date, direction, reason, quantity_kg,
    status, stock_effective_at, notes
  )
  values(
    p_movement_date, p_direction, p_reason, p_quantity_kg,
    'draft', null, nullif(btrim(coalesce(p_notes,'')), '')
  )
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.post_inventory_adjustment(
  p_adjustment_id uuid,
  p_confirmed_stock_effective_at timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_adjustment public.inventory_adjustments%rowtype;
  v_order bigint;
  v_origin timestamptz;
begin
  perform pg_advisory_xact_lock(710128001);
  select * into v_adjustment
  from public.inventory_adjustments
  where id = p_adjustment_id
  for update;
  if not found or v_adjustment.status <> 'draft' then
    raise exception 'draft inventory adjustment not found';
  end if;
  if p_confirmed_stock_effective_at is null
    or p_confirmed_stock_effective_at > clock_timestamp()
    or private.wib_business_date(p_confirmed_stock_effective_at)
      <> v_adjustment.movement_date then
    raise exception 'actual movement time is required and must match movement date';
  end if;

  if v_adjustment.reason = 'opening_balance'
    and exists (
      select 1
      from public.inventory_adjustments
      where reason = 'opening_balance'
        and status = 'posted'
    ) then
    raise exception 'opening stock balance has already been posted';
  end if;

  if v_adjustment.reason <> 'opening_balance' then
    select max(stock_effective_at)
    into v_origin
    from public.inventory_adjustments
    where reason = 'opening_balance'
      and status = 'posted';
    if v_origin is null then
      raise exception 'opening stock balance must be posted first';
    end if;
    if p_confirmed_stock_effective_at < v_origin then
      raise exception 'operational adjustment predates opening stock';
    end if;
  end if;

  v_order := nextval('public.stock_event_seq');
  update public.inventory_adjustments
  set status = 'posted',
      stock_effective_at = p_confirmed_stock_effective_at,
      stock_event_order = v_order
  where id = p_adjustment_id
    and status = 'draft';
  if not found then
    raise exception 'inventory adjustment changed before posting';
  end if;
  perform private.validate_stock_timeline();
  return p_adjustment_id;
end;
$$;

create or replace function public.void_inventory_adjustment(
  p_adjustment_id uuid,
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_status text;
begin
  if btrim(coalesce(p_reason,'')) = '' then
    raise exception 'void reason is required';
  end if;
  perform pg_advisory_xact_lock(710128001);
  select status into v_status
  from public.inventory_adjustments
  where id = p_adjustment_id
  for update;
  update public.inventory_adjustments
  set status = 'voided',
      notes = btrim(p_reason)
  where id = p_adjustment_id
    and status in ('draft','posted');
  if not found then
    raise exception 'inventory adjustment cannot be voided';
  end if;
  if v_status = 'posted' then
    perform private.validate_stock_timeline();
  end if;
end;
$$;

create or replace function public.create_employee(
  p_full_name text,
  p_phone text,
  p_position text,
  p_hire_date date
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_id uuid;
begin
  if btrim(coalesce(p_full_name,'')) = '' then
    raise exception 'employee name is required';
  end if;
  insert into public.employees(full_name, phone, position, hire_date)
  values(
    btrim(p_full_name),
    nullif(btrim(coalesce(p_phone,'')), ''),
    nullif(btrim(coalesce(p_position,'')), ''),
    p_hire_date
  )
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.archive_employee(
  p_employee_id uuid,
  p_employment_end_date date
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_employee public.employees%rowtype;
begin
  select * into v_employee
  from public.employees
  where id = p_employee_id
    and is_active = true;
  if not found then
    raise exception 'active employee not found';
  end if;
  if p_employment_end_date is null
    or (v_employee.hire_date is not null
      and p_employment_end_date < v_employee.hire_date) then
    raise exception 'valid employment end date is required';
  end if;

  update public.employees
  set is_active = false,
      employment_end_date = p_employment_end_date
  where id = p_employee_id;
end;
$$;

create or replace function public.set_employee_salary(
  p_employee_id uuid,
  p_effective_date date,
  p_monthly_salary_idr bigint,
  p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_capability('change_employee_salary');
  v_id uuid;
begin
  if not exists (
    select 1
    from public.user_profiles
    where user_id = v_actor
      and is_bu_tuti = true
      and can_change_employee_salary = true
  ) then
    raise exception 'only Bu Tuti may change employee salary';
  end if;
  if p_effective_date is null
    or p_monthly_salary_idr is null
    or p_monthly_salary_idr < 0
    or btrim(coalesce(p_reason,'')) = '' then
    raise exception 'effective date, nonnegative salary, and reason are required';
  end if;
  if not exists (
    select 1 from public.employees
    where id = p_employee_id
  ) then
    raise exception 'employee not found';
  end if;
  if exists (
    select 1
    from public.employees
    where id = p_employee_id
      and hire_date is not null
      and p_effective_date < hire_date
  ) then
    raise exception 'salary effective date cannot precede employee hire date';
  end if;
  if exists (
    select 1
    from public.employees
    where id = p_employee_id
      and is_active = false
      and employment_end_date is not null
      and p_effective_date > employment_end_date
  ) then
    raise exception 'salary effective date cannot follow employee end date';
  end if;

  insert into public.employee_salary_history(
    employee_id, effective_date, monthly_salary_idr,
    changed_by_user_id, reason
  )
  values(
    p_employee_id, p_effective_date, p_monthly_salary_idr,
    v_actor, btrim(p_reason)
  )
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.create_draft_payroll(
  p_employee_id uuid,
  p_payroll_month date,
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_employee public.employees%rowtype;
  v_id uuid;
  v_salary bigint;
  v_period_start date;
  v_period_end date;
  v_month_end date;
  v_month_days integer;
  v_cursor date;
  v_segment_end date;
  v_segment_days integer;
  v_next_change date;
  v_salary_numerator numeric := 0;
  v_salary_at_cursor bigint;
begin
  if p_payroll_month is null
    or p_payroll_month <> date_trunc('month', p_payroll_month)::date then
    raise exception 'payroll month must be the first day of the month';
  end if;

  select * into v_employee
  from public.employees
  where id = p_employee_id;
  if not found then
    raise exception 'employee not found';
  end if;
  if v_employee.hire_date is not null
    and p_payroll_month < date_trunc('month', v_employee.hire_date)::date then
    raise exception 'payroll month precedes employment';
  end if;
  if v_employee.employment_end_date is not null
    and p_payroll_month > date_trunc('month', v_employee.employment_end_date)::date then
    raise exception 'payroll month follows employment';
  end if;

  v_month_end := (p_payroll_month + interval '1 month' - interval '1 day')::date;
  v_period_start := p_payroll_month;
  v_period_end := v_month_end;
  if v_employee.hire_date is not null
    and v_employee.hire_date > v_period_start then
    v_period_start := v_employee.hire_date;
  end if;
  if v_employee.employment_end_date is not null
    and v_employee.employment_end_date < v_period_end then
    v_period_end := v_employee.employment_end_date;
  end if;
  if v_period_start > v_period_end then
    raise exception 'payroll month does not overlap employment';
  end if;

  v_month_days := extract(
    day from (p_payroll_month + interval '1 month' - interval '1 day')
  )::integer;
  v_cursor := v_period_start;

  while v_cursor <= v_period_end loop
    select monthly_salary_idr
    into v_salary_at_cursor
    from public.employee_salary_history
    where employee_id = p_employee_id
      and effective_date <= v_cursor
    order by effective_date desc
    limit 1;
    if v_salary_at_cursor is null then
      raise exception 'employee salary history is not defined for payroll period';
    end if;

    select min(effective_date)
    into v_next_change
    from public.employee_salary_history
    where employee_id = p_employee_id
      and effective_date > v_cursor
      and effective_date <= v_period_end;

    if v_next_change is null then
      v_segment_end := v_period_end;
    else
      v_segment_end := v_next_change - 1;
    end if;
    v_segment_days := v_segment_end - v_cursor + 1;
    v_salary_numerator :=
      v_salary_numerator + v_salary_at_cursor::numeric * v_segment_days::numeric;
    v_cursor := v_segment_end + 1;
  end loop;

  insert into public.payroll(
    employee_id, payroll_month, gross_amount_idr,
    deductions_idr, status, notes
  )
  values(
    p_employee_id, p_payroll_month,
    round(v_salary_numerator / v_month_days::numeric)::bigint,
    0, 'draft', nullif(btrim(coalesce(p_notes,'')), '')
  )
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.record_payroll_correction(
  p_payroll_id uuid,
  p_corrected_amount_idr bigint,
  p_correction_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_capability('authorize_payroll_correction');
  v_payroll public.payroll%rowtype;
  v_original bigint;
  v_id uuid;
begin
  if not exists (
    select 1
    from public.user_profiles
    where user_id = v_actor
      and (is_bu_tuti = true or is_pak_dedi = true)
  ) then
    raise exception 'only Bu Tuti or Pak Dedi may authorize payroll corrections';
  end if;
  if p_corrected_amount_idr is null
    or p_corrected_amount_idr < 0
    or btrim(coalesce(p_correction_reason,'')) = '' then
    raise exception 'corrected amount and correction reason are required';
  end if;

  select * into v_payroll
  from public.payroll
  where id = p_payroll_id
  for update;
  if not found then
    raise exception 'payroll record not found';
  end if;
  v_original := v_payroll.gross_amount_idr - v_payroll.deductions_idr;
  if p_corrected_amount_idr = v_original then
    raise exception 'corrected amount must differ from original payroll amount';
  end if;

  insert into public.payroll_corrections(
    payroll_id, original_amount_idr, corrected_amount_idr,
    adjustment_delta_idr, correction_reason, authorized_by_user_id
  )
  values(
    p_payroll_id, v_original, p_corrected_amount_idr,
    p_corrected_amount_idr - v_original,
    btrim(p_correction_reason), v_actor
  )
  returning id into v_id;

  -- The correction is append-only and does not change gross/deductions or already-paid
  -- payroll because the already-paid correction effect remains awaiting formal approval.
  return v_id;
end;
$$;

create or replace function public.mark_payroll_paid(p_payroll_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
begin
  update public.payroll
  set status = 'paid',
      paid_at = clock_timestamp()
  where id = p_payroll_id
    and status = 'due';
  if not found then
    raise exception 'payroll is not due';
  end if;
end;
$$;

create or replace function public.mark_payroll_due(p_payroll_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
begin
  update public.payroll
  set status = 'due'
  where id = p_payroll_id
    and status = 'draft';
  if not found then
    raise exception 'payroll is not draft';
  end if;
end;
$$;

create or replace function public.void_unpaid_payroll(p_payroll_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
begin
  if btrim(coalesce(p_reason,'')) = '' then
    raise exception 'void reason is required';
  end if;
  update public.payroll
  set status = 'voided',
      notes = btrim(p_reason)
  where id = p_payroll_id
    and status in ('draft','due');
  if not found then
    raise exception 'unpaid payroll cannot be voided';
  end if;
end;
$$;

create or replace function public.record_historical_transaction(
  p_transaction_type text,
  p_business_date date,
  p_actual_event_at timestamptz,
  p_unknown_actual_time boolean,
  p_amount_idr bigint,
  p_quantity_kg numeric,
  p_details jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor uuid := private.require_manager();
  v_id uuid;
begin
  if btrim(coalesce(p_transaction_type,'')) = '' then
    raise exception 'historical transaction type is required';
  end if;
  if p_unknown_actual_time then
    if p_actual_event_at is not null then
      raise exception 'unknown-time historical event must not contain an actual time';
    end if;
    if not private.current_is_manager() then
      raise exception 'unknown-time historical events require manager review';
    end if;
  elsif p_actual_event_at is null then
    raise exception 'known-time historical event requires actual time';
  end if;
  if p_unknown_actual_time
    and p_actual_event_at is null
    and p_business_date is not null then
    -- Historical backdate retained for reporting; unknown time awaits manager review.
    null;
  end if;

  insert into public.historical_transactions(
    transaction_type, business_date, actual_event_at,
    unknown_actual_time, amount_idr, quantity_kg, details,
    manager_reviewed_by, manager_reviewed_at
  )
  values(
    btrim(p_transaction_type), p_business_date, p_actual_event_at,
    p_unknown_actual_time, p_amount_idr, p_quantity_kg,
    coalesce(p_details,'{}'::jsonb),
    case when p_unknown_actual_time then v_actor else null end,
    case when p_unknown_actual_time then clock_timestamp() else null end
  )
  returning id into v_id;
  return v_id;
end;
$$;

-- TODO: credit settlement and receivable installment ledger.
-- Not implemented because installment timing, allocation, overpayment, and reporting are unresolved.

-- TODO: harvest post-payment financial adjustments.
-- The append-only table exists, but no function or privilege enables mutations until authority
-- and treatment of adjusted payable below already-paid amounts are formally approved.

-- TODO: payroll correction effect.
-- payroll_corrections is append-only foundation only. No function changes payroll or creates
-- a correction until salary source/effective dates and already-paid correction semantics are approved.

revoke execute on all functions in schema public from public, anon;
revoke execute on all functions in schema private from public, anon, authenticated;

grant usage on schema private to authenticated;
grant execute on function private.current_is_manager() to authenticated;
grant execute on function private.current_has_capability(text) to authenticated;

grant execute on function public.create_farmer(text,text,text) to authenticated;
grant execute on function public.update_farmer(uuid,text,text,text) to authenticated;
grant execute on function public.archive_farmer(uuid) to authenticated;
grant execute on function public.record_harvest(uuid,date,numeric,bigint,text,timestamptz,text) to authenticated;
grant execute on function public.correct_harvest_before_allocation(uuid,numeric,bigint,text,timestamptz,text) to authenticated;
grant execute on function public.void_harvest(uuid,text) to authenticated;
grant execute on function public.create_draft_farmer_payment(uuid,date,bigint,text,text,uuid) to authenticated;
grant execute on function public.complete_farmer_payment(uuid) to authenticated;
grant execute on function public.void_draft_farmer_payment(uuid) to authenticated;
grant execute on function public.create_draft_farmer_payment_reversal(uuid,date,bigint,text,text,text,uuid) to authenticated;
grant execute on function public.complete_farmer_payment_reversal(uuid,uuid[],bigint[]) to authenticated;
grant execute on function public.void_draft_farmer_payment_reversal(uuid) to authenticated;
grant execute on function public.create_draft_sale(date,numeric,bigint,text,text,text,text,boolean,text) to authenticated;
grant execute on function public.approve_credit_sale(uuid) to authenticated;
grant execute on function public.complete_sale(uuid,timestamptz) to authenticated;
grant execute on function public.void_sale(uuid,text) to authenticated;
grant execute on function public.create_draft_inventory_adjustment(date,text,text,numeric,timestamptz,text) to authenticated;
grant execute on function public.post_inventory_adjustment(uuid,timestamptz) to authenticated;
grant execute on function public.void_inventory_adjustment(uuid,text) to authenticated;
grant execute on function public.create_employee(text,text,text,date) to authenticated;
grant execute on function public.archive_employee(uuid,date) to authenticated;
grant execute on function public.create_draft_payroll(uuid,date,text) to authenticated;
grant execute on function public.mark_payroll_due(uuid) to authenticated;
grant execute on function public.mark_payroll_paid(uuid) to authenticated;
grant execute on function public.void_unpaid_payroll(uuid,text) to authenticated;
grant execute on function public.record_historical_transaction(text,date,timestamptz,boolean,bigint,numeric,jsonb) to authenticated;
grant execute on function public.stock_as_of(date) to authenticated;
grant execute on function public.request_harvest_default_price_change(bigint,text) to authenticated;
grant execute on function public.approve_harvest_default_price_change(uuid) to authenticated;
grant execute on function public.set_employee_salary(uuid,date,bigint,text) to authenticated;
grant execute on function public.record_payroll_correction(uuid,bigint,text) to authenticated;

grant usage on schema public, private to dsm_function_owner;

do $$
declare
  r record;
  v_current_owner oid;
  v_dsm_owner oid;
  v_sequence_owner oid;
begin
  select oid
  into v_current_owner
  from pg_roles
  where rolname = current_user;
  select oid
  into v_dsm_owner
  from pg_roles
  where rolname = 'dsm_function_owner';
  select relowner
  into v_sequence_owner
  from pg_class
  where oid = 'public.stock_event_seq'::regclass;

  if not pg_has_role(current_user, 'dsm_function_owner', 'USAGE') then
    raise exception 'migration role % is not a member of dsm_function_owner',
      current_user;
  end if;

  for r in
    select c.oid::regclass as table_name
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relkind = 'r'
      and c.relowner = v_current_owner
  loop
    execute format('alter table %s owner to dsm_function_owner', r.table_name);
  end loop;
  for r in
    select c.oid::regclass as view_name
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relkind = 'v'
      and c.relowner = v_current_owner
      and c.relname in (
        'harvest_balances','harvest_balances_with_outstanding','sale_totals'
      )
  loop
    execute format('alter view %s owner to dsm_function_owner', r.view_name);
  end loop;
  if v_sequence_owner <> v_dsm_owner then
    execute 'alter sequence public.stock_event_seq owner to dsm_function_owner';
  end if;
  for r in
    select p.oid::regprocedure as signature
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public','private')
      and p.proowner = v_current_owner
  loop
    execute format('alter function %s owner to dsm_function_owner', r.signature);
  end loop;
end;
$$;
