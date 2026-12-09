-- BR3 example (one SELECT on mart_distributor_performance): full-year service per distributor,
-- worst fill rate first, with inactive distributors listed at the end.
-- Answers: "Which distributors get full and on-time deliveries? Where are fill rate and delays
-- worst? Which distributors are inactive?" Rates are ratios of sums, Cancelled lines excluded (A-DQ20).
-- Run: dbt compile -s br3_distributor_service_examples, then run the compiled SQL in psql.
-- Variant: add month_start to the select / group by for the monthly trend of one distributor.

select
    distributor_id,
    distributor_name,
    tier_en,
    region_en,
    is_inactive,
    max(last_order_date)                                                        as last_order_date,
    sum(order_lines)                                                            as order_lines,
    sum(cancelled_lines)                                                        as cancelled_lines,
    round(100.0 * sum(qty_delivered) / nullif(sum(qty_ordered), 0), 2)          as fill_rate_pct,
    round(100.0 * sum(on_time_lines) / nullif(sum(service_lines), 0), 2)        as on_time_pct,
    round(sum(delay_days_sum)::numeric / nullif(sum(service_lines), 0), 2)      as avg_delay_days,
    round(sum(late_days_sum)::numeric  / nullif(sum(late_lines), 0), 2)         as avg_days_late
from {{ ref('mart_distributor_performance') }}
group by distributor_id, distributor_name, tier_en, region_en, is_inactive
order by is_inactive, fill_rate_pct nulls last, on_time_pct