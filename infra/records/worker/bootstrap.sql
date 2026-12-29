-- Run as the administrator on the dedicated records database before starting GoTrue.
-- Provision login credentials separately and use records_worker for the Hyperdrive origin.
begin;
create role anon nologin;
create role authenticated nologin;
create role records_worker login noinherit nobypassrls;
create role records_auth login nobypassrls;
grant authenticated to records_worker with inherit false, set true;
create schema auth authorization records_auth;
alter role records_auth set search_path = auth, public;
grant usage on schema auth to authenticated;
commit;
