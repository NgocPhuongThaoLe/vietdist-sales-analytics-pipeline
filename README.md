# VietDist Data Pipeline

## Summary
VietDist is an end-to-end data engineering and analytics project that runs locally.

The pipeline loads Excel and CSV files into PostgreSQL and processes the data through three layers: Bronze for raw data, Silver for cleaned and standardised data, and Gold for reporting-ready data. 

Power BI Desktop connects to the Gold layer to report on sales performance and distribution.

## Project Status

## Project Status

| Phase | Scope | Status | Version |
|---|---|---|---|
| 1. Design | Source exploration, business requirements BR1–BR5, star schema, ELT architecture | Done | 0.1.0 – 0.1.1 |
| 2. Setup | Docker Compose PostgreSQL, `.env` config, dbt profile, repo structure | Done | 0.1.2 – 0.1.3 |
| 3. Bronze | Load 10 sources into 11 raw tables; hash check, `raw.ingest_log` |  Done | 0.1.4 – 0.2.1 |
| 4. Silver | 20 data issues profiled and verified; 13 dbt staging models, 185 tests (182 pass, 3 warn, 0 error); rows and net revenue reconcile to raw | Done | 0.2.2 – 0.3.0 |
| 5. Gold | `dim_date`, SCD2 `dim_employee`, other dims, facts, marts | Next | 0.4.0 |
| 6. Power BI | 3 core report pages (sales, sales vs target, distributor service) | Planned | 1.0.0 |


Current version: **0.3.0**. Full history: [`docs/changelog.md`](docs/changelog.md).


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

The source files contain deliberate quality issues. Bronze loads them as-is; Silver handles and tests them. 20 issues are verified with SQL scripts, and each one has a named dbt test.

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
| `dim_distributors` | Dimension | Region, assigned supervisor | Type 2 |
| `fact_sales` | Fact | 1 sales order line (`order_id` + `product_id`) | – |
| `fact_targets` | Fact | Employee × month × plan version (v1 full year, v2 H2 re-plan) | Versioned |
| `fact_returns` | Fact | 1 returned line, linked to the original sale | – |
| `fact_distributor_orders` | Fact | 1 distributor order line: ordered vs delivered qty, promised vs actual date | – |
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
| **Serve** | Power BI | Import marts into 3 report pages |

![VietDist data flow](images/vietdist_data_flow_v1.png)

- **Raw:** one table per source file, loaded as-is
- **Staging:** one model per source; ids, phone and tax code kept as text, target versions v1 + v2 combined, promotion products split
- **Warehouse:** dims and facts; `dim_employees` is SCD2; facts carry data-quality flags (`is_post_resign_sale`, `is_unassigned_customer`)
- **Marts:** one per Power BI page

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
├── vietdist_dbt/      # dbt models and tests        → Silver (staging), Gold (dwh, planned)
├── sql/profiling/     # SQL checks behind the data issues
├── notebooks/         # Source exploration
└── docs/              # Setup guide, data sources, data issues, assumptions, changelog
```

Full tree with every file: [`docs/setup.md`](docs/setup.md#2-repository-structure).

## III. Development

### A. Bronze Layer

The Bronze layer loads the 10 source files into PostgreSQL **as delivered**, with no cleaning or business logic. It does three things: makes the raw data queryable, makes each row traceable to its source file, and makes reloads safe. All cleaning (types, phone/tax_code fixes, Unicode NFC, dropping derived columns) happens later in the Silver layer (dbt staging models).

| Item | Choice |
|---|---|
| Source location | Local folder `data/raw/` (10 files, ~25 MB, CSV + XLSX) |
| Target | PostgreSQL 16 (Docker Compose), schema `raw` |
| Tooling | Python 3.13, pandas, openpyxl, SQLAlchemy 2, psycopg2 |
| Load pattern | Full refresh per source file, skipped if the file is unchanged (hash check) |
| Load method | Postgres `COPY ... FROM STDIN` (SRC01, 119k rows, loads in ~10 s) |
| Entry point | `python loaders/run_all.py` (loads all sources) |

#### Source Connection and File Parsing

**Connection.** Database credentials are read from `.env`, which is never committed (see `.env.example`). Postgres runs in Docker with the host port from `POSTGRES_PORT` (default `5433`) mapped to `5432` in the container:

    docker compose up -d postgres
    docker compose port postgres 5432      # -> 0.0.0.0:5433

`init_db.sql` is mounted into `/docker-entrypoint-initdb.d/` and runs automatically the first time the container starts on an empty volume. It creates the schemas `raw`, `staging`, `dwh` and `snapshots`, plus the table `raw.ingest_log`. The loader runs the same file at the start of every load (`ensure_log_table` in `loader.py`), so an existing database picks up new schemas or tables without a manual step.

On Windows, use `127.0.0.1` instead of `localhost`. Otherwise `localhost` resolves to IPv6 `::1`, and Docker Desktop may drop the connection.

**Source registry.** Every source is declared once in the `SOURCES` list in `loaders/config.py`. Each entry has the source id, the file name, the format and the target table. For Excel files, it also maps each sheet to load to a target table. Sheets not listed in that mapping are skipped. The loader loops over this registry, so adding a source means adding config, not code. Sheet names must match the Excel file exactly. If a listed sheet is missing, the source fails with a message that lists the sheets that are available.

**Parsing rules** (`loaders/reader.py`):
- **Every column is read as text** (`dtype=str`, `keep_default_na=False`). This stops pandas from changing data on read, for example turning `tax_code` into a float or dropping leading zeros. Type casting is left to Silver on purpose.
- **Empty cells become `NULL`**, so Silver can use `not_null` tests directly. Text such as `NA` or `null` is not treated as missing and stays text.
- **CSV**: encoding `utf-8-sig` (UTF-8, BOM-safe for Vietnamese text), comma-delimited, header on row 1.
- **XLSX**: only the sheets listed in the registry are loaded. Summary sheets are skipped (`Summary` in SRC02, `Category_Summary` in SRC04).
- **Multi-version sheets are unioned into one table per entity**, and `_sheet_name` records the version:
  - SRC02: target v1 (full year) and v2 (H2 re-plan) go into `src02_sales_target`.
  - SRC07: employee v1 and v2 go into `src07_employee_master`, and `Change_Log` goes into its own table.

  This keeps the history that Silver needs for target versioning and SCD2, and a version can be filtered with a `WHERE` clause.
- **Light tidy-up only**, with no cell values changed. Spaces around column names are trimmed. Rows where every cell is empty are dropped (the count is logged). Columns with no header (`Unnamed: n`) are dropped if they are completely empty. Column names are otherwise kept as in the source.

| Source | Format | Sheets loaded | Raw table | Rows |
|---|---|---|---|---|
| SRC01 Sales transactions | CSV | – | `raw.src01_sales_transactions` | 119,101 |
| SRC02 Sales target plan | XLSX | Plan_v1_Original, Plan_v2_Adjustment_H2 | `raw.src02_sales_target` | 1,332 + 618 |
| SRC03 Customer master | CSV | – | `raw.src03_customer_master` | 2,000 |
| SRC04 Product master | XLSX | Products | `raw.src04_product_master` | 100 |
| SRC05 Distributor orders | XLSX | Orders | `raw.src05_distributor_orders` | 35,945 |
| SRC06 Distributor master | CSV | – | `raw.src06_distributor_master` | 138 |
| SRC07 Employee master | XLSX | Employee_v1_StartYear, Employee_v2_Adjustment | `raw.src07_employee_master` | 114 + 114 |
| | | Change_Log | `raw.src07_employee_change_log` | 13 |
| SRC08 Territory mapping | XLSX | Sheet1 | `raw.src08_territory_mapping` | 1,843 |
| SRC09 Return transactions | CSV | – | `raw.src09_return_transactions` | 3,665 |
| SRC10 Promotion program | XLSX | Sheet1 | `raw.src10_promotion_program` | 40 |

#### Raw Data Ingestion and Metadata

**One transaction per source file.** Every target table of the file is truncated and reloaded, and the `success` rows are written to `raw.ingest_log`, all in one transaction. If any step fails, nothing from that file is committed, so a failed load never leaves a half-written or mixed-version table. Tables are truncated rather than dropped, so dbt views built on `raw.*` keep working.

**Failures are isolated.** If one source fails, it is logged as `failed` (with the file hash, if it was computed) in a separate transaction and the run continues with the remaining sources. `run_all.py` exits with code 1 if any source failed, so Airflow or CI can mark the run as failed.

**Schema changes fail loudly.** If a file gains or loses a column, or the loader adds a metadata column, the load stops with a message naming the new and missing columns. Drop that raw table (and any views on it), then rerun with `--force`.

The loader adds these metadata columns to every row:

| Column | Type | Purpose |
|---|---|---|
| `_row_number` | BIGINT | Row in the source file or sheet (header = row 1, so the first data row is 2). Traces a failing row back to the file |
| `_batch_id` | TEXT | 12-character run id. Groups everything loaded in one run and joins to `raw.ingest_log.batch_id` |
| `_source_file` | TEXT | Original file name, e.g. `SRC01_sales_transactions.csv` |
| `_sheet_name` | TEXT | Excel sheet the row came from (`NULL` for CSV); also the version key for SRC02/SRC07 |
| `_file_hash` | TEXT | SHA-256 of the source file |
| `_loaded_at` | TIMESTAMPTZ | Load timestamp (UTC) |

**Re-runnable by design.** Before loading, the loader computes the file's SHA-256 and checks `raw.ingest_log`. If the same source already loaded successfully with the same hash, the whole file is `skipped`. If the file changed, every table from that file is reloaded. Running the loader twice therefore never creates duplicates.

    python loaders/run_all.py                    # load all new/changed sources
    python loaders/run_all.py --only SRC07       # one or more sources
    python loaders/run_all.py --force            # reload even if unchanged

The skip is based on the file content only. After changing loader code or `config.py`, run with `--force`, or the old data stays in place.

**Pre-load check (optional, no database).** `python loaders/reader.py` reads every source and compares row counts with the data profile. It also flags columns that are not text, and values that look like floats (`123.0`).

#### Ingestion Log

`raw.ingest_log` keeps one row per sheet, or per CSV file, per run. It is the audit trail for the Bronze layer: what was loaded, when, from which file version, and whether it worked. It is created by `init_db.sql`, with an index on `(source_id, file_hash, status)` for the skip lookup.

| Column | Type | Description |
|---|---|---|
| `log_id` | BIGSERIAL PK | |
| `batch_id` | TEXT | Run identifier (same as `_batch_id` in the data) |
| `source_id` | TEXT | `SRC01` … `SRC10` |
| `file_name` | TEXT | Source file name |
| `file_hash` | TEXT | SHA-256 of the file |
| `sheet` | TEXT | Sheet name (`NULL` for CSV and for skipped/failed files) |
| `target_table` | TEXT | e.g. `raw.src07_employee_master` |
| `row_count` | INT | Rows read from the file and loaded |
| `status` | TEXT | `success` / `skipped` (unchanged hash) / `failed` |
| `error` | TEXT | Exception text if failed (first 2,000 characters) |
| `started_at` / `finished_at` | TIMESTAMPTZ | Load duration |

Example: check the latest run

    SELECT source_id, sheet, target_table, status, row_count,
           finished_at - started_at AS duration
    FROM raw.ingest_log
    WHERE batch_id = (SELECT batch_id FROM raw.ingest_log ORDER BY log_id DESC LIMIT 1)
    ORDER BY source_id, sheet;

**Bronze is done when** a single command loads all 10 sources into 11 raw tables. Each `row_count` must match the table above, and a second run must report every source as `skipped`.

### B. Source Profiling (findings → silver tests)

Before building Silver, every source file was profiled in [`notebooks/00_source_exploration.ipynb`](notebooks/00_source_exploration.ipynb): row counts, data types, null rates, candidate keys and an automatic foreign-key scan across all files. The findings are listed in [`docs/data_issues.md`](docs/data_issues.md), each with its count, the notebook cell it comes from, how Silver will handle it and the dbt test that will guard it. Every count is now proven: 17 SQL scripts in [`sql/profiling/`](sql/profiling/) run against the raw tables (batch `cdaee7385083`), 2 more check rules on the staging views (`territory_flags_check.sql`, `target_versioning_checks.sql`), and the rest come from saved notebook outputs. All 20 findings are verified. The scripts prove the grain (SRC01 and SRC05 unique on `order_id` + `product_id`), the foreign keys, the data period (`dim_date` must reach 2025-01-02) and the issues the Silver layer has to handle: 547 sales after the resign date, 4,192 off-territory lines (all caused by customers still mapped to resigned reps), 85 territory rows not updated for the July transfers, the half-to-even rounding of `discount_amount`, three line-level fields in SRC01, the 145-row promotion × product bridge and the 48 overlapping target rows. Where the data allows more than one reading, the rule is recorded in [`docs/assumptions_log.md`](docs/assumptions_log.md): A-DQ08 (resign date), A-DQ09 (territory mapping ends at the resign date) and A-DQ18 (target rows of resigned employees superseded by v2) are decided. Each finding then becomes a dbt test in the Silver layer, so the checks run on every build instead of only once.

### C. Silver Layer

#### Plain-SQL baseline (before dbt)

To show what dbt replaces, the first staging model is built by hand in [`sql/silver/`](sql/silver/):

- [`stg_sales_transactions.sql`](sql/silver/stg_sales_transactions.sql) creates the view `staging.stg_sales_transactions` from `raw.src01_sales_transactions`. It is a chain of commented CTEs (explicit select, fake nulls to `NULL`, casts, trim and Unicode NFC, dedup on `order_id` + `product_id`, drop derived and dimension columns, `is_post_resign_sale`). Each step cites its issue in [`docs/data_issues.md`](docs/data_issues.md). The header states the contract: 119,101 rows, net 158,957,563,200 VND, money as `numeric(18,2)`.
- Amounts follow DQ14: `gross_amount` is recomputed as `quantity * unit_price`; the stored `discount_amount` and `net_amount` are kept, because the source rounds the discount half-to-even to 100 VND and net must reconcile to raw.
- [`tests/`](sql/silver/tests/) holds 13 tests, one file each. Like dbt tests, each returns its failing rows (0 rows = pass): PK not null and unique, 3 FKs, quantity > 0, accepted values for the 3 line-level fields (DQ15), net = gross − discount, row count, net total and the 547 post-resign flags (A-DQ08).
- `bash sql/silver/run_tests.sh` or `powershell -ExecutionPolicy Bypass -File sql/silver/run_tests.ps1` rebuilds the view and prints `PASS` / `FAIL` per file. Result on 2026-11-28: 13 of 13 pass.

What this costs compared with dbt (run order, lineage, copy-paste tests, two runners, no docs) is listed in [`docs/pain_points.md`](docs/pain_points.md). From the next model on, Silver is built in dbt.

#### dbt staging – masters

The 6 master tables are dbt views in schema `staging`: `stg_customers` (2,000), `stg_products` (100), `stg_employees` (228 = 114 per version), `stg_employee_changes` (13), `stg_distributors` (138) and `stg_territory_mapping` (1,843). Each reads raw only through `{{ source('raw', ...) }}`, cites its DQ IDs in comments and keeps the lineage columns.

- Shared macros replace the copy-paste of the plain-SQL model: `clean_text()` (fake nulls to `NULL`, trim, NFC) and `clean_code()` (plus upper-case for ids). The generic test `row_count_equals` pins each expected row count.
- Tests and column docs live in one file, [`_stg_models.yml`](vietdist_dbt/models/staging/_stg_models.yml): 66 tests (keys, relationships, accepted values with the real Vietnamese values, phone and tax code patterns). One warn-level test documents a known issue: 196 customers are still mapped to a resigned rep (DQ09, A-DQ09).
- Run from `vietdist_dbt/` after loading `.env` (`. ..\scripts\load_env.ps1`): `dbt build -s staging` builds the views and runs the tests; `dbt docs generate` builds the catalogue.

#### dbt staging – facts

5 more views: `stg_sales_transactions` (119,101, migrated from `sql/silver/`), `stg_distributor_orders` (35,945 lines, 8,000 orders), `stg_returns` (3,665), `stg_promotions` (40) and `stg_promotion_products` (145, the `|`-split of `applicable_products`, DQ17).

- Stored amounts are kept, not recomputed (DQ14, DQ20); tolerance tests check them against their base columns. `is_post_resign_sale` follows A-DQ08 and joins `ref('stg_employees')`. There is no territory logic in staging (A-DQ09 applies it in Gold) and no `is_return_on_undelivered` flag (DQ16 = 0, tested instead).
- Business-rule tests on returns: each return matches exactly one sales line, never exceeds the quantity sold, is dated after the order, is on a `Delivered` line, and has the same customer and rep as the sale.
- Reconciliation: every fact model has the raw row count, and staging net revenue equals raw, 158,957,563,200 VND (`assert_stg_sales_transactions_net_amount_reconciles`).
- `dbt build` (whole project) gives PASS=157, WARN=3, ERROR=0: 11 models and 149 tests. The 3 warnings document known issues at their exact counts: 547 post-resign sales (DQ08), 196 customers mapped to a resigned rep (DQ09), 177 `ontime_delivery` mismatches (DQ20). Each warning turns into an error if its count changes.
#### Cleaning and Standardisation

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

#### Sales Target Versioning

`stg_sales_targets` keeps both plan versions as delivered (1,950 rows: v1 1,332, v2 618). `stg_sales_targets_versioned` adds the version logic of [A-DQ18](docs/assumptions_log.md#a-dq18--sales-target-v1-h2-rows-of-resigned-employees) (option a):

- **Rule:** for each employee-month, the latest version is the covering version (by `effective_from` – `effective_to`) with the newest `version_date`. A version re-plans its whole period, so the 48 v1 H2 rows of the 8 resigned employees are superseded even though they have no v2 row. The rule is data-driven, so a further version needs no code change ([A-T01](docs/assumptions_log.md#a-t01--only-v1-and-v2-in-the-sample): the sample has only v1 and v2).
- **Columns:** `is_latest`; `superseded_by_version` (`v2` for v1 rows in months 7–12); `valid_from` = the version's `version_date` (v1 2024-01-05, v2 2024-07-03); `valid_to` = the day before the superseding `version_date` (2024-07-02 for v1 H2 rows) or `9999-12-31`.
- **Result:** 1,284 latest rows (666 v1 in months 1–6 + 618 v2); 0 employee-months with two latest rows; 48 employee-months with none (the resigned employees in H2); H2 latest target 139,998,000,000 VND vs v1 139,999,600,000 VND (−1,600,000 = −10,743,800,000 removed + 10,742,200,000 re-assigned). Checks in section IV.E.

### D. Gold Layer
#### Fact and Dimension Tables
#### Sales vs. Target Mart
#### Distributor Performance Mart

### E. Orchestration and Error Handling

## IV. Testing and Validation

### A. Data Quality Checks

`dbt build` runs 185 tests on the 13 staging models (2026-11-28): **182 pass, 3 warn, 0 error**. The 3 warnings document known issues at their exact count: 547 post-resign sales (DQ08), 196 customers mapped to a resigned rep (DQ09), 177 `ontime_delivery` mismatches (DQ20). Every DQ issue maps to named tests: see the [test coverage table](docs/data_issues.md#test-coverage) in `docs/data_issues.md`.

### B. Source-to-Target Reconciliation

### C. Incremental Load and Rerun Tests

### D. SCD Type 2 Validation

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
### A. First Run

After the Quick start (section II), build and test Silver from `vietdist_dbt/`:

```powershell
. ..\scripts\load_env.ps1          # macOS/Linux: source ../scripts/load_env.sh
dbt deps                            # installs dbt_utils
dbt build                           # 13 staging views + 185 tests
dbt docs generate                   # lineage graph and catalogue
dbt docs serve                      # opens the docs site at http://localhost:8080
```
### B. Simulate a New Monthly File
### C. Verify the Output

## VI. Power BI Dashboard
### A. Gold Tables and KPI Definitions
### B. Report Pages and Screenshots
### C. Key Findings

## VII. Known Limitations and Next Steps

## VIII. References and Supporting Documentation

### A. Project References

### B. Data Dictionary

### C. Assumptions Log