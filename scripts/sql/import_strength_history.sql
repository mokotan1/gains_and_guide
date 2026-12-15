-- Admin-only one-time import from export_strength_history.py. Bind a verified
-- base64 JSON document and its SHA-256. Never commit either value to SQL.
-- Replaying a snapshot only adds missing records. A changed existing row is
-- reported by the comparison query and never silently overwritten.
with input as (
    select decode(:'payload_base64', 'base64') as raw
), verified as (
    select convert_from(raw, 'UTF8')::jsonb as data from input
    where encode(sha256(raw), 'hex') = :'payload_sha256'
), source as (
    -- A local ID is not a Supabase login. Use its digest only as the namespace
    -- for this installation's autoincrement IDs, including unowned legacy rows.
    select data, left(encode(sha256(convert_to(owner, 'UTF8')), 'hex'), 32) as source_key
    from verified cross join lateral (
        select min(value->>'user_id') as owner
        from jsonb_array_elements(data->'workout_history')
        having count(distinct value->>'user_id') = 1
           and left(min(value->>'user_id'), 6) = 'local_'
    ) as owners
), sets as (
    select value->>'user_id' as user_id,
           'sqlite:' || source_key || ':' || (value->>'id')::bigint as client_row_key,
           value->>'name' as name, (value->>'sets')::integer as sets,
           (value->>'reps')::integer as reps,
           (value->>'weight')::double precision as weight,
           (value->>'rpe')::double precision as rpe, (value->>'date')::date as date,
           (value->>'is_deload')::boolean as is_deload,
           (value->>'is_failed')::boolean as is_failed,
           (value->>'is_bodyweight')::boolean as is_bodyweight
    from source cross join lateral jsonb_array_elements(data->'workout_history')
), related as (
    select source_key, t.key as record_type,
           case t.key
              when 'workout_session_commits' then jsonb_build_array(r->'user_id', r->'session_id')::text
              when 'workout_session_reviews' then jsonb_build_array(r->'user_id', r->'date')::text
              else r->>'id'
           end as record_key, r as row_data
    from source cross join lateral jsonb_each(data) t
    cross join lateral jsonb_array_elements(t.value) r
    where t.key in ('progression_history', 'deload_history',
                    'workout_session_commits', 'workout_session_reviews')
)
, added_sets as (
    insert into public.workout_history
        (user_id, client_row_key, name, sets, reps, weight, rpe, date,
         is_deload, is_failed, is_bodyweight, synced_at)
    select s.*, now() from sets s
    on conflict do nothing returning 1
), added_related as (
    insert into app_private.strength_records
        (source_key, record_type, record_key, row_data)
    select * from related on conflict do nothing returning 1
)
-- Modifying CTEs share a snapshot. Existing matches exclude rows just added.
-- Run twice to verify the committed result without modifying existing data.
select (select count(*) from added_sets) as sets_added,
       (select count(*) from added_related) as related_added,
       (select count(*) from sets) as expected_sets,
       (select count(*) from sets s join public.workout_history w
           on w.client_row_key = s.client_row_key
          and (to_jsonb(w) - 'id' - 'synced_at') = to_jsonb(s)) as identical_sets,
       (select count(*) from related) as expected_related,
       (select count(*) from related r join app_private.strength_records a
           using (source_key,record_type,record_key) where a.row_data = r.row_data) as identical_related,
       (select count(*) from source) as verified_sources;
