# MetroEats: Star Schema, dbt Pipeline and Power BI Dashboard

ALY6600 Data Warehousing and Querying, Final Project (Milestones 1 to 4).
Author: Jose De Leon, Northeastern University.

This repository takes a raw, imperfect food-delivery export, turns it into a tested Kimball star schema in BigQuery with dbt, and delivers it to the business through a three-page Power BI dashboard.

## Contents

1. [Project overview](#1-project-overview)
2. [Data sources](#2-data-sources)
3. [Dimensional model](#3-dimensional-model)
4. [SCD decisions](#4-scd-decisions)
5. [dbt pipeline and DAG](#5-dbt-pipeline-and-dag)
6. [Testing strategy](#6-testing-strategy)
7. [Dashboard](#7-dashboard)
8. [Assumptions and limitations](#8-assumptions-and-limitations)
9. [Setup instructions](#9-setup-instructions)
10. [Repository structure](#10-repository-structure)

---

## 1. Project overview

**Business context.** MetroEats is a food-delivery marketplace that connects customers, restaurants and drivers. MetroEats earns a commission on every delivered order.

**Problem.** Operations exported one flat orders table (one row per order line, with customer, restaurant and item data repeated on every line) plus four lookup tables. The export has casing variants, NULLs, outliers, duplicate restaurants and an update anomaly, so it cannot answer business questions reliably as it is.

**Goal.** Let an analyst answer MetroEats' questions with at most one JOIN per dimension, on clean and tested data.

**How the project evolved:**

| Milestone | What I did | Main output |
| --- | --- | --- |
| M1 | Profiled the 5 tables, found the quality issues, normalized orders to 3NF | Design decision log |
| M2 | Wrote 10 analytical queries and compared flat vs. normalized SQL | Evidence that normalized SQL is costly for analysis |
| M3 | Designed the star schema and built it with dbt (Medallion layers, SCD Type 2, 36 tests) | This dbt project |
| M4 | Built and validated a Power BI dashboard on the star schema | `dashboard/` folder |

**Business rules applied everywhere:**

- Revenue counts **delivered orders only** and **excludes quantity outlier lines**.
- NULL discounts and NULL tips are treated as 0.
- Text is standardized to Title Case (for example Delivered, Card, Apple Pay).
- Zip codes are 5-character text (leading zeros kept); money is NUMERIC, not FLOAT.

## 2. Data sources

Five raw tables, loaded into BigQuery dataset `Final_project` (Bronze layer, never modified by dbt):

| Table | Rows | Grain | Main issues found in M1 |
| --- | --- | --- | --- |
| `orders` | 5,011 | One menu item line within one order (2,600 orders, Jan 1, 2024 to Feb 4, 2025) | 5 casing variants of `order_status`, 15 of `item_category`; ~16% NULL discount, ~18% NULL tip; 62 lines with quantity = 99; customer 5 with two cities (update anomaly) |
| `customers` | 200 | One customer | ~10% NULL email, ~20% NULL phone; zips lost their leading zero |
| `restaurants` | 42 | One restaurant | Restaurants 41 and 42 are re-entries of 1 and 2 (casing and trailing-space variants) |
| `menu_items` | 150 | One menu item | Clean; 6 restaurants have no items |
| `drivers` | 30 | One driver | Clean |

## 3. Dimensional model

I followed the four Kimball steps.

1. **Business process:** the food order (a customer orders items from a restaurant and a driver delivers them). It is the moment MetroEats makes money.
2. **Grain:** **one row per menu item line within one order** (5,011 rows). It is the most detailed level in the source, so every question can be rolled up from it. A coarser order grain would lose item and category analysis, and the discount changes inside 1,322 of 2,600 orders.
3. **Dimensions:** customer, restaurant, menu item, driver and date. All are flat (no snowflaking) and use hash surrogate keys.
4. **Facts:** six fully additive measures and one non-additive measure.

### Star schema

![Star schema in Power BI](docs/images/01_model_view.png)

| Table | Rows | Role |
| --- | --- | --- |
| `fct_order_lines` | 5,011 | Fact, grain = order line |
| `dim_customer` | 200 (grows with Type 2 versions) | Who ordered and where they lived |
| `dim_restaurant` | 40 (after merging duplicates) | Where the food came from |
| `dim_menu_item` | 150 | What was ordered |
| `dim_driver` | 30 | Who delivered |
| `dim_date` | 731 (2024 and 2025) | When it was ordered |

### Facts

| Fact | Definition | Additivity |
| --- | --- | --- |
| `quantity` | Units on the line | Fully additive |
| `unit_price` | Price of one unit when ordered | Non-additive (use SUM(gross_amount) / SUM(quantity)) |
| `gross_amount` | unit_price × quantity | Fully additive |
| `discount_amount` | Line discount in dollars, NULL becomes 0 | Fully additive |
| `net_amount` | gross_amount minus discount_amount | Fully additive |
| `tip_allocated` | The order's tip split across its lines | Fully additive |
| `commission_amount` | net_amount × commission rate valid on the order date, 0 when cancelled | Fully additive |

**Degenerate dimensions** in the fact: `order_id` (groups the lines of an order), `payment_method` and `order_status` (only 3 and 2 values after cleaning, so a junk dimension would add a JOIN for 6 combinations).

**Why not 3NF?** My M1 design had 7 tables. In M2, revenue by customer city needed 4 JOINs across 5 tables in 3NF. In the star it needs 1 JOIN, because city and state are copied into `dim_customer` and `dim_restaurant`. The complexity moved into the pipeline (the fact model has the JOINs), where it runs once instead of in every query.

## 4. SCD decisions

I used Type 2 only where history changes a number in a report.

| Dimension | Attribute | Type | Why |
| --- | --- | --- | --- |
| `dim_customer` | `loyalty_tier` | **Type 2** | If a customer moves from Bronze to Gold, earlier orders must stay Bronze, or Gold gets credit for sales made while the customer was Bronze |
| `dim_customer` | `zip`, `city`, `state` | **Type 2** | Old orders must stay in the old city. Customer 5 (Austin and Round Rock in M1) showed what overwriting a location does |
| `dim_restaurant` | `commission_rate` | **Type 2** | If a rate goes from 15% to 18%, earlier orders must keep earning 15%, or past platform revenue is rewritten |
| `dim_customer` | names, email, phone | Type 1 | Corrections overwrite; old spellings have no value |
| `dim_restaurant` | name, cuisine, location, `is_active` | Type 1 | Changes are corrections or only today's value matters |
| `dim_menu_item`, `dim_driver` | all | Type 1 | Only current values matter (the price paid is already in the fact) |
| `signup_date`, `hire_date`, `dim_date` | all | Type 0 | Never change |

**Implementation details:**

- **Hybrid SCD:** Type 2 columns and version dates come from the dbt snapshots; Type 1 columns come from current staging. A check snapshot freezes the columns it does not watch, so without this a fix like "Bbq" to "BBQ" would never reach old versions.
- **Point-in-time join:** each order line gets the version valid on its date (`order_date >= effective_date AND order_date < expiration_date`).
- **First version starts on 1900-01-01:** the first snapshot was taken after the 2024 and 2025 orders happened, so a version starting on the snapshot date would match no past order. The signup date could not be used because 45% of order lines are dated before signup (see limitations).
- **Hash surrogate keys** (`FARM_FINGERPRINT` of the natural key plus the version) stay stable across full rebuilds, which sequential integers would not.

## 5. dbt pipeline and DAG

Built in dbt Cloud on BigQuery, organized with the Medallion architecture:

| Medallion layer | dbt layer | BigQuery dataset | Materialization | Job |
| --- | --- | --- | --- | --- |
| Bronze | Sources (`_sources.yml`) | `Final_project` | Raw tables (not managed by dbt) | Keep the data as it arrived |
| Silver | Staging + intermediate | `Final_project_staging` | Views | Clean, then apply business rules |
| Gold | Marts | `Final_project_marts` | Tables | Deliver the star schema |
| History | Snapshots | `Final_project_snapshots` | Tables | Keep Type 2 history |

Staging and intermediate are views because they are read once per run. Marts are tables because the dashboard reads them all day.

### Models

- **Seed:** `restaurant_id_map`, a reversible mapping of the duplicate restaurants (41 → 1, 42 → 2). If the business confirms they are real branches, deleting the seed row brings them back with no code change.
- **Staging (5):** `stg_orders`, `stg_customers`, `stg_restaurants`, `stg_menu_items`, `stg_drivers`. One model per raw table; they only clean, standardize and type-cast (no joins, no filters).
- **Intermediate (2):** `int_restaurants_deduped` (removes 41 and 42 with the seed) and `int_order_lines` (restaurant mapping, outlier flag, surrogate key, tip allocation).
- **Snapshots (2):** `snap_customers` (loyalty tier and location) and `snap_restaurants` (commission rate), check strategy, because the source has no `updated_at` column.
- **Marts (6):** `fct_order_lines`, `dim_customer`, `dim_restaurant`, `dim_menu_item`, `dim_driver`, `dim_date`.

### DAG

```mermaid
graph LR
    subgraph Bronze
        src_orders[raw.orders]
        src_customers[raw.customers]
        src_restaurants[raw.restaurants]
        src_menu[raw.menu_items]
        src_drivers[raw.drivers]
        seed_map[(seed: restaurant_id_map)]
    end
    subgraph Silver
        stg_orders
        stg_customers
        stg_restaurants
        stg_menu_items
        stg_drivers
        int_restaurants_deduped
        int_order_lines
    end
    subgraph History
        snap_customers
        snap_restaurants
    end
    subgraph Gold
        dim_customer
        dim_restaurant
        dim_menu_item
        dim_driver
        dim_date
        fct_order_lines
    end
    src_orders --> stg_orders
    src_customers --> stg_customers
    src_restaurants --> stg_restaurants
    src_menu --> stg_menu_items
    src_drivers --> stg_drivers
    stg_restaurants --> int_restaurants_deduped
    seed_map --> int_restaurants_deduped
    stg_orders --> int_order_lines
    seed_map --> int_order_lines
    stg_customers --> snap_customers
    int_restaurants_deduped --> snap_restaurants
    snap_customers --> dim_customer
    stg_customers --> dim_customer
    snap_restaurants --> dim_restaurant
    int_restaurants_deduped --> dim_restaurant
    stg_menu_items --> dim_menu_item
    stg_drivers --> dim_driver
    int_order_lines --> dim_driver
    int_order_lines --> fct_order_lines
    dim_customer --> fct_order_lines
    dim_restaurant --> fct_order_lines
    dim_menu_item --> fct_order_lines
    dim_driver --> fct_order_lines
```

![dbt lineage in dbt Cloud](docs/images/03_dbt_dag.png)

`dim_driver` also reads `int_order_lines` to measure `tenure_band` on the last day of the order data. `dim_date` reads no table (it is generated with a date function), so it has no upstream node. The fact computes `date_key` directly, and a `relationships` test enforces the link. The interactive lineage is available in dbt Cloud or with `dbt docs generate` and `dbt docs serve`.

### Key design decisions in the pipeline

- **Tip allocation (Kimball allocated facts):** the tip is recorded once per order but the source repeats it on every line, so summing it at line level counts it several times. Each line gets a share based on its gross amount, only non-outlier lines receive tip (unless an order has only outlier lines, 14 orders, so no tip is lost), and the largest line absorbs the rounding cents. Line tips always add back to the exact order tip.
- **Outliers flagged, not deleted:** `is_qty_outlier = TRUE` when `quantity > 3` (M1 IQR upper fence of 3.5). Today this flags the 62 lines with quantity = 99. Totals still match the source; queries filter the flag.
- **Cancelled orders kept** in the fact; `commission_amount` is 0 on cancelled lines, so commission is right even if an analyst forgets to filter by status.

## 6. Testing strategy

**36 tests**: 32 generic tests in `staging.yml`, `intermediate.yml` and `marts.yml`, plus 4 custom SQL tests in `tests/` (annotated in `tests/tests.yml`). Every test has a description in its `.yml` file that explains what would go wrong downstream if it failed.

The tests cover Kimball's three data quality screens:

| Kimball screen | What it checks | Tests |
| --- | --- | --- |
| Column screens | Valid values inside one column | `accepted_values`, `not_null` |
| Structure screens | Keys and relationships between tables | `unique`, `relationships` |
| Business rule screens | Rules from the business | 4 custom SQL tests |

**Where the tests sit, and why:**

| Where the pipeline can break | Example tests | Consequence prevented |
| --- | --- | --- |
| Cleaning | `accepted_values` on `order_status` (Delivered, Cancelled) | A leftover "DELIVERED" would fall out of the revenue filter and understate revenue |
| Deduplication | `unique` on `int_restaurants_deduped.restaurant_id` | Nonna's Kitchen and Sakura House would appear twice and split their revenue |
| Keys | `unique` + `not_null` on every surrogate key | A duplicate key would count the same line twice in every sum |
| Joins to dimensions | `not_null` + `relationships` on the 5 fact foreign keys (10 tests) | Lines would disappear from customer, cuisine, driver or monthly reports while still counting in total revenue |
| Business rules | `assert_tip_allocation_reconciles`, `assert_one_current_version_per_customer`, `assert_discount_not_above_gross`, `assert_no_commission_on_cancelled` | Wrong total tips, a customer hidden or double-counted, a broken discount assumption, overstated platform revenue |

The tests also caught a real problem during the build: `INITCAP` turned "BBQ" into "Bbq", which I fixed in staging before it reached the dashboard.

**Current result:** `dbt build` passes with 1 seed, 13 models, 2 snapshots and 36 tests, with no errors or warnings.

## 7. Dashboard

**Tool:** Power BI Desktop, Import mode, connected **only** to the Gold dataset `Final_project_marts` (never to raw tables).
**Files:** `dashboard/MetroEats_dashboard.pbix` (interactive) and `dashboard/MetroEats_dashboard.pdf` (static copy).

### Semantic model

- `fct_order_lines` plus the 5 dimensions, with 5 many-to-one relationships, single filter direction.
- `dim_date` is marked as the date table (`full_date`); `month_name` is sorted by `month`.
- **Surrogate keys and SCD columns** (`effective_date`, `expiration_date`, `is_current`) **are hidden**, so nobody counts customer versions instead of customers.
- **One report-level filter:** `full_date` before Feb 1, 2025. February 2025 has only 4 days of data and would look like a 92% drop.

![Relationships](docs/images/02_relationships.png)

### Measures (DAX)

```dax
Net Revenue = CALCULATE(SUM(fct_order_lines[net_amount]), fct_order_lines[order_status] = "Delivered", fct_order_lines[is_qty_outlier] = FALSE())
Platform Commission = CALCULATE(SUM(fct_order_lines[commission_amount]), fct_order_lines[is_qty_outlier] = FALSE())
Orders = DISTINCTCOUNT(fct_order_lines[order_id])
Delivered Orders = CALCULATE([Orders], fct_order_lines[order_status] = "Delivered")
Cancelled Orders = CALCULATE([Orders], fct_order_lines[order_status] = "Cancelled")
Cancellation Rate = DIVIDE([Cancelled Orders], [Orders])
AOV = DIVIDE([Net Revenue], [Delivered Orders])
Take Rate = DIVIDE([Platform Commission], [Net Revenue])
Inactive Revenue Share = DIVIDE(CALCULATE([Net Revenue], dim_restaurant[is_active] = FALSE()), [Net Revenue])
```

Plus one calculated column: `Restaurant Status = IF(dim_restaurant[is_active], "Active", "Inactive")`.

**Interactive filters** (synced across all pages): Year (`dim_date`), Restaurant city (`dim_restaurant`) and Loyalty tier (`dim_customer`). Because `dim_customer` is Type 2, the Gold filter uses the tier the customer had **on the order date**.

### The three pages tell one story

**Page 1: How is MetroEats performing?**
KPIs (net revenue, commission, delivered orders, AOV, cancellation rate) and the monthly revenue and cancellation trend.
Insight: revenue is stable ($5.45K to $7.20K per month) but not growing, and June 2024 had both the highest cancellation rate (about 16%) and the lowest revenue.

![Page 1](docs/images/05_page1_overview.png)

**Page 2: Which cuisines actually make money for MetroEats?**
Revenue by cuisine, commission by cuisine, and a restaurant scatter of revenue vs. take rate with the 15.4% average line.
Insight: **selling more is not earning more.** Salads is #1 in revenue ($9,484) but #6 in commission (13.4% take rate); Thai is #3 in revenue but #1 in commission ($1,436, 17.1%).

![Page 2](docs/images/06_page2_cuisine.png)

**Page 3: Where is MetroEats losing money?**
Cancellation rate by cuisine, revenue from restaurants active today vs. inactive, and a table of inactive restaurants ranked by past revenue.
Insight: 11 restaurants that are inactive today generated 26.2% of delivered revenue.
Recommended actions:

1. Renegotiate commission with active top earners still paying 12%: Leafy Co #5, Spice Route #4 and Leafy Co #4 (revenue ranks #2 to #4).
2. Investigate cancellations in Vegan (15.4%), Pizza (13.0%) and Salads (12.8%).
3. Reactivate inactive restaurants, starting with the top of the table (Smoke Stack #4, $2,353).

![Page 3](docs/images/07_page3_risks.png)

### Validation against SQL

Every number on the dashboard was checked against SQL run directly on the star schema. The queries are in [`analyses/dashboard_validation.sql`](analyses/dashboard_validation.sql).

| KPI | Power BI | SQL (V1) |
| --- | --- | --- |
| Net revenue | $81,223 | 81,222.99 |
| Platform commission | $12,534 | 12,534.27 |
| Delivered orders | 2,287 | 2,287 |
| Cancellation rate | 11.4% | 11.4 |
| AOV | $35.52 | 35.52 |
| Take rate | 15.4% | 15.4 |

![SQL validation result](docs/images/04_kpi_validation.png)

The other queries confirm the charts: revenue and commission by cuisine add up to the same totals (V2), cancellation by cuisine adds up to 2,581 orders (V3a), active plus inactive revenue adds up to $81,222.99 (V3b), and V4 confirms the 12% top earners behind action 1. Matching totals prove that no line is lost or duplicated between the fact and the dimensions.

## 8. Assumptions and limitations

| Limitation | Consequence | How I handled it |
| --- | --- | --- |
| **Discount assumed to be dollars, funded by the restaurant** (not documented in the source) | If it is a percentage, net revenue and commission are wrong | Custom test `assert_discount_not_above_gross` fails if the assumption breaks |
| **45% of order lines (2,263) are dated before the customer's signup date** | Signup date cannot start Type 2 history; tenure or cohort analysis would be unreliable | Documented, not silently corrected; first Type 2 version starts on 1900-01-01 |
| **History starts at the first snapshot** | No tier or commission changes have been captured yet, so today "tier at order date" equals the current tier. Type 2 starts paying off only as new changes arrive | Pipeline is ready; history accumulates with each `dbt snapshot` run |
| **February 2025 has only 4 days** | A monthly trend would show a false 92% drop | Excluded from the whole dashboard with one report-level filter |
| **Restaurants 41 and 42 assumed to be duplicates** | If they are real branches, the restaurant count is 2 short | Reversible seed; neither has orders, so revenue is not affected |
| **Allocated tip is an approximation by line** | Tip by order, customer or driver is exact; tip by item or category is an estimate | Line tips always reconcile to the order tip (custom test) |
| **Outlier rule is quantity > 3** | Today it only flags the 62 quantity = 99 lines, but a real order of 4 units would also be flagged | Lines are flagged, not deleted, so the rule can change without data loss |
| **Menu item owner differs from the order's restaurant on 97% of lines** | Restaurant data in `dim_menu_item` would give two versions of the truth | Restaurant comes only from the fact, never from the item |
| **Snapshots do not handle hard deletes at the source** | A deleted customer or restaurant would stay current | Future improvement (`invalidate_hard_deletes`) |
| **Dashboard uses Import mode and Power BI Desktop** | Data is a copy as of the last refresh; Publish to web may be blocked on the university account | Refresh after each `dbt build`; the PDF and screenshots are in the repo |

## 9. Setup instructions

### Prerequisites

- A Google Cloud project with BigQuery enabled.
- A dbt Cloud account (free tier) or dbt Core with the `dbt-bigquery` adapter.
- Power BI Desktop (Windows) to open the dashboard.

### Step 1: Clone the repository

```bash
git clone https://github.com/josedeleon-analytics/metroeats-dbt.git
```

### Step 2: Load the raw data into BigQuery

1. Create a dataset named `Final_project`.
2. Load the five course CSV files as tables named `orders`, `customers`, `restaurants`, `menu_items` and `drivers` (schema auto-detect). Auto-detect loads zip codes as integers; staging fixes that.

### Step 3: Point the project at your GCP project

The raw tables are declared in `models/staging/_sources.yml` as source `raw`, with `database: aly6600-big-query` and `schema: Final_project`. If your project ID or dataset name is different, change those two keys, and replace the project ID in `analyses/dashboard_validation.sql`.

### Step 4: Connect dbt

**dbt Cloud:** create a project, connect BigQuery with a service account key, link this GitHub repository and set the development dataset to `Final_project`. dbt creates `Final_project_staging`, `Final_project_marts` and `Final_project_snapshots` on the first run.

**dbt Core:** install the adapter and create a BigQuery profile:

```bash
pip install dbt-bigquery
dbt debug      # confirms the connection
```

### Step 5: Build and test

```bash
dbt build      # seed, models, snapshots and tests, in dependency order
```

Expected result: 1 seed, 13 models, 2 snapshots and 36 tests, all passing. To run step by step instead: `dbt seed`, `dbt run`, `dbt snapshot`, `dbt test`.

Optional documentation site: `dbt docs generate` and `dbt docs serve`.

### Step 6: Validate the numbers

Run query V1 in `analyses/dashboard_validation.sql` in BigQuery. It should return 81222.99, 12534.27, 2581, 2287, 11.4, 35.52 and 15.4.

### Step 7: Open the dashboard

1. Open `dashboard/MetroEats_dashboard.pbix` in Power BI Desktop.
2. If you use another GCP project: **Transform data → Data source settings → Change Source**, enter your project, then sign in with your Google account.
3. Click **Refresh**. The KPI cards on page 1 should match step 6.

## 10. Repository structure

```
metroeats-dbt/
├── analyses/
│   └── dashboard_validation.sql   # V1 to V4: dashboard numbers checked in SQL
├── dashboard/
│   ├── MetroEats_dashboard.pbix   # Power BI report (Import mode)
│   └── MetroEats_dashboard.pdf    # static copy of the 3 pages
├── docs/images/                   # screenshots used in this README
├── macros/
├── models/
│   ├── staging/                   # 5 staging views + _sources.yml + staging.yml
│   ├── intermediate/              # 2 intermediate views + intermediate.yml
│   └── marts/                     # fact + 5 dimensions + marts.yml
├── seeds/
│   └── restaurant_id_map.csv      # reversible duplicate-restaurant mapping
├── snapshots/                     # snap_customers, snap_restaurants
├── tests/                         # 4 custom business-rule tests + tests.yml
└── dbt_project.yml                # Medallion layer configuration
```

## References

- Kimball, R., & Ross, M. (2013). *The data warehouse toolkit: The definitive guide to dimensional modeling* (3rd ed.). Wiley.
- Kimball Group. (n.d.). *Allocated facts*. https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/allocated-fact/
- dbt Labs. (n.d.). *dbt documentation*. https://docs.getdbt.com
