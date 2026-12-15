-- Public MFDS snapshot only. Never insert user meals, OCR or barcode data.
create table public.mfds_food_catalog (
  rid integer primary key,
  code text unique not null,
  name text not null,
  search_name text not null,
  search_alias text,
  groups smallint not null,
  stores smallint not null,
  basis double precision not null check (basis > 0),
  unit text not null check (unit in ('g','ml')),
  kcal double precision not null check (kcal >= 0),
  portion double precision,
  evidence text,
  manufacturer text,
  source_date text,
  nutrients_z text not null
);
alter table public.mfds_food_catalog enable row level security;
revoke all on public.mfds_food_catalog from public, anon, authenticated;
grant select on public.mfds_food_catalog to anon, authenticated;
create policy read_public_mfds on public.mfds_food_catalog
  for select to anon, authenticated using (true);

create function public.search_mfds(term text, group_mask int default 0,
  store_mask int default 0, page_offset int default 0)
returns table (item jsonb, total bigint)
language sql stable security invoker set search_path = ''
as $$
  with page as (
    select rid, case when page_offset=0 then count(*) over () end as n,
      case when term='' then 0
           when (groups & 1)<>0 and (groups & 4)=0 and
             (search_name=term or search_alias=term or strpos(name,'_'||term||'_생것')>0 or name=term||'_생것') then 0
           when search_name=term then 1 when search_alias=term then 2
           when starts_with(search_name,term) then 3 else 4 end as priority,
      case when search_name=term and (groups & 4)=0 and manufacturer is null and unit='g' then 0 else 1 end as weighed,
      case when term<>'' then length(search_name) end as len
    from public.mfds_food_catalog
    where length(term)<=80 and (term='' or strpos(search_name,term)>0 or strpos(search_alias,term)>0)
      and (group_mask=0 or (groups & group_mask)<>0)
      and (store_mask=0 or (stores & store_mask)<>0)
    order by priority, weighed, len, rid
    limit 31 offset greatest(page_offset,0)
  )
  select to_jsonb(f), p.n from page p join public.mfds_food_catalog f using (rid)
    order by p.priority, p.weighed, p.len, p.rid
$$;
revoke all on function public.search_mfds(text,int,int,int) from public;
grant execute on function public.search_mfds(text,int,int,int) to anon, authenticated;
