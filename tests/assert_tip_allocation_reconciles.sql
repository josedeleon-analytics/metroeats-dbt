-- Fails if any order's allocated line tips do not add back to the original order tip.
SELECT
    order_id,
    SUM(tip_allocated)      AS allocated_tip_total,
    ANY_VALUE(order_tip)    AS original_order_tip     -- alias must differ from the column name, or BigQuery reads ANY_VALUE(order_tip) in HAVING as an aggregate of an aggregate
FROM {{ ref('int_order_lines') }}
GROUP BY order_id
HAVING ABS(SUM(tip_allocated) - ANY_VALUE(order_tip)) > 0.001