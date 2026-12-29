-- Standalone migration, also compatible with record_metrics. Keep records out
-- of PostgREST's exposed schemas. Only the two API functions are public RPCs.
begin;
create schema if not exists records;
create schema if not exists api;
revoke all on schema records, api from public, anon;
grant usage on schema records, api to authenticated;

create table records.exchange_records (
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('food','workout','goal')),
  id text not null check (length(id) between 1 and 128 and id ~ '[^[:space:]]'),
  local_date date not null,
  version integer not null check (version > 0),
  data jsonb not null check (jsonb_typeof(data) = 'object'),
  primary key (user_id,kind,id),
  check (kind <> 'goal' or (id = 'goal' and local_date = date '1970-01-01'))
);
create index exchange_day on records.exchange_records(user_id,local_date);

create table records.exchange_receipts (
  user_id uuid not null references auth.users(id) on delete cascade,
  request_id uuid not null,
  payload_hash bytea not null,
  result_version integer not null check (result_version > 0),
  primary key (user_id,request_id)
);
alter table records.exchange_records enable row level security;
alter table records.exchange_receipts enable row level security;
create policy owner on records.exchange_records to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy owner on records.exchange_receipts to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke all on records.exchange_records, records.exchange_receipts from public, anon, authenticated;
grant select, insert on records.exchange_records, records.exchange_receipts to authenticated;
grant update (version,data) on records.exchange_records to authenticated;

-- Treat missing properties and JSON null as invalid, including in nested tuples.
create function records.valid_text_v1(v jsonb, max_chars integer)
returns boolean language sql immutable security invoker set search_path='' as $$
  select coalesce(jsonb_typeof(v) = 'string' and length(v #>> '{}') <= max_chars
    and (v #>> '{}') ~ '[^[:space:]]', false)
$$;

create function records.valid_number_v1(v jsonb, lo numeric, hi numeric, decimals integer default null)
returns boolean language sql immutable security invoker set search_path='' as $$
  select case when jsonb_typeof(v) = 'number' then
    v::numeric between lo and hi and (decimals is null or trunc(v::numeric,decimals) = v::numeric)
    else false end
$$;

create function records.valid_nutrients_v1(n jsonb)
returns boolean language plpgsql immutable security invoker set search_path='' as $$
declare
  ids constant text[] := array['c','p','f','su','fi','sf','tf','ch','na','ca','fe','ph',
    'k','va','re','bc','b1','b2','b3','vc','vd','w','as'];
  elem record;
  tuple jsonb;
begin
  if jsonb_typeof(n) is distinct from 'object' then return false; end if;
  for elem in select * from jsonb_each(n) loop
    if elem.key = any(ids) then
      if not records.valid_number_v1(elem.value,0,1e8) then return false; end if;
    elsif elem.key = '_rs' then
      if not records.valid_text_v1(elem.value,256) then return false; end if;
    elsif elem.key = '_e' then
      if jsonb_typeof(elem.value) <> 'object' or elem.value - ids <> '{}'::jsonb then return false; end if;
      for tuple in select value from jsonb_each(elem.value) loop
        if jsonb_typeof(tuple) <> 'array' or jsonb_array_length(tuple) <> 6
          or not records.valid_number_v1(tuple->0,0,1e8)
          or not records.valid_number_v1(tuple->1,0,1e8)
          or not records.valid_number_v1(tuple->2,0,1e8)
          or tuple->1 > tuple->0 or tuple->0 > tuple->2
          or not records.valid_number_v1(tuple->3,1,2147483647,0)
          or not records.valid_text_v1(tuple->4,256)
          or tuple->5 not in ('"m"'::jsonb,'"l"'::jsonb)
          then return false; end if;
      end loop;
    elsif elem.key = '_r' then
      if jsonb_typeof(elem.value) <> 'object' or elem.value - ids - 'kcal' <> '{}'::jsonb then return false; end if;
      for tuple in select value from jsonb_each(elem.value) loop
        if jsonb_typeof(tuple) <> 'array' or jsonb_array_length(tuple) <> 2
          or not records.valid_number_v1(tuple->0,0.000001,1)
          or not records.valid_number_v1(tuple->1,1,1e8)
          then return false; end if;
      end loop;
    else
      return false;
    end if;
  end loop;
  return true;
end $$;

create function records.valid_exchange_v1(k text, body jsonb)
returns boolean language plpgsql stable security invoker set search_path='' as $$
declare
  f jsonb;
  s jsonb;
  ids text[] := array[]::text[];
begin
  if jsonb_typeof(body) is distinct from 'object' then return false; end if;
  if k = 'goal' then
    return body - array['mode','fixed','factor','deficit'] = '{}'::jsonb
      and coalesce(body->>'mode','') in ('fixed','fixedPlusExercise','expenditureMinusDeficit')
      and records.valid_number_v1(body->'factor',1,1.6)
      and records.valid_number_v1(body->'deficit',0,1000,0)
      and (not body ? 'fixed' or records.valid_number_v1(body->'fixed',1,1000000,0));
  elsif k = 'workout' then
    if body - array['started_at','sets'] <> '{}'::jsonb
      or coalesce(body->>'started_at','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T([01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9]([.][0-9]{1,6})?Z$'
      or jsonb_typeof(body->'sets') is distinct from 'array'
      or jsonb_array_length(body->'sets') not between 1 and 500
      then return false; end if;
    perform (body->>'started_at')::timestamptz;
    for s in select value from jsonb_array_elements(body->'sets') loop
      if jsonb_typeof(s) <> 'object' or s - array['id','exercise_id','name','kg','reps'] <> '{}'::jsonb
        or not records.valid_text_v1(s->'id',128) or s->>'id' = any(ids)
        or not records.valid_text_v1(s->'exercise_id',256)
        or not records.valid_text_v1(s->'name',256)
        or not records.valid_number_v1(s->'kg',0,9999.999,3)
        or not records.valid_number_v1(s->'reps',1,9999,0)
        then return false; end if;
      ids := array_append(ids,s->>'id');
    end loop;
    return true;
  elsif k = 'food' then
    f := body->'food';
    if body - array['meal','quantity','food'] <> '{}'::jsonb
      or coalesce(body->>'meal','') not in ('breakfast','lunch','dinner','snack')
      or not records.valid_number_v1(body->'quantity',0.000001,1e7)
      or jsonb_typeof(f) is distinct from 'object'
      or f - array['id','name','basis','unit','kcal','nutrients','source','portion',
        'manufacturer','sourceDate','barcode','custom'] <> '{}'::jsonb
      or not records.valid_text_v1(f->'id',256) or not records.valid_text_v1(f->'name',200)
      or not records.valid_text_v1(f->'source',256) or coalesce(f->>'unit','') not in ('g','ml','회')
      or not records.valid_number_v1(f->'basis',0.000001,1e7)
      or not records.valid_number_v1(f->'kcal',0,1e7)
      or not records.valid_nutrients_v1(f->'nutrients')
      or (f ? 'portion' and not records.valid_number_v1(f->'portion',0.000001,1e7))
      or (f ? 'manufacturer' and not records.valid_text_v1(f->'manufacturer',256))
      or (f ? 'sourceDate' and not records.valid_text_v1(f->'sourceDate',64))
      or (f ? 'custom' and jsonb_typeof(f->'custom') <> 'boolean')
      or (f ? 'barcode' and (jsonb_typeof(f->'barcode') <> 'string' or f->>'barcode' !~ '^([0-9]{8}|[0-9]{12,14})$'))
      then return false; end if;
    return (f->'kcal')::numeric * (body->'quantity')::numeric <= 2147483647 * (f->'basis')::numeric;
  end if;
  return false;
end $$;

create function api.save_record_v1(p_input jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare
  owner_id uuid := auth.uid();
  req uuid;
  d date;
  expected integer;
  k text := p_input->>'kind';
  item_id text := p_input->>'id';
  body jsonb := p_input->'data';
  digest bytea;
  receipt records.exchange_receipts%rowtype;
  saved integer;
begin
  if owner_id is null then raise exception 'authentication_required' using errcode='42501'; end if;
  if jsonb_typeof(p_input) is distinct from 'object'
    or octet_length(p_input::text) > 262144
    or p_input - array['request_id','expected_version','kind','id','date','data'] <> '{}'::jsonb
    or coalesce(p_input->>'request_id','') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    or not records.valid_number_v1(p_input->'expected_version',0,2147483646,0)
    or not records.valid_text_v1(p_input->'id',128)
    or coalesce(p_input->>'date','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    or (k = 'goal' and (item_id <> 'goal' or p_input->>'date' <> '1970-01-01'))
    or records.valid_exchange_v1(k,body) is not true
    then raise exception 'invalid_record' using errcode='22023'; end if;
  d := (p_input->>'date')::date;
  expected := (p_input->'expected_version')::numeric::integer;
  req := (p_input->>'request_id')::uuid;
  digest := sha256(convert_to(p_input::text,'UTF8'));

  -- A concurrent retry waits for the first insert. A conflict rolls back its receipt.
  insert into records.exchange_receipts values(owner_id,req,digest,expected+1) on conflict do nothing;
  if not found then
    select * into strict receipt from records.exchange_receipts where user_id=owner_id and request_id=req;
    if receipt.payload_hash <> digest then raise exception 'request_conflict' using errcode='PT409'; end if;
    return jsonb_build_object('version',receipt.result_version);
  end if;
  if expected = 0 then
    insert into records.exchange_records values(owner_id,k,item_id,d,1,body)
      on conflict do nothing returning version into saved;
  else
    update records.exchange_records set data=body,version=version+1
      where user_id=owner_id and kind=k and id=item_id and local_date=d and version=expected
      returning version into saved;
  end if;
  if saved is null then raise exception 'version_conflict' using errcode='PT409'; end if;
  return jsonb_build_object('version',saved);
end $$;

create function api.read_records_v1(p_input jsonb)
returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare
  owner_id uuid := auth.uid();
  d date;
begin
  if owner_id is null then raise exception 'authentication_required' using errcode='42501'; end if;
  if jsonb_typeof(p_input) is distinct from 'object' or p_input - 'date' <> '{}'::jsonb
    or coalesce(p_input->>'date','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    then raise exception 'invalid_date' using errcode='22023'; end if;
  d := (p_input->>'date')::date;
  return (select jsonb_build_object('records',coalesce(jsonb_agg(jsonb_build_object(
    'kind',kind,'id',id,'date',local_date,'version',version,'data',data) order by kind,id),'[]'::jsonb))
    from records.exchange_records where user_id=owner_id and (local_date=d or kind='goal'));
end $$;

revoke all on function records.valid_text_v1(jsonb,integer), records.valid_number_v1(jsonb,numeric,numeric,integer),
  records.valid_nutrients_v1(jsonb), records.valid_exchange_v1(text,jsonb),
  api.save_record_v1(jsonb), api.read_records_v1(jsonb) from public, anon, authenticated;
grant execute on function records.valid_text_v1(jsonb,integer), records.valid_number_v1(jsonb,numeric,numeric,integer),
  records.valid_nutrients_v1(jsonb), records.valid_exchange_v1(text,jsonb),
  api.save_record_v1(jsonb), api.read_records_v1(jsonb) to authenticated;
commit;
