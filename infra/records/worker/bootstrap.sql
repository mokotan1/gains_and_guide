-- Run as the administrator on the dedicated records database before starting GoTrue.
-- Provision login credentials separately and use records_worker for the Hyperdrive origin.
begin;
create role anon nologin;
create role authenticated nologin;
create role records_worker login noinherit nobypassrls;
create role records_auth login nobypassrls;
grant authenticated to records_worker with inherit false, set true;
-- A managed Postgres owner with CREATEROLE may lack SET ROLE and inherited
-- access to the new auth schema. The migration owner needs both for the FK.
do $$
begin
  if not pg_has_role(current_user, 'records_auth', 'SET')
     or not pg_has_role(current_user, 'records_auth', 'USAGE') then
    grant records_auth to current_user with inherit true, set true;
  end if;
end;
$$;
create schema auth authorization records_auth;
alter role records_auth set search_path = auth, public;
grant usage on schema auth to authenticated;
commit;
