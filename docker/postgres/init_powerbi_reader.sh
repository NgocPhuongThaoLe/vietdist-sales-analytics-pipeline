#!/bin/sh
# Sets the password of the read-only role powerbi_reader (the role itself is created in init_db.sql).
# The password comes from POWERBI_PASSWORD in .env, passed in by docker-compose.yml, so it is never
# written in a committed file.
#
# Docker runs this script on the first start of an empty volume, right after init_db.sql
# (the files in /docker-entrypoint-initdb.d/ run in name order).
# On an existing database, run it once by hand (docs/setup.md, section 4):
#   docker compose exec postgres sh /docker-entrypoint-initdb.d/init_powerbi_reader.sh
#
# No "set -e" and no "exit": the Docker entrypoint may source this file instead of running it,
# and an exit would then stop the entrypoint itself.

if [ -z "${POWERBI_PASSWORD:-}" ]; then
    echo "init_powerbi_reader: POWERBI_PASSWORD is not set; powerbi_reader has no password and cannot log in." >&2
else
    # :'pw' lets psql quote the value, so any character in the password is safe
    psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -v pw="$POWERBI_PASSWORD" <<'SQL'
ALTER ROLE powerbi_reader WITH LOGIN PASSWORD :'pw';
SQL
    echo "init_powerbi_reader: password set for powerbi_reader."
fi