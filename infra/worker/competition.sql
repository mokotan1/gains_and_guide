begin;

do $$
begin
  if not exists (select from pg_roles where rolname = 'competition_worker') then
    create role competition_worker login noinherit nosuperuser nocreatedb nocreaterole noreplication nobypassrls;
  end if;
  execute format('grant connect on database %I to competition_worker', current_database());
end;
$$;

grant usage on schema public to competition_worker;

grant select (subject, updated_at), insert (subject, updated_at), update (updated_at)
  on public.user_profiles to competition_worker;
grant select (id, slug, name, is_active, starts_at, ends_at)
  on public.strength_seasons to competition_worker;
grant select (subject, display_alias, competition_opted_in, leaderboard_opt_in, opted_in_at, body_weight_kg, updated_at),
      insert (subject, display_alias, competition_opted_in, leaderboard_opt_in, opted_in_at, body_weight_kg, updated_at),
      update (display_alias, competition_opted_in, leaderboard_opt_in, opted_in_at, body_weight_kg, updated_at)
  on public.strength_profiles to competition_worker;
grant select (id, subject, season_id, lift_type, weight_kg, reps, estimated_1rm_kg, source,
              verification_status, session_date, submitted_at),
      insert (subject, season_id, lift_type, weight_kg, reps, estimated_1rm_kg, source,
              verification_status, session_date)
  on public.strength_lift_entries to competition_worker;

-- Support databases where RLS has been enabled independently of this bootstrap.
drop policy if exists competition_worker_profiles on public.user_profiles;
create policy competition_worker_profiles on public.user_profiles
  for all to competition_worker using (true) with check (true);
drop policy if exists competition_worker_seasons on public.strength_seasons;
create policy competition_worker_seasons on public.strength_seasons
  for select to competition_worker using (true);
drop policy if exists competition_worker_strength_profiles on public.strength_profiles;
create policy competition_worker_strength_profiles on public.strength_profiles
  for all to competition_worker using (true) with check (true);
drop policy if exists competition_worker_lift_read on public.strength_lift_entries;
create policy competition_worker_lift_read on public.strength_lift_entries
  for select to competition_worker using (true);
drop policy if exists competition_worker_lift_insert on public.strength_lift_entries;
create policy competition_worker_lift_insert on public.strength_lift_entries
  for insert to competition_worker with check (source = 'manual' and verification_status = 'self_reported');

commit;
