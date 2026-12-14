-- Step 0 (v0.3.1) – Evidence for the Gold decisions A-DQ20, A-BR2-01, A-BR2-02, A-BR2-03, A-G05, A-DQ08 fix
-- Question: which numbers back each Gold business rule before any dwh model is written?
-- Run:  docker compose exec -T postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < sql/profiling/gold_decisions_check.sql
-- Reads the staging views (run `dbt build -s staging` first).
-- Pass: no fixed pass condition – copy the results into docs/quality/assumptions_log.md as evidence.

-- 1. A-DQ20 – distributor lines by delivery_status: quantities, fill rate, on-time (derived vs stored)
SELECT
    delivery_status,
    count(*)                                                              AS lines,
    sum(qty_ordered)                                                      AS qty_ordered,
    sum(qty_delivered)                                                    AS qty_delivered,
    round(100.0 * sum(qty_delivered) / nullif(sum(qty_ordered), 0), 2)    AS fill_rate_pct,
    count(*) FILTER (WHERE qty_delivered > 0)                             AS lines_with_delivered_qty,
    count(*) FILTER (WHERE actual_delivery_date IS NOT NULL)              AS lines_with_actual_date,
    count(*) FILTER (WHERE actual_delivery_date <= expected_delivery_date) AS on_time_derived,
    count(*) FILTER (WHERE ontime_delivery = 'Yes')                       AS on_time_stored
FROM staging.stg_distributor_orders
GROUP BY ROLLUP (delivery_status)
ORDER BY delivery_status;

-- 2. A-DQ20 – company fill rate and on-time %: all lines vs excluding Cancelled
SELECT
    'all lines' AS scope,
    round(100.0 * sum(qty_delivered) / sum(qty_ordered), 2)                                        AS fill_rate_pct,
    round(100.0 * count(*) FILTER (WHERE actual_delivery_date <= expected_delivery_date) / count(*), 2) AS on_time_pct
FROM staging.stg_distributor_orders
UNION ALL
SELECT
    'excluding Cancelled',
    round(100.0 * sum(qty_delivered) / sum(qty_ordered), 2),
    round(100.0 * count(*) FILTER (WHERE actual_delivery_date <= expected_delivery_date) / count(*), 2)
FROM staging.stg_distributor_orders
WHERE delivery_status <> 'Cancelled';

-- 3. A-BR2-01 – new customers per month: first order in SRC01 vs customer join_date vs latest target
WITH first_order AS (
    SELECT customer_id, date_trunc('month', min(order_date))::date AS first_order_month
    FROM staging.stg_sales_transactions
    GROUP BY customer_id
),
by_first_order AS (
    SELECT first_order_month AS month, count(*) AS new_by_first_order
    FROM first_order GROUP BY 1
),
by_join_date AS (
    SELECT date_trunc('month', join_date)::date AS month, count(*) AS new_by_join_date
    FROM staging.stg_customers
    WHERE join_date >= '2024-01-01' AND join_date < '2025-01-01'
    GROUP BY 1
),
target AS (
    SELECT target_month AS month, sum(target_new_customers) AS target_new_customers_latest
    FROM staging.stg_sales_targets_versioned
    WHERE is_latest
    GROUP BY 1
)
SELECT t.month, t.target_new_customers_latest, f.new_by_first_order, j.new_by_join_date
FROM target t
LEFT JOIN by_first_order f USING (month)
LEFT JOIN by_join_date   j USING (month)
ORDER BY t.month;

-- 3b. A-BR2-01 – customers who joined before 2024 (they can never be "new" in 2024 by join_date)
SELECT
    count(*)                                              AS customers,
    count(*) FILTER (WHERE join_date <  '2024-01-01')     AS joined_before_2024,
    count(*) FILTER (WHERE join_date >= '2024-01-01')     AS joined_in_2024_or_later,
    min(join_date)                                        AS min_join_date,
    max(join_date)                                        AS max_join_date
FROM staging.stg_customers;

-- 4. A-BR2-02 – the 547 post-resign lines by month, and whether the seller has a latest target that month
SELECT
    date_trunc('month', s.order_date)::date               AS month,
    count(*)                                              AS post_resign_lines,
    sum(s.net_amount)                                     AS post_resign_net_vnd,
    count(DISTINCT s.employee_id)                         AS employees,
    count(*) FILTER (WHERE t.employee_id IS NOT NULL)     AS lines_with_latest_target
FROM staging.stg_sales_transactions s
LEFT JOIN staging.stg_sales_targets_versioned t
       ON t.employee_id = s.employee_id
      AND t.target_month = date_trunc('month', s.order_date)::date
      AND t.is_latest
WHERE s.is_post_resign_sale
GROUP BY ROLLUP (1)
ORDER BY 1;

-- 5. A-BR2-03 – employees with no target row at all, and their sales
WITH no_target AS (
    SELECT DISTINCT e.employee_id, e.position
    FROM staging.stg_employees e
    WHERE NOT EXISTS (SELECT 1 FROM staging.stg_sales_targets t WHERE t.employee_id = e.employee_id)
)
SELECT
    n.employee_id,
    n.position,
    count(s.order_id)                                     AS sales_lines,
    coalesce(sum(s.net_amount), 0)                        AS net_vnd
FROM no_target n
LEFT JOIN staging.stg_sales_transactions s ON s.employee_id = n.employee_id
GROUP BY n.employee_id, n.position
ORDER BY n.employee_id;

-- 6. A-DQ08 fix – the 5 transfers: Change_Log date vs SRC07 v2 effective_date vs first sale after it
SELECT
    c.employee_id,
    c.old_region,
    c.new_region,
    c.effective_date                                      AS change_log_date,
    e2.effective_date                                     AS src07_v2_effective_date,
    e1.region                                             AS src07_v1_region,
    e2.region                                             AS src07_v2_region,
    e2.transfer_note,
    (SELECT min(order_date) FROM staging.stg_sales_transactions s
      WHERE s.employee_id = c.employee_id AND s.order_date >= c.effective_date) AS first_sale_from_change_date,
    (SELECT max(order_date) FROM staging.stg_sales_transactions s
      WHERE s.employee_id = c.employee_id AND s.order_date <  c.effective_date) AS last_sale_before_change_date
FROM staging.stg_employee_changes c
JOIN staging.stg_employees e1 ON e1.employee_id = c.employee_id AND e1.employee_version = 'v1'
JOIN staging.stg_employees e2 ON e2.employee_id = c.employee_id AND e2.employee_version = 'v2'
WHERE c.change_type = 'Chuyển vùng'
ORDER BY c.employee_id;

-- 7. A-G05 – rows dim_employees will have: active rows + transfers + Resigned closing rows
SELECT
    count(DISTINCT employee_id)                                                  AS employees,
    (SELECT count(*) FROM staging.stg_employee_changes WHERE change_type = 'Chuyển vùng') AS transfers,
    count(DISTINCT employee_id) FILTER (WHERE resign_date IS NOT NULL)            AS resigned,
    count(DISTINCT employee_id)
      + (SELECT count(*) FROM staging.stg_employee_changes WHERE change_type = 'Chuyển vùng')
      + count(DISTINCT employee_id) FILTER (WHERE resign_date IS NOT NULL)        AS expected_scd2_rows
FROM staging.stg_employees;

-- 8. BR3 is_inactive – distributor status vs last order date (to choose N months)
SELECT
    d.status,
    count(*)                                                                   AS distributors,
    count(*) FILTER (WHERE o.last_order IS NULL)                               AS never_ordered,
    count(*) FILTER (WHERE o.last_order < '2024-10-01')                        AS no_order_last_3_months,
    count(*) FILTER (WHERE o.last_order < '2024-07-01')                        AS no_order_last_6_months,
    min(o.last_order)                                                          AS earliest_last_order
FROM staging.stg_distributors d
LEFT JOIN (SELECT distributor_id, max(order_date) AS last_order
           FROM staging.stg_distributor_orders GROUP BY 1) o USING (distributor_id)
GROUP BY d.status
ORDER BY d.status;
