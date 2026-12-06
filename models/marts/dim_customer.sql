-- Mart: customer dimension, hybrid SCD (one row per customer version).
-- Type 2 columns (loyalty_tier, zip, city, state) and version dates come from the snapshot.
-- Type 1 columns (names, email, phone) and Type 0 signup_date come from current staging.
WITH snap AS (
    SELECT customer_id, loyalty_tier, zip, city, state, dbt_scd_id, dbt_valid_from, dbt_valid_to
    FROM {{ ref('snap_customers') }}
),

current_attrs AS (
    SELECT customer_id, first_name, last_name, email, phone, signup_date
    FROM {{ ref('stg_customers') }}
),

versioned AS (
    SELECT
        *,
        ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY dbt_valid_from) AS version_num
    FROM snap
)

SELECT
    FARM_FINGERPRINT(v.dbt_scd_id)                      AS customer_key,     -- surrogate key, unique per version
    v.customer_id,                                                           -- natural key
    c.first_name,                                                            -- Type 1
    c.last_name,                                                             -- Type 1
    c.email,                                                                 -- Type 1
    c.phone,                                                                 -- Type 1
    v.zip,                                                                   -- Type 2
    v.city,                                                                  -- Type 2
    v.state,                                                                 -- Type 2
    v.loyalty_tier,                                                          -- Type 2
    c.signup_date,                                                           -- Type 0
    IF(v.version_num = 1, DATE '1900-01-01', DATE(v.dbt_valid_from)) AS effective_date,
    COALESCE(DATE(v.dbt_valid_to), DATE '9999-12-31')   AS expiration_date,
    v.dbt_valid_to IS NULL                              AS is_current
FROM versioned v
LEFT JOIN current_attrs c
    ON v.customer_id = c.customer_id