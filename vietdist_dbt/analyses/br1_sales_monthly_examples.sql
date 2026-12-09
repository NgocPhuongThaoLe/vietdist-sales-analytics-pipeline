-- BR1 example (one SELECT on mart_sales_monthly): net revenue, margin and MoM % by month x region x category.
-- Answers: "What is net revenue by month, region and category, what margin do we make, and is it
-- growing month over month?" MoM % is a ratio of sums (dense grid, so the previous month is complete).
-- Run: dbt compile -s br1_sales_monthly_examples, then run
--      target/compiled/vietdist_dbt/analyses/br1_sales_monthly_examples.sql in psql.
-- Variants: group by product_name instead of category_en for top / declining products;
--           add channel to the group by for the channel split.

select
    month_start,
    region_en,
    category_en,
    sum(net_revenue)                                                            as net_revenue_vnd,
    sum(margin_amount)                                                          as margin_vnd,
    round(100.0 * sum(margin_amount) / nullif(sum(net_revenue), 0), 2)          as margin_pct,
    round(100.0 * (sum(net_revenue) - sum(prev_month_net_revenue))
                / nullif(sum(prev_month_net_revenue), 0), 2)                    as net_revenue_mom_pct
from {{ ref('mart_sales_monthly') }}
group by month_start, region_en, category_en
order by month_start, region_en, category_en