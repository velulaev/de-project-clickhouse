# Аналитика рекламных кампаний в ClickHouse

Итоговый проект модуля «ClickHouse для задач инженера данных». База `ad_analytics`: сырые рекламные события → ETL → витрина KPI `campaign_kpi` (кампания × день × канал).

## Структура

| Файл | Что делает |
|---|---|
| `sql/01_ddl.sql` | База и таблицы: `channels`, `campaigns`, `raw_ads_events`, `campaign_kpi`; дополнительно `campaign_daily_agg` и `campaign_revenue` с Materialized View. Движки, партиции, ORDER BY, TTL, `LowCardinality` / `Enum8` |
| `sql/02_load_data.sql` | 5 каналов, 8 кампаний, 30 000 событий (impression / click / conversion, 4 устройства, 6 стран) |
| `sql/03_etl_kpi.sql` | ETL в витрину: показы, клики, конверсии, spend, revenue, CTR, CVR, CPA, ROI с защитой от деления на ноль |
| `sql/04_reports.sql` | Отчёты: топ-5 кампаний по ROI за 7 дней, топ-5 каналов по CPA, CTR < 1%, динамика по дням, расходы против дневного бюджета |
| `sql/05_admin.sql` | `system.parts`, `system.merges`, `system.query_log`, `EXPLAIN indexes`, TTL, сверка Materialized View |
| `sql/06_checks.sql` | Самопроверка требований автопроверки (13 проверок, все должны вернуть `passed = 1`) |
| `report.md` | Отчёт: архитектура, выбор движков, ORDER BY, партиций, TTL, формулы KPI, выводы |
| `run_all.sh` | Полный прогон в Docker-контейнере |

## Запуск

```bash
docker run -d --name clickhouse-server -p 8123:8123 -p 9000:9000 yandex/clickhouse-server:latest
./run_all.sh
```

Вручную: `docker exec -i clickhouse-server clickhouse-client --multiquery < sql/01_ddl.sql`, затем остальные файлы по порядку номеров.
