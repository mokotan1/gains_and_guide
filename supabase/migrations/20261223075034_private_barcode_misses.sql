begin;



create schema barcode_misses;
revoke all on schema barcode_misses from public, anon, authenticated;
grant usage on schema barcode_misses to service_role, supabase_read_only_user;

create table barcode_misses.daily_counts (
  local_date date not null,
  gtin14 text not null check (gtin14 ~ '^[0-9]{14}$' and gtin14 <> '00000000000000'),
  platform text not null check (platform in ('app', 'web')),
  input_method text not null check (input_method in ('scan', 'manual')),
  miss_count bigint not null default 1 check (miss_count > 0),
  primary key (local_date, gtin14, platform, input_method)
);

alter table barcode_misses.daily_counts enable row level security;
revoke all on barcode_misses.daily_counts from public, anon, authenticated, service_role, supabase_read_only_user;

-- Only the products backend may submit a confirmed miss. No client-supplied
-- date, quantity, metadata or raw lookup payload is accepted.
create function barcode_misses.record_miss(gtin14 text, platform text, input_method text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, pg_temp
as $$
declare
  checksum integer := 0;
begin
  if $1 is null or $1 !~ '^[0-9]{14}$' or $1 = '00000000000000'
     or $2 is null or $2 not in ('app','web')
     or $3 is null or $3 not in ('scan','manual') then
    raise exception using errcode = '22023', message = 'Invalid barcode miss';
  end if;
  for i in 1..14 loop
    checksum := checksum + substr($1,i,1)::integer * (case when i % 2 = 1 then 3 else 1 end);
  end loop;
  if checksum % 10 <> 0 then
    raise exception using errcode = '22023', message = 'Invalid GTIN check digit';
  end if;

  insert into barcode_misses.daily_counts as d (local_date,gtin14,platform,input_method)
    values ((statement_timestamp() at time zone 'Asia/Seoul')::date, $1, $2, $3)
  on conflict on constraint daily_counts_pkey
    do update set miss_count = d.miss_count + 1;
end;
$$;

revoke all on function barcode_misses.record_miss(text,text,text) from public, anon, authenticated, supabase_read_only_user;
grant execute on function barcode_misses.record_miss(text,text,text) to service_role;

create view barcode_misses.daily_report as
select local_date, gtin14, platform, input_method, miss_count,
       max(local_date) over (partition by gtin14) as last_seen_date
from barcode_misses.daily_counts;

revoke all on barcode_misses.daily_report from public, anon, authenticated, service_role, supabase_read_only_user;
grant select on barcode_misses.daily_report to supabase_read_only_user;
-- PostgREST sees this invoker wrapper only. No direct client permissions.
create function public.record_barcode_miss(gtin14 text, platform text, input_method text)
returns void language sql security invoker set search_path = '' as $$
  select barcode_misses.record_miss($1, $2, $3);
$$;
revoke all on function public.record_barcode_miss(text,text,text)
  from public, anon, authenticated, supabase_read_only_user;
grant execute on function public.record_barcode_miss(text,text,text) to service_role;
notify pgrst, 'reload schema';
commit;

