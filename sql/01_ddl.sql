-- =====================================================================
-- 01_ddl.sql — база ad_analytics и таблицы
-- Запуск: clickhouse-client --multiquery < sql/01_ddl.sql
-- Скрипт пересоздаёт объекты: проект разворачивается с чистого состояния.
-- =====================================================================

CREATE DATABASE IF NOT EXISTS ad_analytics;

DROP TABLE IF EXISTS ad_analytics.mv_campaign_daily;
DROP TABLE IF EXISTS ad_analytics.mv_campaign_revenue;
DROP TABLE IF EXISTS ad_analytics.campaign_daily_agg;
DROP TABLE IF EXISTS ad_analytics.campaign_revenue;
DROP TABLE IF EXISTS ad_analytics.campaign_kpi;
DROP TABLE IF EXISTS ad_analytics.raw_ads_events;
DROP TABLE IF EXISTS ad_analytics.campaigns;
DROP TABLE IF EXISTS ad_analytics.channels;

-- ---------------------------------------------------------------------
-- Справочники. Маленькие таблицы: MergeTree без партиций,
-- ORDER BY по ключу для быстрого поиска и JOIN.
-- ---------------------------------------------------------------------

CREATE TABLE ad_analytics.channels
(
    channel_id   UInt16,
    channel_name String,
    channel_type LowCardinality(String)      -- paid / owned
)
ENGINE = MergeTree
ORDER BY channel_id;

CREATE TABLE ad_analytics.campaigns
(
    campaign_id     UInt32,
    campaign_name   String,
    channel_id      UInt16,
    start_date      Date,
    end_date        Date,
    daily_budget    Decimal(18, 2),
    target_audience LowCardinality(String)
)
ENGINE = MergeTree
ORDER BY campaign_id
-- Завершённые кампании старше 2 лет удаляются из справочника
TTL end_date + INTERVAL 2 YEAR DELETE;

-- ---------------------------------------------------------------------
-- Сырые события.
-- MergeTree: вставка пачками, хранение по колонкам со сжатием.
-- PARTITION BY месяц: отчёты фильтруют по периоду, а старые месяцы удаляются
--   целиком; месяц даёт крупные партиции без «россыпи» мелких частей.
-- ORDER BY (campaign_id, event_date, event_type): почти все запросы фильтруют
--   и группируют по кампании и дате; event_type в конце ускоряет countIf
--   по типу события и улучшает сжатие.
-- TTL 180 дней: сырые события нужны для пересчёта витрины и разборов,
--   долгосрочная история хранится в агрегированной витрине.
-- LowCardinality / Enum8 для полей с малым числом значений.
-- ---------------------------------------------------------------------

CREATE TABLE ad_analytics.raw_ads_events
(
    event_id    UUID,
    event_date  Date,
    event_time  DateTime,
    campaign_id UInt32,
    channel_id  UInt16,
    event_type  Enum8('impression' = 1, 'click' = 2, 'conversion' = 3),
    cost        Decimal(18, 4),
    revenue     Decimal(18, 4),
    device      LowCardinality(String),
    country     LowCardinality(String)
)
ENGINE = MergeTree
PARTITION BY toYYYYMM(event_date)
ORDER BY (campaign_id, event_date, event_type)
TTL event_date + INTERVAL 180 DAY DELETE;

-- ---------------------------------------------------------------------
-- Итоговая витрина KPI: кампания × день × канал.
-- MergeTree + полная пересборка в ETL (02 → 03): значения KPI — отношения,
-- их нельзя складывать, поэтому SummingMergeTree для витрины не подходит.
-- ORDER BY (campaign_id, event_date, channel_id) совпадает с ключом агрегации
-- и с фильтрами отчётов (кампания, период).
-- TTL 2 года: витрина компактна и хранит историю дольше сырых событий.
-- ---------------------------------------------------------------------

CREATE TABLE ad_analytics.campaign_kpi
(
    campaign_id UInt32,
    event_date  Date,
    channel_id  UInt16,
    impressions UInt64,
    clicks      UInt64,
    conversions UInt64,
    spend       Decimal(18, 4),
    revenue     Decimal(18, 4),
    ctr         Float64,     -- clicks / impressions
    cvr         Float64,     -- conversions / clicks
    cpa         Float64,     -- spend / conversions
    roi         Float64,     -- (revenue - spend) / spend
    updated_at  DateTime DEFAULT now()
)
ENGINE = MergeTree
PARTITION BY toYYYYMM(event_date)
ORDER BY (campaign_id, event_date, channel_id)
TTL event_date + INTERVAL 2 YEAR DELETE;

-- ---------------------------------------------------------------------
-- Дополнительно: ежедневная предагрегация через Materialized View.
-- SummingMergeTree складывает счётчики при слияниях; MV наполняет таблицу
-- автоматически при каждой вставке в raw_ads_events.
-- ---------------------------------------------------------------------

CREATE TABLE ad_analytics.campaign_daily_agg
(
    campaign_id UInt32,
    event_date  Date,
    channel_id  UInt16,
    impressions UInt64,
    clicks      UInt64,
    conversions UInt64,
    spend       Decimal(18, 4),
    revenue     Decimal(18, 4)
)
ENGINE = SummingMergeTree((impressions, clicks, conversions, spend, revenue))
PARTITION BY toYYYYMM(event_date)
ORDER BY (campaign_id, event_date, channel_id)
TTL event_date + INTERVAL 2 YEAR DELETE;

CREATE MATERIALIZED VIEW ad_analytics.mv_campaign_daily
TO ad_analytics.campaign_daily_agg
AS
SELECT campaign_id,
       event_date,
       channel_id,
       countIf(event_type = 'impression') AS impressions,
       countIf(event_type = 'click')      AS clicks,
       countIf(event_type = 'conversion') AS conversions,
       sum(cost)                          AS spend,
       sum(revenue)                       AS revenue
FROM ad_analytics.raw_ads_events
GROUP BY campaign_id, event_date, channel_id;

-- Дополнительно: доходы от лидогенерации (события-конверсии)
CREATE TABLE ad_analytics.campaign_revenue
(
    event_id    UUID,
    event_date  Date,
    campaign_id UInt32,
    channel_id  UInt16,
    revenue     Decimal(18, 4),
    device      LowCardinality(String),
    country     LowCardinality(String)
)
ENGINE = MergeTree
PARTITION BY toYYYYMM(event_date)
ORDER BY (campaign_id, event_date)
TTL event_date + INTERVAL 2 YEAR DELETE;

CREATE MATERIALIZED VIEW ad_analytics.mv_campaign_revenue
TO ad_analytics.campaign_revenue
AS
SELECT event_id, event_date, campaign_id, channel_id, revenue, device, country
FROM ad_analytics.raw_ads_events
WHERE event_type = 'conversion';
