-- DQ23 – Very high order volume on a few customers
-- Question: how many orders do the three largest customers place, how much of their rep's sales are
--           they, and how concentrated is net revenue across all customers?
-- Run:  docker compose exec -T postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < sql/profiling/dq23_customer_concentration.sql
--       (reads the Gold tables in schema dwh: run dbt build first)
-- Pass: no pass value – not a defect, the counts are the size of the finding.
-- Decile: customers with at least one sale, ranked by net revenue (1 = largest).

-- 1. Three largest customers: orders, net revenue, credit limit and share of the mapped rep's sales
WITH customer AS (
    SELECT
        customer_id,
        count(DISTINCT order_id)                                    AS orders,
        count(DISTINCT order_date)                                  AS order_days,
        sum(net_amount)                                             AS net_vnd
    FROM dwh.fact_sales
    GROUP BY customer_id
),
rep AS (
    SELECT employee_id, sum(net_amount) AS net_vnd
    FROM dwh.fact_sales
    GROUP BY employee_id
)
SELECT
    c.customer_id,
    c.orders,
    c.order_days,
    round(c.orders::numeric / c.order_days, 1)                      AS orders_per_day,
    c.net_vnd,
    d.credit_limit,
    d.mapped_employee_id,
    round(100.0 * c.net_vnd / r.net_vnd, 1)                         AS pct_of_rep_sales
FROM customer c
JOIN dwh.dim_customers d ON d.customer_id = c.customer_id
LEFT JOIN rep r          ON r.employee_id = d.mapped_employee_id
ORDER BY c.net_vnd DESC
LIMIT 3;

-- 2. Net revenue per customer decile
WITH ranked AS (
    SELECT customer_id, sum(net_amount) AS net_vnd,
           ntile(10) OVER (ORDER BY sum(net_amount) DESC)           AS decile
    FROM dwh.fact_sales
    GROUP BY customer_id
)
SELECT
    decile,
    count(*)                                                        AS customers,
    sum(net_vnd)                                                    AS net_vnd,
    round(100.0 * sum(net_vnd) / sum(sum(net_vnd)) OVER (), 1)      AS pct_of_net_revenue
FROM ranked
GROUP BY decile
ORDER BY decile;

-- 3. Line values: a normal size, so the volume comes from the number of orders
SELECT
    count(*)                                                        AS lines,
    percentile_cont(0.5) WITHIN GROUP (ORDER BY net_amount)         AS median_line_vnd,
    max(net_amount)                                                 AS max_line_vnd
FROM dwh.fact_sales;
