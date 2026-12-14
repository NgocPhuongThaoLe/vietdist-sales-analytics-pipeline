-- DQ24 – Sales dated before the customer's join_date
-- Question: how many sales lines are dated before the customer's join_date (SRC03), for how many
--           customers, how much net revenue, how early, and how many of the 82 customers who joined
--           in 2024 (the "new customers" of A-BR2-01) bought before they joined?
-- Run:  docker compose exec -T postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < sql/profiling/dq24_sales_before_join_date.sql
--       (reads the Gold tables in schema dwh: run dbt build first)
-- Pass: no pass value – reported, not fixed; the counts are the size of the finding.

-- 1. Sales lines dated before the customer's join_date
SELECT
    count(*)                                        AS lines_before_join,
    sum(f.net_amount)                               AS net_vnd_before_join,
    count(DISTINCT f.customer_id)                   AS customers,
    max(c.join_date - f.order_date)                 AS max_days_early
FROM dwh.fact_sales f
JOIN dwh.dim_customers c ON c.customer_id = f.customer_id
WHERE f.order_date < c.join_date;

-- 2. The customers who joined in 2024 (A-BR2-01 new customers): how many bought before joining
WITH first_order AS (
    SELECT customer_id, min(order_date) AS first_order_date
    FROM dwh.fact_sales
    GROUP BY customer_id
)
SELECT
    count(*)                                                        AS new_customers_2024,
    count(*) FILTER (WHERE fo.first_order_date < c.join_date)       AS first_order_before_join,
    count(*) FILTER (WHERE fo.first_order_date >= c.join_date)      AS first_order_on_or_after_join,
    count(*) FILTER (WHERE fo.customer_id IS NULL)                  AS never_ordered
FROM dwh.dim_customers c
LEFT JOIN first_order fo ON fo.customer_id = c.customer_id
WHERE c.customer_sk <> '-1'
  AND c.join_date >= '2024-01-01' AND c.join_date < '2025-01-01';
