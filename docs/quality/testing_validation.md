# Testing and Validation

Summary in [README §IV](../../README.md#iv-testing-and-validation).

## 1. Data Quality Checks

`dbt build` runs 185 tests on the 13 staging models (2026-11-28): **182 pass, 3 warn, 0 error**. The 3 warnings document known issues at their exact count: 547 post-resign sales (DQ08), 196 customers mapped to a resigned rep (DQ09), 177 `ontime_delivery` mismatches (DQ20). DQ01–DQ21 map to named tests: see the [test coverage table](data_issues.md#test-coverage) in `docs/quality/data_issues.md`. DQ22–DQ24 are findings, checked by the scripts in [`sql/profiling/`](../../sql/profiling/).

The full `dbt build`, Silver and Gold together, runs 382 tests (2026-12-10): **379 pass, 3 warn, 0 error**. The warnings are the same 3.

## 2. Source-to-Target Reconciliation

Two error-level dbt tests compare every total on each build: `assert_gold_facts_reconcile` (fact = staging = raw figure) and `assert_marts_reconcile` (mart = fact = expected, 22 checks). Both pass on a full rebuild from empty schemas (2026-12-10). Amounts in VND.

| Check | Expected | Facts | Marts | dbt test |
|---|---|---|---|---|
| Sales lines | 119,101 | 119,101 | 119,101 | `row_count_equals_fact_sales_119101`, `assert_marts_reconcile` |
| Sales net revenue (BR1 and BR2) | 158,957,563,200 | 158,957,563,200 | 158,957,563,200 | `assert_gold_facts_reconcile`, `assert_marts_reconcile` |
| of which post-resign sales (A-DQ08) | 736,436,300 | 736,436,300 | 736,436,300 | `assert_marts_reconcile` |
| Targets v1 | 279,998,400,000 | 279,998,400,000 | 279,998,400,000 | `assert_gold_facts_reconcile`, `assert_marts_reconcile` |
| Targets v2 | 139,998,000,000 | 139,998,000,000 | – | `assert_gold_facts_reconcile` |
| Targets latest (A-DQ18) | 279,996,800,000 | 279,996,800,000 | 279,996,800,000 | `assert_gold_facts_reconcile`, `assert_marts_reconcile` |
| Distributor order lines | 35,945 | 35,945 | 35,945 | `row_count_equals_fact_distributor_orders_35945`, `assert_marts_reconcile` |
| of which cancelled | 1,740 | 1,740 | 1,740 | `fact_distributor_orders_cancelled_1740`, `assert_marts_reconcile` |
| Distributor gross | 176,020,881,530 | 176,020,881,530 | 176,020,881,530 | `assert_gold_facts_reconcile`, `assert_marts_reconcile` |
| Distributor delivered | 149,284,908,690 | 149,284,908,690 | 149,284,908,690 | `assert_gold_facts_reconcile`, `assert_marts_reconcile` |
| Returns | 1,308,971,000 | 1,308,971,000 | – | `assert_gold_facts_reconcile` |

All 22 mart checks, including margin, quantities and the BR3 rates: [`docs/layers/gold_layer.md`](../layers/gold_layer.md#reconciliation).

## 3. Incremental Load and Rerun Tests

- **Hash skip:** before loading, the loader computes each file's SHA-256 and checks `raw.ingest_log`; a file is `skipped` only if its hash equals the hash of the **latest** successful load of that source, so a rerun never creates duplicates and a file restored to an older version (A → B → A) is reloaded (tested on SRC06, 2026-12-14).
- **Rerun test:** a second `python loaders/run_all.py` reports all 10 sources as `skipped` ([`bronze_layer.md`](../layers/bronze_layer.md)).
- **One transaction per file:** the file's tables are truncated and reloaded and the log rows written in one transaction, so a failed load never leaves a half-written table.
- **Not incremental yet:** every source is a full refresh today; at about 165k rows a full reload takes seconds. Incremental loading is planned for SRC01 later ([`data_sources.md`](../design/data_sources.md)).

## 4. SCD Type 2 Validation
`dim_employees` is SCD Type 2, built in a model from SRC07 v1/v2 and the Change_Log ([A-G01](assumptions_log.md#a-g01--scd2-built-in-a-model-not-a-dbt-snapshot)). A resigned employee's active row ends at `resign_date` and a closing `Resigned` row starts the next day ([A-G05](assumptions_log.md#a-g05--closing-resigned-row-in-dim_employees)). `dbt test -s dim_employees` runs 27 tests, now that the facts join to it (2026-12-10): **27 pass, 0 warn, 0 error**. The key ones:

| Check | Expected | Actual | dbt test |
|---|---|---|---|
| Rows (114 initial + 5 transfers + 8 `Resigned` + 1 unknown) | 128 | 128 | `row_count_equals_dim_employees_128` |
| Region transfer rows (DQ11) / `Resigned` rows (A-G05) | 5 / 8 | 5 / 8 | `row_count_equals_dim_employees_5`, `row_count_equals_dim_employees_8` |
| Overlapping periods per employee | 0 | 0 | `assert_dim_employees_no_overlap` (guard test\*) |
| Gaps between periods, or a last period that is not open (9999-12-31) | 0 | 0 | `assert_dim_employees_no_gaps` (guard test\*) |
| Employees without exactly one `is_current` row | 0 | 0 | `assert_dim_employees_one_current` (guard test\*) |
| Transferred reps whose region on 2024-06-30 equals 2024-07-01, or whose 1 Jul region ≠ Change_Log `new_region` | 0 | 0 | `assert_dim_employees_transfer_region_changes` |
| Sales lines (of 119,101) matching 0 or more than 1 employee row on `order_date` | 0 | 0 | `assert_dim_employees_sales_match_one_period` |
| Sales lines where "on a `Resigned` row" ≠ `is_post_resign_sale` (547 flagged, A-DQ08) | 0 | 0 | `assert_dim_employees_sales_match_one_period` |
| DQ11: transfers' lines from 2024-07-01 / net VND / lines on another region | 2,272 / 2,921,796,400 / 0 | 2,272 / 2,921,796,400 / 0 | `assert_dim_employees_dq11_transfer_sales` |
| Same DQ11 and `Resigned`-row checks through `fact_sales.employee_sk` | 0 differences | 0 | `assert_fact_sales_scd2_spot_checks` |
| Employee keys in the 4 facts with no `dim_employees` row | 0 | 0 | 4 `relationships_fact_*_dim_employees_` tests |

\* Guard tests: they cannot fail on today's model by construction; they protect against future changes to the SCD2 logic.

Example: EMP1004 is in Miền Bắc from 2024-01-01 to 2024-06-30 and in Miền Trung from 2024-07-01. EMP1054 resigned on 2024-05-24, so the `Resigned` row starts on 2024-05-25 and the employee's 2024-05-25+ sales join to it.

## 5. Sales Target Version Validation

[`sql/profiling/target_versioning_checks.sql`](../../sql/profiling/target_versioning_checks.sql) prints 22 checks in one result set (expected vs actual); all 22 pass (2026-11-28). The key ones are also dbt tests (error level):

| Check | Expected | Actual | dbt test |
|---|---|---|---|
| Rows (v1 / v2) | 1,950 (1,332 / 618) | 1,950 (1,332 / 618) | `row_count_equals_stg_sales_targets_versioned_1950`, `assert_stg_sales_targets_rows_per_version` |
| Latest rows | 1,284 | 1,284 | `assert_stg_sales_targets_versioned_latest_rows` |
| Employee-months with more than one latest row | 0 | 0 | `assert_stg_sales_targets_versioned_one_latest_per_month` |
| Latest H2 rows of the 8 resigned employees | 0 | 0 | `assert_stg_sales_targets_versioned_resigned_no_latest_h2` |
| v2 employee-months missing in v1 | 0 | 0 | `assert_stg_sales_targets_versioned_v2_in_v1` |
| Duplicates on employee × year × month × version | 0 | 0 | `dbt_utils_unique_combination_of_columns_stg_sales_targets_versioned_employee_id__year__month__plan_version` |
| H2 latest vs v1 target revenue (VND) | −1,600,000 | −1,600,000 | – (check 18 in the SQL file) |
