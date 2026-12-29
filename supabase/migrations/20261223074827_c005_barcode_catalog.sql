-- Public MFDS C005 snapshot. No user queries or miss reports are stored here.
create table public.c005_barcode_map (
  gtin14 text primary key check (gtin14 ~ '^[0-9]{14}$' and gtin14 <> '00000000000000'),
  status text not null check (status in ('found','ambiguous','incomplete')),
  report_no text check (report_no ~ '^[0-9]{1,32}$'),
  food_code text references public.mfds_food_catalog(code),
  check ((status = 'found') = (food_code is not null)),
  check (food_code is null or report_no is not null)
);
create index c005_food_code_idx on public.c005_barcode_map(food_code) where food_code is not null;
alter table public.c005_barcode_map enable row level security;
revoke all on public.c005_barcode_map from public, anon, authenticated;
grant select on public.c005_barcode_map to anon, authenticated;
grant select, insert on public.c005_barcode_map to service_role;
create policy read_public_c005 on public.c005_barcode_map for select to anon, authenticated using (true);
notify pgrst, 'reload schema';
