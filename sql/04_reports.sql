-- =====================================================================
-- 04_reports.sql — бизнес-отчёты на витрине ad_analytics.campaign_kpi
-- Показатели за период пересчитываются из сумм (а не усредняются по дням)
-- по тем же формулам, что в витрине.
-- =====================================================================

-- 1. Топ-5 кампаний по ROI за последние 7 дней (включая сегодня)
SELECT
    k.campaign_id,
    any(c.campaign_name)                                         AS campaign_name,
    sum(k.spend)                                                 AS spend,
    sum(k.revenue)                                               AS revenue,
    if(sum(k.spend) > 0,
       round(toFloat64(sum(k.revenue) - sum(k.spend)) / toFloat64(sum(k.spend)), 4), 0) AS roi
FROM ad_analytics.campaign_kpi AS k
LEFT JOIN ad_analytics.campaigns AS c ON c.campaign_id = k.campaign_id
WHERE k.event_date >= today() - 6
GROUP BY k.campaign_id
HAVING spend > 0                    -- ROI без расходов не имеет смысла
ORDER BY roi DESC
LIMIT 5;

-- 2. Топ-5 каналов с лучшим (наименьшим) CPA за всё время
SELECT
    k.channel_id,
    any(ch.channel_name)                                         AS channel_name,
    sum(k.conversions)                                           AS conversions,
    sum(k.spend)                                                 AS spend,
    round(toFloat64(sum(k.spend)) / sum(k.conversions), 2)       AS cpa
FROM ad_analytics.campaign_kpi AS k
LEFT JOIN ad_analytics.channels AS ch ON ch.channel_id = k.channel_id
GROUP BY k.channel_id
HAVING conversions > 0 AND spend > 0   -- бесплатный канал не сравнивается по CPA
ORDER BY cpa ASC
LIMIT 5;

-- 3. Кампании с CTR ниже 1% (за всё время)
SELECT
    k.campaign_id,
    any(c.campaign_name)                                         AS campaign_name,
    sum(k.impressions)                                           AS impressions,
    sum(k.clicks)                                                AS clicks,
    if(sum(k.impressions) > 0, round(sum(k.clicks) / sum(k.impressions), 4), 0) AS ctr
FROM ad_analytics.campaign_kpi AS k
LEFT JOIN ad_analytics.campaigns AS c ON c.campaign_id = k.campaign_id
GROUP BY k.campaign_id
HAVING ctr < 0.01
ORDER BY ctr;

-- Тот же вопрос по дням: дни кампаний, где CTR < 1%
SELECT campaign_id, event_date, impressions, clicks, ctr
FROM ad_analytics.campaign_kpi
WHERE impressions > 0 AND ctr < 0.01
ORDER BY campaign_id, event_date;

-- 4. Динамика расходов и доходов по дням для выбранной кампании
--    (кампания задаётся параметром; по умолчанию 101)
SELECT
    event_date,
    day_spend,
    day_revenue,
    day_revenue - day_spend                                      AS day_profit,
    sum(day_revenue - day_spend) OVER (ORDER BY event_date)      AS cumulative_profit
FROM
(
    SELECT event_date,
           sum(spend)   AS day_spend,
           sum(revenue) AS day_revenue
    FROM ad_analytics.campaign_kpi
    WHERE campaign_id = 101
    GROUP BY event_date
)
ORDER BY event_date;

-- 5. Фактические затраты против дневного бюджета
SELECT
    k.campaign_id,
    any(c.campaign_name)                                         AS campaign_name,
    any(c.daily_budget)                                          AS daily_budget,
    count()                                                      AS active_days,
    round(avg(toFloat64(k.spend)), 2)                            AS avg_daily_spend,
    round(max(toFloat64(k.spend)), 2)                            AS max_daily_spend,
    countIf(k.spend > c.daily_budget)                            AS days_over_budget,
    if(any(c.daily_budget) > 0,
       round(100 * avg(toFloat64(k.spend)) / toFloat64(any(c.daily_budget)), 1), 0) AS budget_utilization_pct
FROM ad_analytics.campaign_kpi AS k
INNER JOIN ad_analytics.campaigns AS c ON c.campaign_id = k.campaign_id
GROUP BY k.campaign_id
ORDER BY budget_utilization_pct DESC;
