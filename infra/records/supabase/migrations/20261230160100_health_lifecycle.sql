-- One caller, one consistent snapshot. The caller cannot choose another owner.
begin;
create or replace function public.export_account_records_v1(p_input jsonb)
returns jsonb language plpgsql stable security invoker set search_path = '' as $$
declare
  owner_id uuid := auth.uid();
  current_rows jsonb;
  legacy_rows jsonb;
  metric_rows jsonb;
  timing_rows jsonb;
begin
  if owner_id is null or p_input is distinct from jsonb_build_object('account_id', owner_id)
    then raise exception 'account_mismatch' using errcode='42501'; end if;

  select jsonb_agg(to_jsonb(r) order by r.date,r.kind,r.id) into current_rows
  from (
    select kind,id,local_date as date,version,data
    from records.exchange_records where user_id=owner_id
  ) r;

  -- Only include the known columns. Never serialize session, receipt or auth tables.
  if to_regclass('public.workout_history') is not null then
    select jsonb_agg(to_jsonb(r) order by r.date,r.id) into legacy_rows
    from (
      select id,client_row_key,name,sets,reps,weight,rpe,date,is_deload,is_failed,
             is_bodyweight,synced_at
      from public.workout_history where user_id=owner_id::text
    ) r;
  end if;
  if to_regclass('records.daily_metrics') is not null then
    select jsonb_agg(to_jsonb(r) order by r.local_date) into metric_rows
    from (
      select local_date,tz,metrics,version from records.daily_metrics where user_id=owner_id
    ) r;
  end if;
  if to_regclass('records.set_timing') is not null then
    select jsonb_agg(to_jsonb(r) order by r.local_date,r.session_id,r.set_id) into timing_rows
    from (
      select local_date,session_id,set_id,started_ms,ended_ms,rest_seconds
      from records.set_timing where user_id=owner_id
    ) r;
  end if;
  return jsonb_build_object(
    'health',coalesce((select jsonb_agg(to_jsonb(h) order by h.date,h.kind,h.id) from (
      select kind,id,local_date as date,version,data from records.health_records where user_id=owner_id
    ) h),'[]'::jsonb),
    'account_id',owner_id, 'records',coalesce(current_rows,'[]'::jsonb),
    'legacy',coalesce(legacy_rows,'[]'::jsonb), 'metrics',coalesce(metric_rows,'[]'::jsonb),
    'timings',coalesce(timing_rows,'[]'::jsonb));
end $$;
revoke all on function public.export_account_records_v1(jsonb) from public,anon,authenticated;
grant execute on function public.export_account_records_v1(jsonb) to authenticated;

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
    delete from records.health_records where user_id = owner_id;
    get diagnostics affected = row_count;
    removed := removed + affected;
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
      or coalesce(target->>'kind','') not in ('food','workout','goal','body','activity','cardio')
      or jsonb_typeof(target->'id') is distinct from 'string'
      or length(target->>'id') not between 1 and 128
      or (target->>'id') !~ '[^[:space:]]'
      or jsonb_typeof(target->'version') is distinct from 'number'
      or (target->>'version') !~ '^[1-9][0-9]{0,9}$' then
      raise exception 'invalid_target' using errcode='22023';
    end if;
    if target->>'kind' in ('body','activity','cardio') then
      delete from records.health_records
        where user_id = owner_id and kind = target->>'kind' and id = target->>'id'
          and version = (target->>'version')::bigint;
      get diagnostics removed = row_count;
    else
      delete from records.exchange_records
        where user_id = owner_id and kind = target->>'kind' and id = target->>'id'
          and version = (target->>'version')::bigint;
      get diagnostics removed = row_count;
    end if;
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
