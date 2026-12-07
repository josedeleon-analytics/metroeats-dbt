-- Mart: menu item dimension, one row per item (150 rows). Type 1.
-- No restaurant attributes: the item's owner in menu_items differs from the order's
-- restaurant on 4,883 of 5,011 lines, so the restaurant comes only from the fact.
WITH items AS (
    SELECT * FROM {{ ref('stg_menu_items') }}
)

SELECT
    FARM_FINGERPRINT(CAST(item_id AS STRING))   AS item_key,      -- surrogate key
    item_id,                                                      -- natural key
    item_name,
    item_category,
    base_price,
    CASE
        WHEN base_price < 10  THEN 'Low'
        WHEN base_price <= 17 THEN 'Mid'
        ELSE 'High'
    END                                         AS price_band
FROM items