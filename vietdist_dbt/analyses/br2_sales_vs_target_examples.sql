-- BR2 example (one SELECT on mart_sales_vs_target): H2 achievement per rep against the original
-- plan (v1) and the plan of record (latest), with post-resign sales shown but not credited.
-- Answers: "Did each rep hit the revenue and quantity target? How did the H2 re-plan (v2) change
-- achievement compared with v1?" Each scenario is filtered on its own before summing (A-BR2-02).
-- Run: dbt compile -s br2_sales_vs_target_examples, then run the compiled SQL in psql.
-- Variant: group by region_en instead of employee for the regional view;
--          drop the month filter for the full year (latest = v1 for Jan-Jun).

select
    employee_id,
    full_name,
    region_en,
    sum(actual_revenue)          filter (where plan_scenario = 'latest')        as actual_revenue_vnd,
    sum(target_revenue)          filter (where plan_scenario = 'v1')            as target_v1_vnd,
    sum(target_revenue)          filter (where plan_scenario = 'latest')        as target_latest_vnd,
    round(100.0 * sum(actual_revenue) filter (where plan_scenario = 'v1')
                / nullif(sum(target_revenue) filter (where plan_scenario = 'v1'), 0), 2)         as achievement_v1_pct,
    round(100.0 * sum(actual_revenue) filter (where plan_scenario = 'latest')
                / nullif(sum(target_revenue) filter (where plan_scenario = 'latest'), 0), 2)     as achievement_latest_pct,
    round(100.0 * sum(actual_quantity) filter (where plan_scenario = 'latest')
                / nullif(sum(target_quantity) filter (where plan_scenario = 'latest'), 0), 2)    as quantity_achievement_latest_pct,
    sum(actual_new_customers)    filter (where plan_scenario = 'latest')        as new_customers,
    sum(target_new_customers)    filter (where plan_scenario = 'latest')        as new_customer_target,   -- no % (DQ21)
    sum(post_resign_revenue)     filter (where plan_scenario = 'latest')        as post_resign_revenue_vnd
from {{ ref('mart_sales_vs_target') }}
where month_num between 7 and 12
group by employee_id, full_name, region_en
order by achievement_latest_pct nulls last