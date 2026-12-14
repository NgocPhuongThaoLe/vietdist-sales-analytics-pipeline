# Setup

How to set up VietDist locally: tools, repository layout, environment variables, PostgreSQL in Docker, dbt connection and source files. The short version is the [Setup section of the README](../README.md#ii-setup); this guide explains each step.

All commands run from the project root unless stated otherwise. dbt commands run from `vietdist_dbt/`. Commands are shown for Windows PowerShell, with macOS/Linux alternatives.

## Contents

- [Setup](#setup)
  - [Contents](#contents)
  - [1. Prerequisites](#1-prerequisites)
  - [2. Repository structure](#2-repository-structure)
  - [3. Environment variables and dbt profile](#3-environment-variables-and-dbt-profile)
  - [4. PostgreSQL setup](#4-postgresql-setup)
  - [5. Source files](#5-source-files)
  - [6. Troubleshooting](#6-troubleshooting)

## 1. Prerequisites

| Tool | Version (tested) | Used for |
|---|---|---|
| [Git](https://git-scm.com/) | 2.40+ | Cloning the repository |
| [Docker Desktop](https://www.docker.com/products/docker-desktop/) (incl. Docker Compose v2) | 4.x / Compose 2.20+ | Running PostgreSQL in a container |
| [Python](https://www.python.org/downloads/) | 3.11 – 3.13 (tested on 3.13) | Python loaders + dbt Core |
| [dbt Core](https://docs.getdbt.com/docs/core/installation-overview) + `dbt-postgres` | dbt Core 1.11+ (below 2.0), `dbt-postgres` 1.11+ | Transformations (staging → warehouse), tests, snapshot, docs |
| [Power BI Desktop](https://powerbi.microsoft.com/desktop/) | Latest | Report layer (Windows only) |
| A SQL client (optional) – DBeaver, pgAdmin or `psql` | Any | Inspecting the database |

**Hardware:** ~2 GB free RAM for Docker and ~1 GB free disk space (raw data is ~25 MB; the database with all three layers is a few hundred MB).

Check that everything is installed:

```bash
git --version
docker --version
docker compose version
python --version        # should print 3.11.x – 3.13.x
```

> Docker only runs PostgreSQL. The Python loaders and dbt run on your machine, so your local Python version matters. All versions are pinned in `requirements.txt`.

Clone the repository, then create a virtual environment and install dependencies:

```bash
git clone https://github.com/NgocPhuongThaoLe/vietdist-sales-analytics-pipeline.git
cd vietdist-sales-analytics-pipeline

python -m venv .venv
.venv\Scripts\activate          # Windows  (macOS/Linux: source .venv/bin/activate)
pip install -r requirements.txt
dbt --version                   # should show core 1.11+ and the postgres plugin
```

All commands in this guide run from the project root (`vietdist-sales-analytics-pipeline/`) unless stated otherwise. dbt commands run from `vietdist_dbt/`.

## 2. Repository structure

```text
vietdist-sales-analytics-pipeline/
├── data/
│   └── raw/                        # Source files go here (git-ignored, see Source files below)
│       ├── .gitkeep                # Keeps the empty folder in Git
│       ├── SRC01_sales_transactions.csv
│       ├── ...
│       └── SRC10_promotion_program.xlsx
│
├── docker/
│   └── postgres/
│       ├── init_db.sql             # Schemas raw, staging, dwh, snapshots + raw.ingest_log + role powerbi_reader (single definition)
│       └── init_powerbi_reader.sh  # Sets the powerbi_reader password from POWERBI_PASSWORD (.env)
│
├── loaders/                        # Layer 1 – Extract & Load (Python)
│   ├── config.py                   # Reads .env; SOURCES registry: file → sheet(s) → raw table
│   ├── reader.py                   # Reads CSV/XLSX as text; `python loaders/reader.py` = pre-check without DB
│   ├── loader.py                   # Hash check, metadata columns, TRUNCATE + COPY, raw.ingest_log
│   └── run_all.py                  # Entry point: loads all sources (--only, --force)
│
├── vietdist_dbt/                   # Layers 2 & 3 – Transform (dbt Core)
│   ├── dbt_project.yml
│   ├── profiles.example.yml        # Template: copy to ~/.dbt/profiles.yml (no secrets, reads env vars)
│   ├── packages.yml                # dbt_utils (package-lock.yml pins the resolved version)
│   ├── models/
│   │   ├── staging/                # _sources.yml (11 raw tables), _stg_models.yml (docs + tests), stg_*.sql (13 models: 6 masters, 5 facts, 2 targets)
│   │   └── dwh/                    # Gold: star schema and marts
│   │       ├── dims/               # 5 dimensions: dim_date, dim_products, dim_customers, dim_distributors, dim_employees
│   │       ├── facts/              # 4 facts: fact_sales, fact_distributor_orders, fact_returns, fact_targets
│   │       ├── bridges/            # bridge_promotion_product
│   │       └── marts/              # 3 marts for Power BI: mart_sales_monthly, mart_sales_vs_target, mart_distributor_performance
│   ├── snapshots/                  # Not used (A-G01); init_db.sql still creates the schema
│   ├── tests/
│   │   ├── generic/                # row_count_equals.sql (reusable generic test)
│   │   └── staging/                # Singular tests (assert_*, warn_*)
│   └── macros/
│       ├── clean_text.sql          # Fake nulls -> NULL, trim, Unicode NFC
│       ├── clean_code.sql          # clean_text + upper-case for ids and codes
│       └── generate_schema_name.sql   # Uses schema names exactly as configured
│
├── notebooks/
│   ├── 00_source_exploration.ipynb # Profiling before modelling (outputs feed docs/quality/data_issues.md)
│   └── 01_source_columns.ipynb     # Column names and inferred types (docs/design/data_sources.md)
│
├── sql/
│   ├── profiling/                  # SQL checks behind docs/quality/data_issues.md (one script per finding)
│   └── silver/                     # Superseded plain-SQL baseline (kept for comparison, do not run): README.md, stg_sales_transactions.sql, tests/, run_tests.sh / .ps1
│
├── scripts/
│   ├── load_env.sh                 # Loads .env into the shell (macOS/Linux)
│   ├── load_env.ps1                # Loads .env into the shell (Windows PowerShell)
│   ├── rebuild_all.ps1             # Full rebuild from scratch: drop schemas → loaders → dbt deps → dbt build (Windows)
│   ├── rebuild_all.sh              # Same, macOS/Linux (syntax-checked, not yet run there)
│   └── build_pbi_pages.py          # One-off scaffold of the report pages, kept for reference; guarded, would overwrite power_bi/
│
├── power_bi/                       # Power BI Project (PBIP), Import from schema dwh
│   ├── vietdist dashboard.pbip     # Open this file in Power BI Desktop
│   ├── vietdist dashboard.SemanticModel/  # Tables, relationships, 43 DAX measures (TMDL)
│   └── vietdist dashboard.Report/  # 4 pages: 3 BR pages + insights (.pbi/ cache git-ignored)
│
├── docs/
│   ├── README.md                   # Index: which doc answers which question
│   ├── setup.md                    # This guide
│   ├── changelog.md                # Version history
│   ├── design/
│   │   ├── data_sources.md         # Source files, volume, scope, column types
│   │   └── power_bi_design_thinking.md  # Stakeholder analysis behind the dashboard
│   ├── layers/
│   │   ├── bronze_layer.md         # Raw load: parsing, metadata columns, hash skip, ingestion log
│   │   ├── silver_layer.md         # Staging models: cleaning, target versioning, tests
│   │   ├── gold_layer.md           # Star schema and marts: grain, row counts, reconciliation
│   │   └── power_bi_layer.md       # Report pages: question → visual → check map
│   ├── quality/
│   │   ├── data_issues.md          # Known data issues: count, evidence, Silver handling, dbt tests, coverage
│   │   ├── assumptions_log.md      # Business rules chosen where the data allows more than one reading
│   │   └── testing_validation.md   # Every test and reconciliation check, expected vs actual
│   └── notes/
│       ├── pain_points.md          # Problems of plain-SQL Silver, and what dbt changed
│       └── archive/
│           └── gold_plan.md        # Gold phase plan (superseded, kept for history)
│
├── images/                         # Diagrams and Power BI screenshots used in the README and docs
│   ├── architecture/
│   │   └── vietdist_architecture_v1.png, vietdist_gold_lineage_v1.png
│   ├── power_bi/
│   │   ├── vietdist_pbi_p1_sales.png    # Page 1 – Sales performance (BR1)
│   │   ├── vietdist_pbi_p2_target.png   # Page 2 – Sales vs target (BR2)
│   │   ├── vietdist_pbi_p3_distributor.png  # Page 3 – Distributor service (BR3)
│   │   ├── vietdist_pbi_p4_insights.png # Page 4 – Insights & recommendations
│   │   └── vietdist_pbi_navigator_readonly.png, vietdist_pbi_model.png, vietdist_pbi_measures.png
│   └── archive/                    # Initial design diagrams, superseded
│
├── docker-compose.yml              # PostgreSQL service
├── requirements.txt                # Python + dbt dependencies (direct, pinned)
├── .env.example                    # Template for environment variables
├── .gitignore
└── README.md
```

| Folder | Layer in the architecture |
|---|---|
| `data/raw/` | Source files |
| `loaders/` | Python loaders → **Layer 1 Raw (Bronze)** |
| `vietdist_dbt/models/staging/` | **Layer 2 Staging (Silver)** |
| `vietdist_dbt/models/dwh/` (`vietdist_dbt/snapshots/` is not used, A-G01) | **Layer 3 Warehouse (Gold)** |
| `power_bi/` | Power BI reports |

## 3. Environment variables and dbt profile

All connection details live in one `.env` file in the project root. It is read by **Docker Compose** (to create the database), the **Python loaders** (via `python-dotenv`) and **dbt** (via `env_var()` in `~/.dbt/profiles.yml`). The real `.env` is listed in `.gitignore` and must never be committed.

**1. Create your `.env` from the template:**

```bash
copy .env.example .env        # Windows
cp .env.example .env          # macOS / Linux
```

**2. Edit the values if needed (`.env.example`):**

```dotenv
# ---------- PostgreSQL (Docker) ----------
POSTGRES_HOST=127.0.0.1
POSTGRES_PORT=5433
POSTGRES_DB=vietdist
POSTGRES_USER=vietdist_admin
POSTGRES_PASSWORD=change_me_please
# Read-only login for Power BI (role powerbi_reader: SELECT on schema dwh only)
POWERBI_PASSWORD=change_me_too

# Optional: a full SQLAlchemy URL overrides the POSTGRES_* values for the loaders (CI / Airflow)
# DATABASE_URL=postgresql+psycopg2://vietdist_admin:change_me_please@127.0.0.1:5433/vietdist

# ---------- Loaders ----------
RAW_DATA_DIR=data/raw

# ---------- dbt ----------
DBT_TARGET=dev
DBT_THREADS=4
```

> Keep comments on their own line. Docker Compose, `python-dotenv` and the shell scripts handle `VALUE  # comment` differently. Avoid spaces, quotes, `#` and `$` in values.

| Variable | Description | Default |
|---|---|---|
| `POSTGRES_HOST` | Database host. Use `127.0.0.1` rather than `localhost`: on Windows, `localhost` can resolve to IPv6 (`::1`) and reach a locally installed Postgres instead of the Docker container | `127.0.0.1` |
| `POSTGRES_PORT` | Host port mapped to the container (`docker-compose.yml` reads it). `5433` avoids a clash with a locally installed Postgres on `5432` (check with `Get-Service *postgres*` on Windows) | `5433` |
| `POSTGRES_DB` | Database name | `vietdist` |
| `POSTGRES_USER` / `POSTGRES_PASSWORD` | Admin user created when the container starts **for the first time** | – |
| `POWERBI_PASSWORD` | Password of the read-only role `powerbi_reader` used by Power BI ([section 4.6](#4-postgresql-setup)). If it is empty, the role exists but cannot log in | – |
| `DATABASE_URL` | Optional. Full SQLAlchemy URL; if set, the loaders use it instead of the `POSTGRES_*` values | not set |
| `RAW_DATA_DIR` | Folder the loaders read source files from, relative to the project root | `data/raw` |
| `DBT_TARGET` | dbt target (output) to use | `dev` |
| `DBT_THREADS` | Number of models dbt builds in parallel | `4` |

**3. dbt reads the same variables through `~/.dbt/profiles.yml`.**

The repository ships a template, `vietdist_dbt/profiles.example.yml`. Copy it to your dbt home folder once:

```powershell
mkdir $HOME\.dbt -Force
copy vietdist_dbt\profiles.example.yml $HOME\.dbt\profiles.yml       # Windows
```

```bash
mkdir -p ~/.dbt && cp vietdist_dbt/profiles.example.yml ~/.dbt/profiles.yml   # macOS / Linux
```

`vietdist_dbt/profiles.example.yml`:

```yaml
vietdist_dbt:
  target: "{{ env_var('DBT_TARGET', 'dev') }}"
  outputs:
    dev:
      type: postgres
      host: "{{ env_var('POSTGRES_HOST', '127.0.0.1') }}"
      port: "{{ env_var('POSTGRES_PORT', '5433') | as_number }}"
      dbname: "{{ env_var('POSTGRES_DB', 'vietdist') }}"
      user: "{{ env_var('POSTGRES_USER') }}"
      password: "{{ env_var('POSTGRES_PASSWORD') }}"
      schema: staging            # default schema; dwh models override it in dbt_project.yml
      threads: "{{ env_var('DBT_THREADS', '4') | as_number }}"
```

The top-level key (`vietdist_dbt`) must match `profile: 'vietdist_dbt'` in `dbt_project.yml`.

> dbt looks for `profiles.yml` in the current folder **before** `~/.dbt/`. Do not keep a second `profiles.yml` inside `vietdist_dbt/`, or dbt will silently use that one instead. `dbt debug` prints which file it is using (`Using profiles.yml file at ...`).

The default schema is `staging`. Models in `models/dwh/` set `+schema: dwh` in `dbt_project.yml`:

```yaml
models:
  vietdist_dbt:
    staging:
      +schema: staging
      +materialized: view
    dwh:
      +schema: dwh
      +materialized: table
```

Without `macros/generate_schema_name.sql`, dbt would join the default and custom schema names and create `staging_staging` and `staging_dwh`. The macro makes dbt use `staging` and `dwh` exactly:

```sql
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
```

**4. Load `.env` into your shell before running dbt.** dbt does not read `.env` files by itself. Run this once per new terminal, **from the project root**:

```bash
. .\scripts\load_env.ps1            # Windows PowerShell
source scripts/load_env.sh          # macOS / Linux
```

Both scripts skip comment lines, set every `NAME=value` from `.env` for the current terminal only, and stop with a message if `.env` is missing.

The Python loaders do not need this step; they read `.env` directly with `python-dotenv`.

## 4. PostgreSQL setup

PostgreSQL runs in Docker, so there is nothing to install on your machine. On first start the container runs `docker/postgres/init_db.sql`, which creates the schemas and the ingest log.

**1. [`docker-compose.yml`](../docker-compose.yml)** defines one service, `postgres` (image `postgres:16`, container `vietdist_postgres`), with a named volume `pg_data`, a health check (`pg_isready`) and `init_db.sql` mounted into `/docker-entrypoint-initdb.d/`.

Docker Compose fills in `${...}` from the `.env` file in the project root automatically (`5433` if `POSTGRES_PORT` is not set). Inside the container Postgres always listens on `5432`; `POSTGRES_PORT` only changes the port on your machine.

**2. `docker/postgres/init_db.sql`** creates the schemas `raw`, `staging`, `dwh` and `snapshots`, and the table `raw.ingest_log` (columns: see [Ingestion log](layers/bronze_layer.md#ingestion-log) in `bronze_layer.md`). It is the only place these are defined. Every statement uses `IF NOT EXISTS`, and the loader runs the same file before each load, so an existing database picks up changes without a reset.

The same file creates the read-only role `powerbi_reader` (see step 6). Docker then runs [`init_powerbi_reader.sh`](../docker/postgres/init_powerbi_reader.sh), which sets the role's password from `POWERBI_PASSWORD`, so the password is never in a committed file.

**3. Start the database and check it is healthy:**

```bash
docker compose up -d
docker compose ps                          # STATUS should show "healthy"; PORTS shows <POSTGRES_PORT>->5432
docker compose exec postgres psql -U vietdist_admin -d vietdist -c "\dn"
```

Expected schemas: `raw`, `staging`, `dwh`, `snapshots`, `public`.

**4. Check that dbt can connect:**

```bash
. .\scripts\load_env.ps1                   # macOS/Linux: source scripts/load_env.sh
cd vietdist_dbt
dbt debug                                  # should end with "All checks passed!"
```

**5. Connection details (SQL client / Power BI):**

| Setting | Value |
|---|---|
| Host | `127.0.0.1` |
| Port | value of `POSTGRES_PORT` (default `5433`) |
| Database | `vietdist` |
| User | `vietdist_admin` (full access) or `powerbi_reader` (read-only, schema `dwh`) |

In DBeaver, create the connection via **Database → New Database Connection → PostgreSQL** (not via *Edit Driver*, which changes the driver for every connection).

**6. Read-only role for Power BI**

Power BI connects as `powerbi_reader`, not as the admin user, so the report can only read the Gold tables.

| What | How it is set up |
|---|---|
| Role `powerbi_reader` (LOGIN) | `init_db.sql`, with an `IF NOT EXISTS` check, so the file stays safe to repeat |
| `USAGE` on schema `dwh` | `init_db.sql`. It is granted again on every load, because `rebuild_all` drops and recreates the schema |
| `SELECT` on every `dwh` table | dbt `+grants` in [`dbt_project.yml`](../vietdist_dbt/dbt_project.yml): dbt drops and recreates the tables on each build and grants `SELECT` again after each one |
| No access to `raw`, `staging`, `seeds` | No grant on those schemas |
| Read-only sessions | `ALTER ROLE powerbi_reader SET default_transaction_read_only = on`; even without it, the role has no `INSERT`, `UPDATE`, `DELETE` or `CREATE` right |
| Password | `init_powerbi_reader.sh`, from `POWERBI_PASSWORD` in `.env` |

On a **new** volume this happens by itself on the first `docker compose up -d`. On a database that **already exists**, Docker does not run the init scripts again. Run these once from the project root (the data is kept):

```powershell
# 1. Add POWERBI_PASSWORD=<password> to .env (no spaces, quotes, # or $)
# 2. Recreate the container so it gets the new variable and the new script
docker compose up -d
# 3. Create the role and the grants (the loader also does this before every load)
docker compose exec -T postgres sh -c 'psql -X -v ON_ERROR_STOP=1 -U $POSTGRES_USER -d $POSTGRES_DB -f /docker-entrypoint-initdb.d/init_db.sql'
# 4. Set the password
docker compose exec -T postgres sh /docker-entrypoint-initdb.d/init_powerbi_reader.sh
# 5. Log in as powerbi_reader over TCP, so the password is checked
"select count(*) from dwh.mart_sales_monthly;" | docker compose exec -T postgres sh -c 'PGPASSWORD=$POWERBI_PASSWORD psql -X -h 127.0.0.1 -U powerbi_reader -d $POSTGRES_DB'
```

Step 5 should print `9936`. To change the password later, edit `.env`, then repeat steps 2 and 4.

**Connect from Power BI Desktop:** *Get data → PostgreSQL database*.

| Setting | Value |
|---|---|
| Server | `127.0.0.1:5433` (the value of `POSTGRES_PORT`) |
| Database | `vietdist` |
| Data connectivity mode | **Import** (the marts have 9,936 + 2,622 + 1,656 rows) |
| Credentials | *Database* tab: user `powerbi_reader`, password from `POWERBI_PASSWORD` |
| Tables (Navigator, schema `dwh`) | `mart_sales_monthly`, `mart_sales_vs_target`, `mart_distributor_performance`, `dim_date` |

The PostgreSQL container has no SSL certificate, so Power BI asks whether to connect without encryption: choose **OK**. This is acceptable for a local database on `127.0.0.1` only.

The values every card on the report must show are in [`vietdist_dbt/analyses/pbi_expected_values.sql`](../vietdist_dbt/analyses/pbi_expected_values.sql) ([KPI definitions](layers/power_bi_layer.md#2-kpi-definitions) in `power_bi_layer.md`).

**Useful commands:**

| Command | What it does |
|---|---|
| `docker compose up -d` | Starts the database |
| `docker compose stop` | Stops the container, keeps the data |
| `docker compose down` | Removes the container, keeps the data (volume `pg_data`) |
| `docker compose down -v` | Removes the container **and all data** – `init_db.sql` runs again on next `up` |
| `docker compose logs -f postgres` | Follows the database log |

> Docker runs `init_db.sql` only when the volume is empty. The loader also runs it before every load, so new schemas or tables added there appear on the next `python loaders/run_all.py`. Changing an existing column still needs `docker compose down -v` and `docker compose up -d` (this deletes all data).

## 5. Source files

**1. Access**

The source data is a synthetic dataset for a fictional Vietnamese FMCG distributor (VietDist), covering calendar year 2024. It contains 10 files (~25 MB) delivered as one zip archive. The raw files are **not committed** to Git (`data/raw/*` is in `.gitignore`, except `.gitkeep`).

To get the data:
1. Download `vietdist_sample_data.zip` from the [GitHub Releases](https://github.com/NgocPhuongThaoLe/vietdist-sales-analytics-pipeline/releases) page.
2. Extract it so the files sit directly in `data/raw/` (no sub-folder).
3. Do not rename the files – the loaders match them by name.

**2. Source files**

The 10 files, the sheets loaded from each and the raw table each one goes to are listed in [`data_sources.md`](design/data_sources.md#source-files-and-volume).

**3. Format rules the loaders follow**

| Rule | Detail |
|---|---|
| Encoding | CSV files are read as **UTF-8** (Vietnamese diacritics). Text is normalised to Unicode **NFC** in staging. |
| Delimiter | CSV uses comma `,`; first row is the header. |
| Excel | Only `.xlsx` is supported (read with `openpyxl`). Summary sheets (`Summary`, `Category_Summary`) are skipped. |
| Versioned sheets | SRC02 and SRC07 have `v1` / `v2` sheets. Both are loaded into the same raw table with a `_sheet_name` column; staging decides which version is used. |
| Data types in Raw | **Every source column is loaded as `TEXT`** – nothing is cast in Layer 1. This keeps values such as `phone` and `tax_code` exactly as delivered; casting and cleaning happen in dbt staging. |
| Empty cells | Stored as `NULL`. Text such as `NA` or `null` stays text. |
| Dates | Single format in the source (`YYYY-MM-DD`, checked by `sql/profiling/data_period.sql`); parsed in staging. |
| Currency | Amounts are in **VND**. Some SRC01 amounts are written as `908000.0` in the file and stay that way in raw. |
| Column names | Kept as in the source (already English `snake_case`); only surrounding spaces are trimmed. |

**4. Metadata columns and known issues**

- Metadata columns added to every raw table (`_row_number`, `_batch_id`, `_source_file`, `_sheet_name`, `_file_hash`, `_loaded_at`): see [Raw data ingestion and metadata](layers/bronze_layer.md#raw-data-ingestion-and-metadata) in `bronze_layer.md`.
- Deliberate quality issues in the files (lost leading zeros, unmapped customers, pipe-delimited lists, derived columns): see [`data_issues.md`](quality/data_issues.md).

## 6. Troubleshooting

| Error | Cause | Fix |
|---|---|---|
| `failed to connect to the docker API ... dockerDesktopLinuxEngine` | Docker Desktop is not running | Start Docker Desktop and wait for "Engine running" |
| `Could not find profile named 'vietdist_dbt'` | No `profiles.yml` in `~/.dbt/` (or the top-level key is misspelled) | Copy `profiles.example.yml` as in [section 3](#3-environment-variables-and-dbt-profile) |
| `Connection refused` | Container not running, or port in `.env` ≠ port in use | `docker compose ps`; use the host port shown under PORTS |
| `password authentication failed` | Another Postgres on the same port, or the password in `.env` changed after the first start | Use `127.0.0.1` and a free port (e.g. `5433`); reset with `docker compose exec postgres psql -U vietdist_admin -d vietdist -c "ALTER USER vietdist_admin PASSWORD '<new>';"` or `docker compose down -v` |
| `env_var ... is not set` in dbt | `.env` not loaded in this terminal | Run `. .\scripts\load_env.ps1` from the project root |
| `role "powerbi_reader" does not exist` during `dbt build` | The database was created before v0.4.1 and the loader has not run since | Run step 3 of [section 4.6](#4-postgresql-setup), or `python loaders/run_all.py` |
| Power BI: `password authentication failed for user "powerbi_reader"` | No password set yet, or `.env` changed after step 4 | Repeat steps 2 and 4 of [section 4.6](#4-postgresql-setup) |
| Power BI: `permission denied for table ...` | The table was built before the grants existed | `dbt build` (dbt grants `SELECT` again), or step 3 of section 4.6 |