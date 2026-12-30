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
    'account_id',owner_id, 'records',coalesce(current_rows,'[]'::jsonb),
    'legacy',coalesce(legacy_rows,'[]'::jsonb), 'metrics',coalesce(metric_rows,'[]'::jsonb),
    'timings',coalesce(timing_rows,'[]'::jsonb));
end $$;
revoke all on function public.export_account_records_v1(jsonb) from public,anon,authenticated;
grant execute on function public.export_account_records_v1(jsonb) to authenticated;
notify pgrst, 'reload schema';
commit;
