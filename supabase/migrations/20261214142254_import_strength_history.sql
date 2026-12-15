-- Keep local identities intact. Only the privileged import may write unowned
-- legacy sets. Authenticated clients still need a matching auth.uid() via RLS.
revoke all on public.workout_history from public, anon, authenticated;
grant select, insert, update, delete on public.workout_history to authenticated;
alter table public.workout_history enable row level security;
alter table public.workout_history alter column user_id drop not null;
alter table public.workout_history add constraint workout_history_legacy_owner
    check (user_id is not null or client_row_key ~ '^sqlite:[0-9a-f]{32}:[0-9]+$');
create unique index workout_history_unowned_key
    on public.workout_history (client_row_key) where user_id is null;

-- Session details have no app-facing remote API. Preserve the original
-- identifiers and strength-only fields behind the private schema boundary.
create schema if not exists app_private;
create table app_private.strength_records (
    source_key text not null check (source_key ~ '^[0-9a-f]{32}$'),
    record_type text not null check (record_type in (
        'progression_history', 'deload_history',
        'workout_session_commits', 'workout_session_reviews'
    )),
    record_key text not null,
    row_data jsonb not null check (jsonb_typeof(row_data) = 'object'),
    imported_at timestamptz not null default now(),
    primary key (source_key, record_type, record_key)
);
alter table app_private.strength_records enable row level security;
revoke all on app_private.strength_records from public, anon, authenticated;
