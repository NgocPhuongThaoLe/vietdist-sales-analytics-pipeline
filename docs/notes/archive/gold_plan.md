# VietDist – Phase 3 (Gold) Plan: v0.3.2 → v0.4.0

**Goal:** build the Gold layer (star schema) in dbt on top of the Silver staging models: 5 dims, 4 facts, 1 bridge and 3 marts (one per Power BI page). Every amount must reconcile to raw to the VND.

**Working style:** Claude Code writes the code from prompts F–J. I review every diff, run `dbt build`, commit and tag. Claude reviews the results.
**Decisions:** all rules (A-DQ20, A-G01…A-G05, A-BR2-01…03, A-BR3-01) are in `docs/quality/assumptions_log.md` (v0.3.1).

> This version replaces the earlier draft. It changes three things:
> - **Resigned employees (A-G05):** each one gets a closing `Resigned` row, so SCD2 has **127** rows, not 119. With the old rule the 547 post-resign sales had no employee row.
> - **`dim_distributors`:** now has `is_inactive` (13 distributors, A-BR3-01).
> - **BR3:** `is_inactive` is based on status, so there is no N-month rule.

---

## Overview

| Step | Output | Version | Prompt |
|---|---|---|---|
| 1 | Static dims | v0.3.2 | F |
| 2 | SCD2 `dim_employees` | v0.3.3 | G |
| 3 | Facts + bridge | v0.3.4 | H |
| 4 | Marts | v0.3.5 | I |
| 5 | Validation, docs, release | **v0.4.0** | J |

Target folder layout:

```
models/dwh/
├── dims/      dim_date, dim_products, dim_customers, dim_distributors, dim_employees
├── facts/     fact_sales, fact_distributor_orders, fact_returns, fact_targets
├── bridges/   bridge_promotion_product
└── marts/     mart_sales_monthly, mart_sales_vs_target, mart_distributor_performance
```

Conventions used in every step:
- Materialize as tables (`+materialized: table` for `dwh` in `dbt_project.yml`).
- Surrogate keys come from `dbt_utils.generate_surrogate_key`. The unknown member has SK `'-1'` and name `'UNKNOWN'` (A-G03).
- Vietnamese values are kept, and each one gets an English `*_en` column next to it (A-G04).
- Each model has a `.yml` with a description, column docs and tests.

---

## Step 1 – Static dims → v0.3.2 · Prompt F

**Why:** fact tables need a surrogate key for each lookup entity. A dim row for every key means facts never lose rows in an inner join.

| Model | Type | Key content | Expected rows |
|---|---|---|---|
| `dim_date` | generated | One row per day from 2024-01-01 to 2025-01-02 (DQ19: deliveries in early 2025). Columns: `date_key`, day, week, month, quarter, year, `is_weekend`, `month_start`. 9999-12-31 is never a key. | **368** (366 + 2) |
| `dim_products` | Type 1 | List price, cost price (used for margin), category + `category_en` | staging + 1 |
| `dim_customers` | Type 1 | Territory = `Unmapped` for the 157 Inactive customers (DQ10) | staging + 1 |
| `dim_distributors` | Type 1 (A-G02) | `supervisor_employee_id`, `is_inactive` = status 'Inactive' (A-BR3-01) | staging + 1 |

Each dim also gets an **unknown member row** (`'-1'` / `'UNKNOWN'`).

**Tests**
- [ ] SK `unique` + `not_null` on every dim.
- [ ] Row count = staging + 1 (`dbt_utils.equal_rowcount` with an offset, or a singular test).
- [ ] `dim_date` = 368 rows, with no gap between min and max date.
- [ ] `accepted_values` on every `*_en` column.
- [ ] `dim_customers`: territory = `Unmapped` → **warn** if ≠ 157.
- [ ] `dim_distributors`: `is_inactive = true` → 13.

**Done when:** `dbt build -s dwh` is green and row counts match staging. Then commit and tag **v0.3.2**.

---

## Step 2 – SCD2 `dim_employees` → v0.3.3 · Prompt G

**Approach (A-G01):** SCD2 is built in a model from the v1/v2 employee versions plus `stg_employee_changes`, not with a dbt snapshot. Snapshots record changes over time as they are observed; here the history is already in the source.

**Columns:** `employee_sk` (= employee_id + valid_from), `employee_id`, region, team, status, `resign_date`, `valid_from`, `valid_to` (9999-12-31 = open), `is_current`.

**Rules**
- **Transfers (5, DQ11):** the old row ends on 2024-06-30. A new row with the new region/team starts on 2024-07-01.
- **Resignations (8, A-G05):** the active row ends at `resign_date`. A `Resigned` row then runs from `resign_date + 1` to 9999-12-31.
- **Everyone else:** one open row.

**Expected rows:** 114 + 5 + 8 = **127** (+ 1 unknown). Query 7 confirms this.

**Tests**
- [ ] No overlapping periods per employee.
- [ ] No gaps between periods per employee.
- [ ] Exactly one `is_current = true` per employee.
- [ ] 5 employees have a transfer row, and 8 have a `Resigned` row.
- [ ] Spot check: a transferred rep's region on 30 Jun ≠ the region on 1 Jul.
- [ ] All 547 post-resign sale lines match a `Resigned` row on their order date.

**Docs:** fill README §IV.D (SCD Type 2 Validation) with an expected/actual table like §IV.E.

**Done when:** all SCD2 tests pass and the 2,272 lines / 2.92 bn VND from DQ11 land on the new region. Then commit and tag **v0.3.3**.

---

## Step 3 – Facts + bridge → v0.3.4 · Prompt H

| Model | Grain | Key points | Expected |
|---|---|---|---|
| `fact_sales` | order line | FKs → dim_date, dim_customers, dim_products, dim_employees (**the SCD2 row valid on order_date**). Margin = net − qty × cost price. Flags: `is_post_resign_sale` (547), `is_unassigned_customer` (4,739 lines / 6,361,734,300 VND), `is_off_territory` (0). | staging rows |
| `fact_distributor_orders` | order line | ordered/delivered qty, gross/delivered amount, `is_on_time` (recomputed) + `source_ontime_flag` (diff 177, A-DQ20), `is_cancelled` (1,740) | 35,945 |
| `fact_returns` | return line | linked to the sales line; `is_return_on_undelivered` (expected 0, DQ16) | 3,665 |
| `fact_targets` | employee × month × version | v1 + v2, `is_latest`, `valid_from/to`; employee key = the SCD2 row valid at the start of the target month | 1,950 |
| `bridge_promotion_product` | promotion × product | – | 145 |

SCD2 join pattern:
```sql
join dim_employees e
  on s.employee_id = e.employee_id
 and s.order_date between e.valid_from and e.valid_to
```

**Tests**
- [ ] PK `unique` on every fact.
- [ ] `relationships` from every FK to its dim: 0 orphans, and the DQ19 dates resolve in dim_date.
- [ ] Each flag count matches the exact value in the table above.
- [ ] **Reconciliation (error severity):**

| Measure | Expected (VND) |
|---|---|
| Sales net | 158,957,563,200 |
| Distributor gross | 176,020,881,530 |
| Distributor delivered | 149,284,908,690 |
| Returns | 1,308,971,000 |
| Targets v1 | 279,998,400,000 |
| Targets v2 | 139,998,000,000 |
| Targets latest | 279,996,800,000 |

**Done when:** every amount above matches raw to the VND, with 0 orphan FKs. Then commit and tag **v0.3.4**.

---

## Step 4 – Marts → v0.3.5 · Prompt I

There is one mart per Power BI page.

| Mart | BR | Grain | Measures |
|---|---|---|---|
| `mart_sales_monthly` | BR1 | month × region × channel × category × product | net revenue, margin, MoM % |
| `mart_sales_vs_target` | BR2 | month × employee × `plan_version` (v1, latest) | actual revenue/qty credited to the selling rep (region from SCD2 on the order date), achievement %, v1 vs latest delta. `post_resign_revenue` is shown separately and not credited (A-BR2-02). New customers: target and actual (by `join_date`, 82) side by side, **with no %** (A-BR2-01, DQ21). The 3 Area Managers have no rows (A-BR2-03). |
| `mart_distributor_performance` | BR3 | month × distributor | fill rate and on-time % (both **excluding Cancelled**, A-DQ20), average delay days, cancelled lines, `is_inactive` (A-BR3-01) |

**Tests**
- [x] Mart totals = fact totals (net revenue, latest target).
- [x] Revenue achievement is never NULL where the target > 0.
- [x] `actual_new_customers` = 82.

**Done when:** each mart answers its BR questions in one SELECT. Save 2–3 example queries in `analyses/`. Then commit and tag **v0.3.5**.

---

## Step 5 – Validation, docs, release → v0.4.0 · Prompt J

- [x] Run a full rebuild from scratch: drop the schemas, load raw, then `dbt build`. Record PASS/WARN/ERROR and the run time.
- [x] Run `dbt docs generate` and save a lineage screenshot to `images/`.
- [x] Write a new `docs/layers/gold_layer.md`, structured like `silver_layer.md`.
- [x] Update the README: §III.D, §IV.B (reconciliation table), §IV.D (SCD2) and the status table (Gold = Done). In A-DQ09, change "will be applied" to "is applied".
- [x] `pain_points.md`: add the Gold-phase pain points (manual runs and no schedule are the reasons for Airflow).
- [ ] Add a changelog row. Claude reviews the zip, then tag **v0.4.0**.

> README Gold went into §III.C, not §III.D.

---

## After Gold

| Phase | Version |
|---|---|
| Power BI: 3 core pages (sales, sales vs target, distributor service) + screenshots + README §VI → **start applying** | 1.0.0 |
| Airflow (Docker): ingest → dbt build → tests; retries; freshness thresholds | 1.1.0 |
| GitHub Actions CI (dbt build, SQLFluff, pytest); returns + promotions pages | 1.2.0 |

## Risks

| Risk | Mitigation |
|---|---|
| The SCD2 join on order_date gives the wrong row or no row | Test it on a transferred rep around 1 Jul and on the 547 post-resign lines **before** building the marts. |
| Reconciliation is off by small amounts | Compare at line level against staging first, then the totals. |
| The schedule slips | Timebox rule: if a step runs 1.5× over, cut scope (e.g. drop `mart_sales_monthly` and let Power BI read `fact_sales`) and log it. |
| Vietnamese text shows as mojibake in psql output | Set `[Console]::OutputEncoding = [System.Text.Encoding]::UTF8` before running. |