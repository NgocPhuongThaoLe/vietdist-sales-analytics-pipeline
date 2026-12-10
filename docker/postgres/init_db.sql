-- Single source of truth for the schemas, the ingest log and the Power BI read-only role.
-- Docker runs this file on the first start of an empty volume.
-- loaders/loader.py (ensure_log_table) also runs it before every load,
-- so every statement must stay safe to repeat (IF NOT EXISTS).

-- Three-layer architecture
CREATE SCHEMA IF NOT EXISTS raw;       -- Layer 1: Bronze (Python loaders)
CREATE SCHEMA IF NOT EXISTS staging;   -- Layer 2: Silver (dbt views)
CREATE SCHEMA IF NOT EXISTS dwh;       -- Layer 3: Gold  (dbt star schema + marts)
CREATE SCHEMA IF NOT EXISTS snapshots; -- dbt snapshot (dim_employee SCD2)

-- One row per sheet (or CSV file) per run, written by the Python loaders
CREATE TABLE IF NOT EXISTS raw.ingest_log (
    log_id        BIGSERIAL PRIMARY KEY,
    batch_id      TEXT        NOT NULL,
    source_id     TEXT        NOT NULL,
    file_name     TEXT        NOT NULL,
    file_hash     TEXT,
    sheet         TEXT,
    target_table  TEXT,
    row_count     INTEGER,
    status        TEXT        NOT NULL,  -- success | skipped | failed
    error         TEXT,
    started_at    TIMESTAMPTZ NOT NULL,
    finished_at   TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS ix_ingest_log_lookup
    ON raw.ingest_log (source_id, file_hash, status);


-- Read-only login for Power BI: SELECT on schema dwh only (no raw, staging or seeds).
-- The password is NOT set here: this file is committed and the loader runs it too.
-- docker/postgres/init_powerbi_reader.sh sets it from POWERBI_PASSWORD (.env).
-- Without a password the role cannot log in, so a missing .env value fails safe.
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'powerbi_reader') THEN
        CREATE ROLE powerbi_reader LOGIN;
    END IF;
END
$$;

-- Every session of this role is read-only, even if a grant is added by mistake later
ALTER ROLE powerbi_reader SET default_transaction_read_only = on;

-- Schema access is re-granted here because rebuild_all drops and recreates schema dwh.
-- Table access: dbt grants SELECT on every dwh model after each build (+grants in
-- vietdist_dbt/dbt_project.yml), because dbt drops and recreates the tables.
-- The GRANT ON ALL TABLES below only covers tables that already exist when this file runs.
GRANT USAGE ON SCHEMA dwh TO powerbi_reader;
GRANT SELECT ON ALL TABLES IN SCHEMA dwh TO powerbi_reader;