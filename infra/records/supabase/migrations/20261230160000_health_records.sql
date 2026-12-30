-- These records require explicit consent on each write. Keep them out of
-- the general exchange API and expose only a caller-bound RPC for writes.
begin;
create table records.health_records (
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('body','activity','cardio')),
  id text not null check (length(id) between 1 and 128 and id ~ '[^[:space:]]'),
  local_date date not null,
  data jsonb not null check (jsonb_typeof(data) = 'object'),
  version integer not null check (version > 0),
  primary key (user_id,kind,id),
  check (kind = 'cardio' or id = to_char(local_date,'YYYY-MM-DD'))
);
alter table records.health_records enable row level security;
create policy owner on records.health_records for select to authenticated
  using (user_id = (select auth.uid()));
revoke all on records.health_records from public,anon,authenticated;
grant select on records.health_records to authenticated;

create function records.valid_health_v1(k text, body jsonb)
returns boolean language plpgsql immutable security invoker set search_path='' as $$
declare
  method text := body->>'kind';
  field record;
begin
  if jsonb_typeof(body) is distinct from 'object' or body = '{}'::jsonb then return false; end if;
  if k = 'activity' then
    for field in select * from jsonb_each(body) loop
      if not (case field.key
        when 'steps' then records.valid_number_v1(field.value,0,2147483647,0)
        when 'life' then records.valid_number_v1(field.value,0,1000000)
        when 'exercise' then records.valid_number_v1(field.value,0,1000000)
        when 'sleep' then records.valid_number_v1(field.value,0,1440,0)
        when 'water' then records.valid_number_v1(field.value,0,100000,0)
        when 'caffeine' then records.valid_number_v1(field.value,0,100000)
        when 'alcohol' then records.valid_number_v1(field.value,0,10000)
        when 'fatigue' then records.valid_number_v1(field.value,0,10,0)
        when 'soreness' then records.valid_number_v1(field.value,0,10,0)
        when 'fastingWeight' then records.valid_number_v1(field.value,0.01,1000)
        else false end) then return false; end if;
    end loop;
    return true;
  elsif k = 'cardio' then
    return body - array['activity','course','minutes','distance','rpe','heartRate'] = '{}'::jsonb
      and records.valid_text_v1(body->'activity',60)
      and (not body ? 'course' or (jsonb_typeof(body->'course') = 'string' and length(body->>'course') <= 100))
      and body ?| array['minutes','distance']
      and (not body ? 'minutes' or records.valid_number_v1(body->'minutes',0.01,1440))
      and (not body ? 'distance' or records.valid_number_v1(body->'distance',0.001,2000))
      and (not body ? 'rpe' or records.valid_number_v1(body->'rpe',1,10))
      and (not body ? 'heartRate' or records.valid_number_v1(body->'heartRate',1,300));
  elsif k = 'body' then
    if (body ? 'weight' and not records.valid_number_v1(body->'weight',0.01,1000))
      or (body ? 'muscle' and not records.valid_number_v1(body->'muscle',0.01,1000))
      or body->'muscle' > body->'weight' then return false; end if;
    if method = 'weightOnly' then
      return body - array['kind','weight','muscle'] = '{}'::jsonb and body ?| array['weight','muscle'];
    elsif method = 'heightWeight' then
      if body - array['kind','weight','muscle','height','age','sex'] <> '{}'::jsonb
        or not body ? 'weight' or coalesce(body->>'sex','') not in ('male','female')
        or not records.valid_number_v1(body->'age',19,150,0)
        or not records.valid_number_v1(body->'height',0.01,300) then return false; end if;
      return 10*(body->'weight')::numeric + 6.25*(body->'height')::numeric
        - 5*(body->'age')::numeric + (case body->>'sex' when 'male' then 5 else -161 end) > 0;
    end if;
    return body - array['kind','weight','muscle','value'] = '{}'::jsonb and case method
      when 'measuredBmr' then records.valid_number_v1(body->'value',0.01,1000000)
      when 'fatFreeMass' then records.valid_number_v1(body->'value',0.01,1000)
        and (not body ? 'weight' or body->'value' <= body->'weight')
      when 'bodyFatPercent' then body ? 'weight' and records.valid_number_v1(body->'value',0.01,100)
        and body->'value' < '100'::jsonb
      else false end;
  end if;
  return false;
end $$;

-- Daily records reuse an ID. Fingerprint their values with normalized
-- decimal scales. Cardio IDs always refer to the same individual session.
create function records.health_replay_guard_v1() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  item records.health_records%rowtype;
  normalized jsonb;
  marker bytea;
begin
  if tg_op = 'DELETE' then item := old; else item := new; end if;
  if auth.uid() is not null and auth.uid() <> item.user_id then
    raise exception 'account_mismatch' using errcode='42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('gg-records:' || item.user_id::text,0));
  if not exists (select 1 from auth.users where id=item.user_id) then
    if tg_op = 'DELETE' then return old; end if;
    raise exception 'account_missing' using errcode='42501';
  end if;
  if item.kind <> 'cardio' then
    select jsonb_object_agg(key,case when jsonb_typeof(value)='number'
      then to_jsonb(trim_scale(value::numeric)) else value end) into normalized
    from jsonb_each(item.data);
  end if;
  marker := sha256(convert_to(jsonb_build_array('health',item.user_id,item.kind,item.id,normalized)::text,'UTF8'));
  if tg_op = 'DELETE' then
    insert into records.erased_keys values(item.user_id,marker) on conflict do nothing;
    return old;
  end if;
  if exists(select 1 from records.erased_keys where user_id=item.user_id and fingerprint=marker) then
    raise exception 'record_erased' using errcode='PT409';
  end if;
  return new;
end $$;
create trigger prevent_erased_replay before insert or update or delete on records.health_records
  for each row execute function records.health_replay_guard_v1();

create function records.save_health_record_v1(p_input jsonb)
returns jsonb language plpgsql volatile security definer set search_path='' as $$
declare
  owner_id uuid := auth.uid();
  k text := p_input->>'kind';
  item_id text := p_input->>'id';
  body jsonb := p_input->'data';
  d date;
  expected integer;
  saved integer;
begin
  if owner_id is null or p_input->'account_id' is distinct from to_jsonb(owner_id) then
    raise exception 'account_mismatch' using errcode='42501';
  end if;
  if p_input->'consent' is distinct from 'true'::jsonb then
    raise exception 'consent_required' using errcode='42501';
  end if;
  if octet_length(p_input::text) > 16384
    or p_input - array['account_id','consent','kind','id','date','data','expected_version'] <> '{}'::jsonb
    or not records.valid_number_v1(p_input->'expected_version',0,2147483646,0)
    or not records.valid_text_v1(p_input->'id',128)
    or coalesce(p_input->>'date','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    or (k <> 'cardio' and item_id <> p_input->>'date')
    or records.valid_health_v1(k,body) is not true then
    raise exception 'invalid_record' using errcode='22023';
  end if;
  begin
    d := (p_input->>'date')::date;
  exception when datetime_field_overflow or invalid_datetime_format then
    raise exception 'invalid_date' using errcode='22023';
  end;
  expected := (p_input->'expected_version')::numeric::integer;
  perform pg_advisory_xact_lock(hashtextextended('gg-records:' || owner_id::text,0));
  if expected = 0 then
    insert into records.health_records(user_id,kind,id,local_date,data,version)
    values(owner_id,k,item_id,d,body,1) on conflict do nothing returning version into saved;
  else
    update records.health_records set data=body,local_date=d,version=version+1
    where user_id=owner_id and kind=k and id=item_id and version=expected returning version into saved;
  end if;
  if saved is null then raise exception 'version_conflict' using errcode='PT409'; end if;
  return jsonb_build_object('version',saved);
end $$;

create function public.save_health_record_v1(p_input jsonb)
returns jsonb language sql volatile security invoker set search_path='' as $$
  select records.save_health_record_v1(p_input)
$$;
revoke all on function records.valid_health_v1(text,jsonb), records.health_replay_guard_v1(),
  records.save_health_record_v1(jsonb), public.save_health_record_v1(jsonb) from public,anon,authenticated;
grant execute on function records.save_health_record_v1(jsonb), public.save_health_record_v1(jsonb)
  to authenticated;
notify pgrst, 'reload schema';
commit;
