-- Delete only the current account's records. Never accept a caller-selected owner.
begin;
create or replace function records.erase_account_records_v1(p_input jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  owner_id uuid;
  target jsonb := p_input->'target';
  removed bigint := 0;
  affected bigint;
begin
  owner_id := records.confirm_owner_v1(p_input - 'target', 'erase');
  if owner_id is null or owner_id is distinct from auth.uid() then
    raise exception 'account_mismatch' using errcode='42501';
  end if;

  if target = '"all"'::jsonb then
    delete from records.exchange_records where user_id = owner_id;
    get diagnostics removed = row_count;
    delete from records.exchange_receipts where user_id = owner_id;
    if to_regclass('public.workout_history') is not null then
      delete from public.workout_history where user_id = owner_id::text;
      get diagnostics affected = row_count;
      removed := removed + affected;
    end if;
    if to_regclass('records.daily_metrics') is not null then
      -- The daily_metrics FK cascades to set_timing. Include those data rows
      -- in the total, but do not count request receipts.
      if to_regclass('records.set_timing') is not null then
        select count(*) into affected from records.set_timing where user_id = owner_id;
        removed := removed + affected;
      end if;
      delete from records.daily_metrics where user_id = owner_id;
      get diagnostics affected = row_count;
      removed := removed + affected;
    end if;
    if to_regclass('records.metric_receipts') is not null then
      delete from records.metric_receipts where user_id = owner_id;
    end if;
  else
    if jsonb_typeof(target) is distinct from 'object' then
      raise exception 'invalid_target' using errcode='22023';
    end if;
    if target - array['kind','id','version'] <> '{}'::jsonb
      or coalesce(target->>'kind','') not in ('food','workout','goal')
      or jsonb_typeof(target->'id') is distinct from 'string'
      or length(target->>'id') not between 1 and 128
      or (target->>'id') !~ '[^[:space:]]'
      or jsonb_typeof(target->'version') is distinct from 'number'
      or (target->>'version') !~ '^[1-9][0-9]{0,9}$' then
      raise exception 'invalid_target' using errcode='22023';
    end if;
    delete from records.exchange_records
      where user_id = owner_id and kind = target->>'kind' and id = target->>'id'
        and version = (target->>'version')::bigint;
    get diagnostics removed = row_count;
    if removed <> 1 then
      raise exception 'version_conflict' using errcode='PT409';
    end if;
  end if;
  return jsonb_build_object('deleted', removed);
end $$;

create or replace function public.erase_account_records_v1(p_input jsonb)
returns jsonb language sql volatile security invoker set search_path = '' as $$
  select records.erase_account_records_v1(p_input)
$$;
revoke all on function records.erase_account_records_v1(jsonb), public.erase_account_records_v1(jsonb)
  from public, anon, authenticated;
grant execute on function records.erase_account_records_v1(jsonb), public.erase_account_records_v1(jsonb)
  to authenticated;
notify pgrst, 'reload schema';
commit;
