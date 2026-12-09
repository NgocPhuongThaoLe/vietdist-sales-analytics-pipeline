-- BR1 Sales performance (Power BI page 1).
-- Grain: month x region x channel x product (category comes with the product).
--   region  = the selling rep's region on the order date (SCD2 dim_employees, DQ11, A-BR1-01),
--             the same region as mart_sales_vs_target, so both pages show the same regional totals.
--   channel = the order's channel (order-level, DQ15).
-- Dense grid (A-BR1-01): every region x channel x product that sold in the year gets a row for
-- EVERY month of the sales period, with 0 when it did not sell that month. This makes
-- prev_month_net_revenue complete, so MoM % stays correct after Power BI sums the rows:
--   MoM % at any level = sum(net_revenue) / sum(prev_month_net_revenue) - 1.
-- Net revenue = fact_sales.net_amount (after discount, before returns; returns are BR4).
-- All 119,101 lines are included, the 547 post-resign lines too (A-BR2-02: they stay in totals).

with sales as (

    select
        f.order_date,
        f.channel,
        f.product_sk,
        e.region,
        e.region_en,
        f.quantity,
        f.gross_amount,
        f.discount_amount,
        f.net_amount,
        f.cost_amount,
        f.margin_amount,
        f.is_post_resign_sale
    from {{ ref('fact_sales') }} as f
    inner join {{ ref('dim_employees') }} as e
        on e.employee_sk = f.employee_sk

),

-- every month of the sales period (from dim_date, so no month is skipped)
months as (

    select distinct d.month_start
    from {{ ref('dim_date') }} as d
    where d.date_day between (select min(date_trunc('month', order_date))::date from sales)
                         and (select max(order_date) from sales)

),

monthly as (

    select
        date_trunc('month', order_date)::date       as month_start,
        region,
        region_en,
        channel,
        product_sk,
        count(*)                                    as order_lines,
        sum(quantity)                               as quantity,
        sum(gross_amount)                           as gross_amount,
        sum(discount_amount)                        as discount_amount,
        sum(net_amount)                             as net_revenue,
        sum(cost_amount)                            as cost_amount,
        sum(margin_amount)                          as margin_amount,
        coalesce(sum(net_amount) filter (where is_post_resign_sale), 0) as post_resign_net_revenue
    from sales
    group by 1, 2, 3, 4, 5

),

-- the region x channel x product combinations that sold at least once
combos as (

    select distinct region, region_en, channel, product_sk
    from monthly

),

grid as (

    select
        m.month_start,
        c.region,
        c.region_en,
        c.channel,
        c.product_sk,
        coalesce(s.order_lines, 0)              as order_lines,
        coalesce(s.quantity, 0)                 as quantity,
        coalesce(s.gross_amount, 0)             as gross_amount,
        coalesce(s.discount_amount, 0)          as discount_amount,
        coalesce(s.net_revenue, 0)              as net_revenue,
        coalesce(s.cost_amount, 0)              as cost_amount,
        coalesce(s.margin_amount, 0)            as margin_amount,
        coalesce(s.post_resign_net_revenue, 0)  as post_resign_net_revenue
    from months as m
    cross join combos as c
    left join monthly as s
        on  s.month_start = m.month_start
        and s.region      = c.region
        and s.channel     = c.channel
        and s.product_sk  = c.product_sk

),

with_prev as (

    select
        g.*,
        -- the first month of the period has no previous month in the data -> NULL, not 0
        lag(g.net_revenue) over (
            partition by g.region, g.channel, g.product_sk
            order by g.month_start
        )                                       as prev_month_net_revenue,
        lag(g.quantity) over (
            partition by g.region, g.channel, g.product_sk
            order by g.month_start
        )                                       as prev_month_quantity
    from grid as g

),

final as (

    select
        -- grain
        {{ dbt_utils.generate_surrogate_key(['w.month_start', 'w.region', 'w.channel', 'w.product_sk']) }} as sales_monthly_sk,
        w.month_start,
        to_char(w.month_start, 'YYYYMMDD')::int     as month_key,
        extract(year  from w.month_start)::int      as year_num,
        extract(month from w.month_start)::int      as month_num,
        w.region,
        w.region_en,
        w.channel,
        w.product_sk,
        p.product_id,
        p.product_name,
        p.category,
        p.category_en,
        p.sub_category,

        -- additive measures (VND / units)
        w.order_lines,
        w.quantity,
        w.gross_amount,
        w.discount_amount,
        w.net_revenue,
        w.cost_amount,
        w.margin_amount,
        w.post_resign_net_revenue,
        w.prev_month_net_revenue,
        w.prev_month_quantity,

        -- ratios at row level (Power BI recomputes them from the sums above)
        round(100.0 * w.margin_amount / nullif(w.net_revenue, 0), 2)                    as margin_pct,
        round(100.0 * (w.net_revenue - w.prev_month_net_revenue)
                    / nullif(w.prev_month_net_revenue, 0), 2)                           as net_revenue_mom_pct,
        w.net_revenue - w.prev_month_net_revenue                                        as net_revenue_mom_change,
        w.order_lines > 0                                                               as has_sales

    from with_prev as w
    inner join {{ ref('dim_products') }} as p
        on p.product_sk = w.product_sk

)

select * from final