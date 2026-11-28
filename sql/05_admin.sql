-- =====================================================================
-- 05_admin.sql — администрирование и проверка физической модели
-- =====================================================================

-- 1. Партиции и части: сколько строк и места занимает каждая партиция
SELECT
    table,
    partition,
    count()                                AS parts,
    sum(rows)                              AS rows,
    formatReadableSize(sum(bytes_on_disk)) AS size_on_disk
FROM system.parts
WHERE database = 'ad_analytics' AND active
GROUP BY table, partition
ORDER BY table, partition;

-- 2. Размер таблиц и степень сжатия
SELECT
    table,
    sum(rows)                                        AS rows,
    formatReadableSize(sum(data_compressed_bytes))   AS compressed,
    formatReadableSize(sum(data_uncompressed_bytes)) AS uncompressed,
    round(sum(data_uncompressed_bytes) / sum(data_compressed_bytes), 2) AS ratio
FROM system.parts
WHERE database = 'ad_analytics' AND active
GROUP BY table
ORDER BY sum(data_compressed_bytes) DESC;

-- 3. Текущие слияния (обычно пусто — слияния короткие)
SELECT database, table, elapsed, progress, num_parts, result_part_name
FROM system.merges
WHERE database = 'ad_analytics';

-- 4. Последние запросы к базе: длительность, прочитанные строки и объём
--    (system.query_log наполняется с задержкой до ~7 секунд)
SYSTEM FLUSH LOGS;
SELECT
    event_time,
    query_duration_ms,
    read_rows,
    formatReadableSize(read_bytes) AS read_size,
    substring(query, 1, 80)        AS query_head
FROM system.query_log
WHERE type = 'QueryFinish'
  AND has(databases, 'ad_analytics')
ORDER BY event_time DESC
LIMIT 20;

-- 5. Действие ORDER BY: фильтр по кампании и периоду читает только нужные гранулы
EXPLAIN indexes = 1
SELECT count(), sum(cost)
FROM ad_analytics.raw_ads_events
WHERE campaign_id = 101 AND event_date >= today() - 6;

-- 6. TTL таблиц (видно в DDL)
SELECT name, engine, partition_key, sorting_key,
       extract(create_table_query, 'TTL [^S]+') AS ttl
FROM system.tables
WHERE database = 'ad_analytics' AND engine LIKE '%MergeTree%'
ORDER BY name;

-- 7. Применить TTL сразу (обычно выполняется в фоне при слияниях)
ALTER TABLE ad_analytics.raw_ads_events MATERIALIZE TTL;

-- 8. Ручная очистка старой партиции (альтернатива TTL; пример, не выполняется):
-- ALTER TABLE ad_analytics.raw_ads_events DROP PARTITION 202501;

-- 9. Materialized View: предагрегат совпадает с витриной
--    (FINAL — чтобы SummingMergeTree досуммировал ещё не слитые части)
SELECT
    (SELECT sum(impressions) FROM ad_analytics.campaign_daily_agg FINAL)
      = (SELECT sum(impressions) FROM ad_analytics.campaign_kpi) AS mv_impressions_match,
    (SELECT sum(spend) FROM ad_analytics.campaign_daily_agg FINAL)
      = (SELECT sum(spend) FROM ad_analytics.campaign_kpi)       AS mv_spend_match,
    (SELECT count() FROM ad_analytics.campaign_revenue)
      = (SELECT sum(conversions) FROM ad_analytics.campaign_kpi) AS mv_revenue_rows_match;
