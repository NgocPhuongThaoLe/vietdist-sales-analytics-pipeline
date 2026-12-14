# Silver Layer

The Silver layer turns the raw tables into clean, typed and tested **dbt staging views** in schema `staging`. Every known data issue is handled here or guarded by a test, and rows and amounts still reconcile to raw.

**Result (2026-11-28):** 13 staging models, `dbt build` runs 185 tests – **182 pass, 3 warn, 0 error**. Staging net revenue equals raw (158,957,563,200 VND).

## Contents

- [Silver Layer](#silver-layer)
  - [Contents](#contents)
  - [Build and test](#build-and-test)
  - [From profiling to tests](#from-profiling-to-tests)
  - [Plain-SQL baseline (before dbt)](#plain-sql-baseline-before-dbt)
  - [dbt staging models](#dbt-staging-models)
    - [Masters](#masters)
    - [Facts](#facts)
  - [Cleaning and standardisation](#cleaning-and-standardisation)
  - [Sales target versioning](#sales-target-versioning)
    - [Target version validation](#target-version-validation)
  - [Test results](#test-results)

## Build and test

After the [Setup](../../README.md#ii-setup), run from `vietdist_dbt/`:

```powershell
. ..\scripts\load_env.ps1
dbt deps
dbt build
dbt docs generate
dbt docs serve
```

On macOS/Linux, load the environment with `source ../scripts/load_env.sh`; the dbt commands are the same.

- `dbt deps` installs `dbt_utils`.
- `dbt build` builds the 13 staging views and runs their 185 tests, and now also builds Gold (382 tests in total, see [`gold_layer.md`](gold_layer.md)).
- `dbt build -s staging --indirect-selection cautious` builds Silver only, with its 185 tests. Without the flag, dbt also runs 6 Gold tests that read staging models.
- `dbt docs generate` and `dbt docs serve` build the lineage graph and column catalogue and open them at `http://localhost:8080`.

## From profiling to tests

Before Silver was built, every source was profiled in [`notebooks/00_source_exploration.ipynb`](../../notebooks/00_source_exploration.ipynb) and with SQL scripts in [`sql/profiling/`](../../sql/profiling/): 17 scripts on the raw tables and 2 on the staging views. All 20 findings are verified and listed in [`data_issues.md`](../quality/data_issues.md) with their count, evidence, handling and test.

- Where the data allows more than one reading, the rule is recorded in [`assumptions_log.md`](../quality/assumptions_log.md): A-DQ08 (resign date), A-DQ09 (territory mapping ends at the resign date), A-DQ18 (target rows of resigned employees superseded by v2).
- Each finding then became a dbt test, so the checks run on every build instead of only once.

## Plain-SQL baseline (before dbt)

To show what dbt replaces, the first staging model is built by hand in [`sql/silver/`](../../sql/silver/):

- [`stg_sales_transactions.sql`](../../sql/silver/stg_sales_transactions.sql) creates the view `staging.stg_sales_transactions` from `raw.src01_sales_transactions`. It is a chain of commented CTEs (explicit select, fake nulls to `NULL`, casts, trim and Unicode NFC, dedup on `order_id` + `product_id`, drop derived and dimension columns, `is_post_resign_sale`). Each step cites its issue in [`docs/quality/data_issues.md`](../quality/data_issues.md). The header states the contract: 119,101 rows, net 158,957,563,200 VND, money as `numeric(18,2)`.
- Amounts follow DQ14: `gross_amount` is recomputed as `quantity * unit_price`; the stored `discount_amount` and `net_amount` are kept, because the source rounds the discount half-to-even to 100 VND and net must reconcile to raw.
- [`tests/`](../../sql/silver/tests/) holds 13 tests, one file each. Like dbt tests, each returns its failing rows (0 rows = pass): PK not null and unique, 3 FKs, quantity > 0, accepted values for the 3 line-level fields (DQ15), net = gross − discount, row count, net total and the 547 post-resign flags (A-DQ08).
- `bash sql/silver/run_tests.sh` or `powershell -ExecutionPolicy Bypass -File sql/silver/run_tests.ps1` rebuilds the view and prints `PASS` / `FAIL` per file. Result on 2026-11-28, before the migration to dbt: 13 of 13 pass.

What this costs compared with dbt (run order, lineage, copy-paste tests, two runners, no docs) is listed in [`pain_points.md`](../notes/pain_points.md). From the next model on, Silver is built in dbt.

> The baseline is kept only for this comparison. Do not run it now: it would overwrite the dbt-built view `staging.stg_sales_transactions`.

## dbt staging models

### Masters

The 6 master tables are dbt views in schema `staging`: `stg_customers` (2,000), `stg_products` (100), `stg_employees` (228 = 114 per version), `stg_employee_changes` (13), `stg_distributors` (138) and `stg_territory_mapping` (1,843). Each reads raw only through `{{ source('raw', ...) }}`, cites its DQ IDs in comments and keeps the lineage columns.

- Shared macros replace the copy-paste of the plain-SQL model: `clean_text()` (fake nulls to `NULL`, trim, NFC) and `clean_code()` (plus upper-case for ids). The generic test `row_count_equals` pins each expected row count.
- Tests and column docs live in one file, [`_stg_models.yml`](../../vietdist_dbt/models/staging/_stg_models.yml): keys, relationships, accepted values with the real Vietnamese values, phone and tax code patterns. One warn-level test documents a known issue: 196 customers are still mapped to a resigned rep (DQ09, A-DQ09).

### Facts

5 more views: `stg_sales_transactions` (119,101, migrated from `sql/silver/`), `stg_distributor_orders` (35,945 lines, 8,000 orders), `stg_returns` (3,665), `stg_promotions` (40) and `stg_promotion_products` (145, the `|`-split of `applicable_products`, DQ17).

- Stored amounts are kept, not recomputed (DQ14, DQ20); tolerance tests check them against their base columns. `is_post_resign_sale` follows A-DQ08 and joins `ref('stg_employees')`. There is no territory logic in staging (A-DQ09 applies it in Gold) and no `is_return_on_undelivered` flag (DQ16 = 0, tested instead).
- Business-rule tests on returns: each return matches exactly one sales line, never exceeds the quantity sold, is dated after the order, is on a `Delivered` line, and has the same customer and rep as the sale.
- Reconciliation: every fact model has the raw row count, and staging net revenue equals raw, 158,957,563,200 VND (`assert_stg_sales_transactions_net_amount_reconciles`).

## Cleaning and standardisation

The 13 staging models (all views in schema `staging`) apply the same steps; each step in the SQL carries a comment with its DQ or assumption ID.

1. Read raw only through `{{ source('raw', ...) }}`; models refer to each other only with `{{ ref() }}`.
2. Select columns explicitly; rename where the raw name is unclear (`assigned_supervisor_id` → `supervisor_employee_id`, DQ06; `region` / `team` → `plan_region` / `plan_team` in targets).
3. `clean_text()`: fake nulls (`''`, `nan`, `NaN`, `None`) to `NULL`, trim, Unicode NFC. Vietnamese values keep their diacritics.
4. `clean_code()`: `clean_text()` plus upper-case, for every id and code, so keys match across sources.
5. Cast types: dates → `date`, money → `numeric(18,2)`, quantities and counts → `integer`, percentages → `numeric(5,2)`; ids, phone and tax code stay text (DQ12, DQ13).
6. Derive version keys from the sheet name (`employee_version`, `plan_version`) and test them against the raw version column.
7. Drop derived and dimension columns that Gold dims provide (month / quarter / year, region, product category, employee name; DQ14, DQ20).
8. Keep stored amounts as booked (DQ14, DQ20); tolerance tests check them against their base columns instead of recomputing.
9. Add the columns Gold needs: `is_post_resign_sale` (A-DQ08), `is_open_ended` (DQ19), `target_month`, and the version columns below.
10. Split the multi-value `applicable_products` into the bridge `stg_promotion_products` (DQ17).
11. Keep lineage: `_source_file`, `_sheet_name` (Excel sources), `_row_number`, `_batch_id`, `_loaded_at`.

No code is written for an issue that does not exist in raw (for example the phone leading zero, DQ12): a test guards it instead. Tests follow one convention: errors for anything that must hold, `warn` only for a known, accepted issue. The three warn tests return the affected rows and use `warn_if: != 0` with `error_if: != <count>`, so they warn at the documented count and fail the build if it changes.

## Sales target versioning

`stg_sales_targets` keeps both plan versions as delivered (1,950 rows: v1 1,332, v2 618). `stg_sales_targets_versioned` adds the version logic of [A-DQ18](../quality/assumptions_log.md#a-dq18--sales-target-v1-h2-rows-of-resigned-employees) (option a):

- **Rule:** for each employee-month, the latest version is the covering version (by `effective_from` – `effective_to`) with the newest `version_date`. A version re-plans its whole period, so the 48 v1 H2 rows of the 8 resigned employees are superseded even though they have no v2 row. The rule is data-driven, so a further version needs no code change ([A-T01](../quality/assumptions_log.md#a-t01--only-v1-and-v2-in-the-sample): the sample has only v1 and v2).
- **Columns:** `is_latest`; `superseded_by_version` (`v2` for v1 rows in months 7–12); `valid_from` = the version's `version_date` (v1 2024-01-05, v2 2024-07-03); `valid_to` = the day before the superseding `version_date` (2024-07-02 for v1 H2 rows) or `9999-12-31`.
- **Result:** 1,284 latest rows (666 v1 in months 1–6 + 618 v2); 0 employee-months with two latest rows; 48 employee-months with none (the resigned employees in H2); H2 latest target 139,998,000,000 VND vs v1 139,999,600,000 VND (−1,600,000 = −10,743,800,000 removed + 10,742,200,000 re-assigned). Checks: [Target version validation](#target-version-validation).

### Target version validation

[`sql/profiling/target_versioning_checks.sql`](../../sql/profiling/target_versioning_checks.sql) prints 22 checks in one result set (expected vs actual); all 22 pass (2026-11-28). The key ones are also dbt tests (error level):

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

## Test results

`dbt build` runs 185 tests on the 13 staging models (2026-11-28): **182 pass, 3 warn, 0 error**.

- The 3 warnings document known issues at their exact count: 547 post-resign sales (DQ08), 196 customers mapped to a resigned rep (DQ09), 177 `ontime_delivery` mismatches (DQ20). Each warning becomes an error if its count changes.
- Every DQ issue maps to named tests: see the [test coverage table](../quality/data_issues.md#test-coverage).