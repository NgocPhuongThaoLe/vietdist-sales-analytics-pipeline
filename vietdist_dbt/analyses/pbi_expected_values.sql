-- Power BI expected values: the number every card and total on the 3 report pages must show,
-- for the full year and for one sample month, in ONE result set. The report is checked against it
-- number by number before the v1.0.0 release (README section VI.B).
--
-- Run (from vietdist_dbt/, after `. ..\scripts\load_env.ps1`). Runs as powerbi_reader, so it also
-- proves the read-only login can read everything the report needs:
--   dbt compile -s pbi_expected_values
--   Get-Content target\compiled\vietdist_dbt\analyses\pbi_expected_values.sql |
--     docker compose -f ..\docker-compose.yml exec -T postgres sh -c 'PGPASSWORD=$POWERBI_PASSWORD psql -X -P pager=off -h 127.0.0.1 -U powerbi_reader -d $POSTGRES_DB'
--
-- Rules (README section VI.A, docs/quality/assumptions_log.md A-PBI-01 to A-PBI-04):
--   - every rate is a ratio of sums, recomputed here from the additive mart columns, never an
--     average of a row-level *_pct column (the same way the DAX measures compute it);
--   - BR2 is filtered on ONE plan scenario before summing (actuals are in both scenarios);
--     the default scenario is 'latest' (A-PBI-01);
--   - BR3 cards use active distributors only (A-PBI-03). The 13 inactive ones have no order lines,
--     so the filter changes no rate or count; it only keeps them out of the tables and the scatter;
--   - MoM % is the change of the LAST month in the selected period against the month before it
--     (full year -> December vs November).
-- Change the sample month in `params` to check another month.
--
-- Columns: check_id | page | visual | measure | period | scenario | value | unit | display | rule

with params as (

    select date '2024-07-01' as sample_month   -- first month of the v2 re-plan and of the DQ11 transfers

),

-- the two periods every card is checked for: the full year of the sales data and the sample month
periods as (

    select
        'Full year ' || extract(year from min(month_start))::int   as period,
        true                                                        as is_full_year,
        min(month_start)                                            as month_from,
        max(month_start)                                            as month_to
    from {{ ref('mart_sales_monthly') }}

    union all

    select
        to_char(sample_month, 'YYYY-MM'),
        false,
        sample_month,
        sample_month
    from params

),

-- ---------------------------------------------------------------- Page 1: Sales performance (BR1)
p1 as (

    select
        p.period,
        sum(s.net_revenue)                                                          as net_revenue,
        sum(s.margin_amount)                                                        as margin_amount,
        sum(s.order_lines)                                                          as order_lines,
        sum(s.net_revenue)            filter (where s.month_start = p.month_to)     as last_month_net_revenue,
        sum(s.prev_month_net_revenue) filter (where s.month_start = p.month_to)     as last_month_prev_net_revenue
    from periods as p
    inner join {{ ref('mart_sales_monthly') }} as s
        on s.month_start between p.month_from and p.month_to
    group by p.period

),

-- bar chart and matrix totals (full year only)
p1_by_dim as (

    select 'region' as dim, region_en as member, sum(net_revenue) as net_revenue
    from {{ ref('mart_sales_monthly') }}
    group by region_en

    union all

    select 'channel', channel, sum(net_revenue)
    from {{ ref('mart_sales_monthly') }}
    group by channel

    union all

    select 'category', category_en, sum(net_revenue)
    from {{ ref('mart_sales_monthly') }}
    group by category_en

),

-- ---------------------------------------------------------------- Page 2: Sales vs target (BR2)
p2 as (

    select
        p.period,
        t.plan_scenario,
        sum(t.target_revenue)           as target_revenue,
        sum(t.actual_revenue)           as actual_revenue,
        sum(t.post_resign_revenue)      as post_resign_revenue,
        sum(t.actual_new_customers)     as actual_new_customers,
        sum(t.target_new_customers)     as target_new_customers,
        -- NOT a page value: v1 target read from target_revenue_v1 on the scenario's own rows.
        -- On 'latest' rows it misses the v1 H2 targets of the 8 resigned reps (they have no
        -- latest row in H2, A-DQ18), so v1 achievement must be computed on the v1 scenario.
        sum(t.target_revenue_v1)        as target_revenue_v1_column
    from periods as p
    inner join {{ ref('mart_sales_vs_target') }} as t
        on t.month_start between p.month_from and p.month_to
    group by p.period, t.plan_scenario

),

p2_achievement as (

    select
        period,
        plan_scenario,
        round(100.0 * actual_revenue / nullif(target_revenue, 0), 2)   as achievement_pct
    from p2

),

-- rep table: achievement per rep, full year, default scenario, for the colour bands (A-PBI-02)
p2_reps as (

    select
        employee_id,
        100.0 * sum(actual_revenue) / nullif(sum(target_revenue), 0)   as achievement_pct
    from {{ ref('mart_sales_vs_target') }}
    where plan_scenario = 'latest'
      and employee_id <> 'UNKNOWN'
    group by employee_id
    having sum(target_revenue) > 0

),

p2_rep_stats as (

    select
        count(*)                                                            as reps,
        count(*) filter (where achievement_pct >= 100)                      as reps_green,
        count(*) filter (where achievement_pct >= 70 and achievement_pct < 100) as reps_amber,
        count(*) filter (where achievement_pct < 70)                        as reps_red,
        round(min(achievement_pct), 2)                                      as min_pct,
        round((percentile_cont(0.5) within group (order by achievement_pct))::numeric, 2) as median_pct,
        round(max(achievement_pct), 2)                                      as max_pct
    from p2_reps

),

-- ---------------------------------------------------------------- Page 3: Distributor service (BR3)
p3 as (

    select
        p.period,
        sum(d.qty_delivered)        as qty_delivered,
        sum(d.qty_ordered)          as qty_ordered,
        sum(d.on_time_lines)        as on_time_lines,
        sum(d.service_lines)        as service_lines,
        sum(d.delay_days_sum)       as delay_days_sum,
        sum(d.cancelled_lines)      as cancelled_lines
    from periods as p
    inner join {{ ref('mart_distributor_performance') }} as d
        on d.month_start between p.month_from and p.month_to
    where not d.is_inactive
    group by p.period

),

p3_distributors as (

    select
        count(distinct distributor_id) filter (where not is_inactive)   as active_distributors,
        count(distinct distributor_id) filter (where is_inactive)       as inactive_distributors
    from {{ ref('mart_distributor_performance') }}

),

-- worst fill rate, active distributors, full year (the table is sorted by on-time %, see p3_worst_on_time)
p3_worst as (

    select
        distributor_id,
        round(100.0 * sum(qty_delivered) / nullif(sum(qty_ordered), 0), 2) as fill_rate_pct
    from {{ ref('mart_distributor_performance') }}
    where not is_inactive
    group by distributor_id
    order by fill_rate_pct, distributor_id
    limit 1

),

-- first row of the distributor table: worst on-time %, active distributors, full year (A-PBI-06)
p3_worst_on_time as (

    select
        distributor_id,
        round(100.0 * sum(on_time_lines) / nullif(sum(service_lines), 0), 2) as on_time_pct
    from {{ ref('mart_distributor_performance') }}
    where not is_inactive
    group by distributor_id
    order by on_time_pct, distributor_id
    limit 1

),

-- ---------------------------------------------------------------- one row per check
checks as (

    -- Page 1 cards
    select 'P1-01' as check_id, 'Page 1 Sales' as page, 'Card' as visual, 'Net revenue' as measure,
           period, null::text as scenario, net_revenue as value, 'VND' as unit,
           'SUM(net_revenue)' as rule
    from p1
    union all
    select 'P1-02', 'Page 1 Sales', 'Card', 'Margin %', period, null,
           round(100.0 * margin_amount / nullif(net_revenue, 0), 2), '%',
           'SUM(margin_amount) / SUM(net_revenue)'
    from p1
    union all
    select 'P1-03', 'Page 1 Sales', 'Card', 'MoM % (last month of the period)', period, null,
           round(100.0 * (last_month_net_revenue - last_month_prev_net_revenue)
                       / nullif(last_month_prev_net_revenue, 0), 2), '%',
           'last month: SUM(net_revenue) / SUM(prev_month_net_revenue) - 1'
    from p1
    union all
    select 'P1-04', 'Page 1 Sales', 'Card', 'Order lines', period, null, order_lines, 'lines',
           'SUM(order_lines)'
    from p1
    union all
    select 'P1-05', 'Page 1 Sales', 'Bar / matrix total', 'Net revenue by ' || dim || ': ' || member,
           (select period from periods where is_full_year), null,
           net_revenue, 'VND', 'SUM(net_revenue) by ' || dim
    from p1_by_dim

    -- Page 2 cards (both scenarios; the page default is latest)
    union all
    select 'P2-01', 'Page 2 Target', 'Card', 'Target revenue', period, plan_scenario,
           target_revenue, 'VND', 'SUM(target_revenue), one scenario'
    from p2
    union all
    select 'P2-02', 'Page 2 Target', 'Card', 'Actual revenue (credited)', period, plan_scenario,
           actual_revenue, 'VND', 'SUM(actual_revenue): post-resign excluded (A-BR2-02)'
    from p2
    union all
    select 'P2-03', 'Page 2 Target', 'Card', 'Achievement %', p2.period, p2.plan_scenario,
           a.achievement_pct, '%', 'SUM(actual_revenue) / SUM(target_revenue), one scenario'
    from p2
    inner join p2_achievement as a
        on a.period = p2.period and a.plan_scenario = p2.plan_scenario
    union all
    select 'P2-04', 'Page 2 Target', 'Card', 'Revenue gap', period, plan_scenario,
           actual_revenue - target_revenue, 'VND', 'SUM(actual_revenue) - SUM(target_revenue)'
    from p2
    union all
    select 'P2-05', 'Page 2 Target', 'Card', 'Post-resign revenue (not credited)', period, plan_scenario,
           post_resign_revenue, 'VND', 'SUM(post_resign_revenue) (A-BR2-02)'
    from p2
    union all
    select 'P2-06', 'Page 2 Target', 'Table total', 'Achievement delta vs v1 (pp)', l.period, 'latest',
           l.achievement_pct - v.achievement_pct, 'pp', 'Achievement % latest - Achievement % v1'
    from p2_achievement as l
    inner join p2_achievement as v
        on v.period = l.period and v.plan_scenario = 'v1'
    where l.plan_scenario = 'latest'
    union all
    select 'P2-07', 'Page 2 Target', 'New customers', 'New customers, actual', period, plan_scenario,
           actual_new_customers, 'customers', 'SUM(actual_new_customers), by join_date; no % (A-BR2-01)'
    from p2
    union all
    select 'P2-08', 'Page 2 Target', 'New customers', 'New customers, target', period, plan_scenario,
           target_new_customers, 'customers', 'SUM(target_new_customers); no % (DQ21)'
    from p2
    union all
    select 'P2-09', 'Not on a page', 'Info', 'v1 target from target_revenue_v1 column', period, plan_scenario,
           target_revenue_v1_column, 'VND',
           'Do not use for v1 achievement: misses the 48 v1 H2 rows of resigned reps on latest'
    from p2
    union all
    select v.check_id, 'Page 2 Target', 'Rep table', v.measure,
           (select period from periods where is_full_year), 'latest',
           v.value, v.unit, v.rule
    from p2_rep_stats as s
    cross join lateral (values
        ('P2-10', 'Reps with a target'           , s.reps::numeric       , 'reps' , 'employee_id <> UNKNOWN, SUM(target_revenue) > 0'),
        ('P2-11', 'Reps green (>= 100 %)'        , s.reps_green::numeric , 'reps' , 'A-PBI-02 band'),
        ('P2-12', 'Reps amber (70 to < 100 %)'   , s.reps_amber::numeric , 'reps' , 'A-PBI-02 band'),
        ('P2-13', 'Reps red (< 70 %)'            , s.reps_red::numeric   , 'reps' , 'A-PBI-02 band'),
        ('P2-14', 'Rep achievement, min'         , s.min_pct             , '%'    , 'per rep, ratio of sums'),
        ('P2-15', 'Rep achievement, median'      , s.median_pct          , '%'    , 'per rep, ratio of sums'),
        ('P2-16', 'Rep achievement, max'         , s.max_pct             , '%'    , 'per rep, ratio of sums')
    ) as v (check_id, measure, value, unit, rule)

    -- Page 3 cards (active distributors, A-PBI-03)
        union all
    select 'P3-01', 'Page 3 Distributor', 'Card', 'Fill rate', period, null,
           round(100.0 * qty_delivered / nullif(qty_ordered, 0), 2), '%',
           'SUM(qty_delivered) / SUM(qty_ordered), cancelled excluded (A-DQ20)'
    from p3
    union all
    select 'P3-02', 'Page 3 Distributor', 'Card', 'On-time %', period, null,
           round(100.0 * on_time_lines / nullif(service_lines, 0), 2), '%',
           'SUM(on_time_lines) / SUM(service_lines) (A-DQ20)'
    from p3
    union all
    select 'P3-03', 'Page 3 Distributor', 'Card', 'Average delay days', period, null,
           round(delay_days_sum::numeric / nullif(service_lines, 0), 2), 'days',
           'SUM(delay_days_sum) / SUM(service_lines); negative = early'
    from p3
    union all
    select 'P3-04', 'Page 3 Distributor', 'Card', 'Cancelled lines', period, null,
           cancelled_lines, 'lines', 'SUM(cancelled_lines)'
    from p3
    union all
    select 'P3-05', 'Page 3 Distributor', 'Table / scatter', 'Active distributors', null, null,
           active_distributors, 'distributors', 'is_inactive = false (A-PBI-03)'
    from p3_distributors
    union all
    select 'P3-06', 'Page 3 Distributor', 'Inactive list', 'Inactive distributors', null, null,
           inactive_distributors, 'distributors', 'is_inactive = true (A-BR3-01)'
    from p3_distributors
    union all
    select 'P3-07', 'Page 3 Distributor', 'Table, sorted by fill rate', 'Worst fill rate: ' || distributor_id,
           (select period from periods where is_full_year), null,
           fill_rate_pct, '%', 'sorted by fill rate ascending'
    from p3_worst
    union all
    select 'P3-08', 'Page 3 Distributor', 'Table, first row', 'Worst on-time %: ' || distributor_id,
           (select period from periods where is_full_year), null,
           on_time_pct, '%', 'SUM(on_time_lines) / SUM(service_lines), sorted ascending (A-PBI-06)'
    from p3_worst_on_time

)

select
    check_id,
    page,
    visual,
    measure,
    period,
    scenario,
    value,
    unit,
    -- what the card shows: amounts in billions of VND (bn), rates with 2 decimals
    case
        when unit = 'VND'           then to_char(value / 1e9, 'FM999G990D00') || ' bn'
        when unit in ('%', 'pp')    then to_char(value, 'FM999G990D00') || ' ' || unit
        when unit = 'days'          then to_char(value, 'FM990D00') || ' days'
        else to_char(value, 'FM999G999G990')
    end                                         as display,
    rule
from checks
order by check_id, (period like 'Full year%') desc, period, scenario nulls first, measure