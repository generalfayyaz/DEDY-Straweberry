-- Priority repairs for application authorization and safe transaction recovery.
-- No existing business records are changed by this migration.

do $$
begin
  if not pg_has_role(current_user, 'dsm_function_owner', 'USAGE') then
    raise exception 'migration role % cannot SET ROLE dsm_function_owner',
      current_user;
  end if;
end;
$$;

set role dsm_function_owner;

create or replace function private.profile_has_general_manager_access(
  p_role text,
  p_is_pak_dedi boolean
)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(p_role = 'manager', false)
    and not coalesce(p_is_pak_dedi, false);
$$;

revoke all on function private.profile_has_general_manager_access(text,boolean)
  from public, anon, authenticated;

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
    where p.user_id = coalesce(
  nullif(current_setting('request.jwt.claim.sub', true), '')::uuid,
  (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid
)
      and p.is_active = true
      and private.profile_has_general_manager_access(p.role, p.is_pak_dedi)
  );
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
      and private.profile_has_general_manager_access(p.role, p.is_pak_dedi)
  ) then
    raise exception 'general manager permission required';
  end if;
  return v_user_id;
end;
$$;

create or replace function private.require_unpaid_payroll_correction(
  p_status text
)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_status = 'paid' then
    raise exception 'paid payroll corrections are blocked pending formal business approval';
  end if;
end;
$$;

revoke all on function private.require_unpaid_payroll_correction(text)
  from public, anon, authenticated;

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
  perform private.require_unpaid_payroll_correction(v_payroll.status);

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
  return v_id;
end;
$$;

alter table public.harvests
  add column if not exists submission_key uuid;

create unique index if not exists harvests_submission_key_uq
  on public.harvests(submission_key)
  where submission_key is not null;

drop function public.record_harvest(
  uuid, date, numeric, bigint, text, timestamptz, text
);

create function public.record_harvest(
  p_farmer_id uuid,
  p_harvest_date date,
  p_weight_kg numeric,
  p_price_per_kg_idr bigint,
  p_zero_price_reason text,
  p_stock_effective_at timestamptz,
  p_submission_key uuid,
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
  v_existing public.harvests%rowtype;
begin
  if p_submission_key is null then
    raise exception 'harvest submission key is required';
  end if;

  perform pg_advisory_xact_lock(710128001);

  select * into v_existing
  from public.harvests
  where submission_key = p_submission_key;
  if found then
    if v_existing.farmer_id is distinct from p_farmer_id
      or v_existing.harvest_date is distinct from p_harvest_date
      or v_existing.weight_kg is distinct from p_weight_kg
      or (
        p_price_per_kg_idr is not null
        and v_existing.price_per_kg_idr is distinct from p_price_per_kg_idr
      )
      or v_existing.zero_price_reason is distinct from (
        case
          when coalesce(p_price_per_kg_idr, v_existing.price_per_kg_idr) = 0
            then nullif(btrim(coalesce(p_zero_price_reason,'')), '')
          else null
        end
      )
      or v_existing.stock_effective_at is distinct from p_stock_effective_at
      or v_existing.notes is distinct from p_notes then
      raise exception 'harvest submission key conflicts with an existing record';
    end if;
    if v_existing.status <> 'recorded' then
      raise exception 'harvest submission key belongs to a voided record';
    end if;
    return v_existing.id;
  end if;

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
    zero_price_reason, status, stock_effective_at, stock_event_order,
    submission_key, notes
  )
  values(
    p_farmer_id, p_harvest_date, p_weight_kg, v_price,
    case when v_price = 0 then btrim(p_zero_price_reason) else null end,
    'recorded', p_stock_effective_at, v_order, p_submission_key, p_notes
  )
  returning id into v_id;
  perform private.validate_stock_timeline();
  return v_id;
end;
$$;

grant execute on function public.record_harvest(
  uuid, date, numeric, bigint, text, timestamptz, uuid, text
) to authenticated;
revoke all on function public.record_harvest(
  uuid, date, numeric, bigint, text, timestamptz, uuid, text
) from public, anon;

create or replace function private.require_opening_stock_reference(
  p_reason text,
  p_notes text
)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_reason = 'opening_balance'
    and btrim(coalesce(p_notes,'')) = '' then
    raise exception 'opening stock count requires a reason or reference';
  end if;
end;
$$;

revoke all on function private.require_opening_stock_reference(text,text)
  from public, anon, authenticated;

create or replace function private.enforce_opening_stock_reference()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  perform private.require_opening_stock_reference(new.reason, new.notes);
  return new;
end;
$$;

drop trigger if exists inventory_opening_reference_required
  on public.inventory_adjustments;

create trigger inventory_opening_reference_required
before insert or update of reason, notes
on public.inventory_adjustments
for each row
execute function private.enforce_opening_stock_reference();

revoke all on function private.enforce_opening_stock_reference()
  from public, anon, authenticated;

reset role;
