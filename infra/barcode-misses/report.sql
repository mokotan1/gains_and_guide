-- Run via the owner's read-only reporting login. Aggregate 30 KST calendar days.
select gtin14, sum(miss_count) as misses,
       coalesce(sum(miss_count) filter (where platform='app'), 0) as app,
       coalesce(sum(miss_count) filter (where platform='web'), 0) as web,
       coalesce(sum(miss_count) filter (where input_method='scan'), 0) as scan,
       coalesce(sum(miss_count) filter (where input_method='manual'), 0) as manual,
       max(last_seen_date) as last_seen_date
from barcode_misses.daily_report
where local_date between (statement_timestamp() at time zone 'Asia/Seoul')::date - 29
                     and (statement_timestamp() at time zone 'Asia/Seoul')::date
group by gtin14
order by misses desc, last_seen_date desc, gtin14;
