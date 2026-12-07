-- Staging: clean and type-cast raw drivers (one row per driver)
WITH source AS (
    SELECT * FROM {{ source('raw', 'drivers') }}
),

cleaned AS (
    SELECT
        CAST(driver_id AS INT64)        AS driver_id,
        INITCAP(TRIM(driver_name))      AS driver_name,
        INITCAP(TRIM(vehicle_type))     AS vehicle_type,  -- Car / Scooter / Bike
        INITCAP(TRIM(region))           AS region,        -- North / South / East / West / Central
        CAST(hire_date AS DATE)         AS hire_date,
        INITCAP(TRIM(status))           AS status         -- Active / Inactive
    FROM source
    WHERE driver_id IS NOT NULL
)

SELECT * FROM cleaned