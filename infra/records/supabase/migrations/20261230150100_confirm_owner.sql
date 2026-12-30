-- Only called from the restricted lifecycle functions. Never trust a client
-- account identifier, token issue time (refresh) or editable user metadata.
begin;
create function records.confirm_owner_v1(p_input jsonb, expected_action text)
returns uuid language plpgsql security invoker set search_path = '' as $$
declare
  owner_id uuid := auth.uid();
  session_key text := nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'session_id';
  phrase text := case expected_action when 'erase' then '기록 삭제' when 'close' then '회원 탈퇴' end;
begin
  if owner_id is null or phrase is null or
      p_input is distinct from jsonb_build_object('account_id',owner_id,'action',expected_action,'confirm',phrase)
    then raise exception 'invalid_confirmation' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended('gg-records:' || owner_id::text, 0));
  if not exists (
    select 1 from auth.sessions s join auth.users u on u.id=s.user_id
    where s.id::text=session_key and s.user_id=owner_id
      and s.created_at between clock_timestamp()-interval '15 minutes' and clock_timestamp()
      and (s.not_after is null or s.not_after>clock_timestamp())
  ) then raise exception 'recent_login_required' using errcode='PT422'; end if;
  return owner_id;
end $$;
revoke all on function records.confirm_owner_v1(jsonb,text) from public,anon,authenticated;
commit;
