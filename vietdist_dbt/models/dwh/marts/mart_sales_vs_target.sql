-- BR2 Sales vs target (Power BI page 2).
-- Grain: plan_scenario x month x employee.
--   plan_scenario 'v1'     = the original full-year plan (fact_targets plan_version = 'v1', 1,332 rows)
--   plan_scenario 'latest' = the plan of record per month (is_latest: v1 for Jan-Jun, v2 for Jul-Dec,
--                            1,284 rows, A-DQ18); source_plan_version says which version it is.
-- The actuals are the same in both scenarios; only the target changes. Filter on ONE scenario
-- before summing, otherwise actuals are counted twice.
--
-- Actuals (from fact_sales):
--   - credited to the selling rep; region / team = the rep's SCD2 row on the order date (DQ11).
--     A rep has one region per month (transfers start on the 1st); the unique test on the grain
--     fails if that ever changes.
--   - actual_revenue / actual_quantity exclude the 547 post-resign lines; they are shown as
--     post_resign_revenue / post_resign_quantity and never count toward achievement (A-BR2-02).
--   - actual_new_customers = customers whose join_date falls in the month, credited to the rep of
--     the customer's first order (82 in 2024, A-BR2-01). A new customer with no order is shown on
--     the unknown employee ('UNKNOWN'), so the total still adds up to 82.
-- Targets with no actuals and actuals with no target both get a row (full outer join). No target ->
-- target and achievement NULL, never 0 % (A-BR2-03; the 3 Area Managers have neither, so no rows).
-- No new-customer achievement %: the target is not plausible (DQ21, A-BR2-01).

with targets as (

    select
        'v1'::text                  as plan_scenario,
        t.employee_id,
        t.target_month              as month_start,
        t.plan_version              as source_plan_version,
        e.region,
        e.region_en,
        e.team,
        t.target_revenue,
        t.target_quantity,
        t.target_new_customers
    from {{ ref('fact_targets') }} as t
    inner join {{ ref('dim_employees') }} as e
        on e.employee_sk = t.employee_sk
    where t.plan_version = 'v1'

    union all

    select
        'latest'::text              as plan_scenario,
        t.employee_id,
        t.target_month              as month_start,
        t.plan_version              as source_plan_version,
        e.region,
        e.region_en,
        e.team,
        t.target_revenue,
        t.target_quantity,
        t.target_new_customers
    from {{ ref('fact_targets') }} as t
    inner join {{ ref('dim_employees') }} as e
        on e.employee_sk = t.employee_sk
    where t.is_latest

),

sales_actuals as (

    select
        f.employee_id,
        date_trunc('month', f.order_date)::date                                 as month_start,
        e.region,
        e.region_en,
        e.team,
        coalesce(sum(f.net_amount) filter (where not f.is_post_resign_sale), 0) as actual_revenue,
        coalesce(sum(f.quantity)   filter (where not f.is_post_resign_sale), 0) as actual_quantity,
        count(*)                   filter (where not f.is_post_resign_sale)     as actual_order_lines,
        coalesce(sum(f.net_amount) filter (where f.is_post_resign_sale), 0)     as post_resign_revenue,
        coalesce(sum(f.quantity)   filter (where f.is_post_resign_sale), 0)     as post_resign_quantity,
        count(*)                   filter (where f.is_post_resign_sale)         as post_resign_lines
    from {{ ref('fact_sales') }} as f
    inner join {{ ref('dim_employees') }} as e
        on e.employee_sk = f.employee_sk
    group by 1, 2, 3, 4, 5

),

-- A-BR2-01: new customer = join_date in the month; only months covered by dim_date (2024)
first_orders as (

    select
        customer_id,
        employee_sk,
        employee_id,
        row_number() over (partition by customer_id order by order_date, order_id) as rn
    from {{ ref('fact_sales') }}

),

new_customers as (

    select
        coalesce(fo.employee_id, 'UNKNOWN')         as employee_id,
        d.month_start,
        coalesce(e.region, 'Unknown')               as region,
        coalesce(e.region_en, 'Unknown')            as region_en,
        coalesce(e.team, 'Unknown')                 as team,
        count(*)                                    as actual_new_customers
    from {{ ref('dim_customers') }} as c
    inner join {{ ref('dim_date') }} as d
        on d.date_day = c.join_date
    left join first_orders as fo
        on  fo.customer_id = c.customer_id
        and fo.rn = 1
    -- region of the rep in the JOIN month (the row the customer is counted on)
    left join {{ ref('dim_employees') }} as e
        on  e.employee_id = fo.employee_id
        and d.month_start between e.valid_from and e.valid_to
    where c.customer_sk <> '-1'
    group by 1, 2, 3, 4, 5

),

-- one row per rep x month that has a sale or a new customer (scenario-independent)
actuals as (

    select
        coalesce(s.employee_id, n.employee_id)      as employee_id,
        coalesce(s.month_start, n.month_start)      as month_start,
        coalesce(s.region, n.region)                as region,
        coalesce(s.region_en, n.region_en)          as region_en,
        coalesce(s.team, n.team)                    as team,
        coalesce(s.actual_revenue, 0)               as actual_revenue,
        coalesce(s.actual_quantity, 0)              as actual_quantity,
        coalesce(s.actual_order_lines, 0)           as actual_order_lines,
        coalesce(s.post_resign_revenue, 0)          as post_resign_revenue,
        coalesce(s.post_resign_quantity, 0)         as post_resign_quantity,
        coalesce(s.post_resign_lines, 0)            as post_resign_lines,
        coalesce(n.actual_new_customers, 0)         as actual_new_customers
    from sales_actuals as s
    full outer join new_customers as n
        on  n.employee_id = s.employee_id
        and n.month_start = s.month_start
        and n.region      = s.region
        and n.team        = s.team

),

scenarios as (

    select 'v1'::text as plan_scenario
    union all
    select 'latest'::text

),

actuals_by_scenario as (

    select sc.plan_scenario, a.*
    from scenarios as sc
    cross join actuals as a

),

combined as (

    select
        coalesce(t.plan_scenario, a.plan_scenario)  as plan_scenario,
        coalesce(t.employee_id, a.employee_id)      as employee_id,
        coalesce(t.month_start, a.month_start)      as month_start,
        coalesce(a.region, t.region)                as region,
        coalesce(a.region_en, t.region_en)          as region_en,
        coalesce(a.team, t.team)                    as team,
        t.source_plan_version,
        t.target_revenue,
        t.target_quantity,
        t.target_new_customers,
        coalesce(a.actual_revenue, 0)               as actual_revenue,
        coalesce(a.actual_quantity, 0)              as actual_quantity,
        coalesce(a.actual_order_lines, 0)           as actual_order_lines,
        coalesce(a.post_resign_revenue, 0)          as post_resign_revenue,
        coalesce(a.post_resign_quantity, 0)         as post_resign_quantity,
        coalesce(a.post_resign_lines, 0)            as post_resign_lines,
        coalesce(a.actual_new_customers, 0)         as actual_new_customers
    from targets as t
    full outer join actuals_by_scenario as a
        on  a.plan_scenario = t.plan_scenario
        and a.employee_id   = t.employee_id
        and a.month_start   = t.month_start
        and a.region        = t.region
        and a.team          = t.team

),

-- v1 target of the same rep x month, put on every row for the v1-vs-latest comparison
v1 as (

    select employee_id, month_start, target_revenue, target_quantity
    from targets
    where plan_scenario = 'v1'

),

employees as (

    select employee_id, full_name, position, resign_date
    from {{ ref('dim_employees') }}
    where is_current

),

final as (

    select
        -- grain
        {{ dbt_utils.generate_surrogate_key(['c.plan_scenario', 'c.month_start', 'c.employee_id']) }} as sales_vs_target_sk,
        c.plan_scenario,
        c.month_start,
        to_char(c.month_start, 'YYYYMMDD')::int                                         as month_key,
        extract(year  from c.month_start)::int                                          as year_num,
        extract(month from c.month_start)::int                                          as month_num,
        c.employee_id,
        coalesce(emp.full_name, 'UNKNOWN')                                              as full_name,
        coalesce(emp.position, 'Unknown')                                               as position,
        c.region,
        c.region_en,
        c.team,
        c.source_plan_version,

        -- targets (NULL = no target for this rep x month in this scenario)
        c.target_revenue,
        c.target_quantity,
        c.target_new_customers,

        -- actuals (post-resign sales excluded, A-BR2-02)
        c.actual_revenue,
        c.actual_quantity,
        c.actual_order_lines,
        c.actual_new_customers,

        -- post-resign sales, shown separately and not credited
        c.post_resign_revenue,
        c.post_resign_quantity,
        c.post_resign_lines,
        c.actual_revenue + c.post_resign_revenue                                        as total_net_revenue,
        coalesce(c.month_start > emp.resign_date, false)                                as is_after_resign_month,

        -- achievement (row level; Power BI recomputes from the sums). NULL when no target.
        round(100.0 * c.actual_revenue  / nullif(c.target_revenue, 0), 2)               as revenue_achievement_pct,
        round(100.0 * c.actual_quantity / nullif(c.target_quantity, 0), 2)              as quantity_achievement_pct,
        c.actual_revenue  - c.target_revenue                                            as revenue_gap,
        c.actual_quantity - c.target_quantity                                           as quantity_gap,

        -- v1 vs this scenario (0 on v1 rows; on latest rows = effect of the H2 re-plan)
        v1.target_revenue                                                               as target_revenue_v1,
        v1.target_quantity                                                              as target_quantity_v1,
        c.target_revenue  - v1.target_revenue                                           as target_revenue_delta_vs_v1,
        c.target_quantity - v1.target_quantity                                          as target_quantity_delta_vs_v1,
        round(100.0 * c.actual_revenue / nullif(v1.target_revenue, 0), 2)               as revenue_achievement_pct_v1,
        round(100.0 * c.actual_revenue / nullif(c.target_revenue, 0), 2)
          - round(100.0 * c.actual_revenue / nullif(v1.target_revenue, 0), 2)           as revenue_achievement_delta_pp_vs_v1

    from combined as c
    left join v1
        on  v1.employee_id = c.employee_id
        and v1.month_start = c.month_start
    left join employees as emp
        on emp.employee_id = c.employee_id

)

select * from final