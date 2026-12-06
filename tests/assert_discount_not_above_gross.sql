-- Fails if a discount exceeds its line's gross amount (negative net revenue).
SELECT
    order_line_key,
    gross_amount,
    discount_amount,
    net_amount
FROM {{ ref('fct_order_lines') }}
WHERE net_amount < 0