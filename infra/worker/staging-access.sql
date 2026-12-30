-- Only on the dedicated, freshly provisioned two-database staging branch.
-- Run after both bootstraps, before assigning credentials.
begin;
do $$
begin
  if current_user <> 'gg_owner' or current_database() not in ('gg_records', 'gg_foods')
     or (select count(*) from pg_database where datname in ('gg_records','gg_foods')
         and datdba = current_user::regrole) <> 2 then
    raise exception 'Expected the two staging databases owned by gg_owner';
  end if;
end;
$$;
revoke all on database gg_records, gg_foods from public;
grant connect on database gg_records to records_worker, records_auth;
grant connect on database gg_foods to foods_worker;
do $$
begin
  if has_database_privilege('foods_worker','gg_records','CONNECT')
     or has_database_privilege('records_worker','gg_foods','CONNECT')
     or has_database_privilege('records_auth','gg_foods','CONNECT')
     or has_database_privilege('authenticated','gg_foods','CONNECT')
     or pg_has_role('foods_worker','authenticated','SET')
     or pg_has_role('records_worker','records_auth','SET')
     or not pg_has_role('records_worker','authenticated','SET')
     or exists (select from pg_roles where rolname in ('foods_worker','records_worker','records_auth')
                and (rolsuper or rolbypassrls or rolcreaterole or rolcreatedb)) then
    raise exception 'Unexpected staging role access';
  end if;
end;
$$;
commit;
