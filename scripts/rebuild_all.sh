#!/usr/bin/env bash
# Rebuild the whole warehouse from scratch with one command:
#   drop schemas -> python loaders/run_all.py -> dbt deps -> dbt build
# Run from anywhere:  bash scripts/rebuild_all.sh      (Windows: use scripts/rebuild_all.ps1)
# Needs: docker compose with the postgres service up, the 10 files in data/raw/, .venv and .env.
#
# WARNING: drops raw, staging, dwh, seeds and snapshots. Everything in them is rebuilt from data/raw/,
# except the run history in raw.ingest_log, which starts again.
#
# Each step is timed, the first non-zero exit code stops the run, and the full output goes to
# logs/rebuild_<timestamp>.log.
set -u -o pipefail
cd "$(dirname "$0")/.." || exit 1
root=$(pwd)

# Use the project's virtual environment even when it is not activated
[ -d "$root/.venv/bin" ] && PATH="$root/.venv/bin:$PATH"
export PYTHONIOENCODING=utf-8

mkdir -p logs
log="$root/logs/rebuild_$(date +%Y%m%d_%H%M%S).log"
timings=""
start=$(date +%s)

say() { echo "$*" | tee -a "$log"; }

summary() {
    say ""
    say "=== Summary"
    printf '%s' "$timings" | tee -a "$log"
    say "$(printf '%-28s %8d s' 'Total' $(( $(date +%s) - start )))"
    grep 'Done\. PASS=' "$log" | tail -n 1 | tee -a "$log"
    say "Result: $1"
    say "Log: $log"
}

# Runs one step, streams its output to the console and the log, stops on a non-zero exit code
step() {
    local name=$1; shift
    local t0 code
    say ""
    say "=== $name"
    t0=$(date +%s)
    "$@" 2>&1 | tee -a "$log"
    code=${PIPESTATUS[0]}
    timings+=$(printf '%-28s %8d s   exit %d' "$name" $(( $(date +%s) - t0 )) "$code")$'\n'
    if [ "$code" -ne 0 ]; then
        say ""
        say "STOPPED: $name failed (exit code $code)"
        summary FAILED
        exit 1
    fi
}

# Source files declared in loaders/config.py but missing on disk
check_files() {
    python -c "import sys; sys.path.insert(0, 'loaders'); from config import SOURCES, DATA_RAW_DIR as d; m = [s['file'] for s in SOURCES if not (d / s['file']).exists()]; print('missing source files:', m or 'none'); sys.exit(1 if m else 0)"
}

check_postgres() {
    docker compose exec -T postgres sh -c 'pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < /dev/null
}

# lock_timeout: a forgotten SQL client or Power BI session must not block the drop for ever
drop_schemas() {
    echo "set lock_timeout = '30s'; drop schema if exists raw, staging, dwh, seeds, snapshots cascade;" |
        docker compose exec -T postgres sh -c 'psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
}

# shellcheck disable=SC1091
source scripts/load_env.sh || exit 1

# Nothing is dropped unless it can be rebuilt
step "0a. Check source files"   check_files
step "0b. Check PostgreSQL"     check_postgres

step "1. Drop schemas"          drop_schemas
step "2. Load raw (Bronze)"     python loaders/run_all.py
cd "$root/vietdist_dbt" || exit 1
step "3. dbt deps"              dbt --no-use-colors deps
step "4. dbt build"             dbt --no-use-colors build
summary OK
