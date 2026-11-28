-- =====================================================================
-- 06_checks.sql — самопроверка: повторяет требования автопроверки.
-- Все строки результата должны иметь passed = 1.
-- =====================================================================

SELECT check_name, passed, details FROM
(
    SELECT '01 database ad_analytics exists' AS check_name,
           (SELECT count() FROM system.databases WHERE name = 'ad_analytics') = 1 AS passed,
           '' AS details
    UNION ALL
    SELECT '02 required tables exist',
           (SELECT count() FROM system.tables WHERE database = 'ad_analytics'
              AND name IN ('channels', 'campaigns', 'raw_ads_events', 'campaign_kpi')) = 4,
           ''
    UNION ALL
    SELECT '03 required columns exist',
           (SELECT count() FROM system.columns WHERE database = 'ad_analytics' AND
              ((table = 'campaigns' AND name IN ('campaign_id','campaign_name','channel_id','start_date',
                                                 'end_date','daily_budget','target_audience'))
            OR (table = 'channels' AND name IN ('channel_id','channel_name','channel_type'))
            OR (table = 'raw_ads_events' AND name IN ('event_id','event_date','campaign_id','channel_id',
                                                      'event_type','cost','revenue','device','country'))
            OR (table = 'campaign_kpi' AND name IN ('campaign_id','event_date','channel_id','impressions',
                                                    'clicks','conversions','spend','revenue','ctr','cvr',
                                                    'cpa','roi')))) = 7 + 3 + 9 + 12,
           ''
    UNION ALL
    SELECT '04 channels >= 4, campaigns >= 4, audiences > 1',
           (SELECT count() FROM ad_analytics.channels) >= 4
           AND (SELECT count() FROM ad_analytics.campaigns) >= 4
           AND (SELECT uniqExact(target_audience) FROM ad_analytics.campaigns) > 1,
           concat(toString((SELECT count() FROM ad_analytics.channels)), ' channels / ',
                  toString((SELECT count() FROM ad_analytics.campaigns)), ' campaigns')
    UNION ALL
    SELECT '05 events >= 10000',
           (SELECT count() FROM ad_analytics.raw_ads_events) >= 10000,
           toString((SELECT count() FROM ad_analytics.raw_ads_events))
    UNION ALL
    SELECT '06 event types impression/click/conversion',
           (SELECT uniqExact(event_type) FROM ad_analytics.raw_ads_events) = 3,
           ''
    UNION ALL
    SELECT '07 several devices and countries',
           (SELECT uniqExact(device) FROM ad_analytics.raw_ads_events) > 1
           AND (SELECT uniqExact(country) FROM ad_analytics.raw_ads_events) > 1,
           ''
    UNION ALL
    SELECT '08 kpi mart is filled',
           (SELECT count() FROM ad_analytics.campaign_kpi) > 0,
           toString((SELECT count() FROM ad_analytics.campaign_kpi))
    UNION ALL
    SELECT '09 one row per campaign/date/channel, groups match raw',
           (SELECT count() FROM ad_analytics.campaign_kpi)
             = (SELECT uniqExact(campaign_id, event_date, channel_id) FROM ad_analytics.raw_ads_events)
           AND (SELECT count() FROM (SELECT campaign_id, event_date, channel_id
                                     FROM ad_analytics.campaign_kpi
                                     GROUP BY campaign_id, event_date, channel_id
                                     HAVING count() > 1)) = 0,
           ''
    UNION ALL
    SELECT '10 impressions/clicks/conversions/spend/revenue match raw (per group)',
           (SELECT count()
            FROM ad_analytics.campaign_kpi AS k
            FULL OUTER JOIN
            (
                SELECT campaign_id, event_date, channel_id,
                       countIf(event_type = 'impression') AS i,
                       countIf(event_type = 'click')      AS c,
                       countIf(event_type = 'conversion') AS v,
                       sum(cost)                          AS s,
                       sum(revenue)                       AS r
                FROM ad_analytics.raw_ads_events
                GROUP BY campaign_id, event_date, channel_id
            ) AS e
            ON k.campaign_id = e.campaign_id AND k.event_date = e.event_date AND k.channel_id = e.channel_id
            WHERE k.impressions != e.i OR k.clicks != e.c OR k.conversions != e.v
               OR k.spend != e.s OR k.revenue != e.r) = 0,
           ''
    UNION ALL
    SELECT '11 totals match raw',
           (SELECT sum(impressions) FROM ad_analytics.campaign_kpi)
             = (SELECT countIf(event_type = 'impression') FROM ad_analytics.raw_ads_events)
           AND (SELECT sum(spend) FROM ad_analytics.campaign_kpi)
             = (SELECT sum(cost) FROM ad_analytics.raw_ads_events)
           AND (SELECT sum(revenue) FROM ad_analytics.campaign_kpi)
             = (SELECT sum(revenue) FROM ad_analytics.raw_ads_events),
           ''
    UNION ALL
    SELECT '12 zero denominators handled (no inf/nan) and present in data',
           (SELECT countIf(NOT isFinite(ctr) OR NOT isFinite(cvr) OR NOT isFinite(cpa) OR NOT isFinite(roi))
            FROM ad_analytics.campaign_kpi) = 0
           AND (SELECT countIf(conversions = 0) FROM ad_analytics.campaign_kpi) > 0
           AND (SELECT countIf(spend = 0) FROM ad_analytics.campaign_kpi) > 0,
           concat('groups without conversions: ',
                  toString((SELECT countIf(conversions = 0) FROM ad_analytics.campaign_kpi)),
                  ', without spend: ',
                  toString((SELECT countIf(spend = 0) FROM ad_analytics.campaign_kpi)))
    UNION ALL
    SELECT '13 invariants and formulas',
           (SELECT countIf(
                spend < 0 OR revenue < 0
                OR abs(ctr - if(impressions > 0, clicks / impressions, 0)) > 1e-5
                OR abs(cvr - if(clicks > 0, conversions / clicks, 0)) > 1e-5
                OR abs(cpa - if(conversions > 0, toFloat64(spend) / conversions, 0)) > 1e-3
                OR abs(roi - if(spend > 0, toFloat64(revenue - spend) / toFloat64(spend), 0)) > 1e-5)
            FROM ad_analytics.campaign_kpi) = 0,
           ''
)
ORDER BY check_name;
