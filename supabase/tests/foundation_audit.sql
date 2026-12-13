-- DSM database catalog/static audit
-- Execute only in a disposable local/Supabase development database.
-- Behavioral sections must use authenticated test JWT contexts and concurrency.

do $$
declare
  r record;
  v_required text[] := array[
    'public.user_profiles','public.farmers','public.harvests',
    'public.harvest_financial_adjustments','public.farmer_payments',
    'public.farmer_payment_allocations','public.farmer_payment_reversals',
    'public.farmer_payment_allocation_reversals','public.sales',
    'public.inventory_adjustments','public.employees',
    'public.employee_salary_history','public.payroll',
    'public.payroll_corrections','public.historical_transactions',
    'public.harvest_default_price_requests','public.harvest_default_prices',
    'public.audit_logs'
  ];
  v_name text;
begin
  foreach v_name in array v_required loop
    if to_regclass(v_name) is null then
      raise exception 'missing required table %', v_name;
    end if;
  end loop;

  if not exists (
    select 1
    from pg_roles
    where rolname = 'dsm_function_owner'
      and rolcanlogin = false
      and rolsuper = false
      and rolbypassrls = false
      and rolcreaterole = false
      and rolcreatedb = false
      and rolreplication = false
  ) then
    raise exception 'dsm_function_owner missing or unsafe';
  end if;

  if not pg_has_role(current_user, 'dsm_function_owner', 'USAGE') then
    raise exception 'migration role % is not a member of dsm_function_owner',
      current_user;
  end if;

  if has_schema_privilege('dsm_function_owner', 'public', 'USAGE') = false
    or has_schema_privilege('dsm_function_owner', 'public', 'CREATE') = false then
    raise exception 'dsm_function_owner lacks public USAGE/CREATE';
  end if;

  if to_regnamespace('private') is not null
    and (
      has_schema_privilege('dsm_function_owner', 'private', 'USAGE') = false
      or has_schema_privilege('dsm_function_owner', 'private', 'CREATE') = false
    ) then
    raise exception 'dsm_function_owner lacks private USAGE/CREATE';
  end if;
end;
$$;

do $$
declare
  r record;
begin
  for r in
    select p.oid,
           p.proname,
           p.pronamespace::regnamespace::text as schema_name,
           pg_get_function_identity_arguments(p.oid) as args
    from pg_proc p
    where p.pronamespace in (
      'public'::regnamespace,
      'private'::regnamespace
    )
      and p.prosecdef
  loop
    if not exists (
      select 1
      from pg_roles owner_role
      where owner_role.oid = (
        select proowner from pg_proc where oid = r.oid
      )
        and owner_role.rolname = 'dsm_function_owner'
    ) then
      raise exception 'SECURITY DEFINER owner mismatch: %.%(%)',
        r.schema_name, r.proname, r.args;
    end if;
  end loop;
end;
$$;

do $$
declare
  v_required_functions text[] := array[
    'public.record_harvest(uuid,date,numeric,bigint,text,timestamptz,uuid,text)',
    'public.correct_harvest_before_allocation(uuid,numeric,bigint,text,timestamptz,text)',
    'public.void_harvest(uuid,text)',
    'public.complete_farmer_payment(uuid)',
    'public.complete_farmer_payment_reversal(uuid,uuid[],bigint[])',
    'public.request_harvest_default_price_change(bigint,text)',
    'public.approve_harvest_default_price_change(uuid)',
    'public.set_employee_salary(uuid,date,bigint,text)',
    'public.create_draft_payroll(uuid,date,text)',
    'public.record_payroll_correction(uuid,bigint,text)',
    'public.post_inventory_adjustment(uuid,timestamptz)',
    'public.stock_as_of(date)'
  ];
  v_signature text;
begin
  foreach v_signature in array v_required_functions loop
    if to_regprocedure(v_signature) is null then
      raise exception 'missing required function %', v_signature;
    end if;
  end loop;
end;
$$;

do $$
declare
  v_table text;
  r record;
begin
  for r in
    select c.relname
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relkind = 'r'
      and c.relname <> 'spatial_ref_sys'
      and c.relname <> 'spatial_ref_sys'
  loop
    v_table := r.relname;
    if exists (
      select 1
      from information_schema.role_table_grants
      where table_schema = 'public'
        and table_name = v_table
        and grantee = 'authenticated'
        and privilege_type in ('INSERT','UPDATE','DELETE')
    ) then
      raise exception 'authenticated has direct DML on public.%', v_table;
    end if;
    if has_table_privilege(
      'authenticated',
      format('public.%I', v_table),
      'INSERT'
    ) or has_table_privilege(
      'authenticated',
      format('public.%I', v_table),
      'UPDATE'
    ) or has_table_privilege(
      'authenticated',
      format('public.%I', v_table),
      'DELETE'
    ) then
      raise exception 'authenticated effectively has direct DML on public.%', v_table;
    end if;
    if has_table_privilege(
      'anon',
      format('public.%I', v_table),
      'INSERT'
    ) or has_table_privilege(
      'anon',
      format('public.%I', v_table),
      'UPDATE'
    ) or has_table_privilege(
      'anon',
      format('public.%I', v_table),
      'DELETE'
    ) then
      raise exception 'anon effectively has direct DML on public.%', v_table;
    end if;
  end loop;
end;
$$;

do $$
declare
  r record;
begin
  for r in
    select c.relname
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relkind = 'r'
  loop
    if not exists (
      select 1
      from pg_policies
      where schemaname = 'public'
        and tablename = r.relname
        and policyname = 'dsm_owner_full'
        and 'dsm_function_owner' = any(roles)
    ) then
      raise exception 'missing dsm owner RLS policy on public.%', r.relname;
    end if;
  end loop;
end;
$$;

do $$
begin
  if not exists (
    select 1
    from public.harvest_default_prices
    where singleton_key = true
      and price_per_kg_idr = 35000
  ) then
    raise exception 'Rp35,000 starting harvest default missing';
  end if;

  if not exists (
    select 1
    from pg_constraint
    where conname = 'employee_salary_history_employee_id_effective_date_key'
  ) then
    raise exception 'employee salary effective-date uniqueness missing';
  end if;
end;
$$;

do $$
declare
  v_definition text;
  v_security_definer boolean;
  v_empty_search_path boolean;
begin
  select pg_get_functiondef(p.oid),
         p.prosecdef,
         coalesce(p.proconfig @> array['search_path=""'], false)
  into v_definition, v_security_definer, v_empty_search_path
  from pg_proc p
  where p.oid = 'public.audit_application_change()'::regprocedure;

  if v_definition ~* E'\\m(old|new)[[:space:]]*::[[:space:]]*jsonb\\M' then
    raise exception 'audit trigger function contains invalid row-to-jsonb casts';
  end if;
  if v_security_definer is distinct from true then
    raise exception 'audit trigger function must remain SECURITY DEFINER';
  end if;
  if v_empty_search_path is distinct from true then
    raise exception 'audit trigger function must retain an empty search_path';
  end if;
end;
$$;

do $$
begin
  if private.profile_has_general_manager_access('manager', false) is distinct from true then
    raise exception 'Bu Tuti manager authorization regression';
  end if;
  if private.profile_has_general_manager_access('manager', true) is distinct from false then
    raise exception 'Pak Dedi must not receive general manager authorization';
  end if;
  if private.profile_has_general_manager_access('staff', false) is distinct from false then
    raise exception 'non-manager authorization regression';
  end if;

  if not has_function_privilege(
    'authenticated',
    'public.record_payroll_correction(uuid,bigint,text)',
    'EXECUTE'
  ) then
    raise exception 'authorized payroll correction RPC must remain callable';
  end if;
  if has_function_privilege(
    'anon',
    'public.record_payroll_correction(uuid,bigint,text)',
    'EXECUTE'
  ) then
    raise exception 'anon must not execute payroll correction RPC';
  end if;

  if pg_get_functiondef(
    'public.approve_harvest_default_price_change(uuid)'::regprocedure
  ) not like '%is_pak_dedi%' then
    raise exception 'Pak Dedi default-price approval authorization missing';
  end if;
  if position(
    'private.require_capability(''authorize_payroll_correction'')'
    in pg_get_functiondef(
      'public.record_payroll_correction(uuid,bigint,text)'::regprocedure
    )
  ) = 0 then
    raise exception 'payroll correction RPC capability check missing';
  end if;
  if position(
    'p_code = ''authorize_payroll_correction'' and p.can_authorize_payroll_correction'
    in pg_get_functiondef(
      'private.current_has_capability(text)'::regprocedure
    )
  ) = 0 then
    raise exception 'payroll correction capability mapping missing';
  end if;
  if pg_get_functiondef(
    'public.record_payroll_correction(uuid,bigint,text)'::regprocedure
  ) not like '%is_bu_tuti%'
    or pg_get_functiondef(
      'public.record_payroll_correction(uuid,bigint,text)'::regprocedure
    ) not like '%is_pak_dedi%' then
    raise exception 'payroll correction must be restricted to Bu Tuti or Pak Dedi';
  end if;
  if position(
    'private.require_unpaid_payroll_correction(v_payroll.status)'
    in pg_get_functiondef(
      'public.record_payroll_correction(uuid,bigint,text)'::regprocedure
    )
  ) = 0 then
    raise exception 'payroll correction RPC must block paid payroll';
  end if;

  if to_regclass('public.harvests_submission_key_uq') is null then
    raise exception 'harvest submission idempotency index missing';
  end if;
  if not has_function_privilege(
    'authenticated',
    'public.record_harvest(uuid,date,numeric,bigint,text,timestamptz,uuid,text)',
    'EXECUTE'
  ) then
    raise exception 'authenticated harvest RPC missing';
  end if;
  if has_function_privilege(
    'anon',
    'public.record_harvest(uuid,date,numeric,bigint,text,timestamptz,uuid,text)',
    'EXECUTE'
  ) then
    raise exception 'anon must not execute harvest RPC';
  end if;
  if has_function_privilege(
    'authenticated',
    'private.enforce_opening_stock_reference()',
    'EXECUTE'
  ) then
    raise exception 'authenticated must not execute opening stock trigger function';
  end if;
end;
$$;

do $$
begin
  perform private.require_unpaid_payroll_correction('draft');
  perform private.require_unpaid_payroll_correction('due');

  begin
    perform private.require_unpaid_payroll_correction('paid');
    raise exception 'paid payroll correction should have been rejected';
  exception
    when others then
      if sqlerrm not like 'paid payroll corrections are blocked%' then
        raise;
      end if;
  end;
end;
$$;

do $$
begin
  perform private.require_opening_stock_reference('correction', null);
  perform private.require_opening_stock_reference('opening_balance', 'physical count reference');

  begin
    perform private.require_opening_stock_reference('opening_balance', '  ');
    raise exception 'opening stock without a reference should have been rejected';
  exception
    when others then
      if sqlerrm not like 'opening stock count requires a reason or reference%' then
        raise;
      end if;
  end;
end;
$$;

-- BEHAVIORAL TESTS NOT EXECUTED BY THIS STATIC FILE:
-- The policy-helper and validation-helper cases above run without creating users
-- or business rows. Remaining identity-bound behavior needs provisioned test JWTs:
-- 1. Direct-DML/RLS and RPC calls as Bu Tuti, Pak Dedi, and an unauthorized profile.
-- 2. Dual harvest-default approval and historical harvest immutability.
-- 3. FIFO payment, reversal totals, idempotency, and concurrent retry.
-- 4. Stock chronology, opening origin, backdates, and negative balances.
-- 5. Inventory posting/voiding concurrency.
-- 6. Harvest correction/payment concurrency and duplicate submission retry.
-- 7. Salary changes within a month and final calendar-day proration.
-- 8. Audit trigger appends and exact REVERSE/COMPLETE/POST/VOID actions.

do $$
declare
  r record;
begin
  for r in
    select p.oid, p.proname, pg_get_function_identity_arguments(p.oid) as args,
           coalesce(p.proconfig, array[]::text[]) as configs
    from pg_proc p
    where p.pronamespace in ('public'::regnamespace, 'private'::regnamespace)
      and p.prosecdef
  loop
    if not exists (
      select 1
      from unnest(r.configs) config
      where config like 'search_path=%'
    ) then
      raise exception 'SECURITY DEFINER missing fixed search_path: %.%(%)',
        'public/private', r.proname, r.args;
    end if;
  end loop;
end;
$$;

do $$
declare
  r record;
begin
  for r in
    select c.relname, pg_get_userbyid(c.relowner) as owner_name
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relkind = 'r'
      and c.relname in (
        'user_profiles','farmers','harvest_default_prices','harvests',
        'harvest_financial_adjustments','farmer_payments',
        'farmer_payment_allocations','farmer_payment_reversals',
        'farmer_payment_allocation_reversals','sales',
        'inventory_adjustments','employees','employee_salary_history',
        'payroll','payroll_corrections','historical_transactions',
        'harvest_default_price_requests','audit_logs'
      )
  loop
    if r.owner_name <> 'dsm_function_owner' then
      raise exception 'public table not owned by dsm_function_owner: %', r.relname;
    end if;
  end loop;
end;
$$;

do $$
declare
  r record;
begin
  for r in
    select c.relname, c.relrowsecurity, c.relforcerowsecurity
    from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relkind = 'r'
      and c.relname <> 'spatial_ref_sys'
  loop
    if r.relrowsecurity = false or r.relforcerowsecurity = false then
      raise exception 'RLS/FORCE RLS missing on public.%', r.relname;
    end if;
  end loop;
end;
$$;
