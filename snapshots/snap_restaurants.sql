{% snapshot snap_restaurants %}
{{
    config(
        unique_key='restaurant_id',
        strategy='check',
        check_cols=['commission_rate']
    )
}}
-- SCD Type 2 on commission rate, so past orders keep the rate valid when they were placed.
-- Reads from the deduplicated model, so restaurant_id is unique (40 rows, 41/42 merged).
SELECT * FROM {{ ref('int_restaurants_deduped') }}
{% endsnapshot %}