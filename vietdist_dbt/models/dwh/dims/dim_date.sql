-- Grain: one row per calendar day.
-- Range comes from vars (DQ19: delivery dates reach 2025-01-02).

with days as (

    select generate_series(
        '{{ var("dim_date_start") }}'::date,
        '{{ var("dim_date_end") }}'::date,
        interval '1 day'
    )::date as date_day

)

select
    to_char(date_day, 'YYYYMMDD')::int          as date_key,
    date_day,
    extract(isodow  from date_day)::int         as day_of_week,     -- 1 = Mon … 7 = Sun
    to_char(date_day, 'FMDay')                  as day_name,
    extract(day     from date_day)::int         as day_of_month,
    extract(isoyear from date_day)::int         as iso_year,
    extract(week    from date_day)::int         as iso_week,
    extract(month   from date_day)::int         as month_num,
    to_char(date_day, 'FMMonth')                as month_name,
    date_trunc('month', date_day)::date         as month_start,
    extract(quarter from date_day)::int         as quarter_num,
    extract(year    from date_day)::int         as year_num,
    extract(isodow  from date_day) in (6, 7)    as is_weekend
from days