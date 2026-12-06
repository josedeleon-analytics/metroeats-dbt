-- Staging: clean and type-cast raw order lines (one row per order line, 5,011 rows)
-- Descriptive customer/restaurant/item columns are dropped on purpose:
-- they come from their own sources, which avoids the update anomaly found in M1 (customer 5).
WITH source AS (
    SELECT * FROM {{ source('raw', 'orders') }}
),

cleaned AS (
    SELECT
        CAST(order_id AS INT64)                         AS order_id,
        CAST(order_datetime AS TIMESTAMP)               AS order_datetime,
        CAST(customer_id AS INT64)                      AS customer_id,
        CAST(restaurant_id AS INT64)                    AS restaurant_id,
        CAST(driver_id AS INT64)                        AS driver_id,
        CAST(item_id AS INT64)                          AS item_id,
        CAST(ROUND(unit_price, 2) AS NUMERIC)           AS unit_price,
        CAST(quantity AS INT64)                         AS quantity,
        CAST(ROUND(line_total, 2) AS NUMERIC)           AS gross_amount,     -- unit_price x quantity
        CAST(COALESCE(discount, 0) AS NUMERIC)          AS discount_amount,  -- NULL -> 0, dollars
        CAST(ROUND(COALESCE(tip, 0), 2) AS NUMERIC)     AS order_tip,        -- order-level, repeated per line
        CASE LOWER(TRIM(payment_method))
            WHEN 'card'      THEN 'Card'
            WHEN 'paypal'    THEN 'PayPal'
            WHEN 'apple_pay' THEN 'Apple Pay'
            ELSE INITCAP(TRIM(payment_method))
        END                                             AS payment_method,
        INITCAP(LOWER(TRIM(order_status)))              AS order_status      -- Delivered / Cancelled
    FROM source
    WHERE order_id IS NOT NULL
)

SELECT * FROM cleaned