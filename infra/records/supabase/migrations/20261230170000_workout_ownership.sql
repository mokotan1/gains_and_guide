-- Keep the session JSON authoritative. The links carry no exercise values.
begin;
-- Serialize writes through trigger installation and backfill while allowing reads.
lock table records.exchange_records in share row exclusive mode;

create table records.workout_sets (
  user_id uuid not null,
  kind text not null default 'workout' check (kind = 'workout'),
  session_id text not null,
  set_id text not null check (length(set_id) between 1 and 128 and set_id ~ '[^[:space:]]'),
  set_order smallint not null check (set_order between 1 and 500),
  primary key (user_id, session_id, set_id),
  unique (user_id, session_id, set_order),
  foreign key (user_id, kind, session_id)
    references records.exchange_records (user_id, kind, id) on delete cascade
);
alter table records.workout_sets enable row level security;
create policy owner on records.workout_sets for select to authenticated
  using (user_id = (select auth.uid()));
revoke all on records.workout_sets from public, anon, authenticated;
grant select on records.workout_sets to authenticated;

-- Legacy direct writes may contain malformed arrays, duplicate IDs or dates
-- that throw during validation. Leave those sessions intact and unindexed
-- until a valid edit replaces their data. Never project part of a session.
create function records.workout_members_v1(body jsonb)
returns table(set_id text, set_order smallint)
language plpgsql stable security invoker set search_path = '' as $$
begin
  if records.valid_exchange_v1('workout', body) is not true then return; end if;
  return query
    select item->>'id', pos::smallint
    from jsonb_array_elements(body->'sets') with ordinality as s(item,pos);
exception when data_exception then
  return;
end $$;
revoke all on function records.workout_members_v1(jsonb) from public, anon, authenticated;

create function records.sync_workout_sets_v1() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    delete from records.workout_sets where user_id = new.user_id and session_id = new.id;
  end if;
  insert into records.workout_sets (user_id, session_id, set_id, set_order)
    select new.user_id, new.id, m.set_id, m.set_order
    from records.workout_members_v1(new.data) m;
  if not found then
    raise exception 'invalid_record' using errcode = '22023';
  end if;
  return new;
end $$;
revoke all on function records.sync_workout_sets_v1() from public, anon, authenticated;
-- Supabase may grant default privileges to an API role that bypasses RLS.
do $$
begin
  if to_regrole('service_role') is not null then
    revoke all on records.workout_sets from service_role;
    revoke all on function records.workout_members_v1(jsonb), records.sync_workout_sets_v1() from service_role;
  end if;
end $$;
create trigger sync_workout_sets after insert or update of data,kind on records.exchange_records
  for each row when (new.kind = 'workout') execute function records.sync_workout_sets_v1();

insert into records.workout_sets (user_id, session_id, set_id, set_order)
  select r.user_id, r.id, m.set_id, m.set_order
  from records.exchange_records r
  cross join lateral records.workout_members_v1(r.data) m
  where r.kind = 'workout';
commit;
