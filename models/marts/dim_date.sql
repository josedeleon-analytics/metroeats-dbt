-- Mart: calendar dimension, one row per day, full years 2024-2025 (731 rows). Type 0.
WITH dates AS (
    SELECT d AS full_date
    FROM UNNEST(GENERATE_DATE_ARRAY(DATE '2024-01-01', DATE '2025-12-31')) AS d
)

SELECT
    CAST(FORMAT_DATE('%Y%m%d', full_date) AS INT64)     AS date_key,      -- e.g. 20240626
    full_date,
    FORMAT_DATE('%A', full_date)                        AS day_name,
    EXTRACT(DAYOFWEEK FROM full_date)                   AS day_of_week,   -- 1 = Sunday ... 7 = Saturday
    EXTRACT(DAYOFWEEK FROM full_date) IN (1, 7)         AS is_weekend,
    EXTRACT(ISOWEEK FROM full_date)                     AS week_of_year,
    EXTRACT(MONTH FROM full_date)                       AS month,
    FORMAT_DATE('%B', full_date)                        AS month_name,
    EXTRACT(QUARTER FROM full_date)                     AS quarter,
    EXTRACT(YEAR FROM full_date)                        AS year
FROM dates