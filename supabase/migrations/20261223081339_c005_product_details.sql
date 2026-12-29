-- Public historical product labels, never scan events or personal records.
-- A separate table keeps tentative data out of confirmed food references.
begin;
create table public.c005_product_details (
  gtin14 text primary key references public.c005_barcode_map(gtin14),
  name text not null check (length(btrim(name)) between 1 and 300),
  manufacturer text not null check (length(manufacturer) <= 300),
  category text not null check (length(category) <= 300),
  retired boolean not null,
  nutrition jsonb,
  check (nutrition is null or (
    manufacturer <> '' and jsonb_typeof(nutrition)='object' and
    nutrition ?& array['match','year','unit','basis','kcal','nutrients'] and
    nutrition->>'match' in ('report','name') and nutrition->>'unit' in ('g','ml') and
    (nutrition->>'year')::integer between 2021 and 2026 and
    (nutrition->>'basis')::numeric > 0 and (nutrition->>'kcal')::numeric >= 0 and
    (nutrition->'nutrients') ?& array['c','p','f']
  ))
);
alter table public.c005_product_details enable row level security;
revoke all on public.c005_product_details from public, anon, authenticated, service_role;
grant select on public.c005_product_details to anon, authenticated;
grant select, insert on public.c005_product_details to service_role;
create policy read_c005_product_details on public.c005_product_details
  for select to anon, authenticated using (true);
notify pgrst, 'reload schema';
commit;
