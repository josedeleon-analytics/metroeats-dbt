-- Fails if a customer has zero or more than one current version in the Type 2 dimension.
SELECT
    customer_id,
    COUNTIF(is_current) AS current_versions
FROM {{ ref('dim_customer') }}
GROUP BY customer_id
HAVING COUNTIF(is_current) != 1