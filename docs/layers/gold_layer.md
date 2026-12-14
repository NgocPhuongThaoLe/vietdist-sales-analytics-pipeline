# Gold Layer

The Gold layer turns the staging views into a **star schema and three reporting marts**, built as dbt tables in schema `dwh`. Power BI reads the marts: one mart per report page. Every amount still reconciles to raw.

**Result (2026-12-10):** 13 Gold models (5 dims, 4 facts, 1 bridge, 3 marts). A full rebuild from empty schemas runs the 26 models, 1 seed and 382 tests of the project – **PASS = 406, WARN = 3, ERROR = 0** (TOTAL 409). Net revenue in the facts and marts equals raw (158,957,563,200 VND).

## Contents

- [Gold Layer](#gold-layer)
  - [Contents](#contents)
  - [Build and test](#build-and-test)
    - [Rebuild everything with one command](#rebuild-everything-with-one-command)
  - [Lineage](#lineage)
  - [Dimensions](#dimensions)
    - [SCD2 employees](#scd2-employees)
  - [Facts and bridge](#facts-and-bridge)
  - [Marts](#marts)
  - [Reconciliation](#reconciliation)
    - [Facts](#facts)
    - [Marts vs facts](#marts-vs-facts)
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

- `dbt build` builds Silver, the seed `label_translations` and Gold, and runs all 382 tests. It needs the raw tables (`python loaders/run_all.py`).
- `dbt build -s dwh` builds and tests Gold only, when staging is already up to date.
- `dbt build -s "+mart_sales_monthly" --indirect-selection buildable` builds one mart with everything it needs. Without the flag, dbt also runs tests that touch models outside the selection, and they fail if those tables do not exist yet ([pain points](../notes/pain_points.md#gold-phase-v032--v040)).
- The example queries in [`vietdist_dbt/analyses/`](../../vietdist_dbt/analyses/) (`br1_`, `br2_`, `br3_`) answer each business requirement with one `SELECT` on its mart.

### Rebuild everything with one command

```powershell
powershell -ExecutionPolicy Bypass -File scripts\rebuild_all.ps1
```

On macOS/Linux: `bash scripts/rebuild_all.sh` (syntax-checked, but not yet run on macOS/Linux). The script first checks that the 10 source files and PostgreSQL are there, then runs the steps below. It stops at the first non-zero exit code and writes the full output to `logs/rebuild_<timestamp>.log`.

> It drops the schemas `raw`, `staging`, `dwh`, `seeds` and `snapshots`. All the data is rebuilt from `data/raw/`, but the run history in `raw.ingest_log` starts again.

| Step | Time (2026-12-10) |
|---|---|
| Checks (source files, PostgreSQL) | 0.5 s |
| Drop schemas | 0.4 s |
| Load raw: 10 sources into 11 tables | 20.6 s |
| `dbt deps` | 6.7 s |
| `dbt build` | 20.6 s |
| **Total** | **49.1 s** |

## Lineage

From the raw tables to the three marts:

![Gold lineage: raw tables to the three marts](../../images/architecture/vietdist_gold_lineage_v1.png)

`fact_returns` and `bridge_promotion_product` are built and tested, but no mart reads them yet; they feed BR4 (returns) and BR5 (promotions) after v1.0.

## Dimensions

| Model | Grain | Type | Rows | Key columns |
|---|---|---|---|---|
| `dim_date` | 1 row per day, 2024-01-01 to 2025-01-02 | Static | 368 | `date_key` (`yyyymmdd`), `date_day`, `month_start` |
| `dim_products` | 1 row per product | Type 1 | 101 = 100 + 1 | `product_sk`, `product_id`, `category_en`, `list_price`, `cost_price` |
| `dim_customers` | 1 row per customer | Type 1 | 2,001 = 2,000 + 1 | `customer_sk`, `customer_id`, `customer_type_en`, `region_en`, `territory_id`, `mapped_employee_id` |
| `dim_distributors` | 1 row per distributor | Type 1 | 139 = 138 + 1 | `distributor_sk`, `distributor_id`, `tier_en`, `region_en`, `is_inactive`, `supervisor_employee_id` |
| `dim_employees` | 1 row per employee per period | **Type 2** | 128 = 127 + 1 | `employee_sk`, `employee_id`, `region`, `team`, `status`, `valid_from`, `valid_to`, `is_current` |

The "+ 1" is the unknown member. Decisions:

- **Keys** ([A-G03](../quality/assumptions_log.md#a-g03--surrogate-keys-and-unknown-members)): surrogate keys are the md5 of the business key, so they are stable across rebuilds. Each dim except `dim_date` has an unknown member with key `'-1'`; tests check that no fact row falls back to it.
- **Labels** ([A-G04](../quality/assumptions_log.md#a-g04--vietnamese-values-english-labels)): Vietnamese values are kept as delivered, with an English `*_en` column next to them for Power BI. A new value without a label fails a test.
- **`dim_date`** stops at 2025-01-02 because some expected deliveries fall in early 2025 (DQ19). `9999-12-31` is an open end, never a date key.
- **`dim_customers`**: the 157 customers with no territory mapping, all inactive, get `territory_id = 'Unmapped'` (DQ10).
- **`dim_distributors`** is Type 1 because the source has no change history ([A-G02](../quality/assumptions_log.md#a-g02--dim_distributors-is-type-1)). `is_inactive` follows the source status: 13 distributors ([A-BR3-01](../quality/assumptions_log.md#a-br3-01--inactive-distributors)).

### SCD2 employees

`dim_employees` keeps one row per period in which an employee's region, team and status stay the same. It is built in a model, not a dbt snapshot, because the 2024 history is already in the source files ([A-G01](../quality/assumptions_log.md#a-g01--scd2-built-in-a-model-not-a-dbt-snapshot)).

| Period | Rows | Rule |
|---|---|---|
| Initial | 114 | Every employee from 2024-01-01, with the v1 region and team |
| Region transfer | 5 | New region and team from 2024-07-01 (DQ11) |
| Resigned | 8 | Closing row from the day after `resign_date` ([A-DQ08](../quality/assumptions_log.md#a-dq08--resign-date-rule), [A-G05](../quality/assumptions_log.md#a-g05--closing-resigned-row-in-dim_employees)) |

Each period ends the day before the next one starts, so an order date matches exactly one row:

```sql
join dim_employees e
  on s.employee_id = e.employee_id
 and s.order_date between e.valid_from and e.valid_to
```

This puts the 5 transferred reps' 2,272 sales lines from July on (2,921,796,400 VND) in their new region, and the 547 post-resign lines on a `Resigned` row. Tests: [README §IV.D](../quality/testing_validation.md#4-scd-type-2-validation).

## Facts and bridge

| Model | Grain | Rows | Key columns |
|---|---|---|---|
| `fact_sales` | 1 sales order line (`order_id` + `product_id`) | 119,101 | FKs to date, customer, product, employee; `quantity`, `net_amount`, `cost_amount`, `margin_amount`; 3 flags |
| `fact_distributor_orders` | 1 distributor order line (`order_id` + `product_id`) | 35,945 | FKs to 3 dates, distributor, product, supervisor; `qty_ordered`, `qty_delivered`, `gross_amount`, `delivered_amount`, `delay_days`; `is_cancelled`, `is_on_time` |
| `fact_returns` | 1 return (`return_id`) | 3,665 | FKs to the sales line, date, customer, product, employee; `return_quantity`, `return_amount` |
| `fact_targets` | employee × month × plan version | 1,950 | FKs to month, employee; `target_revenue`, `target_quantity`, `target_new_customers`; `is_latest` |
| `bridge_promotion_product` | promotion × product | 145 | `promotion_id`, `product_sk`, promotion dates and discount |

Decisions:

- **Employee key**: every fact joins to the `dim_employees` row valid on its date – the order date for sales, returns and supervisors, the first of the month for targets. A return is charged to the same rep version as the sale it reverses.
- **Margin** = `net_amount` − `quantity` × `cost_price`. The cost is today's value for the whole year, because the product master has no price history.
- **Sales flags** never drop a line: `is_post_resign_sale` (547, [A-DQ08](../quality/assumptions_log.md#a-dq08--resign-date-rule)), `is_unassigned_customer` (4,739 lines, 6,361,734,300 VND) and `is_off_territory` (0) ([A-DQ09](../quality/assumptions_log.md#a-dq09--territory-mapping-ends-at-the-resign-date)).
- **On-time** is recomputed from the delivery dates (14,628 lines); the stored value is kept as `source_ontime_flag` (14,451 lines), so the 177 differences stay visible ([A-DQ20](../quality/assumptions_log.md#a-dq20--distributor-fill-rate-and-on-time-kpis)).
- **Targets** keep both plan versions (v1 1,332, v2 618). `is_latest` marks the plan of record: 1,284 rows ([A-DQ18](../quality/assumptions_log.md#a-dq18--sales-target-v1-h2-rows-of-resigned-employees)).
- **Returns on undelivered lines**: 0 (DQ16), kept as a tested flag.
- **The bridge** uses `promotion_id` as a natural key; there is no `dim_promotions` yet.

## Marts

| Mart | Page | Grain | Rows | Main measures |
|---|---|---|---|---|
| `mart_sales_monthly` | BR1 Sales performance | month × region × channel × product | 9,936 = 12 months × 828 combinations | `net_revenue`, `margin_amount`, `prev_month_net_revenue` |
| `mart_sales_vs_target` | BR2 Sales vs target | plan scenario × month × employee | 2,622 = v1 1,335 + latest 1,287 | `target_revenue`, `actual_revenue`, `revenue_achievement_pct`, `post_resign_revenue` |
| `mart_distributor_performance` | BR3 Distributor service | month × distributor | 1,656 = 12 months × 138 distributors | `fill_rate_pct`, `on_time_pct`, `avg_delay_days`, `cancelled_lines` |

> Row-level percentages must not be averaged. Each mart stores the sums behind its rates, so Power BI recomputes every rate as a ratio of sums.

**`mart_sales_monthly`** ([A-BR1-01](../quality/assumptions_log.md#a-br1-01--region-and-mom--in-mart_sales_monthly))

- Region is the selling rep's region on the order date, the same as in `mart_sales_vs_target`, so both pages show the same regional totals.
- Every combination that sold in the year has a row for all 12 months (0 when nothing sold), so month-over-month % is correct at any level: Σ `net_revenue` / Σ `prev_month_net_revenue` − 1.

**`mart_sales_vs_target`**

- `plan_scenario` is `v1` (the original plan) or `latest` (v1 for January–June, v2 for July–December, [A-DQ18](../quality/assumptions_log.md#a-dq18--sales-target-v1-h2-rows-of-resigned-employees)). **Filter on one scenario before summing**: the actuals are in both.
- Post-resign sales are not credited to the resigned rep; they are shown as `post_resign_revenue` ([A-BR2-02](../quality/assumptions_log.md#a-br2-02--post-resign-sales-and-targets)).
- New customers show target and actual side by side with no achievement %, because the target is not plausible ([A-BR2-01](../quality/assumptions_log.md#a-br2-01--new-customer-actual), DQ21). Each scenario has 3 `UNKNOWN` rows without a target: the 15 new customers (January–March) who never ordered, so have no rep.
- The 3 Area Managers have no target and no sales, so no rows ([A-BR2-03](../quality/assumptions_log.md#a-br2-03--employees-with-no-target)).

**`mart_distributor_performance`**

- Fill rate, on-time % and delays exclude cancelled lines, which are counted on their own ([A-DQ20](../quality/assumptions_log.md#a-dq20--distributor-fill-rate-and-on-time-kpis)). Full year: fill rate 84.82 %, on-time 40.64 %.
- All 138 distributors have a row every month, so the 13 inactive ones ([A-BR3-01](../quality/assumptions_log.md#a-br3-01--inactive-distributors)) and months without orders stay visible.

## Reconciliation

Two error-level tests compare every total on each build and return one row per total that is off (0 rows = pass). The actual values below come from the full rebuild on 2026-12-10.

### Facts

[`assert_gold_facts_reconcile`](../../vietdist_dbt/tests/dwh/assert_gold_facts_reconcile.sql) checks that fact = staging = the expected raw figure. Amounts in VND.

| Check | Expected | Actual (fact) | Test |
|---|---|---|---|
| Sales net | 158,957,563,200 | 158,957,563,200 | `assert_gold_facts_reconcile` |
| Distributor gross | 176,020,881,530 | 176,020,881,530 | `assert_gold_facts_reconcile` |
| Distributor delivered | 149,284,908,690 | 149,284,908,690 | `assert_gold_facts_reconcile` |
| Returns | 1,308,971,000 | 1,308,971,000 | `assert_gold_facts_reconcile` |
| Targets v1 | 279,998,400,000 | 279,998,400,000 | `assert_gold_facts_reconcile` |
| Targets v2 | 139,998,000,000 | 139,998,000,000 | `assert_gold_facts_reconcile` |
| Targets latest | 279,996,800,000 | 279,996,800,000 | `assert_gold_facts_reconcile` |

The first six were also summed directly on the raw tables after the rebuild, with the same results. "Targets latest" is a Silver rule (A-DQ18), so raw has no figure for it.

### Marts vs facts

[`assert_marts_reconcile`](../../vietdist_dbt/tests/dwh/assert_marts_reconcile.sql) runs 22 checks: mart = fact = expected. BR2 checks run once per plan scenario. Where the expected value is marked *fact*, raw has no separate figure and the mart is compared with the fact.

| Check | Expected | Actual (mart) | Test |
|---|---|---|---|
| BR1 net revenue (VND) | 158,957,563,200 | 158,957,563,200 | `assert_marts_reconcile` |
| BR1 margin (VND) | 55,112,473,300 (*fact*) | 55,112,473,300 | `assert_marts_reconcile` |
| BR1 order lines | 119,101 | 119,101 | `assert_marts_reconcile` |
| BR1 post-resign revenue (VND) | 736,436,300 | 736,436,300 | `assert_marts_reconcile` |
| BR2 actual + post-resign revenue, v1 / latest (VND) | 158,957,563,200 | 158,957,563,200 / 158,957,563,200 | `assert_marts_reconcile` |
| BR2 post-resign revenue, v1 / latest (VND) | 736,436,300 | 736,436,300 / 736,436,300 | `assert_marts_reconcile` |
| BR2 quantity incl. post-resign, v1 / latest | 7,455,076 (*fact*) | 7,455,076 / 7,455,076 | `assert_marts_reconcile` |
| BR2 actual new customers, v1 / latest | 82 | 82 / 82 | `assert_marts_reconcile` |
| BR2 target revenue, v1 (VND) | 279,998,400,000 | 279,998,400,000 | `assert_marts_reconcile` |
| BR2 target revenue, latest (VND) | 279,996,800,000 | 279,996,800,000 | `assert_marts_reconcile` |
| BR2 target quantity, latest | 15,554,795 (*fact*) | 15,554,795 | `assert_marts_reconcile` |
| BR3 order lines | 35,945 | 35,945 | `assert_marts_reconcile` |
| BR3 cancelled lines | 1,740 | 1,740 | `assert_marts_reconcile` |
| BR3 gross amount (VND) | 176,020,881,530 | 176,020,881,530 | `assert_marts_reconcile` |
| BR3 delivered amount (VND) | 149,284,908,690 | 149,284,908,690 | `assert_marts_reconcile` |
| BR3 fill rate, cancelled excluded | 84.82 % | 84.82 % | `assert_marts_reconcile` |
| BR3 on-time, cancelled excluded | 40.64 % | 40.64 % | `assert_marts_reconcile` |
| BR3 rows (138 distributors × 12 months) | 1,656 | 1,656 | `assert_marts_reconcile` |

## Test results

The full `dbt build` (2026-12-10) runs 382 tests: **379 pass, 3 warn, 0 error**. With the 26 models and the seed, dbt reports PASS = 406, WARN = 3, ERROR = 0, TOTAL = 409.

| Group | Tests | Pass | Warn |
|---|---|---|---|
| Staging (Silver) | 185 | 182 | 3 |
| Seed `label_translations` | 4 | 4 | 0 |
| Dimensions | 54 | 54 | 0 |
| Facts | 73 | 73 | 0 |
| Bridge | 9 | 9 | 0 |
| Marts | 47 | 47 | 0 |
| Singular Gold tests (`tests/dwh/`: SCD2, spot checks, reconciliation) | 10 | 10 | 0 |
| **Total** | **382** | **379** | **3** |

The 3 warnings are the known Silver issues at their exact count; each becomes an error if its count changes:

| Warning | Count | Issue |
|---|---|---|
| `warn_stg_sales_transactions_post_resign_sale` | 547 | Sales dated after the rep resigned (DQ08) |
| `warn_stg_territory_mapping_resigned_rep` | 196 | Customers still mapped to a resigned rep (DQ09) |
| `warn_stg_distributor_orders_ontime_mismatch` | 177 | Stored `ontime_delivery` disagrees with the dates (DQ20) |

Every DQ issue maps to named tests: see the [test coverage table](../quality/data_issues.md#test-coverage).
