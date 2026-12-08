-- Gold reconciliation (error): every fact amount equals staging AND the raw figure to the VND.
-- Expected values: gold_plan.md Step 3 (from the profiling queries on raw batch cdaee7385083).
-- Returns one row per measure that is off (0 rows = pass).
with checks as (

    select 'sales net'             as measure,
           (select sum(net_amount)       from {{ ref('fact_sales') }})                           as fact_amount,
           (select sum(net_amount)       from {{ ref('stg_sales_transactions') }})               as staging_amount,
           158957563200::numeric                                                                 as expected_amount

    union all
    select 'distributor gross',
           (select sum(gross_amount)     from {{ ref('fact_distributor_orders') }}),
           (select sum(gross_amount)     from {{ ref('stg_distributor_orders') }}),
           176020881530::numeric

    union all
    select 'distributor delivered',
           (select sum(delivered_amount) from {{ ref('fact_distributor_orders') }}),
           (select sum(delivered_amount) from {{ ref('stg_distributor_orders') }}),
           149284908690::numeric

    union all
    select 'returns',
           (select sum(return_amount)    from {{ ref('fact_returns') }}),
           (select sum(return_amount)    from {{ ref('stg_returns') }}),
           1308971000::numeric

    union all
    select 'targets v1',
           (select sum(target_revenue)   from {{ ref('fact_targets') }} where plan_version = 'v1'),
           (select sum(target_revenue)   from {{ ref('stg_sales_targets') }} where plan_version = 'v1'),
           279998400000::numeric

    union all
    select 'targets v2',
           (select sum(target_revenue)   from {{ ref('fact_targets') }} where plan_version = 'v2'),
           (select sum(target_revenue)   from {{ ref('stg_sales_targets') }} where plan_version = 'v2'),
           139998000000::numeric

    union all
    select 'targets latest',
           (select sum(target_revenue)   from {{ ref('fact_targets') }} where is_latest),
           (select sum(target_revenue)   from {{ ref('stg_sales_targets_versioned') }} where is_latest),
           279996800000::numeric

)

select *
from checks
where fact_amount    is distinct from expected_amount
   or staging_amount is distinct from expected_amount
