-- BR3 Distributor service (Power BI page 3).
-- Grain: month x distributor. Month = the month of order_date (a December order delivered in
-- January 2025 stays in December, DQ19).
-- Dense grid: every distributor (138, the 13 inactive ones included) x every month of the order
-- period, so inactive distributors and months without orders are visible (0 lines, NULL rates).
-- KPIs follow A-DQ20:
--   fill rate  = sum(qty_delivered) / sum(qty_ordered) on lines that are NOT Cancelled
--   on-time %  = on-time lines / non-cancelled lines; on-time = actual <= expected (recomputed)
--   delay days = actual_delivery_date - expected_delivery_date on non-cancelled lines
--                (negative = early); avg_delay_days is signed, avg_days_late covers late lines only
--   cancelled lines are their own measure and never enter the rates.
-- Every rate is a ratio of sums; the numerators and denominators are stored so Power BI can
-- recompute the rate at any level (never average the row-level %).
-- is_inactive = dim_distributors.is_inactive (status 'Inactive', A-BR3-01). last_order_date and
-- months_since_last_order (counted to the last month of the
-- order period) let the page show an N-month view without a second rule.

with orders as (

    select * from {{ ref('fact_distributor_orders') }}

),

distributors as (

    select *
    from {{ ref('dim_distributors') }}
    where distributor_sk <> '-1'

),

months as (

    select distinct d.month_start
    from {{ ref('dim_date') }} as d
    where d.date_day between (select min(date_trunc('month', order_date))::date from orders)
                         and (select max(order_date) from orders)

),

monthly as (

    select
        distributor_sk,
        date_trunc('month', order_date)::date                                       as month_start,
        count(*)                                                                    as order_lines,
        count(distinct order_id)                                                    as orders,
        count(*) filter (where is_cancelled)                                        as cancelled_lines,
        count(*) filter (where not is_cancelled)                                    as service_lines,
        count(*) filter (where not is_cancelled and delivery_status = 'Partial')    as partial_lines,

        -- fill rate inputs (non-cancelled)
        coalesce(sum(qty_ordered)   filter (where not is_cancelled), 0)             as qty_ordered,
        coalesce(sum(qty_delivered) filter (where not is_cancelled), 0)             as qty_delivered,

        -- on-time / delay inputs (non-cancelled)
        count(*) filter (where not is_cancelled and is_on_time)                     as on_time_lines,
        count(*) filter (where not is_cancelled and delay_days > 0)                 as late_lines,
        coalesce(sum(delay_days) filter (where not is_cancelled), 0)                as delay_days_sum,
        coalesce(sum(delay_days) filter (where not is_cancelled and delay_days > 0), 0) as late_days_sum,
        max(delay_days) filter (where not is_cancelled)                             as max_delay_days,

        -- DQ20: stored flag kept for transparency
        count(*) filter (where not is_cancelled and source_ontime_flag)             as source_on_time_lines,

        -- amounts (all lines, so they reconcile to fact_distributor_orders)
        sum(gross_amount)                                                           as gross_amount,
        sum(delivered_amount)                                                       as delivered_amount,
        coalesce(sum(gross_amount) filter (where is_cancelled), 0)                  as cancelled_gross_amount,
        sum(qty_ordered)                                                            as qty_ordered_all_lines
    from orders
    group by 1, 2

),

last_orders as (

    select distributor_sk, max(order_date) as last_order_date
    from orders
    group by 1

),

grid as (

    select
        m.month_start,
        d.distributor_sk,
        coalesce(s.order_lines, 0)              as order_lines,
        coalesce(s.orders, 0)                   as orders,
        coalesce(s.cancelled_lines, 0)          as cancelled_lines,
        coalesce(s.service_lines, 0)            as service_lines,
        coalesce(s.partial_lines, 0)            as partial_lines,
        coalesce(s.qty_ordered, 0)              as qty_ordered,
        coalesce(s.qty_delivered, 0)            as qty_delivered,
        coalesce(s.on_time_lines, 0)            as on_time_lines,
        coalesce(s.late_lines, 0)               as late_lines,
        coalesce(s.delay_days_sum, 0)           as delay_days_sum,
        coalesce(s.late_days_sum, 0)            as late_days_sum,
        s.max_delay_days,
        coalesce(s.source_on_time_lines, 0)     as source_on_time_lines,
        coalesce(s.gross_amount, 0)             as gross_amount,
        coalesce(s.delivered_amount, 0)         as delivered_amount,
        coalesce(s.cancelled_gross_amount, 0)   as cancelled_gross_amount,
        coalesce(s.qty_ordered_all_lines, 0)    as qty_ordered_all_lines
    from months as m
    cross join distributors as d
    left join monthly as s
        on  s.distributor_sk = d.distributor_sk
        and s.month_start    = m.month_start

),

final as (

    select
        -- grain
        {{ dbt_utils.generate_surrogate_key(['g.month_start', 'g.distributor_sk']) }}   as distributor_monthly_sk,
        g.month_start,
        to_char(g.month_start, 'YYYYMMDD')::int                                     as month_key,
        extract(year  from g.month_start)::int                                      as year_num,
        extract(month from g.month_start)::int                                      as month_num,
        g.distributor_sk,
        d.distributor_id,
        d.distributor_name,
        d.tier,
        d.tier_en,
        d.channel,
        d.province,
        d.region,
        d.region_en,
        d.status,
        d.is_inactive,
        d.supervisor_employee_id,
        lo.last_order_date,
        -- whole months from the last order month to the last month of the order period
        -- (0 = ordered in the last month; NULL = never ordered)
        (  (extract(year  from pe.period_end_month) - extract(year  from lo.last_order_date)) * 12
         + (extract(month from pe.period_end_month) - extract(month from lo.last_order_date)))::int
                                                                                    as months_since_last_order,

        -- additive measures
        g.order_lines,
        g.orders,
        g.cancelled_lines,
        g.service_lines,
        g.partial_lines,
        g.qty_ordered,
        g.qty_delivered,
        g.on_time_lines,
        g.late_lines,
        g.delay_days_sum,
        g.late_days_sum,
        g.source_on_time_lines,
        g.gross_amount,
        g.delivered_amount,
        g.cancelled_gross_amount,
        g.qty_ordered_all_lines,
        g.max_delay_days,

        -- KPIs at row level (A-DQ20); NULL when there is no non-cancelled line
        round(100.0 * g.qty_delivered / nullif(g.qty_ordered, 0), 2)                as fill_rate_pct,
        round(100.0 * g.on_time_lines / nullif(g.service_lines, 0), 2)              as on_time_pct,
        round(g.delay_days_sum::numeric / nullif(g.service_lines, 0), 2)            as avg_delay_days,
        round(g.late_days_sum::numeric  / nullif(g.late_lines, 0), 2)               as avg_days_late,
        round(100.0 * g.cancelled_lines / nullif(g.order_lines, 0), 2)              as cancelled_line_pct,
        g.order_lines > 0                                                           as has_orders

    from grid as g
    inner join distributors as d
        on d.distributor_sk = g.distributor_sk
    left join last_orders as lo
        on lo.distributor_sk = g.distributor_sk
    cross join (select max(month_start) as period_end_month from months) as pe

)

select * from final