-- Only used by the empty, temporary database in compose.yaml.
\getenv password POSTGRES_PASSWORD
create role anon nologin;
create role authenticated nologin;
create role local_api login noinherit password :'password';
grant anon, authenticated to local_api;
create role local_auth login password :'password';
create schema auth authorization local_auth;
alter role local_auth set search_path = auth, public;

grant usage on schema auth to authenticated;
