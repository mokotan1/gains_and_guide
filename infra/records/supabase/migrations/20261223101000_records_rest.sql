-- Development project already exposes public. No change to exposed schemas.
begin;
create function public.read_records_v1(p_input jsonb) returns jsonb
language sql stable security invoker set search_path = '' as $$
  select api.read_records_v1(p_input)
$$;
create function public.save_record_v1(p_input jsonb) returns jsonb
language sql volatile security invoker set search_path = '' as $$
  select api.save_record_v1(p_input)
$$;
revoke all on function public.read_records_v1(jsonb), public.save_record_v1(jsonb)
  from public, anon, authenticated;
grant execute on function public.read_records_v1(jsonb), public.save_record_v1(jsonb)
  to authenticated;
notify pgrst, 'reload schema';
commit;
