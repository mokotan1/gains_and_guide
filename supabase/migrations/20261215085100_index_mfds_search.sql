-- Only the public list of names is needed for ranking. Refresh when the snapshot changes.
create schema if not exists mfds_read;
grant usage on schema mfds_read to anon, authenticated;
create materialized view mfds_read.names as
  select rid, groups, stores, search_name, search_alias,
    case when (groups & 1)<>0 then name end as name,
    (manufacturer is null and unit='g') as plain_weight
  from public.mfds_food_catalog order by rid;
create unique index mfds_names_id on mfds_read.names(rid);
create materialized view mfds_read.counts as
  select groups, stores, count(*) as n from mfds_read.names group by groups,stores;
grant select on mfds_read.names,mfds_read.counts to anon,authenticated;

-- Korean substring searches are often shorter than three characters.
create function mfds_read.grams(key text, alias_name text)
returns text[] language sql immutable parallel safe set search_path = ''
as $$
  select array(
    select substr(t,i,w)
    from (values (key),(alias_name)) s(t)
    cross join lateral generate_series(1,length(t)) g(i)
    cross join (values (1),(2)) sizes(w)
  )
$$;
revoke all on function mfds_read.grams(text,text) from public;
grant execute on function mfds_read.grams(text,text) to anon, authenticated;
create index mfds_names_grams on mfds_read.names using gin(mfds_read.grams(search_name,search_alias));
analyze mfds_read.names;

create or replace function public.search_mfds(term text, group_mask int default 0,
  store_mask int default 0, page_offset int default 0)
returns table (item jsonb, total bigint)
language plpgsql stable security invoker set search_path = ''
as $$
begin
  if term='' then
    return query
      select (select to_jsonb(f) from public.mfds_food_catalog f where f.rid=k.rid),
        case when page_offset=0 then (
          select sum(c.n)::bigint from mfds_read.counts c
          where (group_mask=0 or (c.groups & group_mask)<>0)
            and (store_mask=0 or (c.stores & store_mask)<>0)
        ) end
      from mfds_read.names k
      where (group_mask=0 or (k.groups & group_mask)<>0)
        and (store_mask=0 or (k.stores & store_mask)<>0)
      order by k.rid limit 31 offset greatest(page_offset,0);
    return;
  end if;
  return query
  with page as materialized (
    select rid, case when page_offset=0 then count(*) over () end as n,
      case when term='' then 0
           when (groups & 1)<>0 and (groups & 4)=0 and
             (search_name=term or search_alias=term or strpos(name,'_'||term||'_생것')>0 or name=term||'_생것') then 0
           when search_name=term then 1 when search_alias=term then 2
           when starts_with(search_name,term) then 3 else 4 end as priority,
      case when search_name=term and (groups & 4)=0 and plain_weight then 0 else 1 end as weighed,
      case when term<>'' then length(search_name) end as len
    from mfds_read.names
    where length(term)<=80 and mfds_read.grams(search_name,search_alias) @> array[left(term,2)] and (strpos(search_name,term)>0 or strpos(search_alias,term)>0)
      and (group_mask=0 or (groups & group_mask)<>0)
      and (store_mask=0 or (stores & store_mask)<>0)
    order by priority, weighed, len, rid
    limit 31 offset greatest(page_offset,0)
  )
  select (select to_jsonb(f) from public.mfds_food_catalog f where f.rid=p.rid), p.n from page p
    order by p.priority, p.weighed, p.len, p.rid;
end
$$;
