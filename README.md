# VietDist Sales Analytics Pipeline


## Summary
VietDist is a data pipeline and Power BI dashboard for a sales and distribution company. It turns 10 sources into one trusted place where management can see how much they sell and where, whether each rep hits the target, and which distributors deliver in full and on time.

This project builds a local, end-to-end pipeline that fixes that:
- **Load:** Python loads the 10 Excel and CSV files (~165k rows) into PostgreSQL (Docker), with hash checks and an ingest log.
- **Transform:** dbt cleans and models the data in three layers: Bronze (raw), Silver (cleaned, 24 documented data issues) and Gold (star schema with an SCD2 employee dimension, plus 3 reporting marts).
- **Test:** 382 dbt tests run on every rebuild, and net revenue reconciles to the raw files to the VND. A full rebuild takes one command.
- **Report:** a Power BI dashboard (4 pages, 43 DAX measures) answers three business questions: sales performance, sales vs target, and distributor service.

**Key finding:** the company reached only 56.5 % of its revenue target, mainly because targets were split evenly across reps instead of following each rep's customer base (see [Key Findings](#c-key-findings)).

<table>
  <tr>
    <td width="50%" align="center">
      <a href="images/vietdist_pbi_p1_sales.png"><img src="images/vietdist_pbi_p1_sales.png" alt="Page 1: Sales performance (BR1)"></a>
      <br><sub><b>1. Sales</b>: how much do we sell, where and through which channel?</sub>
    </td>
    <td width="50%" align="center">
      <a href="images/vietdist_pbi_p2_target.png"><img src="images/vietdist_pbi_p2_target.png" alt="Page 2: Sales vs target (BR2)"></a>
      <br><sub><b>2. Sales vs target</b>: did each rep and region hit the plan?</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <a href="images/vietdist_pbi_p3_distributor.png"><img src="images/vietdist_pbi_p3_distributor.png" alt="Page 3: Distributor service (BR3)"></a>
      <br><sub><b>3. Distributor service</b>: who delivers in full and on time?</sub>
    </td>
    <td width="50%" align="center">
      <a href="images/vietdist_pbi_p4_insights.png"><img src="images/vietdist_pbi_p4_insights.png" alt="Page 4: Insights and recommendations"></a>
      <br><sub><b>4. Insights</b>: six findings with a recommendation each</sub>
    </td>
  </tr>
</table>


## Project Status

| Phase | Scope | Status | Version |
|---|---|---|---|
| 1. Design | Source exploration, business requirements BR1–BR5, star schema, ELT architecture | Done | 0.1.0 – 0.1.1 |
| 2. Setup | Docker Compose PostgreSQL, `.env` config, dbt profile, repo structure | Done | 0.1.2 – 0.1.3 |
| 3. Bronze | Load 10 sources into 11 raw tables; hash check, `raw.ingest_log` |  Done | 0.1.4 – 0.2.1 |
| 4. Silver | 20 data issues (24 after DQ22–DQ23 in the Power BI phase and DQ24 in the v1.0.0 logic review) profiled and verified; 13 dbt staging models, 185 tests (182 pass, 3 warn, 0 error); rows and net revenue reconcile to raw | Done | 0.2.2 – 0.3.0 |
| 5. Gold | 5 dims (SCD2 `dim_employees`), 4 facts, 1 bridge, 3 marts; full rebuild runs 382 tests (379 pass, 3 warn, 0 error); facts and marts reconcile to raw | Done | 0.3.2 – 0.4.0 |
| 6. Power BI | 3 BR pages (sales, sales vs target, distributor service) + an insights page; 43 DAX measures; read-only login; card values validated against [`pbi_expected_values.sql`](vietdist_dbt/analyses/pbi_expected_values.sql) | Done | 0.4.1 – 1.0.0 |


Current version: **1.0.0**. Full history: [`docs/changelog.md`](docs/changelog.md).


## I. Design
### A. Users and Purpose
**Users:** Sales managers and distribution operations teams.

**Purpose:** This project helps VietDist sales managers and distribution teams track sales trends and performance, and identify distribution issues that need attention.

### B. Data Sources

- **Files:** 10 CSV/XLSX files, 165,023 rows, about 25 MB
- **Origin:** simulated ERP, CRM and HR exports of a Vietnamese FMCG distributor
- **Period:** calendar year 2024, currency VND
- **Facts:** sales lines, distributor order lines, returns, sales targets (two plan versions: v1 full year, v2 H2 re-plan)
- **Masters:** customers, products, employees, distributors, territory mapping, promotions
- **Language:** text values in Vietnamese, normalised to Unicode NFC in staging

File list, volume, scope rules and column types: [`data_sources.md`](docs/data_sources.md).


### C. Known Data Quality Issues

The source files contain deliberate quality issues. Bronze loads them as-is; Silver handles and tests them. 24 issues are verified with SQL, and DQ01–DQ21 each have a named dbt test.

- **Sales after resignation:** 547 sales lines (736M VND) by 8 employees after their resign date – flagged, never dropped
- **Stale territory mapping:** not updated for the 8 resignations and 5 July transfers; 157 customers have no mapping
- **Two target plan versions:** v1 and v2 overlap for July–December; the latest version is chosen per employee-month
- **Derived columns stored in facts:** month, amounts, on-time flag; 177 `ontime_delivery` values disagree with the dates
- **Multi-value field:** promotion `applicable_products` holds several ids separated by `|`, split into a bridge table (145 pairs)

Full list with counts, evidence, handling and tests: [`docs/data_issues.md`](docs/data_issues.md). Business rules chosen for ambiguous cases: [`docs/assumptions_log.md`](docs/assumptions_log.md).

### D. Business Requirements
The warehouse must answer five groups of business questions (BR1–BR5). Each requirement decides which facts, dimensions and marts are built in section F. BR1–BR3 are the priority for v1.0 (the three core Power BI pages); BR4–BR5 follow after v1.0.

#### Business Requirements

| ID | Requirement | Main users | Example questions | Sources | Priority |
|---|---|---|---|---|---|
| BR1 | Sales performance | Sales managers | What is net revenue by month, region, channel, category and product? Which products and customers grow or decline month over month? What margin do we make? | SRC01, SRC03, SRC04 | v1.0 |
| BR2 | Sales vs target | Sales managers | Did each rep and region hit their revenue, quantity and new-customer targets? How did the H2 re-plan (v2) change achievement compared with the original plan (v1)? | SRC01, SRC02, SRC07, SRC08 | v1.0 |
| BR3 | Distributor service | Distribution operations | Which distributors get full and on-time deliveries? Where are fill rate and delays worst? Which distributors are inactive? | SRC05, SRC06, SRC04 | v1.0 |
| BR4 | Returns | Sales managers, distribution operations | What share of sales comes back, for which products, customers and reasons? Are returns linked to orders that were never delivered? | SRC09, SRC01 | After v1.0 |
| BR5 | Promotions | Sales managers | Did sales of covered products rise during each promotion? Did the promotion stay within budget? | SRC10, SRC01, SRC04 | After v1.0 |

### E. Data Model – Star Schema

| Table | Type | Grain / description | SCD type |
|---|---|---|---|
| `dim_date` | Dimension | Calendar: day, week, month, quarter, year | Static |
| `dim_employees` | Dimension | Sales reps, with region/team changes and resignations from `Change_Log` | Type 2 |
| `dim_customers` | Dimension | Customer type, territory, tax code, phone | Type 1 |
| `dim_products` | Dimension | Category, unit, list price, cost price | Type 1 |
| `dim_distributors` | Dimension | Region, assigned supervisor | Type 1 |
| `fact_sales` | Fact | 1 sales order line (`order_id` + `product_id`) | – |
| `fact_targets` | Fact | Employee × month × plan version (v1 full year, v2 H2 re-plan) | Versioned |
| `fact_returns` | Fact | 1 returned line, linked to the original sale | – |
| `fact_distributor_orders` | Fact | 1 distributor order line: ordered vs delivered qty, promised vs actual date | – |
| `bridge_promotion_product` | Bridge | Promotion × product (`applicable_products` split into one row per product) | – |
| `mart_sales_monthly` | Mart | Month × region × channel × product: net revenue, margin, previous month's net revenue | – |
| `mart_sales_vs_target` | Mart | Monthly actual vs target, credited to the rep/region valid on the order date | – |
| `mart_distributor_performance` | Mart | Fill rate, on-time delivery %, inactive distributors | – |

### F. ELT Architecture

![VietDist three-layer data architecture](images/vietdist_architecture_v1.png)

Three-layer ELT on PostgreSQL (Docker): **Raw (Bronze) → Staging (Silver) → Warehouse (Gold)**.

| Step | Tool | What happens |
|---|---|---|
| **Extract** | Python, pandas | Read 10 CSV/XLSX files from `data/raw/` |
| **Load** | Python → PostgreSQL | Load each file as-is into schema `raw` with metadata columns; log every run in `raw.ingest_log` |
| **Transform** | dbt | `staging` views clean, type and test; `dwh` tables hold the star schema (SCD2 for employees) and marts |
| **Serve** | Power BI | Import 3 marts + dim_date into 4 report pages (3 BR pages + insights) |

- **Raw:** one table per source file, loaded as-is
- **Staging:** one model per source; ids, phone and tax code kept as text, target versions v1 + v2 combined, promotion products split
- **Warehouse:** dims and facts; `dim_employees` is SCD2; facts carry data-quality flags (`is_post_resign_sale`, `is_unassigned_customer`)
- **Marts:** one per Power BI page

The real model-level flow, generated by dbt docs, is the lineage graph in [section III.C](#c-gold-layer).

## II. Setup

Needs Git, Docker Desktop (running) and Python 3.11–3.13.

1. **Clone the repo and start PostgreSQL** – Docker creates the database on `127.0.0.1:5433` with schemas `raw`, `staging`, `dwh`, `snapshots`.
2. **Create a Python environment** and install the loaders and dbt.
3. **Add the source files** – download `vietdist_sample_data.zip` from [Releases](https://github.com/NgocPhuongThaoLe/vietdist-sales-analytics-pipeline/releases) and extract the 10 files directly into `data/raw/`.
4. **Load the data** – `reader.py` is a pre-check without the database and should end with `0 item(s) to check`; `run_all.py` loads all 10 sources into schema `raw`.
5. **Connect dbt** – copy the profile template, load `.env` into the terminal, then `dbt debug` should end with `All checks passed!`.

**Windows (PowerShell)**

```powershell
# 1. Clone and start PostgreSQL
git clone https://github.com/NgocPhuongThaoLe/vietdist-sales-analytics-pipeline.git
cd vietdist-sales-analytics-pipeline
copy .env.example .env
docker compose up -d

# 2. Python environment
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt

# 4. Load the data (after step 3)
python loaders\reader.py
python loaders\run_all.py

# 5. Connect dbt
mkdir $HOME\.dbt -Force
copy vietdist_dbt\profiles.example.yml $HOME\.dbt\profiles.yml
. .\scripts\load_env.ps1
cd vietdist_dbt
dbt debug
```

**macOS / Linux**

```bash
# 1. Clone and start PostgreSQL
git clone https://github.com/NgocPhuongThaoLe/vietdist-sales-analytics-pipeline.git
cd vietdist-sales-analytics-pipeline
cp .env.example .env
docker compose up -d

# 2. Python environment
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

# 4. Load the data (after step 3)
python loaders/reader.py
python loaders/run_all.py

# 5. Connect dbt
mkdir -p ~/.dbt
cp vietdist_dbt/profiles.example.yml ~/.dbt/profiles.yml
source scripts/load_env.sh
cd vietdist_dbt
dbt debug
```

Each step explained, plus troubleshooting: [`docs/setup.md`](docs/setup.md).

## Repository Structure

```text
vietdist-sales-analytics-pipeline/
├── data/raw/          # Source files (git-ignored)
├── docker/            # PostgreSQL init script: schemas, ingest log
├── loaders/           # Python Extract & Load      → Bronze
├── vietdist_dbt/      # dbt models and tests        → Silver (staging/), Gold (dwh/: dims/, facts/, bridges/, marts/)
│   └── analyses/      # Example queries, one per business requirement (BR1–BR3)
├── scripts/           # load_env (.env → terminal), rebuild_all (full rebuild), each .ps1 / .sh
├── sql/profiling/     # SQL checks behind the data issues
├── power_bi/          # Power BI Project (PBIP): 4 pages, 43 DAX measures
├── notebooks/         # Source exploration
└── docs/              # Setup guide, data sources, data issues, assumptions, changelog
```

Full tree with every file: [`docs/setup.md`](docs/setup.md#2-repository-structure).

## III. Development

### A. Bronze Layer

Loads the 10 source files into PostgreSQL schema `raw` **as delivered**, with no cleaning or business logic.

- **Load:** Python (pandas, openpyxl) + Postgres `COPY` – SRC01 (119k rows) loads in about 10 seconds
- **Everything as text:** every column is loaded as `TEXT`, so values such as `phone` and `tax_code` keep their leading zeros; casting happens in Silver
- **Traceable:** every row gets metadata columns (`_source_file`, `_sheet_name`, `_row_number`, `_batch_id`, `_file_hash`, `_loaded_at`)
- **Re-runnable:** a SHA-256 hash check skips unchanged files, so a second run never creates duplicates
- **Safe:** one transaction per file – a failed load never leaves a half-written table; schema changes stop the load with a clear message
- **Audited:** every run is logged in `raw.ingest_log` (status, row count, duration)
- **Config-driven:** sources are declared once in `loaders/config.py`; adding a source means adding config, not code

**Result:** one command (`python loaders/run_all.py`) loads all 10 sources into 11 raw tables; every row count matches the source, and a second run skips all 10.

Parsing rules, metadata columns, re-run options and the ingestion log: [`docs/bronze_layer.md`](docs/bronze_layer.md).

### B. Silver Layer

Turns the raw tables into clean, typed and tested dbt staging views in schema `staging`.

- **Profiling first:** 20 data issues verified with SQL scripts before any model was built
- **Plain SQL vs dbt:** the first model was built by hand to show what dbt replaces – see [`pain_points.md`](docs/pain_points.md)
- **13 staging models:** 6 masters, 5 facts, 2 sales-target models
- **Reusable cleaning:** macros `clean_text` and `clean_code` (fake nulls, trim, Unicode NFC, upper-case ids)
- **Business rules as columns:** `is_post_resign_sale` (A-DQ08); target versioning with `is_latest`, `valid_from` / `valid_to` (A-DQ18)
- **Tested:** 185 tests – 182 pass, 3 warn (known issues at their exact count), 0 error
- **Reconciled:** every row count and the net revenue (158,957,563,200 VND) match raw

Build commands, cleaning steps, target versioning and validation: [`docs/silver_layer.md`](docs/silver_layer.md).

### C. Gold Layer

Turns the staging views into a star schema and three reporting marts, built as dbt tables in schema `dwh`.

- **Star schema:** 5 dims, 4 facts and 1 bridge; every fact row finds its dim rows (0 unknown keys)
- **Employee history (SCD2):** `dim_employees` keeps the 5 region transfers and 8 resignations, so revenue lands on the rep's region on the order date (A-G01, A-G05)
- **One mart per Power BI page:** `mart_sales_monthly` (BR1), `mart_sales_vs_target` (BR2), `mart_distributor_performance` (BR3)
- **Business rules decided and logged:** original vs latest plan (A-DQ18), post-resign sales not credited to a target (A-BR2-02), cancelled lines out of the service KPIs (A-DQ20) – see [`assumptions_log.md`](docs/assumptions_log.md)
- **Tested:** 193 tests on the Gold models – 193 pass, 0 warn, 0 error
- **Reconciled:** every fact and mart total reconciles, net revenue equals raw at 158,957,563,200 VND – see [section IV.B](#b-source-to-target-reconciliation)
- **One-command rebuild:** `scripts/rebuild_all.ps1` drops the schemas, reloads raw and runs `dbt build` in 49 seconds; on macOS/Linux, `bash scripts/rebuild_all.sh` (syntax-checked, not yet run there)

![Gold lineage: raw tables to the three marts](images/vietdist_gold_lineage_v1.png)

Grain, row counts, decisions and validation of every model: [`docs/gold_layer.md`](docs/gold_layer.md).

## IV. Testing and Validation

### A. Data Quality Checks

`dbt build` runs 185 tests on the 13 staging models (2026-11-28): **182 pass, 3 warn, 0 error**. The 3 warnings document known issues at their exact count: 547 post-resign sales (DQ08), 196 customers mapped to a resigned rep (DQ09), 177 `ontime_delivery` mismatches (DQ20). DQ01–DQ21 map to named tests: see the [test coverage table](docs/data_issues.md#test-coverage) in `docs/data_issues.md`. DQ22–DQ24 are findings, checked by the scripts in [`sql/profiling/`](sql/profiling/).

The full `dbt build`, Silver and Gold together, runs 382 tests (2026-12-10): **379 pass, 3 warn, 0 error**. The warnings are the same 3.

### B. Source-to-Target Reconciliation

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

All 22 mart checks, including margin, quantities and the BR3 rates: [`docs/gold_layer.md`](docs/gold_layer.md#reconciliation).

### C. Incremental Load and Rerun Tests

- **Hash skip:** before loading, the loader computes each file's SHA-256 and checks `raw.ingest_log`; a file is `skipped` only if its hash equals the hash of the **latest** successful load of that source, so a rerun never creates duplicates and a file restored to an older version (A → B → A) is reloaded (tested on SRC06, 2026-12-14).
- **Rerun test:** a second `python loaders/run_all.py` reports all 10 sources as `skipped` ([`bronze_layer.md`](docs/bronze_layer.md)).
- **One transaction per file:** the file's tables are truncated and reloaded and the log rows written in one transaction, so a failed load never leaves a half-written table.
- **Not incremental yet:** every source is a full refresh today; at about 165k rows a full reload takes seconds. Incremental loading is planned for SRC01 later ([`data_sources.md`](docs/data_sources.md)).

### D. SCD Type 2 Validation
`dim_employees` is SCD Type 2, built in a model from SRC07 v1/v2 and the Change_Log ([A-G01](docs/assumptions_log.md#a-g01--scd2-built-in-a-model-not-a-dbt-snapshot)). A resigned employee's active row ends at `resign_date` and a closing `Resigned` row starts the next day ([A-G05](docs/assumptions_log.md#a-g05--closing-resigned-row-in-dim_employees)). `dbt test -s dim_employees` runs 27 tests, now that the facts join to it (2026-12-10): **27 pass, 0 warn, 0 error**. The key ones:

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

### E. Sales Target Version Validation

[`sql/profiling/target_versioning_checks.sql`](sql/profiling/target_versioning_checks.sql) prints 22 checks in one result set (expected vs actual); all 22 pass (2026-11-28). The key ones are also dbt tests (error level):

| Check | Expected | Actual | dbt test |
|---|---|---|---|
| Rows (v1 / v2) | 1,950 (1,332 / 618) | 1,950 (1,332 / 618) | `row_count_equals_stg_sales_targets_versioned_1950`, `assert_stg_sales_targets_rows_per_version` |
| Latest rows | 1,284 | 1,284 | `assert_stg_sales_targets_versioned_latest_rows` |
| Employee-months with more than one latest row | 0 | 0 | `assert_stg_sales_targets_versioned_one_latest_per_month` |
| Latest H2 rows of the 8 resigned employees | 0 | 0 | `assert_stg_sales_targets_versioned_resigned_no_latest_h2` |
| v2 employee-months missing in v1 | 0 | 0 | `assert_stg_sales_targets_versioned_v2_in_v1` |
| Duplicates on employee × year × month × version | 0 | 0 | `dbt_utils_unique_combination_of_columns_stg_sales_targets_versioned_employee_id__year__month__plan_version` |
| H2 latest vs v1 target revenue (VND) | −1,600,000 | −1,600,000 | – (check 18 in the SQL file) |

## V. How to Run Locally

After the Quick start (section II), build and test Silver and Gold from `vietdist_dbt/`:

```powershell
. ..\scripts\load_env.ps1          # macOS/Linux: source ../scripts/load_env.sh
dbt deps                            # installs dbt_utils
dbt build                           # 26 models + 382 tests: 379 pass, 3 warn, 0 error
dbt docs generate                   # lineage graph and catalogue
dbt docs serve                      # opens the docs site at http://localhost:8080
```

To rebuild everything from scratch instead (drops all schemas, reloads raw, then builds), run one command from the project root:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\rebuild_all.ps1     # macOS/Linux: bash scripts/rebuild_all.sh
```

## VI. Power BI Dashboard
### A. Gold Tables and KPI Definitions

- **Tables:** Power BI imports the three marts and `dim_date` from schema `dwh`: `mart_sales_monthly` (Page 1), `mart_sales_vs_target` (Page 2), `mart_distributor_performance` (Page 3). Each mart joins `dim_date` on `month_key` → `date_key`; the marts do not join to each other. Mart grains and rules: [`gold_layer.md`](docs/gold_layer.md#marts).
- **Login:** the read-only role `powerbi_reader` (`SELECT` on schema `dwh` only), in Import mode. Setup and connection: [`setup.md`](docs/setup.md#4-postgresql-setup), step 6.
- **Ratio of sums:** every rate below is a DAX measure that divides two sums. The row-level `*_pct` columns in the marts are never averaged.
- **Report decisions:** default plan scenario, colour bands, inactive distributors, default period, Sales Supervisors: [A-PBI-01 to A-PBI-05](docs/assumptions_log.md#a-pbi-01--default-plan-scenario-on-the-target-page).
- **Expected values:** [`pbi_expected_values.sql`](vietdist_dbt/analyses/pbi_expected_values.sql) returns, in one result set, the value every card and total must show for the full year and for July 2024. Section VI.B compares the report with it.

| Page | KPI | Formula | Mart columns | Rule |
|---|---|---|---|---|
| 1 Sales | Net revenue | Σ `net_revenue` | `net_revenue` | After discount, before returns; includes the 547 post-resign lines ([A-BR1-01](docs/assumptions_log.md#a-br1-01--region-and-mom--in-mart_sales_monthly)). Region = the selling rep's SCD2 region on the order date |
| 1 Sales | Margin % | Σ `margin_amount` / Σ `net_revenue` | `margin_amount`, `net_revenue` | Margin = net − quantity × cost price (today's cost price for the whole year) |
| 1 Sales | MoM % | Σ `net_revenue` / Σ `prev_month_net_revenue` − 1, for the last month of the selection | `net_revenue`, `prev_month_net_revenue` | Dense month grid, so it is correct at any level (A-BR1-01); full year = December vs November ([A-PBI-04](docs/assumptions_log.md#a-pbi-04--default-period-and-month-over-month-)) |
| 1 Sales | Order lines | Σ `order_lines` | `order_lines` | Sales order lines (`order_id` + `product_id`) |
| 2 Target | Target revenue | Σ `target_revenue` for one plan scenario | `plan_scenario`, `target_revenue` | Default scenario `latest`: the measure uses `SELECTEDVALUE(plan_scenario, "latest")`, so with no or several scenarios selected the page falls back to `latest`; the scenario slicer is single-select, so both scenarios are never summed ([A-PBI-01](docs/assumptions_log.md#a-pbi-01--default-plan-scenario-on-the-target-page)) |
| 2 Target | Actual revenue | Σ `actual_revenue` | `actual_revenue` | Same scenario rule as Target revenue. Credited to the selling rep; post-resign sales excluded ([A-BR2-02](docs/assumptions_log.md#a-br2-02--post-resign-sales-and-targets)) |
| 2 Target | Achievement % | Σ `actual_revenue` / Σ `target_revenue`, both for the same scenario (falls back to `latest` like Target revenue; never blank because of the scenario) | `actual_revenue`, `target_revenue`, `plan_scenario` | Colour bands ≥ 100 % / 70–< 100 % / < 70 % ([A-PBI-02](docs/assumptions_log.md#a-pbi-02--achievement-colour-bands)) |
| 2 Target | Revenue gap | Σ `actual_revenue` − Σ `target_revenue` | `actual_revenue`, `target_revenue` | Negative = below target |
| 2 Target | Post-resign revenue | Σ `post_resign_revenue` | `post_resign_revenue` | Same scenario rule as Target revenue. Shown on its own card, not credited to any target (A-BR2-02) |
| 2 Target | v1 achievement % | Achievement % on `plan_scenario = 'v1'` rows | `actual_revenue`, `target_revenue`, `plan_scenario` | Not from `target_revenue_v1` on `latest` rows, which misses the resigned reps' v1 H2 targets (A-PBI-01) |
| 2 Target | Delta vs v1 (points) | Achievement % (`latest`) − v1 achievement % | as above | Effect of the H2 re-plan (v2) |
| 2 Target | New customers, actual vs target | Σ `actual_new_customers` and Σ `target_new_customers`, side by side | `actual_new_customers`, `target_new_customers` | Actual by `join_date`; **no %** because the target is not plausible ([A-BR2-01](docs/assumptions_log.md#a-br2-01--new-customer-actual), DQ21). `UNKNOWN` rows = new customers who never ordered |
| 3 Distributor | Fill rate | Σ `qty_delivered` / Σ `qty_ordered` | `qty_delivered`, `qty_ordered` | Cancelled lines excluded ([A-DQ20](docs/assumptions_log.md#a-dq20--distributor-fill-rate-and-on-time-kpis)); active distributors only ([A-PBI-03](docs/assumptions_log.md#a-pbi-03--inactive-distributors-on-the-service-page)) |
| 3 Distributor | On-time % | Σ `on_time_lines` / Σ `service_lines` | `on_time_lines`, `service_lines` | On-time recomputed from the dates; cancelled lines excluded (A-DQ20) |
| 3 Distributor | Average delay days | Σ `delay_days_sum` / Σ `service_lines` | `delay_days_sum`, `service_lines` | Signed: negative = delivered early |
| 3 Distributor | Cancelled lines | Σ `cancelled_lines` | `cancelled_lines` | Counted on their own, never in the rates |
### B. Report Pages and Screenshots

- Three BR pages, one per business requirement (BR1 sales, BR2 sales vs target, BR3 distributor service), plus an insights page with the key findings and recommendations (section C). The stakeholder analysis is in [`power_bi_design_thinking.md`](docs/power_bi_design_thinking.md); the page plan and the question → visual → check map are in [`power_bi_layer.md`](docs/power_bi_layer.md).
- Data model: three marts and `dim_date` (Import, read-only login), one relationship per mart to `dim_date`, 43 DAX measures (21 KPI measures + 22 helper / VND bn measures) in display folders by page. Saved as a Power BI Project (`power_bi/`), so the model and measures are text files under version control.

Screenshots of the four pages: see the top of this README (click a thumbnail for full size).

![Navigator: the read-only login sees only the 13 tables of schema dwh](images/vietdist_pbi_navigator_readonly.png)

![Model view: three marts, each joined to dim_date (many-to-one, single direction)](images/vietdist_pbi_model.png)

![43 DAX measures in display folders by page](images/vietdist_pbi_measures.png)

### C. Key Findings

Full year 2024, from Page 4 of the report.

- **56.5 % of the revenue target was achieved:** credited actual 158.2 bn VND vs latest target 280.0 bn; the H2 re-plan moved resigned reps' targets to other reps, so the total target stayed almost the same (−1.6 m VND).
  → Re-base 2025 targets on each rep's customer base and sales trend, not a flat split.
- **11 vs 37 customers per rep, South vs Central:** each South rep carries 77 % of a Central rep's target with a third of the customers; South reaches 40.6 %, Central 125.2 % (supervisors excluded).
  → Rebalance customer portfolios or set regional targets from customers per rep.
- **24.2 bn of target sits on 9 supervisors:** they get rep-sized targets but no mapped customers (DQ22) and sold 0.54 bn (2.2 %).
  → Remove supervisor targets from rep quotas, or map customers to them.
- **59.6 % of revenue comes from the top 10 % of customers:** one customer (CUS00573) is 76 % of rep EMP1041's sales (DQ23).
  → Run a key-account plan and track concentration risk per rep.
- **40.6 % of distributor lines arrive on time:** fill rate is steady at 84.8 %, but average delay is 0.97 days and 1,740 lines were cancelled.
  → Agree a delivery-date SLA with distributors and review the worst on-time list monthly.
- **34.7 % margin on 159.0 bn VND net revenue:** December grew 36.1 % month over month; July fell 22.6 %, the month of the H2 re-plan and the transfers.
  → Investigate the July dip before planning H2 2025 promotions.

## VII. Limitations and Roadmap

### A. Limitations

- **Synthetic data:** the 10 source files are simulated ERP, CRM and HR exports, with deliberate quality issues; they are not real company data.
- **One year only:** the data covers 2024, so there is no year-over-year comparison; growth is month over month.
- **Full refresh only:** every source is reloaded in full when its file changes; there is no incremental load yet.
- **Not tested on macOS/Linux:** `scripts/rebuild_all.sh` is syntax-checked but has not yet been run there.
- **BR4–BR5 not built:** `fact_returns` and `bridge_promotion_product` are built and tested, but no mart or page uses them; net revenue is before returns.
- **Cost price:** margin uses today's cost price for the whole year, because the product master has no price history.
- **Static insights page:** Page 4 is text for the full year; it does not change with the slicers and must be re-checked after a reload.
- **Manual runs:** the pipeline is started by hand; there is no schedule yet.

### B. Roadmap

| Version | Scope | Source |
|---|---|---|
| 1.1.0 | Airflow (Docker): ingest → `dbt build` → tests; retries; freshness thresholds | [`pain_points.md`](docs/pain_points.md), [`gold_plan.md`](docs/gold_plan.md) |
| 1.2.0 | BR4 returns page; then GitHub Actions CI (`dbt build`, SQLFluff, pytest) | [`power_bi_layer.md`](docs/power_bi_layer.md), [`gold_plan.md`](docs/gold_plan.md) |

### C. Known small issues (v1.1)

- `loaders/reader.py` (the pre-load check) does not check its own expected-sheet list: a sheet or source removed from `config.py` is not reported.
- Two DAX edge cases, neither reachable with today's data: `On-time Sub` shows "Late lines 100.00%" when On-time % is blank, and `Revenue Gap` equals Actual revenue when there is no target.

## VIII. References and Supporting Documentation

| File | Purpose |
|---|---|
| [`docs/setup.md`](docs/setup.md) | Local setup step by step: tools, repository tree, `.env`, PostgreSQL in Docker, dbt profile, source files, troubleshooting |
| [`docs/data_sources.md`](docs/data_sources.md) | The 10 source files: content, volume, scope rules, column types |
| [`docs/data_issues.md`](docs/data_issues.md) | The 24 data quality issues (DQ01–DQ24): count, evidence, handling, dbt tests |
| [`docs/assumptions_log.md`](docs/assumptions_log.md) | Business rules chosen where the data allows more than one reading |
| [`docs/bronze_layer.md`](docs/bronze_layer.md) | Bronze load: parsing rules, metadata columns, hash skip, reruns, ingestion log |
| [`docs/silver_layer.md`](docs/silver_layer.md) | Silver staging models: cleaning, target versioning, tests, validation |
| [`docs/pain_points.md`](docs/pain_points.md) | What plain SQL cost compared with dbt, and why Airflow comes next |
| [`docs/gold_plan.md`](docs/gold_plan.md) | Plan of the Gold phase (v0.3.2 → v0.4.0) and the versions after it |
| [`docs/gold_layer.md`](docs/gold_layer.md) | Gold star schema and marts: grain, row counts, decisions, reconciliation |
| [`docs/power_bi_design_thinking.md`](docs/power_bi_design_thinking.md) | Stakeholder analysis behind the dashboard design |
| [`docs/power_bi_layer.md`](docs/power_bi_layer.md) | Page plan, question → visual → check map, what is not covered |
| [`docs/changelog.md`](docs/changelog.md) | Version history |
| [`vietdist_dbt/analyses/pbi_expected_values.sql`](vietdist_dbt/analyses/pbi_expected_values.sql) | The value every card and total in the report must show (full year and July 2024) |
| [`sql/profiling/README.md`](sql/profiling/README.md) | Profiling scripts behind each data issue, with pass conditions and results |

Code: MIT ([`LICENSE`](LICENSE)). Data: synthetic, generated for this project.
