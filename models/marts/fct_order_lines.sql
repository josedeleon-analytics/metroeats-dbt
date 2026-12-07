-- Mart: order line fact table. Grain = one row per menu item line within one order (5,011 rows).
WITH lines AS (
    SELECT * FROM {{ ref('int_order_lines') }}
),

customers AS (
    SELECT customer_key, customer_id, effective_date, expiration_date
    FROM {{ ref('dim_customer') }}
),

restaurants AS (
    SELECT restaurant_key, restaurant_id, commission_rate, effective_date, expiration_date
    FROM {{ ref('dim_restaurant') }}
),

items AS (
    SELECT item_key, item_id FROM {{ ref('dim_menu_item') }}
),

drivers AS (
    SELECT driver_key, driver_id FROM {{ ref('dim_driver') }}
)

SELECT
    l.order_line_key,                                               -- surrogate key
    l.order_id,                                                     -- degenerate dimension
    CAST(FORMAT_DATE('%Y%m%d', l.order_date) AS INT64)  AS date_key,
    c.customer_key,
    r.restaurant_key,
    i.item_key,
    d.driver_key,
    l.order_datetime,
    l.payment_method,                                               -- degenerate dimension
    l.order_status,                                                 -- degenerate dimension
    l.quantity,
    l.unit_price,
    l.gross_amount,
    l.discount_amount,
    l.net_amount,
    l.tip_allocated,
    CASE
        WHEN l.order_status = 'Cancelled' THEN 0
        ELSE ROUND(l.net_amount * r.commission_rate, 2)
    END                                                 AS commission_amount,  -- earned only on delivered orders, at the rate valid on the order date
    l.is_qty_outlier
FROM lines l
-- Type 2 point-in-time joins: pick the dimension version valid on the order date
LEFT JOIN customers c
    ON  l.customer_id = c.customer_id
    AND l.order_date >= c.effective_date
    AND l.order_date <  c.expiration_date
LEFT JOIN restaurants r
    ON  l.restaurant_id = r.restaurant_id
    AND l.order_date >= r.effective_date
    AND l.order_date <  r.expiration_date
-- Type 1 dimensions: one row per natural key
LEFT JOIN items i
    ON l.item_id = i.item_id
LEFT JOIN drivers d
    ON l.driver_id = d.driver_id