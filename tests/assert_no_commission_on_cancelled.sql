-- Fails if a cancelled order line carries commission (MetroEats earns nothing on cancelled orders).
SELECT order_line_key, order_status, commission_amount
FROM {{ ref('fct_order_lines') }}
WHERE order_status = 'Cancelled'
  AND commission_amount != 0