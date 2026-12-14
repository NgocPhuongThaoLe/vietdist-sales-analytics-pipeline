# vietdist_dbt

dbt Core project for the VietDist warehouse. It transforms the raw tables loaded by the Python loaders (schema `raw`) into tested staging views (Silver, schema `staging`) and, since v0.4.0, the star schema and marts (Gold, schema `dwh`).

Project overview: [README](../README.md). Silver details: [`docs/layers/silver_layer.md`](../docs/layers/silver_layer.md).

## Status

| Layer | Folder | Schema | Materialisation | Status |
|---|---|---|---|---|
| Silver | `models/staging/` | `staging` | view | ✅ 13 models, 185 tests (182 pass, 3 warn, 0 error) |
| Gold | `models/dwh/` | `dwh` | table | ✅ 13 models (5 dims, 4 facts, 1 bridge, 3 marts), 193 tests (193 pass, 0 warn, 0 error) |
| SCD2 snapshot | `snapshots/` | `snapshots` | – | Not used: SCD2 `dim_employees` is built in a model ([A-G01](../docs/quality/assumptions_log.md#a-g01--scd2-built-in-a-model-not-a-dbt-snapshot)) |

## Structure

```text
vietdist_dbt/
├── dbt_project.yml          # Folder → schema and materialisation
├── packages.yml             # dbt_utils 1.4.1
├── profiles.example.yml     # Template for ~/.dbt/profiles.yml (reads .env variables)
├── models/
│   ├── staging/
│   │   ├── _sources.yml     # The 11 raw tables
│   │   ├── _stg_models.yml  # Column docs and tests for every staging model
│   │   └── stg_*.sql        # 13 models: 6 masters, 5 facts, 2 sales targets
│   └── dwh/                 # Gold; each folder has a _*.yml with column docs and tests
│       ├── dims/            # 5 dims, incl. SCD2 dim_employees
│       ├── facts/           # 4 facts
│       ├── bridges/         # bridge_promotion_product
│       └── marts/           # 3 marts, one per Power BI page
├── analyses/                # Example queries per business requirement (br1_, br2_, br3_) + Step 3 checks
├── macros/
│   ├── clean_text.sql       # Fake nulls → NULL, trim, Unicode NFC
│   ├── clean_code.sql       # clean_text + upper-case, for ids and codes
│   └── generate_schema_name.sql  # Use schema names exactly as configured
└── tests/
    ├── generic/             # row_count_equals
    ├── dwh/                 # Singular tests: SCD2, spot checks, reconciliation
    └── staging/             # Singular tests: assert_* (error), warn_* (known issues)
```

## Run

From the project root, load `.env` into the terminal, then move into this folder:

```powershell
. .\scripts\load_env.ps1
cd vietdist_dbt
dbt deps
dbt build
```

On macOS/Linux, load the environment with `source scripts/load_env.sh`.

Useful commands:

| Command | What it does |
|---|---|
| `dbt debug` | Checks the connection and which `profiles.yml` is used |
| `dbt build` | Builds Silver, the seed `label_translations` and Gold, and runs all 382 tests, in dependency order |
| `dbt build -s staging --indirect-selection cautious` | Builds Silver only, with its 185 tests. Without the flag, dbt also runs 6 Gold tests that read staging models |
| `dbt build -s stg_returns+` | One model and everything downstream of it |
| `dbt test -s stg_sales_transactions` | Every test that reads one model (Gold tests included), without rebuilding |
| `dbt ls -s source:raw.src07_employee_master+` | What depends on one raw table |
| `dbt docs generate` then `dbt docs serve` | Lineage graph and column catalogue at `http://localhost:8080` |

The connection setup (`profiles.yml`, environment variables) is explained in [`docs/setup.md`](../docs/setup.md#3-environment-variables-and-dbt-profile).

## Conventions

- **Sources and refs.** Raw tables are read only through `{{ source('raw', ...) }}`; models refer to each other only with `{{ ref() }}`.
- **Naming.** Staging models are `stg_<entity>`; Gold will use `dim_`, `fact_`, `bridge_` and `mart_`.
- **One cleaning path.** Every text column goes through `clean_text()`; every id and code through `clean_code()`.
- **Traceable steps.** Each cleaning step in the SQL has a comment with its data issue (DQ) or assumption (A-) ID from [`docs/quality/data_issues.md`](../docs/quality/data_issues.md) and [`docs/quality/assumptions_log.md`](../docs/quality/assumptions_log.md).
- **Lineage columns kept.** `_source_file`, `_sheet_name`, `_row_number`, `_batch_id`, `_loaded_at` stay in every staging model.
- **Test severity.**
  - `error` for anything that must hold: keys, relationships, accepted values, row counts, reconciliation.
  - `warn` only for a known, accepted issue. These tests use `warn_if: != 0` and `error_if: != <count>`, so they warn at the documented count and fail the build if it changes.
- **Expected numbers are never estimated.** Every row count and amount in a test comes from `docs/quality/data_issues.md` or a profiling script in [`sql/profiling/`](../sql/profiling/).