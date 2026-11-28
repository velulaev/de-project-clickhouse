-- =====================================================================
-- 02_load_data.sql — справочники и генерация событий
-- Даты строятся от today(), чтобы в данных всегда были «последние 7 дней».
-- В ClickHouse одинаковые вызовы rand() внутри строки вычисляются один раз,
-- поэтому у каждого вызова свой аргумент: rand(1), rand(2), ...
-- =====================================================================

TRUNCATE TABLE IF EXISTS ad_analytics.channels;
TRUNCATE TABLE IF EXISTS ad_analytics.campaigns;
TRUNCATE TABLE IF EXISTS ad_analytics.raw_ads_events;
TRUNCATE TABLE IF EXISTS ad_analytics.campaign_daily_agg;
TRUNCATE TABLE IF EXISTS ad_analytics.campaign_revenue;

INSERT INTO ad_analytics.channels (channel_id, channel_name, channel_type) VALUES
    (1, 'Yandex Direct', 'paid'),
    (2, 'VK Ads',        'paid'),
    (3, 'Telegram Ads',  'paid'),
    (4, 'Email',         'owned'),
    (5, 'Partner CPA',   'paid');

-- 8 кампаний, разные каналы и целевые аудитории
INSERT INTO ad_analytics.campaigns
    (campaign_id, campaign_name, channel_id, start_date, end_date, daily_budget, target_audience)
VALUES
    (101, 'Winter Sale Search',     1, today() - 75, today() + 15, 900.00,  'adults 25-44'),
    (102, 'Brand Awareness VK',     2, today() - 70, today() + 30, 700.00,  'youth 18-24'),
    (103, 'Retargeting Telegram',   3, today() - 60, today() + 10, 400.00,  'cart abandoners'),
    (104, 'Newsletter Promo',       4, today() - 75, today() + 60, 0.00,    'subscribers'),
    (105, 'New Year Gifts Search',  1, today() - 30, today() + 35, 1200.00, 'families'),
    (106, 'Lookalike VK',           2, today() - 45, today() + 20, 600.00,  'lookalike buyers'),
    (107, 'Partner Leads',          5, today() - 60, today() + 30, 500.00,  'b2b managers'),
    (108, 'Premium Telegram',       3, today() - 20, today() + 40, 350.00,  'premium 35-55');

-- 30 000 событий: каждая дата лежит внутри периода своей кампании
-- (от start_date до сегодняшнего дня, не позже end_date).
-- Типы: ~86% impression, ~11% click, ~3% conversion (у кампании 102 CTR < 1%).
-- Стоимость: показ — CPM-модель (0.02–0.11), клик — CPC (5–40), конверсия бесплатна.
-- Канал Email (owned) не стоит ничего → есть группы с нулевыми расходами.
-- Доход есть только у конверсий (300–5000).
INSERT INTO ad_analytics.raw_ads_events
    (event_id, event_date, event_time, campaign_id, channel_id, event_type,
     cost, revenue, device, country)
SELECT
    generateUUIDv4()                                         AS event_id,
    x.ev_date                                                AS event_date,
    toDateTime(x.ev_date) + (rand(1) % 86400)                AS event_time,
    x.campaign_id                                            AS campaign_id,
    x.channel_id                                             AS channel_id,
    x.ev_type                                                AS event_type,
    toDecimal64(
        if(x.channel_id = 4, 0,
           multiIf(x.ev_type = 'impression', 0.02 + (rand(2) % 900) / 10000.0,
                   x.ev_type = 'click',      5 + (rand(3) % 3500) / 100.0,
                   0)), 4)                                   AS cost,
    toDecimal64(
        if(x.ev_type = 'conversion', 300 + (rand(4) % 470000) / 100.0, 0), 4) AS revenue,
    arrayElement(['desktop', 'mobile', 'tablet', 'smart_tv'],
                 1 + (rand(5) % 4))                          AS device,
    arrayElement(['RU', 'KZ', 'BY', 'UZ', 'AM', 'GE'],
                 1 + (rand(6) % 6))                          AS country
FROM
(
    SELECT
        e.campaign_id                                        AS campaign_id,
        c.channel_id                                         AS channel_id,
        e.ev_type                                            AS ev_type,
        c.start_date
          + (e.r % (dateDiff('day', c.start_date, least(c.end_date, today())) + 1)) AS ev_date
    FROM
    (
        SELECT
            arrayElement([101, 102, 103, 104, 105, 106, 107, 108],
                         1 + (rand(8) % 8))                  AS campaign_id,
            -- охватная кампания 102 почти не кликается (CTR < 1%)
            multiIf(rand(9) % 1000 < if(campaign_id = 102, 988, 860), 'impression',
                    rand(9) % 1000 < if(campaign_id = 102, 996, 970), 'click',
                    'conversion')                            AS ev_type,
            rand(7)                                          AS r
        FROM numbers(30000)
    ) AS e
    INNER JOIN ad_analytics.campaigns AS c ON c.campaign_id = e.campaign_id
) AS x;
