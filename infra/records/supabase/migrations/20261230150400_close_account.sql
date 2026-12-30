-- The identity and recent-session checks are inside the privileged function
-- so that even a direct call to the private implementation goes through them.
begin;
create or replace function records.close_own_account_v1(p_input jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $$
declare
  owner_id uuid;
begin
  owner_id := records.confirm_owner_v1(p_input, 'close');
  if owner_id is null or owner_id is distinct from auth.uid() then
    raise exception 'account_mismatch' using errcode = '42501';
  end if;

  -- This legacy table uses text IDs and does not have a cascading FK.
  if to_regclass('public.workout_history') is not null then
    delete from public.workout_history where user_id = owner_id::text;
  end if;

  -- The auth sessions, record rows and receipts belong to this auth user via
  -- ON DELETE CASCADE. A failed cascade or FK violation rolls everything back.
  delete from auth.users where id = owner_id;
  if not found or exists (select 1 from auth.sessions where user_id = owner_id) then
    raise exception 'account_not_closed' using errcode = 'PT409';
  end if;
  return jsonb_build_object('closed', true);
end $$;

create or replace function public.close_own_account_v1(p_input jsonb)
returns jsonb language sql volatile security invoker set search_path = '' as $$
  select records.close_own_account_v1(p_input)
$$;
revoke all on function records.close_own_account_v1(jsonb), public.close_own_account_v1(jsonb)
  from public, anon, authenticated;
grant execute on function records.close_own_account_v1(jsonb), public.close_own_account_v1(jsonb)
  to authenticated;
notify pgrst, 'reload schema';
commit;
