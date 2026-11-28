-- =====================================================================
-- 03_etl_kpi.sql — ETL: raw_ads_events → campaign_kpi
--
-- Зерно: campaign_id × event_date × channel_id.
-- Формулы (одни и те же в витрине и во всех отчётах):
--   impressions = число событий 'impression'
--   clicks      = число событий 'click'
--   conversions = число событий 'conversion'
--   spend       = sum(cost)     — все расходы группы (показы + клики)
--   revenue     = sum(revenue)  — доход от конверсий
--   ctr = clicks / impressions,         0, если показов нет
--   cvr = conversions / clicks,         0, если кликов нет
--   cpa = spend / conversions,          0, если конверсий нет (в отчётах по CPA
--                                       такие группы исключаются: conversions > 0)
--   roi = (revenue - spend) / spend,    0, если расходов нет (например, канал Email)
-- Деление выполняется только при ненулевом знаменателе: ни ошибок,
-- ни inf/nan в витрине нет.
-- Пересборка полная (TRUNCATE + INSERT): повторный запуск даёт тот же результат.
-- =====================================================================

TRUNCATE TABLE IF EXISTS ad_analytics.campaign_kpi;

INSERT INTO ad_analytics.campaign_kpi
    (campaign_id, event_date, channel_id, impressions, clicks, conversions,
     spend, revenue, ctr, cvr, cpa, roi, updated_at)
SELECT
    campaign_id,
    event_date,
    channel_id,
    impressions,
    clicks,
    conversions,
    spend,
    revenue,
    if(impressions > 0, round(clicks / impressions, 6), 0)                   AS ctr,
    if(clicks > 0,      round(conversions / clicks, 6), 0)                   AS cvr,
    if(conversions > 0, round(toFloat64(spend) / conversions, 4), 0)         AS cpa,
    if(spend > 0,       round(toFloat64(revenue - spend) / toFloat64(spend), 6), 0) AS roi,
    now()                                                                    AS updated_at
FROM
(
    SELECT
        campaign_id,
        event_date,
        channel_id,
        countIf(event_type = 'impression') AS impressions,
        countIf(event_type = 'click')      AS clicks,
        countIf(event_type = 'conversion') AS conversions,
        sum(cost)                          AS spend,
        sum(revenue)                       AS revenue
    FROM ad_analytics.raw_ads_events
    GROUP BY campaign_id, event_date, channel_id
);

OPTIMIZE TABLE ad_analytics.campaign_kpi FINAL;
