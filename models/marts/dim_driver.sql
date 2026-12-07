-- Mart: driver dimension, one row per driver (30 rows). Type 1.
WITH drivers AS (
    SELECT * FROM {{ ref('stg_drivers') }}
),

-- Tenure is measured at the end of the order data, so it reflects the period analyzed
as_of AS (
    SELECT MAX(order_date) AS as_of_date FROM {{ ref('int_order_lines') }}
)

SELECT
    FARM_FINGERPRINT(CAST(d.driver_id AS STRING))       AS driver_key,    -- surrogate key
    d.driver_id,                                                          -- natural key
    d.driver_name,
    d.vehicle_type,
    d.region,
    d.hire_date,
    d.status,
    CASE
        WHEN DATE_DIFF(a.as_of_date, d.hire_date, DAY) < 365 THEN '<1 yr'
        WHEN DATE_DIFF(a.as_of_date, d.hire_date, DAY) < 730 THEN '1-2 yrs'
        ELSE '2+ yrs'
    END                                                 AS tenure_band
FROM drivers d
CROSS JOIN as_of a