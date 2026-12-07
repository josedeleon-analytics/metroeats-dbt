-- Staging: clean and type-cast raw menu items (one row per menu item)
WITH source AS (
    SELECT * FROM {{ source('raw', 'menu_items') }}
),

cleaned AS (
    SELECT
        CAST(item_id AS INT64)                      AS item_id,
        CAST(restaurant_id AS INT64)                AS restaurant_id,
        INITCAP(TRIM(item_name))                    AS item_name,
        INITCAP(TRIM(item_category))                AS item_category,  -- 5 standardized categories
        CAST(ROUND(base_price, 2) AS NUMERIC)       AS base_price      -- FLOAT -> NUMERIC (money)
    FROM source
    WHERE item_id IS NOT NULL
)

SELECT * FROM cleaned