# Assumptions Log

Business rules chosen where the source data allows more than one reading. Each entry states the decision, why it was made, the evidence, and where it is applied. Counts come from the scripts in [`sql/profiling/`](../../sql/profiling/); related issues are in [`data_issues.md`](data_issues.md).

| ID | Assumption | Status | Decided |
|---|---|---|---|
| A-DQ08 | Resign date rule | Decided | 2026-11-28 |
| A-DQ09 | Territory: mapping ends at the mapped rep's resign date; credit the selling rep | Decided | 2026-11-28 |
| A-DQ18 | Sales target: v1 H2 rows of resigned employees are superseded by v2 (option a) | Decided | 2026-11-28 |
| A-T01 | Only v1 and v2 in the sample; the version logic handles further versions | Decided | 2026-11-28 |
| A-DQ20 | Distributor KPIs: fill rate and on-time exclude Cancelled lines; on-time is derived from the dates | Decided | 2026-12-05 |
| A-G01 | `dim_employees` SCD2 is built in a model from SRC07 + Change_Log, not with a dbt snapshot | Decided | 2026-12-05 |
| A-G02 | `dim_distributors` is Type 1 (no history in the source) | Decided | 2026-12-05 |
| A-G03 | Surrogate keys and unknown members | Decided | 2026-12-05 |
| A-G04 | Vietnamese values kept; English labels in `*_en` columns | Partly done | 2026-12-05 |
| A-G05 | Resigned employees get a closing `Resigned` SCD2 row | Decided | 2026-12-05 |
| A-BR1-01 | Sales mart: region = the selling rep's SCD2 region; dense month grid for MoM % | Decided | 2026-12-09 |
| A-BR2-01 | New customers: actual by `join_date`; no achievement % (target not plausible, DQ21) | Decided | 2026-12-05 |
| A-BR2-02 | Post-resign sales are not credited to the resigned rep's target | Decided | 2026-12-05 |
| A-BR2-03 | Employees with no target (3 Area Managers): no rows in the target mart | Decided | 2026-12-05 |
| A-BR2-04 | Targets of reps who resigned during the year are kept as issued | Decided | 2026-12-14 |
| A-BR3-01 | Inactive distributor = SRC06 `status = 'Inactive'` | Decided | 2026-12-05 |
| A-PBI-01 | Power BI: default plan scenario `latest`, one scenario at a time; v1 achievement from the v1 scenario | Decided | 2026-12-10 |
| A-PBI-02 | Power BI: achievement colour bands are fixed (≥ 100 % / 70–< 100 % / < 70 %), not relative | Decided | 2026-12-10 |
| A-PBI-03 | Power BI: inactive distributors only in their own list, not in the service visuals | Decided | 2026-12-10 |
| A-PBI-04 | Power BI: default period = full year; MoM % = last month of the selection | Decided | 2026-12-10 |
| A-PBI-05 | Power BI: Sales Supervisors in totals, but apart from the rep table and colour bands | Decided | 2026-12-10 |
| A-PBI-06 | Power BI: distributor table sorted by on-time %, not fill rate | Decided | 2026-12-11 |

---

## A-DQ08 – Resign date rule

**Issue:** [DQ08](data_issues.md) – sales recorded for employees after they resigned.

**Decision**
- `resign_date` (SRC07 `Employee_v2_Adjustment`) is the true end of employment.
- `Change_Log.effective_date` (2024-07-01 for every row) is the date HR recorded the change in a batch update. It is not the resign date.
- Rule: `is_post_resign_sale = order_date > resign_date`. The resign day itself counts as worked.
- Sales are **flagged, never dropped**. Total net revenue must still reconcile to raw.
- SCD2 (`dim_employees`, Phase 3): a resigned employee's active row ends at `resign_date`; a closing `Resigned` row runs from `resign_date + 1` to 9999-12-31 ([A-G05](#a-g05--closing-resigned-row-in-dim_employees)).
- Transferred employees change region on `Change_Log.effective_date` (2024-07-01). This is the same column rejected above as a resign date. For transfers the other data agree with it, so it is used there: for all 5 transfers SRC07 v2 `effective_date` is also 2024-07-01, the last sale before it is on or before 2024-06-30 and the first sale after it is between 2024-07-01 and 2024-07-05 (`gold_decisions_check.sql` query 6, run 2026-12-05). For resignations the data disagree with it: every resigned rep stopped selling before 1 July.

**Evidence** (`sql/profiling/dq08_resign_rule.sql`, run 2026-11-28 on raw batch `cdaee7385083`)

| Measure | Chosen rule: `order_date > resign_date` | Rejected rule: `order_date >= 2024-07-01` |
|---|---|---|
| Sales lines flagged | 547 | 0 |
| Net amount flagged (VND) | 736,436,300 | 0 |

- 8 resigned employees, 4,336 sales lines in total. Their resign dates fall between 2024-05-24 and 2024-06-18; the latest sale of any of them is 2024-06-30. The 1-July rule would therefore flag nothing and hide the issue.
- Per employee (chosen rule):

| Employee | resign_date | Sales lines | Flagged lines |
|---|---|---|---|
| EMP1035 | 2024-06-03 | 966 | 161 |
| EMP1046 | 2024-06-10 | 781 | 79 |
| EMP1048 | 2024-06-18 | 572 | 45 |
| EMP1051 | 2024-06-18 | 1,184 | 108 |
| EMP1054 | 2024-05-24 | 125 | 37 |
| EMP1070 | 2024-06-01 | 476 | 62 |
| EMP1075 | 2024-06-09 | 142 | 33 |
| EMP1100 | 2024-05-29 | 90 | 22 |
| **Total** | | **4,336** | **547** |

- Reconciliation baseline: SRC01 has 119,101 lines and 158,957,563,200 VND net (about 159 bn). Flagging keeps all of them.

**Where it is applied**
- Silver: `is_post_resign_sale` on the sales staging model; warn-level test that the flagged count is 547; test that staging net revenue equals raw.
- Gold: `dim_employees` SCD2 validity dates as above; `fact_sales` carries the flag.

---

## A-DQ09 – Territory mapping ends at the resign date

**Issue:** [DQ09](data_issues.md) – sales by a rep who is not the customer's mapped rep; [DQ11](data_issues.md) – SRC08 not updated for the July transfers.

**Status:** Decided 2026-11-28. `stg_territory_mapping` passes SRC08 through unchanged; the rule is applied in Gold (`fact_sales`, `mart_sales_vs_target`).

**Decision**
- A territory mapping ends at the mapped rep's resign date. Revenue is credited to the **selling rep**.
- Crediting (Gold, `mart_sales_vs_target`): the selling rep (SRC01 `employee_id`) and that rep's SCD2 region on the order date, not the SRC08 territory, because SRC08 was never updated after the resignations and the July transfers (DQ09, DQ11).
- Two flags in Gold `fact_sales`:
  - `is_off_territory` = the mapping is active on the order date (the mapped rep never resigned, or `order_date <= ` the mapped rep's `resign_date`) **and** the mapped rep <> the selling rep. Expected **0**.
  - `is_unassigned_customer` = the customer's mapped rep resigned before the order date (`order_date > resign_date`), regardless of who sold. Expected **4,739** lines (6,361,734,300 VND).
- Breakdown: 4,739 = **4,192** sold by another rep (the DQ09 lines) + **547** sold by the resigned mapped rep himself (the DQ08 lines, which also carry `is_post_resign_sale`).
- Amount check: 6,361,734,300 VND = 5,625,298,000 (DQ09 lines) + 736,436,300 (DQ08 lines).
- `is_off_territory` is expected to be 0 in this sample. It is kept as an error-level test so that a future mapping file with real out-of-area selling is caught.
- The flags are independent: `is_unassigned_customer` describes the customer's state on the order date, `is_post_resign_sale` the seller's. The 547 overlap is real, not double counting.

**Check** (`sql/profiling/territory_flags_check.sql`, run 2026-11-28 on the staging views built from raw batch `cdaee7385083`)

| Measure | Expected | Actual |
|---|---|---|
| `off_territory_lines` | 0 | 0 |
| `unassigned_customer_lines` | 4,739 | 4,739 |
| `unassigned_customer_net_vnd` | – | 6,361,734,300 |
| `unassigned_sold_by_other_rep` (DQ09 lines) | 4,192 | 4,192 |
| `unassigned_sold_by_mapped_rep` (DQ08 lines) | 547 | 547 |
| `seller_differs_from_mapped_rep` (SRC08 as delivered) | – | 4,192 |

**Facts** (`sql/profiling/off_territory_sales.sql`, `sql/profiling/territory_vs_transfers.sql`, run 2026-11-28 on raw batch `cdaee7385083`; dbt test `warn_stg_territory_mapping_resigned_rep`)

- SRC08 has one version (v1, 2024-01-01 to 9999-12-31) and was never updated in 2024.
- 4,192 sales lines (5,625,298,000 VND) are sold by a rep other than the mapped rep, all in July–December.
- Every one of them is to a customer mapped to one of the 8 resigned employees, ordered from 2024-07-01 on. All resign dates fall between 2024-05-24 and 2024-06-18 (`data_period.sql`).
- 196 customers in SRC08 are mapped to a resigned rep (`warn_stg_territory_mapping_resigned_rep`).
- The 5 transferred reps are not a cause: 0 off-territory lines are mapped to them.

**Options considered** (before the decision)

| Option | Rule | Lines flagged `is_off_territory` |
|---|---|---|
| (a) SRC08 as delivered | Flag when the seller differs from the SRC08 rep | 4,192 |
| (b) Mapping ends at resign date | A customer whose mapped rep resigned before the order date has no valid mapping, so the line is not flagged (it could get its own flag, e.g. `is_orphaned_territory`) | 0 |

Option (b) was chosen, with the separate flag named `is_unassigned_customer`.

**Where it is applied**
- `fact_sales`: `is_off_territory`, `is_unassigned_customer`.
- `mart_sales_vs_target`: revenue is credited to the selling rep (`employee_id`, `actual_revenue`), with the `region` and `team` of that rep's SCD2 row on the order date.
- Tests: `fact_sales_off_territory_0` (count = 0, error) and `fact_sales_unassigned_customer_4739` (count = 4,739, warn).

---

## A-DQ18 – Sales target: v1 H2 rows of resigned employees

**Issue:** [DQ18](data_issues.md) – target versions overlap for July–December.

**Status:** Decided 2026-11-28 – option (a).

**Decision**
- The 48 v1 H2 rows (months 7–12) of the 8 resigned employees are **superseded** by the v2 re-plan.
- Reason: v2 re-plans the whole H2 and re-assigned almost exactly their target to the other 103 reps (+10,742,200,000 VND vs 10,743,800,000 VND removed); keeping them would double-count about 10.7 bn VND of H2 target. All 8 resigned before July.
- Rule: months 1–6 → v1 `is_latest = true`; months 7–12 → v2 `is_latest = true`, all v1 rows `false` (including the 48). Expected latest rows = **1,284**.
- Dates (raw SRC02): v1 `version_date` 2024-01-05, `effective_from` 2024-01-01; v2 `version_date` 2024-07-03, `effective_from` 2024-07-01. `valid_from` / `valid_to` use `version_date` because they record when a plan was the plan of record (v2 did not exist before 2024-07-03, so v1 H2 rows are valid until 2024-07-02), while `effective_from` says which months a plan covers; `is_latest` answers "final target for the month", so July 1–2 sales are still measured against v2.

**Facts** (`sql/profiling/target_overlap.sql`, run 2026-11-28 on raw batch `cdaee7385083`)

| Measure | v1 (`Plan_v1_Original`) | v2 (`Plan_v2_Adjustment_H2`) |
|---|---|---|
| Rows | 1,332 | 618 |
| Employees | 111 | 103 |
| Rows months 1–6 | 666 | 0 |
| Rows months 7–12 | 666 | 618 |
| Target revenue months 7–12 (VND) | 139,999,600,000 | 139,998,000,000 |

- `plan_version` agrees with `_sheet_name` on every row (`version_sheet_mismatch = 0`); 0 duplicates on (`plan_version`, `employee_id`, `year`, `month`); every v2 employee-month also exists in v1 (`v2_months_missing_in_v1 = 0`).
- 618 v1 H2 rows are replaced by a v2 row. The other **48 v1 H2 rows** (6 months × 8 employees) have no v2 row. The 8 employees are exactly the resigned employees in SRC07 `Employee_v2_Adjustment` (`resigned_with_v2_rows = 0`, `without_v2_not_resigned = 0`): EMP1035, EMP1046, EMP1048, EMP1051, EMP1054, EMP1070, EMP1075, EMP1100.
- Those 48 rows hold 10,743,800,000 VND of target revenue. v2 raised the H2 target of the 103 remaining employees by 10,742,200,000 VND compared with their v1 H2 rows, so the H2 company total is almost unchanged. This suggests v2 moved the resigned employees' targets to the remaining reps.

**Options considered** (before the decision)

| Option | Rule | Latest rows (`is_latest = true`) | Effect |
|---|---|---|---|
| (a) Superseded | The 48 v1 H2 rows of resigned employees get `is_latest = false`; latest = v1 months 1–6 + all of v2 | 1,284 | H2 latest target = v2 total (139,998,000,000 VND). Resigned employees have no H2 target |
| (b) Kept | The 48 rows stay `is_latest = true`; latest = v1 months 1–6 + v2 + the 48 rows | 1,332 | H2 latest target includes the 10,743,800,000 VND of the 48 rows on top of v2, which already re-assigned almost the same amount |

**Where it is applied:** `stg_sales_targets_versioned` (`is_latest`, `superseded_by_version`, `valid_from`, `valid_to`), then Gold `fact_targets` and `mart_sales_vs_target`. Test: `is_latest` row count = 1,284.

---

## A-T01 – Only v1 and v2 in the sample

**Issue:** the project guide mentions a third target version (v3, October re-plan). It is not in this data: SRC02 has two sheets, `Plan_v1_Original` and `Plan_v2_Adjustment_H2` (`target_versioning_checks.sql` check 22: 2 plan versions).

**Status:** Decided 2026-11-28.

**Decision**
- Build and test for the two versions that exist. Do not invent a v3.
- `stg_sales_targets_versioned` is written so that a further version needs no code change: each version covers `effective_from` to `effective_to`; for every employee-month the latest version is the covering version with the newest `version_date`; `superseded_by_version` is the next covering version; `valid_to` is the day before that version's `version_date`.
- With a v3 covering October–December, months 10–12 would get `is_latest` on v3, the v2 rows for those months `superseded_by_version = 'v3'`, and v1 would stay superseded by v2. Not tested: there is no v3 data.

**Where it is applied:** `stg_sales_targets_versioned`. A new version also needs the sheet name added to the `plan_version` mapping in `stg_sales_targets` and to `accepted_values`; the count tests (1,950 rows, 1,284 latest) would change and fail on purpose.


---

## A-DQ20 – Distributor fill rate and on-time KPIs

**Issue:** [DQ20](data_issues.md) – no distributor line is fully delivered; all 1,740 `Cancelled` lines still have a delivered quantity and an `actual_delivery_date`; the stored `ontime_delivery` disagrees with the delivery dates on 177 lines.

**Status:** Decided 2026-12-05.

**Decision**
- **Fill rate** = Σ `qty_delivered` / Σ `qty_ordered` on lines whose `delivery_status` is not `Cancelled`. A cancelled order is not a delivery promise, so it does not count towards service quality.
- **On-time** = `actual_delivery_date <= expected_delivery_date`, recomputed in Gold as `fact_distributor_orders.is_on_time`, on lines that are not `Cancelled`. The stored value is kept as `source_ontime_flag`, so the 177 differences stay visible.
- Cancelled lines stay in `fact_distributor_orders` with `is_cancelled = true`; `mart_distributor_performance` reports them as their own measure (`cancelled_lines`).
- The KPI is always a ratio of sums, never an average of the line-level `fill_rate_pct`.

**Evidence** (`sql/profiling/gold_decisions_check.sql` queries 1–2, run 2026-12-05)

| delivery_status | Lines | Qty ordered | Qty delivered | Fill rate % | On-time (derived) | On-time (stored) |
|---|---|---|---|---|---|---|
| Cancelled | 1,740 | 457,467 | 388,259 | 84.87 | 726 | 717 |
| Delivered | 29,585 | 7,752,647 | 6,576,345 | 84.83 | 12,035 | 11,890 |
| Partial | 4,620 | 1,209,466 | 1,025,766 | 84.81 | 1,867 | 1,844 |
| **Total** | **35,945** | **9,419,580** | **7,990,370** | **84.83** | **14,628** | **14,451** |

| Scope | Fill rate % | On-time % |
|---|---|---|
| All lines | 84.83 | 40.70 |
| Excluding Cancelled (34,205 lines) | 84.82 | 40.64 |

- Derived minus stored on-time = 14,628 − 14,451 = 177 (DQ20).
- All 1,740 Cancelled lines have a delivered quantity and an actual delivery date.
- `Delivered` lines have the same fill rate as `Partial` (≈ 84.8 %), so `delivery_status` does not say whether the full quantity arrived. The KPI uses quantities, not the status.
- Excluding Cancelled changes the KPIs by less than 0.1 point in this sample. The rule is chosen for its meaning, not its effect.

**Options rejected:** (a) include Cancelled lines (mixes cancelled orders into service quality); (b) use the stored `ontime_delivery` (counts 177 early or on-time deliveries as late).

**Where it is applied:** `fact_distributor_orders` (`is_cancelled`, `is_on_time`, `source_ontime_flag`), `mart_distributor_performance`. Tests: `is_on_time` differs from `source_ontime_flag` on exactly 177 lines (warn); mart fill rate equals the ratio recomputed from the fact (error).

---

## A-G01 – SCD2 built in a model, not a dbt snapshot

**Status:** Decided 2026-12-05.

**Decision:** `dim_employees` is a dbt model that builds the 2024 history from SRC07 (employee versions v1/v2, `resign_date`) and the SRC07 Change_Log (`stg_employee_changes`).

**Why:** a dbt snapshot records a change only when it sees the source change between two runs. It cannot rebuild history that happened before its first run, and all 2024 changes are already in the files. The model rebuilds the full history from the change records on every run.

**Later:** once new monthly files arrive (Airflow phase), a snapshot on `stg_employees` can track changes from then on.

---

## A-G02 – `dim_distributors` is Type 1

**Status:** Decided 2026-12-05. Trade-off.

**Decision:** SRC06 has one state per distributor and no dated changes (no supervisor or region history), so `dim_distributors` is Type 1. README §I.E said Type 2 and is corrected.

**Effect:** a distributor's region and supervisor are today's values for all 2024 orders. If a future SRC06 carries change dates, the dim moves to SCD2 like `dim_employees`.

---

## A-G03 – Surrogate keys and unknown members

**Status:** Decided 2026-12-05.

**Decision**
- Surrogate keys use `dbt_utils.generate_surrogate_key` (md5 of the business key), so they are stable across rebuilds.
- Type 1 dims hash the business key (`customer_id`, `product_id`, `distributor_id`); `dim_employees` (SCD2) hashes `employee_id` + `valid_from`.
- Every dim has one unknown member row: key `'-1'`, text columns `'UNKNOWN'`. A fact row whose business key finds no dim row gets `'-1'`; a test checks that each fact has 0 such rows.
- `dim_date` uses `date_key` = `yyyymmdd` integer.

---

## A-G04 – Vietnamese values, English labels

**Status:** Partly done (decided 2026-12-05; checked against Gold 2026-12-14, see *What is built* below).

**Decision:** Gold keeps every Vietnamese source value unchanged (the value as delivered is the audit trail). Categorical columns get an English twin `*_en`, used by Power BI:

| Column | Vietnamese → English |
|---|---|
| region | Miền Bắc → North, Miền Trung → Central, Miền Nam → South |
| customer_type | Tạp hóa → Grocery store, Siêu thị → Supermarket, Cửa hàng tiện lợi → Convenience store, Nhà hàng → Restaurant, Canteen → Canteen, Online Seller → Online seller |
| category | Thực phẩm → Food, Thức uống → Beverages, Gia dụng → Household, Chăm sóc cá nhân → Personal care |
| tier | Nhà phân phối cấp 1 → Tier 1 distributor, Đại lý cấp 2 → Tier 2 agent, Điểm bán lẻ → Retail outlet |
| payment_method | Tiền mặt → Cash, Chuyển khoản → Bank transfer, Công nợ → Credit |
| change_type | Nghỉ việc → Resigned, Chuyển vùng → Region transfer |
| gender | Nam → Male, Nữ → Female |

An `accepted_values` test on every `*_en` column fails if a new source value has no label.

**What is built (checked 2026-12-14):**
- In Gold: `region_en` (`dim_customers`, `dim_distributors`, `dim_employees` and the three marts), `customer_type_en` (`dim_customers`), `tier_en` (`dim_distributors`, `mart_distributor_performance`), `change_type_en` (`dim_employees`), all from the seed `label_translations`; `category_en` (`dim_products`, `mart_sales_monthly`).
- `category_en` is set in the model (a `CASE` in `dim_products.sql`), not from the seed; the seed's `product_category` rows are not read by any model.
- Not in Gold: no `payment_method_en` (`fact_sales` keeps only `payment_method`) and no `gender_en` (`dim_employees` has no `gender` column). Neither is used by the report.

---

## A-G05 – Closing `Resigned` row in `dim_employees`

**Issue:** with `valid_to = resign_date` only, the 547 post-resign sales (A-DQ08) would have no employee row valid on their order date, so they would fail the `fact_sales` → `dim_employees` relationship test or lose their employee.

**Status:** Decided 2026-12-05.

**Decision**
- A resigned employee's last active row ends at `resign_date` (the resign day counts as worked, A-DQ08).
- A closing row with `status = 'Resigned'`, the same region and team, runs from `resign_date + 1` to 9999-12-31. It is the employee's `is_current` row.
- Every order date then matches exactly one row; the 547 lines join to a `Resigned` row, which agrees with `is_post_resign_sale`.

**Expected rows** (`gold_decisions_check.sql` query 7, run 2026-12-05): 114 employees + 5 transfer rows + 8 `Resigned` rows = **127**, plus 1 unknown member.

**Tests:** no overlapping or missing days per employee; one `is_current` row per employee; every `is_post_resign_sale` line joins to a `Resigned` row and no other line does (error).

---
## A-BR1-01 – Region and MoM % in `mart_sales_monthly`

**Issue:** BR1 asks for net revenue by region, and for month-over-month change. Two readings of "region" exist, and MoM % needs a previous month that is not always there.

**Status:** Decided 2026-12-09.

**Decision**
- **Region = the selling rep's region on the order date** (`fact_sales.employee_sk` → SCD2 `dim_employees`), not the customer's region. It is the same region as `mart_sales_vs_target`, so the BR1 and BR2 pages show the same regional totals, and the 2,272 July+ lines (2,921,796,400 VND) of the 5 transferred reps land on their new region (DQ11). The customer's region equals the stored SRC01 `region` (DQ14); most of those 2,272 lines are to customers still in the old region, so a customer-geography view would differ for exactly those lines. It can be added later from `fact_sales` → `dim_customers` if the business asks.
- **Dense grid:** every region × channel × product that sold in the year gets a row for every month of the sales period, with 0 when nothing sold. `prev_month_net_revenue` is then complete, and MoM % = Σ `net_revenue` / Σ `prev_month_net_revenue` − 1 is correct at any level after Power BI sums the rows. The first month has `prev_month_net_revenue` NULL.
- **Net revenue** = `net_amount` (after discount, before returns; returns are BR4). The 547 post-resign lines are included (A-BR2-02) and also shown as `post_resign_net_revenue`.

**Option rejected:** customer region (matches the raw file, but then the BR1 and BR2 pages disagree by region and the DQ11 transfers stay in the old region).

**Where it is applied:** `mart_sales_monthly`. Tests: unique grain, reconciliation to `fact_sales` (`tests/dwh/assert_marts_reconcile.sql`).

---

## A-BR2-01 – New-customer actual

**Issue:** SRC02 sets `target_new_customers` per rep and month, but no source says when a customer is "new". The targets are also not reachable with this customer base ([DQ21](data_issues.md)).

**Status:** Decided 2026-12-05.

**Evidence** (`gold_decisions_check.sql` queries 3, 3b, run 2026-12-05)

| Month | Target (latest) | (a) First order in SRC01 | (b) `join_date` |
|---|---|---|---|
| Jan | 791 | 1,187 | 29 |
| Feb | 810 | 168 | 25 |
| Mar | 846 | 153 | 28 |
| Apr–Dec | 794–979 per month | 11–76 per month | 0 |
| **Year** | **10,744** | **1,802** | **82** |

- SRC03 has 2,000 customers: 1,918 joined before 2024 (from 2018-01-01), 82 in 2024 (last `join_date` 2024-03-29).
- The yearly target (10,744) is more than 5 times the whole customer base, so no definition can make achievement meaningful.
- (a) counts a customer as new in the month of their first order in the data. Because the data start on 2024-01-01, 1,187 existing customers look new in January.
- (b) counts real sign-ups (`join_date`), the business meaning of "new customer".

**Decision**
- `actual_new_customers` = customers whose `join_date` falls in the month (option b). Each one is credited to the rep and region of the customer's first order; a customer with no order counts in the company total only.
- `mart_sales_vs_target` shows `target_new_customers` and `actual_new_customers` side by side but does **not** compute a new-customer achievement %. Revenue and quantity achievement are unaffected.
- The target issue is logged as DQ21 and named in the Power BI notes.

**Option rejected:** (a) first order in the data, because it measures the start of the data window, not customer acquisition.

**Note (2026-12-14, [DQ24](data_issues.md)):** `join_date` is not fully reliable. 42 of the 82 customers who joined in 2024 placed their first order before their `join_date` (638 lines, 863,196,900 VND, up to 85 days early; `dq24_sales_before_join_date.sql`). The rule is unchanged: they still count in their `join_date` month. So `actual_new_customers` counts registrations in SRC03, not first purchases; for these 42 customers the registration came after they started buying.

---

## A-BR2-02 – Post-resign sales and targets

**Issue:** the 547 post-resign lines (736,436,300 VND) fall in months where the resigned reps still have a latest (v1) target.

**Status:** Decided 2026-12-05.

**Evidence** (`gold_decisions_check.sql` query 4, run 2026-12-05)

| Month | Lines | Net (VND) | Employees | Lines with a latest target that month |
|---|---|---|---|---|
| May 2024 | 3 | 2,533,000 | 1 | 3 |
| Jun 2024 | 544 | 733,903,300 | 8 | 544 |
| **Total** | **547** | **736,436,300** | **8** | **547** |

**Decision:** post-resign sales do **not** count towards the resigned rep's achievement. `mart_sales_vs_target` shows them as a separate measure `post_resign_revenue`. Region and company totals still include them, so revenue still reconciles to raw.

**Why:** a rep who has left cannot have earned these sales; counting them would add up to 733.9m VND to the June achievement of the 8 resigned reps. The sales are real, so they stay in every total.

**Option rejected:** count them as the rep's actual (simpler, but credits people who no longer work there).

---

## A-BR2-03 – Employees with no target

**Issue:** 114 employees, 111 with target rows.

**Status:** Decided 2026-12-05.

**Evidence** (`gold_decisions_check.sql` query 5, run 2026-12-05): EMP1112, EMP1113, EMP1114, all `Area Manager`, 0 sales lines.

**Decision:** Area Managers do not sell and have no target, so they have no rows in `mart_sales_vs_target`. They stay in `dim_employees`. If a future file gives them sales, the mart shows those sales with target and achievement NULL (not 0 %).

---

## A-BR2-04 – Targets of reps who resigned during the year

**Issue:** the latest plan supersedes v1 only from July (A-DQ18), so reps who resigned before July keep their v1 targets up to June, including months after their resign date. A-BR2-02 decides about post-resign sales, not post-resign targets.

**Status:** Decided 2026-12-14.

**Evidence** (`dwh.mart_sales_vs_target`, `plan_scenario = 'latest'` and `is_after_resign_month`, logic review 2026-12-14)

| Employee | Resign date | Month | Target (latest, VND) | Credited actual | Post-resign revenue (VND) |
|---|---|---|---|---|---|
| EMP1054 | 2024-05-24 | Jun 2024 | 177,200,000 | 0 | 39,378,200 |
| EMP1100 | 2024-05-29 | Jun 2024 | 204,100,000 | 0 | 24,618,000 |
| **Total** | | | **381,300,000** | **0** | **63,996,200** |

The 6 reps who resigned in June also keep their full June target.

**Decision:** keep the targets as issued by management. Achievement is measured against the plan as issued; the mart does not remove or pro-rate a target after the resign date. `is_after_resign_month` marks the affected rows.

**Why:** the plan of record is what management issued; the H2 re-plan (v2) is where management reassigned the resigned reps' targets. Removing the two whole-month targets would move company achievement (`latest`, full year) from 56.51 % to 56.59 %.

**Option rejected:** drop or pro-rate targets after the resign date (it changes the plan as issued and makes the target total differ from SRC02).

---

## A-BR3-01 – Inactive distributors

**Issue:** BR3 asks which distributors are inactive. Two possible rules: SRC06 `status`, or no orders in the last N months.

**Status:** Decided 2026-12-05.

**Evidence** (`gold_decisions_check.sql` query 8, run 2026-12-05)

| status | Distributors | Never ordered | No order in last 3 / 6 months | Earliest last order |
|---|---|---|---|---|
| Active | 125 | 0 | 0 / 0 | 2024-11-30 |
| Inactive | 13 | 13 | – | – |

**Decision:** `is_inactive = (status = 'Inactive')`. In this sample both rules give the same 13 distributors, and the status is the business's own label. An N-month rule is not needed.

**Where it is applied:** `dim_distributors.is_inactive`, `mart_distributor_performance`. Test: inactive distributors have 0 order lines (warn).


`mart_distributor_performance` also carries `last_order_date` and `months_since_last_order` (counted to the last month of the order period), so the Power BI page can show an N-month view if the business later asks for one, without a second rule in the warehouse.

---

## A-PBI-01 – Default plan scenario on the target page

**Issue:** `mart_sales_vs_target` has every rep × month twice, once per `plan_scenario` (`v1`, `latest`), and the actuals are the same in both. Summing over both scenarios doubles the actuals and mixes two targets.

**Status:** Decided 2026-12-10.

**Decision**
- Page 2 has a **single-select** plan scenario slicer, default **`latest`** (the plan of record: v1 for January–June, v2 for July–December, [A-DQ18](#a-dq18--sales-target-v1-h2-rows-of-resigned-employees)).
- Target, Actual and Post-resign Revenue (and the new-customer measures) use `SELECTEDVALUE(plan_scenario, "latest")` and then filter to that one scenario. With no or several scenarios selected, the page falls back to `latest`, so `Achievement %` is never blank because of the scenario and the actuals are never doubled. The scenario slicer is single-select, so both scenarios are never summed.
- **v1 achievement and the delta in points** are computed on the `v1` scenario rows (Σ `actual_revenue` / Σ `target_revenue` where `plan_scenario = 'v1'`), not from the `target_revenue_v1` column on the `latest` rows. On `latest` rows that column misses the v1 H2 targets of the 8 resigned reps, who have no `latest` row in July–December: 48 rows, 10,743,800,000 VND (A-DQ18). Summed over the year it gives 269,254,600,000 VND instead of the v1 total 279,998,400,000 VND. Check `P2-09` in `pbi_expected_values.sql` shows both values.

**Expected (full year, from the reconciled mart totals in [`gold_layer.md`](../layers/gold_layer.md#marts-vs-facts)):** actual credited revenue 158,221,126,900 VND (158,957,563,200 − 736,436,300 post-resign); achievement **56.51 %** against `latest` (279,996,800,000) and **56.51 %** against `v1` (279,998,400,000). The H2 re-plan moved target between reps but left the company total almost unchanged, so the full-year delta is about 0.00 points; the delta shows up per rep and per H2 month. Confirmed on the full data (2026-12-10): `P2-06` = 0.00 points for the full year and for July 2024; `P2-09` on `latest` = 269,254,600,000 VND.

**Where it is applied:** Page 2 slicer and DAX measures (Step 2); `pbi_expected_values.sql` checks `P2-01` to `P2-09`.

---

## A-PBI-02 – Achievement colour bands

**Issue:** the rep table and the region/team visuals colour achievement %. Company achievement is about 56.5 % of the latest target (A-PBI-01), so with usual bands most reps may be red.

**Status:** Decided 2026-12-10.

**Decision**
- Fixed bands on revenue achievement %: **green ≥ 100 %**, **amber 70 % to < 100 %**, **red < 70 %**. Blank (no target) stays uncoloured.
- The bands are not moved to fit the data (no relative or percentile bands). If most reps are red, the page says so: either the reps are far below plan, or the targets are not realistic (a target data issue like [DQ21](data_issues.md)). That is a finding for README §VI.A (Key Findings), not a colour problem.
- No colour and no % on new customers (A-BR2-01).

**Check:** `pbi_expected_values.sql` checks `P2-10` to `P2-16`.

**Result (2026-12-10, full data, full year, `latest`):** 111 reps with a target: 12 green (≥ 100 %), 14 amber (70 to < 100 %), 85 red (< 70 %, 77 % of reps). Rep achievement: minimum 0.00 %, median 39.72 %, maximum 391.85 %. Company achievement (56.51 %) is above the median because a few reps far above target carry the total. The bands stay as decided.

Without the 9 Sales Supervisors (A-PBI-05, DQ22): 102 reps, 12 green, 14 amber, 76 red; minimum 7.92 %, median 41.62 %. The rest of the spread is in the source: monthly targets are almost flat across reps (coefficient of variation 0.26) while sales are not (1.29), because reps have very different customer bases (Central about 37 mapped customers per rep, South about 11). The reps at 0 % are the supervisors of DQ22; the reps above 200 % each have one very large customer (DQ23).

**Where it is applied:** conditional formatting on Page 2 (Step 4).

---

## A-PBI-03 – Inactive distributors on the service page

**Issue:** `mart_distributor_performance` keeps all 138 distributors in every month, including the 13 inactive ones ([A-BR3-01](#a-br3-01--inactive-distributors)), which have no order lines and therefore blank rates.

**Status:** Decided 2026-12-10.

**Decision**
- The service visuals (cards, monthly trend, distributor table sorted by worst fill rate, fill rate vs on-time scatter) use **active distributors only** (`is_inactive = false`, 125 distributors).
- The 13 inactive distributors are listed in **their own table** (id, name, tier, region, status, last order date: none).
- The filter changes no number: inactive distributors have 0 lines, so every sum and rate is the same with or without them. It only keeps 13 empty rows out of the table and the scatter.

**Where it is applied:** Page 3 filters (Step 4); `pbi_expected_values.sql` checks `P3-01` to `P3-07` use the same filter.

---

## A-PBI-04 – Default period and month-over-month %

**Issue:** the pages can open on the last month with data (December 2024) or on the full year, and the MoM % card needs one month to compare.

**Status:** Decided 2026-12-10.

**Decision**
- The pages open on the **full year 2024** (no month selected). The full-year totals are the ones that reconcile to raw, and the business requirements are yearly questions (sales by region, target achievement, distributor service over the year).
- The month slicer narrows any page to one or more months.
- **MoM %** = the last month in the selection against the month before it: Σ `net_revenue` / Σ `prev_month_net_revenue` − 1 for that month ([A-BR1-01](#a-br1-01--region-and-mom--in-mart_sales_monthly)). On the full year this is December against November. The card label names the month.
- Sample month for the number-by-number check: **July 2024** (first month of the v2 re-plan and of the DQ11 transfers, so `latest` and `v1` differ).

**Where it is applied:** Page 1 MoM card and the month slicer on all pages (Steps 2–4); `pbi_expected_values.sql` (`params.sample_month`).

---

## A-PBI-05 – Sales Supervisors on the target page

**Issue:** 9 Sales Supervisors have rep-sized revenue targets in SRC02 (24.16 bn VND, `latest`, full year) but SRC08 maps no customers to them ([DQ22](data_issues.md)). They sold 0.54 bn VND (2.22 %), so they sit at the bottom of the rep table and in the red band.

**Status:** Decided 2026-12-10.

**Decision**
- Cards and totals on Page 2 **keep** the supervisors: their targets are in the source, and the totals must reconcile to raw (achievement 56.51 %).
- The rep table, the region/team achievement visuals and the colour-band counts **default to Sales Rep and Senior Sales Rep** (102 reps, 61.64 %).
- The 9 supervisors are listed in **their own table**, with a note pointing to DQ22.
- It uses the existing `position` column of `mart_sales_vs_target` (`position = 'Sales Supervisor'`), taken from the employee's current row in `dim_employees`, so no model change is needed.

**Where it is applied:** Page 2 filters and the supervisors' table (Step 4).



---

## A-PBI-06 – Sort order of the distributor table

**Issue:** the plan sorted the Page 3 distributor table by worst fill rate. On the full data, fill rate is almost flat across distributors (lowest 83.08 %, all distributors 84.82 %), while on-time delivery is 40.64 %.

**Status:** Decided 2026-12-11.

**Decision:** the table is sorted by On-time % ascending (worst first). Fill rate stays as a column and in the scatter chart, so a distributor with a low fill rate is still visible.

**Where it is applied:** Page 3 distributor table (Step 4).