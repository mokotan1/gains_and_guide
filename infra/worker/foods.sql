begin;

do $$
begin
  if not exists (select from pg_roles where rolname = 'foods_worker') then
    create role foods_worker login noinherit nosuperuser nocreatedb nocreaterole noreplication nobypassrls;
  end if;
  execute format('grant connect on database %I to foods_worker', current_database());
end;
$$;

grant usage on schema public, mfds_read, barcode_misses to foods_worker;
grant select on public.mfds_food_catalog, public.c005_barcode_map, public.c005_product_details,
  mfds_read.names, mfds_read.counts to foods_worker;
grant execute on function public.search_mfds(text, int, int, int),
  mfds_read.grams(text, text), public.record_barcode_miss(text, text, text),
  barcode_misses.record_miss(text, text, text) to foods_worker;

drop policy if exists foods_worker_mfds on public.mfds_food_catalog;
create policy foods_worker_mfds on public.mfds_food_catalog
  for select to foods_worker using (true);
drop policy if exists foods_worker_barcodes on public.c005_barcode_map;
create policy foods_worker_barcodes on public.c005_barcode_map
  for select to foods_worker using (true);
drop policy if exists foods_worker_details on public.c005_product_details;
create policy foods_worker_details on public.c005_product_details
  for select to foods_worker using (true);

commit;
