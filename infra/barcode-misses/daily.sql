-- The most recent complete calendar day in Seoul, with 30-day context.
with bounds as (
  select (statement_timestamp() at time zone 'Asia/Seoul')::date as today
), per_code as (
  select gtin14, sum(miss_count) filter (where local_date=today-1) as misses,
    coalesce(sum(miss_count) filter (where local_date=today-1 and platform='app'),0) as app,
    coalesce(sum(miss_count) filter (where local_date=today-1 and platform='web'),0) as web,
    coalesce(sum(miss_count) filter (where local_date=today-1 and input_method='scan'),0) as scan,
    coalesce(sum(miss_count) filter (where local_date=today-1 and input_method='manual'),0) as manual,
    sum(miss_count) as misses_30d, today-1 as report_date
  from barcode_misses.daily_report cross join bounds
  where local_date >= today-30 and local_date < today
  group by gtin14, today
)
select *, sum(misses) over () as total_misses, count(*) over () as distinct_codes,
  sum(app) over () as total_app, sum(web) over () as total_web,
  sum(scan) over () as total_scan, sum(manual) over () as total_manual
from per_code where misses > 0
order by misses desc, misses_30d desc, gtin14
limit 10;
