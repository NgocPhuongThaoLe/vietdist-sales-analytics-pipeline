-- DQ22 – Sales Supervisors have revenue targets but no customers
-- Question: which Sales Supervisors have a revenue target, do they have mapped customers or sales,
--           and what is company achievement with and without them?
-- Run:  docker compose exec -T postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < sql/profiling/dq22_supervisor_targets.sql
--       (reads the Gold tables in schema dwh: run dbt build first)
-- Pass: query 1 mapped_customers = 0 on every row; query 3 reps_different = 0 and
--       target_rows_different = 0 (not a mart bug). The other counts have no pass value: they are
--       the size of the issue.
-- Scope: full year 2024, plan_scenario 'latest' (A-DQ18), rep-months with a target.

-- 1. One row per supervisor: target, actual, mapped customers, and who the sold customers are mapped to
WITH target AS (
    SELECT
        employee_id,
        sum(target_revenue)                                         AS target_vnd,
        sum(actual_revenue)                                         AS actual_vnd
    FROM dwh.mart_sales_vs_target
    WHERE plan_scenario = 'latest'
      AND position = 'Sales Supervisor'
      AND target_revenue IS NOT NULL
    GROUP BY employee_id
),
mapped AS (
    SELECT mapped_employee_id AS employee_id, count(*) AS customers
    FROM dwh.dim_customers
    WHERE mapped_employee_id IS NOT NULL
    GROUP BY mapped_employee_id
),
sales AS (
    SELECT
        f.employee_id,
        count(*)                                                    AS sales_lines,
        min(f.order_date)                                           AS first_order_date,
        -- is_unassigned_customer = the customer's mapped rep resigned before the order date (A-DQ09)
        count(*) FILTER (WHERE NOT f.is_unassigned_customer)        AS lines_not_from_resigned_reps
    FROM dwh.fact_sales f
    GROUP BY f.employee_id
)
SELECT
    t.employee_id,
    t.target_vnd,
    t.actual_vnd,
    round(100.0 * t.actual_vnd / t.target_vnd, 2)                   AS achievement_pct,
    coalesce(m.customers, 0)                                        AS mapped_customers,
    coalesce(s.sales_lines, 0)                                      AS sales_lines,
    s.first_order_date,
    coalesce(s.lines_not_from_resigned_reps, 0)                     AS lines_not_from_resigned_reps
FROM target t
LEFT JOIN mapped m ON m.employee_id = t.employee_id
LEFT JOIN sales s  ON s.employee_id = t.employee_id
ORDER BY t.employee_id;

-- 2. Achievement of the supervisors, of the reps without them, and of the company
SELECT
    coalesce(
        CASE WHEN position = 'Sales Supervisor' THEN 'supervisors' ELSE 'reps without supervisors' END,
        'company'
    )                                                               AS scope,
    count(DISTINCT employee_id)                                     AS employees,
    sum(target_revenue)                                             AS target_vnd,
    sum(actual_revenue)                                             AS actual_vnd,
    round(100.0 * sum(actual_revenue) / sum(target_revenue), 2)     AS achievement_pct
FROM dwh.mart_sales_vs_target
WHERE plan_scenario = 'latest'
  AND target_revenue IS NOT NULL
GROUP BY ROLLUP (CASE WHEN position = 'Sales Supervisor' THEN 'supervisors' ELSE 'reps without supervisors' END)
ORDER BY employees;

-- 3. Not a mart bug: mart actuals and targets equal fact_sales and fact_targets
WITH fact_rep AS (
    SELECT employee_id, sum(net_amount) AS net_vnd
    FROM dwh.fact_sales
    GROUP BY employee_id
),
mart_rep AS (
    SELECT employee_id, sum(total_net_revenue) AS net_vnd
    FROM dwh.mart_sales_vs_target
    WHERE plan_scenario = 'latest' AND total_net_revenue <> 0
    GROUP BY employee_id
),
fact_target AS (
    SELECT employee_id, target_month AS month_start, target_revenue
    FROM dwh.fact_targets
    WHERE is_latest
),
mart_target AS (
    SELECT employee_id, month_start, target_revenue
    FROM dwh.mart_sales_vs_target
    WHERE plan_scenario = 'latest' AND target_revenue IS NOT NULL
)
SELECT
    (SELECT count(*) FROM fact_rep f FULL JOIN mart_rep m USING (employee_id)
      WHERE f.net_vnd IS DISTINCT FROM m.net_vnd)                   AS reps_different,
    (SELECT count(*) FROM fact_target f FULL JOIN mart_target m USING (employee_id, month_start)
      WHERE f.target_revenue IS DISTINCT FROM m.target_revenue)     AS target_rows_different;
