-- Intermediate: one row per real restaurant (40 rows)
-- Duplicates listed in the restaurant_id_map seed (41 -> 1, 42 -> 2) are removed.
-- Reversible: deleting a row from the seed restores that restaurant.
WITH restaurants AS (
    SELECT * FROM {{ ref('stg_restaurants') }}
),

id_map AS (
    SELECT * FROM {{ ref('restaurant_id_map') }}
)

SELECT r.*
FROM restaurants r
LEFT JOIN id_map m
    ON r.restaurant_id = m.source_restaurant_id
WHERE m.source_restaurant_id IS NULL   -- keep only survivors