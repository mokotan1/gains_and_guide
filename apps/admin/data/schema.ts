export const schema = `
  create table if not exists admin_accounts (
    id text primary key,
    alias text not null unique,
    provider text not null,
    joined_at timestamptz not null,
    last_seen_at timestamptz,
    status text not null default 'active' check (status in ('active', 'suspended', 'deleted'))
  );
  create table if not exists admin_record_events (
    id bigint generated always as identity primary key,
    user_id text not null references admin_accounts(id),
    kind text not null check (kind in ('food', 'workout')),
    created_at timestamptz not null
  );
  create index if not exists admin_record_events_user_idx on admin_record_events(user_id, created_at);
  create index if not exists admin_record_events_time_idx on admin_record_events(created_at);
  create table if not exists admin_food_misses (
    id bigint generated always as identity primary key,
    kind text not null check (kind in ('barcode', 'search')),
    value text not null,
    created_at timestamptz not null
  );
  create index if not exists admin_food_misses_time_idx on admin_food_misses(created_at);
  create table if not exists admin_api_events (
    id bigint generated always as identity primary key,
    route text not null,
    status int not null check (status between 100 and 599),
    created_at timestamptz not null
  );
  create index if not exists admin_api_events_time_idx on admin_api_events(created_at);
  create table if not exists admin_requests (
    id text primary key,
    kind text not null check (kind in ('deletion', 'feedback')),
    user_id text not null references admin_accounts(id),
    message text not null,
    status text not null default 'pending' check (status in ('pending', 'resolved')),
    created_at timestamptz not null,
    resolved_at timestamptz
  );
  create index if not exists admin_requests_status_idx on admin_requests(status, created_at);
  create table if not exists admin_announcements (
    id text primary key,
    title text not null,
    body text not null,
    status text not null default 'draft' check (status in ('draft', 'published')),
    created_at timestamptz not null,
    updated_at timestamptz not null
  );
  create table if not exists admin_audit (
    id bigint generated always as identity primary key,
    actor text not null,
    action text not null,
    target_id text not null,
    created_at timestamptz not null
  );
  create index if not exists admin_audit_time_idx on admin_audit(created_at);
`;
