#!/usr/bin/env bash
# Полный прогон проекта с чистого состояния в контейнере ClickHouse.
# docker run -d --name clickhouse-server -p 8123:8123 -p 9000:9000 yandex/clickhouse-server:latest
set -euo pipefail

CONTAINER="${CONTAINER:-clickhouse-server}"
DIR="$(cd "$(dirname "$0")" && pwd)/sql"

for f in 01_ddl 02_load_data 03_etl_kpi 04_reports 05_admin 06_checks; do
    echo "=== ${f}.sql"
    docker exec -i "${CONTAINER}" clickhouse-client --multiquery --format PrettyCompact < "${DIR}/${f}.sql"
done
