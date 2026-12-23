-- Personal records project only. Expose api, never records or the food project.
begin;
create schema if not exists records;
create schema if not exists api;
revoke all on schema records, api from public, anon;
grant usage on schema records, api to authenticated;
alter default privileges in schema api revoke execute on functions from public, anon, authenticated;

create table records.daily_metrics (
  user_id uuid not null references auth.users(id) on delete cascade,
  local_date date not null,
  tz text not null,
  metrics jsonb not null check (jsonb_typeof(metrics)='object'),
  version integer not null check (version>0),
  primary key (user_id, local_date)
);
create table records.set_timing (
  user_id uuid not null,
  local_date date not null,
  session_id uuid not null,
  set_id uuid not null,
  started_ms bigint check (started_ms between 0 and 8640000000000000),
  ended_ms bigint check (ended_ms between 0 and 8640000000000000),
  rest_seconds integer check (rest_seconds between 0 and 86400),
  check (ended_ms >= started_ms),
  primary key (user_id, set_id),
  foreign key (user_id, local_date) references records.daily_metrics on delete cascade
);
create index set_timing_day on records.set_timing(user_id,local_date);
create table records.metric_receipts (
  user_id uuid not null references auth.users(id) on delete cascade,
  request_id uuid not null,
  payload_hash bytea not null,
  result_version integer not null,
  primary key (user_id, request_id)
);
do $$
declare t text;
begin
  foreach t in array array['daily_metrics','set_timing','metric_receipts'] loop
    execute format('alter table records.%I enable row level security', t);
    execute format('revoke all on records.%I from public, anon, authenticated',t);
    execute format('create policy own_rows on records.%I to authenticated
      using (user_id=(select auth.uid())) with check (user_id=(select auth.uid()))',t);
    execute format('grant select,insert on records.%I to authenticated',t);
  end loop;
end $$;
grant update (metrics,version,tz) on records.daily_metrics to authenticated;
grant delete on records.set_timing to authenticated;

create function api.save_metrics_v1(p_input jsonb) returns jsonb
language plpgsql security invoker set search_path='' as $$
declare
  owner_id uuid := auth.uid();
  req uuid;
  d date;
  zone_name text := p_input->>'tz';
  expected integer;
  body jsonb := p_input->'metrics';
  timings jsonb := p_input->'sets';
  item jsonb;
  digest bytea := sha256(convert_to(p_input::text,'UTF8'));
  previous records.metric_receipts%rowtype;
  saved integer;
begin
  if owner_id is null then raise exception 'authentication_required' using errcode='42501'; end if;
  if jsonb_typeof(p_input) is distinct from 'object'
    or not p_input ?& array['request_id','expected_version','local_date','tz','metrics','sets']
    or p_input - array['request_id','expected_version','local_date','tz','metrics','sets'] <> '{}'::jsonb
    or jsonb_typeof(body)<>'object' or jsonb_typeof(timings)<>'array'
    or jsonb_typeof(p_input->'expected_version')<>'number'
    or jsonb_typeof(p_input->'tz')<>'string' or length(zone_name)>100
    or coalesce(p_input->>'local_date','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    or coalesce(p_input->>'request_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then raise exception 'invalid_request' using errcode='22023'; end if;
  d := (p_input->>'local_date')::date;
  req := (p_input->>'request_id')::uuid;
  expected := (p_input->>'expected_version')::integer;
  if expected not between 0 and 2147483646 or jsonb_array_length(timings)>500
    or not exists(select 1 from pg_catalog.pg_timezone_names where name=zone_name)
    then raise exception 'invalid_request' using errcode='22023'; end if;

  if exists (
    select 1 from jsonb_each(body) e
    left join (values
      ('fasting_weight_kg', 'number', 1000::numeric),
      ('body_fat_pct', 'number', 100::numeric),
      ('sleep_minutes', 'integer', 1440::numeric),
      ('food_complete', 'boolean', 1::numeric),
      ('fatigue', 'integer', 10::numeric),
      ('soreness', 'integer', 10::numeric),
      ('water_ml', 'integer', 100000::numeric),
      ('caffeine_mg', 'number', 100000::numeric),
      ('alcohol_g', 'number', 10000::numeric),
      ('steps', 'integer', 2147483647::numeric),
      ('active_kcal', 'number', 1000000::numeric),
      ('total_kcal', 'number', 1000000::numeric),
      ('observed_ms', 'integer', 8640000000000000::numeric),
      ('day_closed', 'boolean', 1::numeric)
    ) as rules(field,kind,maximum) on rules.field=e.key
    where rules.field is null or case
      when e.value='null'::jsonb then false
      when rules.kind='boolean' then jsonb_typeof(e.value)<>'boolean'
      when jsonb_typeof(e.value)<>'number' then true
      else e.value::numeric not between 0 and rules.maximum
        or (rules.kind='integer' and trunc(e.value::numeric)<>e.value::numeric)
        or (e.key='fasting_weight_kg' and e.value::numeric=0) end
  ) then raise exception 'invalid_metric' using errcode='22023'; end if;

  -- Unique insert serializes equal request IDs. A failed mutation rolls it back.
  insert into records.metric_receipts values(owner_id,req,digest,expected+1)
    on conflict do nothing;
  if not found then
    select * into strict previous from records.metric_receipts
      where user_id=owner_id and request_id=req;
    if previous.payload_hash<>digest then raise exception 'request_conflict' using errcode='PT409'; end if;
    return jsonb_build_object('local_date',d,'version',previous.result_version,'replayed',true);
  end if;
  if expected=0 then
    insert into records.daily_metrics values(owner_id,d,zone_name,body,1)
      on conflict do nothing returning version into saved;
  else
    update records.daily_metrics set metrics=body,tz=zone_name,version=version+1
      where user_id=owner_id and local_date=d and version=expected returning version into saved;
  end if;
  if saved is null then raise exception 'version_conflict' using errcode='PT409'; end if;

  delete from records.set_timing where user_id=owner_id and local_date=d;
  for item in select value from jsonb_array_elements(timings) loop
    if jsonb_typeof(item)<>'object' or
      item - array['set_id','session_id','started_ms','ended_ms','rest_seconds'] <> '{}'::jsonb
      or coalesce(item->>'set_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      or coalesce(item->>'session_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      or exists (select 1 from jsonb_each(item) x
        where x.key in ('started_ms','ended_ms','rest_seconds') and
          case jsonb_typeof(x.value) when 'null' then false when 'number' then
            trunc(x.value::numeric)<>x.value::numeric else true end)
      then raise exception 'invalid_set' using errcode='22023'; end if;
    insert into records.set_timing(user_id,local_date,session_id,set_id,started_ms,ended_ms,rest_seconds)
      values(owner_id,d,(item->>'session_id')::uuid,(item->>'set_id')::uuid,
        (item->>'started_ms')::numeric::bigint,(item->>'ended_ms')::numeric::bigint,
        (item->>'rest_seconds')::numeric::integer);
  end loop;
  return jsonb_build_object('local_date',d,'version',saved,'replayed',false);
end $$;

create function api.read_metrics_v1(p_input jsonb) returns jsonb
language plpgsql stable security invoker set search_path='' as $$
declare first_day date; last_day date;
begin
  if auth.uid() is null then raise exception 'authentication_required' using errcode='42501'; end if;
  if jsonb_typeof(p_input) is distinct from 'object' or
     p_input - array['from','until'] <> '{}'::jsonb or
     coalesce(p_input->>'from','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' or
     coalesce(p_input->>'until','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    then raise exception 'invalid_range' using errcode='22023'; end if;
  first_day:=(p_input->>'from')::date;
  last_day:=(p_input->>'until')::date;
  if last_day-first_day not between 1 and 31 then raise exception 'invalid_range' using errcode='22023'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('local_date',m.local_date,
    'tz',m.tz,'metrics',m.metrics,'version',m.version,'sets',
    (select coalesce(jsonb_agg(to_jsonb(s)-'user_id'-'local_date' order by s.set_id),'[]'::jsonb)
      from records.set_timing s where s.user_id=m.user_id and s.local_date=m.local_date))
    order by m.local_date),'[]'::jsonb)
    from records.daily_metrics m where m.user_id=auth.uid()
    and m.local_date>=first_day and m.local_date<last_day);
end $$;
revoke all on function api.save_metrics_v1(jsonb), api.read_metrics_v1(jsonb) from public, anon, authenticated;
grant execute on function api.save_metrics_v1(jsonb), api.read_metrics_v1(jsonb) to authenticated;
commit;
