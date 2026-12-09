-- Gold Step 4 reconciliation (error): every mart total equals its fact AND the raw figure.
-- Expected values: gold_plan.md Step 3 / Step 4, assumptions_log.md (A-DQ08, A-BR2-01, A-DQ20).
-- mart_sales_vs_target holds the actuals once per scenario, so each scenario is checked on its own.
-- Returns one row per check that is off (0 rows = pass).

with sm  as (select * from {{ ref('mart_sales_monthly') }}),
     st  as (select * from {{ ref('mart_sales_vs_target') }}),
     dp  as (select * from {{ ref('mart_distributor_performance') }}),
     fs  as (select * from {{ ref('fact_sales') }}),
     ft  as (select * from {{ ref('fact_targets') }}),
     fd  as (select * from {{ ref('fact_distributor_orders') }}),

checks as (

    -- BR1 -------------------------------------------------------------------------------
    select 'BR1 net revenue' as check_name,
           (select sum(net_revenue) from sm)::numeric      as mart_value,
           (select sum(net_amount)  from fs)::numeric      as fact_value,
           158957563200::numeric                           as expected_value
    union all
    select 'BR1 margin',
           (select sum(margin_amount) from sm), (select sum(margin_amount) from fs),
           (select sum(margin_amount) from fs)                         -- recorded, no raw figure
    union all
    select 'BR1 order lines',
           (select sum(order_lines) from sm), (select count(*) from fs), 119101
    union all
    select 'BR1 post-resign net',
           (select sum(post_resign_net_revenue) from sm),
           (select sum(net_amount) from fs where is_post_resign_sale), 736436300

    -- BR2, per scenario -------------------------------------------------------------------
    union all
    select 'BR2 ' || sc || ' actual + post-resign = sales net',
           (select sum(total_net_revenue) from st where plan_scenario = sc),
           (select sum(net_amount) from fs), 158957563200
    from (values ('v1'), ('latest')) as s(sc)
    union all
    select 'BR2 ' || sc || ' post-resign revenue',
           (select sum(post_resign_revenue) from st where plan_scenario = sc),
           (select sum(net_amount) from fs where is_post_resign_sale), 736436300
    from (values ('v1'), ('latest')) as s(sc)
    union all
    select 'BR2 ' || sc || ' actual quantity incl. post-resign',
           (select sum(actual_quantity + post_resign_quantity) from st where plan_scenario = sc),
           (select sum(quantity) from fs),
           (select sum(quantity) from fs)
    from (values ('v1'), ('latest')) as s(sc)
    union all
    select 'BR2 ' || sc || ' actual new customers',
           (select sum(actual_new_customers) from st where plan_scenario = sc), 82, 82
    from (values ('v1'), ('latest')) as s(sc)
    union all
    select 'BR2 target latest',
           (select sum(target_revenue) from st where plan_scenario = 'latest'),
           (select sum(target_revenue) from ft where is_latest), 279996800000
    union all
    select 'BR2 target v1',
           (select sum(target_revenue) from st where plan_scenario = 'v1'),
           (select sum(target_revenue) from ft where plan_version = 'v1'), 279998400000
    union all
    select 'BR2 target quantity latest',
           (select sum(target_quantity) from st where plan_scenario = 'latest'),
           (select sum(target_quantity) from ft where is_latest),
           (select sum(target_quantity) from ft where is_latest)

    -- BR3 -------------------------------------------------------------------------------
    union all
    select 'BR3 order lines',
           (select sum(order_lines) from dp), (select count(*) from fd), 35945
    union all
    select 'BR3 cancelled lines',
           (select sum(cancelled_lines) from dp), (select count(*) from fd where is_cancelled), 1740
    union all
    select 'BR3 gross amount',
           (select sum(gross_amount) from dp), (select sum(gross_amount) from fd), 176020881530
    union all
    select 'BR3 delivered amount',
           (select sum(delivered_amount) from dp), (select sum(delivered_amount) from fd), 149284908690
    -- A-DQ20 company KPIs, excluding Cancelled (gold_decisions_check.sql query 2: 84.82 / 40.64)
    union all
    select 'BR3 fill rate % excl. cancelled',
           (select round(100.0 * sum(qty_delivered) / nullif(sum(qty_ordered), 0), 2) from dp),
           (select round(100.0 * sum(qty_delivered) / nullif(sum(qty_ordered), 0), 2) from fd where not is_cancelled),
           84.82
    union all
    select 'BR3 on-time % excl. cancelled',
           (select round(100.0 * sum(on_time_lines) / nullif(sum(service_lines), 0), 2) from dp),
           (select round(100.0 * count(*) filter (where is_on_time) / nullif(count(*), 0), 2) from fd where not is_cancelled),
           40.64
    union all
    select 'BR3 grid rows = 138 distributors x months',
           (select count(*) from dp)::numeric,
           (select 138 * count(distinct month_start) from dp)::numeric,
           (select count(distinct distributor_sk) * count(distinct month_start) from dp)::numeric
)

select *
from checks
where mart_value is distinct from fact_value
   or mart_value is distinct from expected_value