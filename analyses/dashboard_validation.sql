-- =====================================================================
-- MetroEats M4 dashboard: validation queries on the star schema
-- Run in BigQuery. The Power BI numbers must match these results.
-- Rules (same as the dashboard and M3 Part 4):
--   * Revenue = delivered orders only, quantity outlier lines excluded
--   * Commission = outlier lines excluded (cancelled lines are already 0 in the fact)
--   * Cancellation rate = all orders, counted at order grain
--   * Feb 2025 excluded (data ends Feb 4, 2025)
-- =====================================================================


-- V1. Headline KPIs (Overview page)
-- Expected: 81,222.99 | 12,534.27 | 2,581 | 2,287 | 11.4 | 35.52 | 15.4
WITH kpis AS (
    SELECT
        SUM(IF(f.order_status = 'Delivered' AND NOT f.is_qty_outlier, f.net_amount, 0))  AS net_revenue,
        SUM(IF(NOT f.is_qty_outlier, f.commission_amount, 0))                            AS platform_commission,
        COUNT(DISTINCT f.order_id)                                                       AS total_orders,
        COUNT(DISTINCT IF(f.order_status = 'Delivered', f.order_id, NULL))               AS delivered_orders,
        COUNT(DISTINCT IF(f.order_status = 'Cancelled', f.order_id, NULL))               AS cancelled_orders
    FROM `aly6600-big-query.Final_project_marts.fct_order_lines` f
    JOIN `aly6600-big-query.Final_project_marts.dim_date` d ON f.date_key = d.date_key
    WHERE d.full_date < '2025-02-01'
)
SELECT
    ROUND(net_revenue, 2)                                          AS net_revenue,
    ROUND(platform_commission, 2)                                  AS platform_commission,
    total_orders,
    delivered_orders,
    ROUND(100 * SAFE_DIVIDE(cancelled_orders, total_orders), 1)    AS cancellation_rate_pct,
    ROUND(SAFE_DIVIDE(net_revenue, delivered_orders), 2)           AS aov,
    ROUND(100 * SAFE_DIVIDE(platform_commission, net_revenue), 1)  AS take_rate_pct
FROM kpis;


-- V2. Revenue vs platform commission by cuisine (Cuisine profitability page)
-- Expected: Salads #1 in revenue (9,484.13) but #6 in commission (13.4%);
--           Thai #3 in revenue but #1 in commission (1,436.02, 17.1%)
SELECT
    r.cuisine,
    ROUND(SUM(f.net_amount), 2)                                         AS net_revenue,
    ROUND(SUM(f.commission_amount), 2)                                  AS platform_commission,
    ROUND(100 * SUM(f.commission_amount) / SUM(f.net_amount), 1)        AS take_rate_pct,
    RANK() OVER (ORDER BY SUM(f.net_amount) DESC)                       AS revenue_rank,
    RANK() OVER (ORDER BY SUM(f.commission_amount) DESC)                AS commission_rank
FROM `aly6600-big-query.Final_project_marts.fct_order_lines` f
JOIN `aly6600-big-query.Final_project_marts.dim_restaurant` r ON f.restaurant_key = r.restaurant_key
JOIN `aly6600-big-query.Final_project_marts.dim_date` d ON f.date_key = d.date_key
WHERE f.order_status = 'Delivered'
  AND NOT f.is_qty_outlier
  AND d.full_date < '2025-02-01'
GROUP BY r.cuisine
ORDER BY platform_commission DESC;


-- V3a. Cancellation rate by cuisine, order level (Revenue risks page)
-- Expected: Vegan 15.4 | Pizza 13.0 | Salads 12.8 ... Sushi 7.7 (orders sum to 2,581)
SELECT
    r.cuisine,
    COUNT(DISTINCT f.order_id)                                                          AS orders,
    ROUND(100 * COUNT(DISTINCT IF(f.order_status = 'Cancelled', f.order_id, NULL))
              / COUNT(DISTINCT f.order_id), 1)                                          AS cancellation_rate_pct
FROM `aly6600-big-query.Final_project_marts.fct_order_lines` f
JOIN `aly6600-big-query.Final_project_marts.dim_restaurant` r ON f.restaurant_key = r.restaurant_key
JOIN `aly6600-big-query.Final_project_marts.dim_date` d ON f.date_key = d.date_key
WHERE d.full_date < '2025-02-01'
GROUP BY r.cuisine
ORDER BY cancellation_rate_pct DESC;


-- V3b. Share of delivered revenue from restaurants that are inactive today (Revenue risks page)
-- restaurant_id (not restaurant_key) so Type 2 versions are not counted as extra restaurants
-- Expected: Active 29 / 59,954.26 / 73.8 | Inactive 11 / 21,268.73 / 26.2
SELECT
    IF(r.is_active, 'Active', 'Inactive')                                   AS restaurant_status,
    COUNT(DISTINCT r.restaurant_id)                                         AS restaurants,
    ROUND(SUM(f.net_amount), 2)                                             AS net_revenue,
    ROUND(100 * SUM(f.net_amount) / SUM(SUM(f.net_amount)) OVER (), 1)      AS share_pct
FROM `aly6600-big-query.Final_project_marts.fct_order_lines` f
JOIN `aly6600-big-query.Final_project_marts.dim_restaurant` r ON f.restaurant_key = r.restaurant_key
JOIN `aly6600-big-query.Final_project_marts.dim_date` d ON f.date_key = d.date_key
WHERE f.order_status = 'Delivered'
  AND NOT f.is_qty_outlier
  AND d.full_date < '2025-02-01'
GROUP BY restaurant_status;


-- V4. Top 10 restaurants by delivered net revenue, with their take rate
-- Validates recommended action 1: active top earners still paying 12%
-- Expected: Leafy Co #5 (#2), Spice Route #4 (#3), Leafy Co #4 (#4) at 12%, all Active;
--           Smoke Stack #4 (#9) at 12% but Inactive
SELECT
    r.restaurant_name,
    r.cuisine,
    IF(r.is_active, 'Active', 'Inactive')                         AS restaurant_status,
    ROUND(SUM(f.net_amount), 2)                                   AS net_revenue,
    ROUND(100 * SUM(f.commission_amount) / SUM(f.net_amount), 1)  AS take_rate_pct,
    RANK() OVER (ORDER BY SUM(f.net_amount) DESC)                 AS revenue_rank
FROM `aly6600-big-query.Final_project_marts.fct_order_lines` f
JOIN `aly6600-big-query.Final_project_marts.dim_restaurant` r ON f.restaurant_key = r.restaurant_key
JOIN `aly6600-big-query.Final_project_marts.dim_date` d ON f.date_key = d.date_key
WHERE f.order_status = 'Delivered'
  AND NOT f.is_qty_outlier
  AND d.full_date < '2025-02-01'
GROUP BY r.restaurant_id, r.restaurant_name, r.cuisine, r.is_active
ORDER BY net_revenue DESC
LIMIT 10;
