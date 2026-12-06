{% snapshot snap_customers %}
{{
    config(
        unique_key='customer_id',
        strategy='check',
        check_cols=['loyalty_tier', 'zip', 'city', 'state']
    )
}}
-- SCD Type 2 on loyalty tier and location.
-- Strategy 'check': the source has no updated_at column, so changes are detected by comparing these columns.
-- Reads from cleaned staging, so casing differences ("gold" vs "Gold") never create false changes.
SELECT * FROM {{ ref('stg_customers') }}
{% endsnapshot %}