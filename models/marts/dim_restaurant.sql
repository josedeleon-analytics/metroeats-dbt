-- Mart: restaurant dimension, hybrid SCD (one row per restaurant version, 40 restaurants).
-- Type 2 column (commission_rate) and version dates come from the snapshot (history).
-- Type 1 columns come from the current model, so corrections (e.g. 'Bbq' -> 'BBQ') overwrite every version.
WITH snap AS (
    SELECT restaurant_id, commission_rate, dbt_scd_id, dbt_valid_from, dbt_valid_to
    FROM {{ ref('snap_restaurants') }}
),

current_attrs AS (
    SELECT restaurant_id, restaurant_name, cuisine, zip, city, state, is_active
    FROM {{ ref('int_restaurants_deduped') }}
),

versioned AS (
    SELECT
        *,
        ROW_NUMBER() OVER (PARTITION BY restaurant_id ORDER BY dbt_valid_from) AS version_num
    FROM snap
)

SELECT
    FARM_FINGERPRINT(v.dbt_scd_id)                      AS restaurant_key,   -- surrogate key, unique per version
    v.restaurant_id,                                                         -- natural key
    c.restaurant_name,                                                       -- Type 1
    c.cuisine,                                                               -- Type 1
    c.zip,                                                                   -- Type 1
    c.city,                                                                  -- Type 1
    c.state,                                                                 -- Type 1
    v.commission_rate,                                                       -- Type 2
    c.is_active,                                                             -- Type 1
    IF(v.version_num = 1, DATE '1900-01-01', DATE(v.dbt_valid_from)) AS effective_date,
    COALESCE(DATE(v.dbt_valid_to), DATE '9999-12-31')   AS expiration_date,
    v.dbt_valid_to IS NULL                              AS is_current
FROM versioned v
LEFT JOIN current_attrs c
    ON v.restaurant_id = c.restaurant_id