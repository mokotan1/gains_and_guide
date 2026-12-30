-- Keep no deleted payload. A previously erased ID cannot be recreated by an
-- offline phone, even if the client retries with a different request UUID.
begin;
create table records.erased_keys (
  user_id uuid not null references auth.users(id) on delete cascade,
  fingerprint bytea not null,
  primary key(user_id, fingerprint)
);
alter table records.erased_keys enable row level security;
revoke all on records.erased_keys from public, anon, authenticated;

create function records.replay_guard_v1() returns trigger
language plpgsql security definer set search_path='' as $$
declare
  row_data jsonb;
  owner_id uuid;
  identity_key jsonb;
  marker bytea;
  values_key jsonb;
begin
  if tg_op = 'DELETE' then row_data := to_jsonb(old); else row_data := to_jsonb(new); end if;
  owner_id := (row_data->>'user_id')::uuid;
  if auth.uid() is not null and auth.uid() <> owner_id then
    raise exception 'account_mismatch' using errcode='42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('gg-records:' || owner_id::text,0));
  if not exists(select 1 from auth.users where id=owner_id) then
    -- A cascading account deletion also removes every marker.
    if tg_op = 'DELETE' then return old; end if;
    raise exception 'account_missing' using errcode='42501';
  end if;
  -- Both value-based identities use flat JSON. JSON numbers compare equal
  -- across decimal scales even when their text encodings differ.
  if tg_table_name = 'daily_metrics' or row_data->>'kind' = 'goal' then
    select jsonb_object_agg(key,case when jsonb_typeof(value)='number'
      then to_jsonb(trim_scale(value::numeric)) else value end) into values_key
    from jsonb_each(coalesce(row_data->'metrics',row_data->'data'));
  end if;
  if tg_table_name = 'exchange_records' then
    -- Goals reuse a single ID. Block the erased value, allow a different goal.
    identity_key := jsonb_build_array(row_data->>'kind',row_data->>'id',values_key);
  elsif tg_table_name = 'workout_history' then
    identity_key := jsonb_build_array('legacy',row_data->>'client_row_key');
  else
    identity_key := jsonb_build_array('metrics',row_data->>'local_date',values_key);
  end if;
  marker := sha256(convert_to(owner_id::text || identity_key::text,'UTF8'));
  if tg_op = 'DELETE' then
    insert into records.erased_keys values(owner_id,marker) on conflict do nothing;
    return old;
  end if;
  if exists(select 1 from records.erased_keys where user_id=owner_id and fingerprint=marker) then
    raise exception 'record_erased' using errcode='PT409';
  end if;
  return new;
end $$;
revoke all on function records.replay_guard_v1() from public,anon,authenticated;
create trigger prevent_erased_replay before insert or update or delete on records.exchange_records
  for each row execute function records.replay_guard_v1();
do $$
begin
  if to_regclass('public.workout_history') is not null then
    create trigger prevent_erased_replay before insert or update or delete on public.workout_history
      for each row execute function records.replay_guard_v1();
  end if;
  if to_regclass('records.daily_metrics') is not null then
    create trigger prevent_erased_replay before insert or update or delete on records.daily_metrics
      for each row execute function records.replay_guard_v1();
  end if;
end $$;
commit;
