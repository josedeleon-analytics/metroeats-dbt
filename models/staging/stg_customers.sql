-- Staging: clean and type-cast raw customers (one row per customer)
WITH source AS (
    SELECT * FROM {{ source('raw', 'customers') }}
),

cleaned AS (
    SELECT
        CAST(customer_id AS INT64)              AS customer_id,
        INITCAP(TRIM(first_name))               AS first_name,
        INITCAP(TRIM(last_name))                AS last_name,
        LOWER(TRIM(email))                      AS email,        -- ~10% NULL in source
        TRIM(phone)                             AS phone,        -- ~20% NULL in source
        LPAD(CAST(zip AS STRING), 5, '0')       AS zip,          -- restore leading zero (2108 -> 02108)
        INITCAP(TRIM(city))                     AS city,
        UPPER(TRIM(state))                      AS state,
        INITCAP(TRIM(loyalty_tier))             AS loyalty_tier, -- Bronze / Silver / Gold
        CAST(signup_date AS DATE)               AS signup_date
    FROM source
    WHERE customer_id IS NOT NULL
)

SELECT * FROM cleaned