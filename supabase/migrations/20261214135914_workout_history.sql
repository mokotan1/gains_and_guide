-- One row per recorded strength set, including identical sets in a session.
create table if not exists public.workout_history (
    id uuid primary key default gen_random_uuid(),
    user_id text not null,
    client_row_key text not null,
    name text,
    sets integer,
    reps integer,
    weight double precision,
    rpe double precision,
    date date,
    is_deload boolean,
    is_failed boolean,
    is_bodyweight boolean,
    synced_at timestamptz,
    unique (user_id, client_row_key)
);

create index if not exists idx_workout_history_user_date
    on public.workout_history (user_id, date desc);

alter table public.workout_history enable row level security;

do $$
begin
    if not exists (
        select 1 from pg_policies
        where schemaname = 'public' and tablename = 'workout_history'
          and policyname = 'Users manage own workout_history'
    ) then
        create policy "Users manage own workout_history"
            on public.workout_history for all to authenticated
            using ((select auth.uid())::text = user_id)
            with check ((select auth.uid())::text = user_id);
    end if;
end $$;

grant select, insert, update, delete on public.workout_history to authenticated;
