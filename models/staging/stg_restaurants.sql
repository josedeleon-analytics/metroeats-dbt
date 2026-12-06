-- Staging: clean and type-cast raw restaurants (one row per source restaurant)
-- Note: duplicates 41/42 are kept here; they are merged in intermediate via the seed mapping
WITH source AS (
    SELECT * FROM {{ source('raw', 'restaurants') }}
),

cleaned AS (
    SELECT
        CAST(restaurant_id AS INT64)                    AS restaurant_id,
        TRIM(restaurant_name)                           AS restaurant_name,  -- removes trailing space ("nonna's kitchen ")
        CASE WHEN UPPER(TRIM(cuisine)) = 'BBQ' THEN 'BBQ'
             ELSE INITCAP(TRIM(cuisine)) END            AS cuisine,          -- "sushi" -> "Sushi", keeps "BBQ"
        LPAD(CAST(zip AS STRING), 5, '0')               AS zip,              -- restore leading zero
        INITCAP(TRIM(city))                             AS city,
        UPPER(TRIM(state))                              AS state,
        CAST(ROUND(commission_rate, 3) AS NUMERIC)      AS commission_rate,  -- 0.120 to 0.200
        CAST(is_active AS BOOL)                         AS is_active         -- 1/0 -> TRUE/FALSE
    FROM source
    WHERE restaurant_id IS NOT NULL
)

SELECT * FROM cleaned