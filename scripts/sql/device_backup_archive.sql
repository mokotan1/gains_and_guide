-- Private, lossless device imports. No application login/ownership is guessed.
-- The app's eventual account-linked sync can migrate this verified source.
create schema if not exists app_private;
revoke all on schema app_private from public, anon, authenticated;

create table if not exists app_private.device_backups (
    id uuid primary key,
    source_app text not null,
    source_schema_version integer not null,
    source_database_sha256 text not null check (source_database_sha256 ~ '^[0-9a-f]{64}$'),
    compressed_sha256 text not null check (compressed_sha256 ~ '^[0-9a-f]{64}$'),
    compressed_bytes bigint not null check (compressed_bytes > 0),
    expected_chunks integer not null check (expected_chunks > 0),
    expected_records integer not null check (expected_records >= 0),
    manifest jsonb not null,
    status text not null default 'uploading' check (status in ('uploading', 'verified')),
    imported_at timestamptz not null default now(),
    verified_at timestamptz,
    unique (source_app, source_database_sha256)
);

create table if not exists app_private.device_backup_chunks (
    backup_id uuid not null references app_private.device_backups(id),
    chunk_index integer not null check (chunk_index >= 0),
    content bytea not null check (octet_length(content) > 0),
    chunk_sha256 text not null check (encode(sha256(content), 'hex') = chunk_sha256),
    primary key (backup_id, chunk_index)
);

create table if not exists app_private.device_backup_records (
    backup_id uuid not null references app_private.device_backups(id),
    table_name text not null,
    row_index integer not null check (row_index >= 0),
    row_json text not null,
    row_sha256 text not null check (encode(sha256(convert_to(row_json, 'UTF8')), 'hex') = row_sha256),
    row_data jsonb generated always as (row_json::jsonb) stored,
    primary key (backup_id, table_name, row_index)
);

alter table app_private.device_backups enable row level security;
alter table app_private.device_backup_chunks enable row level security;
alter table app_private.device_backup_records enable row level security;
revoke all on all tables in schema app_private from public, anon, authenticated;

comment on table app_private.device_backups is 'Verified SQLite gzip snapshot, original source manifest and import status; project-admin access only';
comment on table app_private.device_backup_chunks is 'Ordered gzip bytes. Concatenating content in chunk_index order reproduces the complete compressed SQLite database';
comment on table app_private.device_backup_records is 'Queryable original user-data rows; catalog rows remain in the full SQLite snapshot. Original user_id values are preserved without assigning ownership';
