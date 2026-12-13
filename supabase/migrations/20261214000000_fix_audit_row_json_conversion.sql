set role dsm_function_owner;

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
    v_old_status := coalesce(to_jsonb(OLD) ->> 'status', '');
    v_new_status := coalesce(to_jsonb(NEW) ->> 'status', '');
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
    if (to_jsonb(OLD) ->> 'is_active') = 'true'
      and (to_jsonb(NEW) ->> 'is_active') = 'false' then
      v_action := 'ARCHIVE';
    end if;
  end if;

  if tg_table_name = 'user_profiles' then
    v_record_id := (to_jsonb(NEW) ->> 'user_id')::uuid;
  else
    v_record_id := (to_jsonb(NEW) ->> 'id')::uuid;
  end if;

  if tg_op = 'UPDATE' then
    v_before := to_jsonb(OLD);
    v_after := to_jsonb(NEW);
  elsif tg_op = 'INSERT' then
    v_after := to_jsonb(NEW);
  end if;

  perform private.append_audit(
    v_actor, v_action, tg_table_name, v_record_id, v_before, v_after
  );
  return NEW;
end;
$$;

reset role;
