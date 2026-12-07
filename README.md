# MetroEats dbt Pipeline

ALY6600 Data Warehousing and Querying, Final Project, Milestone 3.

This project transforms the raw MetroEats food-delivery export in BigQuery into a Kimball star schema: one fact table at order-line grain and five dimensions, with SCD Type 2 history, 36 annotated tests and a Medallion layer structure.

## Architecture

| Medallion layer | dbt layer | BigQuery dataset | Materialization |
| --- | --- | --- | --- |
| Bronze | Sources (`_sources.yml`) | `Final_project` | Raw tables (not managed by dbt) |
| Silver | Staging + intermediate | `Final_project_staging` | Views |
| Gold | Marts | `Final_project_marts` | Tables |
| History | Snapshots | `Final_project_snapshots` | Tables (SCD Type 2) |

## Models

- **Seed:** `restaurant_id_map`, a reversible mapping of duplicate restaurants (41 → 1, 42 → 2).
- **Staging (5):** `stg_orders`, `stg_customers`, `stg_restaurants`, `stg_menu_items`, `stg_drivers`. They clean, standardize and type-cast only.
- **Intermediate (2):** `int_restaurants_deduped`, `int_order_lines`. They handle restaurant deduplication, the outlier flag, the surrogate key and the tip allocation.
- **Snapshots (2):** `snap_customers` (loyalty tier + location) and `snap_restaurants` (commission rate), with the check strategy.
- **Marts (6):** `fct_order_lines` (grain: one row per menu item line within one order) and `dim_customer`, `dim_restaurant`, `dim_menu_item`, `dim_driver`, `dim_date`.

## Key design decisions

- **Tip allocation (Kimball allocated facts):** the order-level tip is split across lines by gross amount, only to non-outlier lines; the largest line absorbs rounding so line tips sum exactly to the order tip.
- **Outliers flagged, not deleted:** `is_qty_outlier = TRUE` when `quantity > 3` (Milestone 1 IQR upper fence).
- **Cancelled orders kept** in the fact and filtered by `order_status`; `commission_amount` is 0 on cancelled orders.
- **Hybrid SCD:** Type 2 attributes come from the snapshots, Type 1 attributes from current staging.
- **First Type 2 version starts on 1900-01-01** so 2024 and 2025 orders find their dimension row.
- **Hash surrogate keys** (`FARM_FINGERPRINT`) keep keys stable across full rebuilds.

## Tests

36 tests, each annotated with the downstream consequence of a failure: `unique`, `not_null`, `accepted_values`, `relationships` and 4 custom business-rule tests (tip reconciliation, one current version per customer, discount not above gross, no commission on cancelled orders).

## How to run

```
dbt seed       # load the restaurant mapping
dbt run        # build staging, intermediate and marts
dbt snapshot   # capture Type 2 history
dbt test       # run all 36 tests
# or, all in dependency order:
dbt build
```

## Known limitations and assumptions

- `discount` is treated as dollars and as restaurant-funded (not documented in the source).
- 2,263 order lines (45%) are dated before the customer's signup date; documented, not corrected.
- February 2025 contains only 4 days of data (the export ends on 2025-02-04).
- Snapshots do not yet close versions for records deleted at the source (future improvement: hard-delete handling).
