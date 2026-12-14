# Bronze Layer

How the 10 source files are loaded into PostgreSQL schema `raw`: connection, parsing rules, metadata columns, re-runs and the ingestion log. The files themselves are described in [`data_sources.md`](../design/data_sources.md).

The Bronze layer loads the 10 source files into PostgreSQL **as delivered**, with no cleaning or business logic. It does three things: makes the raw data queryable, makes each row traceable to its source file, and makes reloads safe. All cleaning (types, phone/tax_code fixes, Unicode NFC, dropping derived columns) happens later in the Silver layer (dbt staging models).

| Item | Choice |
|---|---|
| Source location | Local folder `data/raw/` (10 files, ~25 MB, CSV + XLSX) |
| Target | PostgreSQL 16 (Docker Compose), schema `raw` |
| Tooling | Python 3.13, pandas, openpyxl, SQLAlchemy 2, psycopg2 |
| Load pattern | Full refresh per source file, skipped if the file is unchanged (hash check) |
| Load method | Postgres `COPY ... FROM STDIN` (SRC01, 119k rows, loads in ~10 s) |
| Entry point | `python loaders/run_all.py` (loads all sources) |

## Source connection and file parsing

**Connection.** Database credentials are read from `.env`, which is never committed. PostgreSQL runs in Docker on host port `POSTGRES_PORT` (default `5433`). Setup details: [`setup.md`](../setup.md#4-postgresql-setup).

`init_db.sql` creates the schemas `raw`, `staging`, `dwh` and `snapshots`, plus the table `raw.ingest_log`. Docker runs it the first time the container starts on an empty volume, and the loader runs the same file at the start of every load (`ensure_log_table` in `loader.py`), so an existing database picks up new schemas or tables without a manual step.

**Source registry.** Every source is declared once in the `SOURCES` list in [`loaders/config.py`](../../loaders/config.py). Each entry has the source id, the file name, the format and the target table. For Excel files, it also maps each sheet to load to a target table. Sheets not listed in that mapping are skipped. The loader loops over this registry, so adding a source means adding config, not code. Sheet names must match the Excel file exactly. If a listed sheet is missing, the source fails with a message that lists the sheets that are available.

**Parsing rules** ([`loaders/reader.py`](../../loaders/reader.py)):
- **Every column is read as text** (`dtype=str`, `keep_default_na=False`). This stops pandas from changing data on read, for example turning `tax_code` into a float or dropping leading zeros. Type casting is left to Silver on purpose.
- **Empty cells become `NULL`**, so Silver can use `not_null` tests directly. Text such as `NA` or `null` is not treated as missing and stays text.
- **CSV**: encoding `utf-8-sig` (UTF-8, BOM-safe for Vietnamese text), comma-delimited, header on row 1.
- **XLSX**: only the sheets listed in the registry are loaded. Summary sheets are skipped (`Summary` in SRC02, `Category_Summary` in SRC04).
- **Multi-version sheets are unioned into one table per entity**, and `_sheet_name` records the version:
  - SRC02: target v1 (full year) and v2 (H2 re-plan) go into `src02_sales_target`.
  - SRC07: employee v1 and v2 go into `src07_employee_master`, and `Change_Log` goes into its own table.

  This keeps the history that Silver needs for target versioning and SCD2, and a version can be filtered with a `WHERE` clause.
- **Light tidy-up only**, with no cell values changed. Spaces around column names are trimmed. Rows where every cell is empty are dropped (the count is logged). Columns with no header (`Unnamed: n`) are dropped if they are completely empty. Column names are otherwise kept as in the source.

The sources, the sheets loaded from each and their raw tables are listed in [`data_sources.md`](../design/data_sources.md#source-files-and-volume).

## Raw data ingestion and metadata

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

**Re-runnable by design.** Before loading, the loader computes the file's SHA-256 and checks `raw.ingest_log`. If the **latest** successful load of the same source has the same hash, raw already holds this file and the whole file is `skipped`. Otherwise every table from that file is reloaded, including when a file is restored to an older version: A → B → A reloads A (tested on SRC06, 2026-12-14). Until v1.0.0 the check matched any past successful load, so a restored file was wrongly skipped and raw kept B. Running the loader twice therefore never creates duplicates.

```bash
python loaders/run_all.py                    # load all new/changed sources
python loaders/run_all.py --only SRC07       # one or more sources
python loaders/run_all.py --force            # reload even if unchanged
```

The skip is based on the file content only. After changing loader code or `config.py`, run with `--force`, or the old data stays in place.

**Pre-load check (optional, no database).** `python loaders/reader.py` reads every source and compares row counts with the data profile. It also flags columns that are not text, and values that look like floats (`123.0`).

## Ingestion log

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

```sql
SELECT source_id, sheet, target_table, status, row_count,
       finished_at - started_at AS duration
FROM raw.ingest_log
WHERE batch_id = (SELECT batch_id FROM raw.ingest_log ORDER BY log_id DESC LIMIT 1)
ORDER BY source_id, sheet;
```

**Bronze is done when** a single command loads all 10 sources into 11 raw tables. Each `row_count` must match the table in [`data_sources.md`](../design/data_sources.md#source-files-and-volume), and a second run must report every source as `skipped`.