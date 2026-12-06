-- Intermediate: business rules at order-line grain (5,011 rows)
WITH orders AS (
    SELECT * FROM {{ ref('stg_orders') }}
),

id_map AS (
    SELECT * FROM {{ ref('restaurant_id_map') }}
),

-- 1. Apply the duplicate-restaurant mapping (41 -> 1, 42 -> 2)
mapped AS (
    SELECT
        o.* EXCEPT (restaurant_id),
        COALESCE(m.master_restaurant_id, o.restaurant_id) AS restaurant_id
    FROM orders o
    LEFT JOIN id_map m
        ON o.restaurant_id = m.source_restaurant_id
),

-- 2. Flag quantity outliers (M1 IQR upper fence = 3.5) and number repeated (order_id, item_id) pairs
flagged AS (
    SELECT
        *,
        quantity > 3 AS is_qty_outlier,
        ROW_NUMBER() OVER (
            PARTITION BY order_id, item_id
            ORDER BY quantity, gross_amount, discount_amount
        ) AS line_seq
    FROM mapped
),

-- 3. Order-level totals for the tip allocation
order_totals AS (
    SELECT
        *,
        SUM(IF(is_qty_outlier, 0, gross_amount)) OVER (PARTITION BY order_id) AS clean_gross,
        SUM(gross_amount)                        OVER (PARTITION BY order_id) AS all_gross,
        COUNTIF(NOT is_qty_outlier)              OVER (PARTITION BY order_id) AS n_clean_lines
    FROM flagged
),

-- 4. Allocation weight: healthy lines only; if the order has no healthy line, all lines
alloc_base AS (
    SELECT
        *,
        CASE
            WHEN n_clean_lines > 0 THEN IF(is_qty_outlier, 0, gross_amount)
            ELSE gross_amount
        END AS alloc_weight,
        IF(n_clean_lines > 0, clean_gross, all_gross) AS alloc_total
    FROM order_totals
),

raw_alloc AS (
    SELECT
        *,
        COALESCE(ROUND(SAFE_DIVIDE(order_tip * alloc_weight, alloc_total), 2), 0) AS raw_tip,
        ROW_NUMBER() OVER (
            PARTITION BY order_id
            ORDER BY alloc_weight DESC, item_id, line_seq
        ) AS alloc_rank
    FROM alloc_base
)

SELECT
    FARM_FINGERPRINT(
        CONCAT(CAST(order_id AS STRING), '-', CAST(item_id AS STRING), '-', CAST(line_seq AS STRING))
    )                                           AS order_line_key,
    order_id,
    line_seq,
    order_datetime,
    DATE(order_datetime)                        AS order_date,
    customer_id,
    restaurant_id,
    driver_id,
    item_id,
    payment_method,
    order_status,
    quantity,
    unit_price,
    gross_amount,
    discount_amount,
    gross_amount - discount_amount              AS net_amount,
    order_tip,
    -- largest line absorbs the rounding remainder so line tips sum exactly to the order tip
    CASE
        WHEN alloc_rank = 1
            THEN order_tip - (SUM(raw_tip) OVER (PARTITION BY order_id) - raw_tip)
        ELSE raw_tip
    END                                         AS tip_allocated,
    is_qty_outlier
FROM raw_alloc