# E-Commerce Sales Data Pipeline (ETL & ELT)

An end-to-end data pipeline that takes **raw, messy e-commerce exports** (orders,
customers, products, returns) from CSV files into a **MySQL star-schema data
warehouse**, cleans them inside the database (ELT), validates data quality, and
publishes reporting views that Power BI / Excel can consume.

- **Raw records:** 109,038 (100,040 order rows incl. duplicates + 5,000 customers
  + 498 products + 3,500 returns)
- **Curated fact rows:** 99,784 after de-duplication and business-rule validation
- **Engine:** MySQL 8.x (`mysqld 26.10` tested) - no external tooling required

---

## Why "ETL & ELT"?

The pipeline demonstrates **both patterns side by side**:

| Pattern | Where it happens in this repo |
|---------|-------------------------------|
| **ETL** (Extract → Transform → Load) | `sql/03_transform_elt.sql` builds cleaned, type-cast, de-duplicated records in temp tables *before* they land in the star schema |
| **ELT** (Extract → Load → Transform) | `sql/02_load_staging.sql` loads raw CSVs **as-is** into `stg_*` tables, then all cleaning runs **inside the database** (`sql/03`) over 100k+ rows |

## Architecture

```
data/raw/*.csv            sql/01_schema.sql         sql/02_load_staging.sql
 (orders, customers,  -->  (staging + star    -->    (LOAD DATA LOCAL INFILE,
  products, returns)       schema DDL)               raw landing, no changes)
                                                           |
                                                           v
                       sql/05_reporting_views.sql    sql/03_transform_elt.sql
                        (Power BI / Excel feed)  <--  (de-dup, cast, standardise,
                                                       quarantine, build dims+facts)
                                   ^
                                   |
                            sql/04_validation.sql
                            (10 data-quality checks)
```

## Repository layout

```
ecommerce-etl-pipeline/
├── README.md
├── data/
│   └── raw/                     # generated CSV exports (the "source systems")
│       ├── orders.csv           # 100,040 rows - includes 40 duplicates
│       ├── customers.csv        #   5,000 rows
│       ├── products.csv         #     498 rows - inconsistent category casing
│       └── returns.csv          #   3,500 rows - 12 orphan references
├── sql/
│   ├── 01_schema.sql            # staging (all VARCHAR) + star schema DDL
│   ├── 02_load_staging.sql      # Extract & Load: raw CSV -> staging
│   ├── 03_transform_elt.sql     # Transform: de-dup, dates, numbers, dims, facts
│   ├── 04_validation.sql        # 10 data-quality checks with expected results
│   └── 05_reporting_views.sql   # KPI views consumed by Power BI
└── scripts/
    └── generate_sample_data.py  # regenerates the synthetic raw data (seed=42)
```

## Quick start

```bash
# 1. (Optional) regenerate the raw data
python scripts/generate_sample_data.py

# 2. Run the pipeline from the repository root
mysql --local-infile=1 -u root -p < sql/01_schema.sql
mysql --local-infile=1 -u root -p < sql/02_load_staging.sql
mysql --local-infile=1 -u root -p < sql/03_transform_elt.sql
mysql --local-infile=1 -u root -p < sql/04_validation.sql
mysql --local-infile=1 -u root -p < sql/05_reporting_views.sql
```

> In MySQL Workbench enable *Allow local infile* in the connection settings,
> otherwise `LOAD DATA LOCAL INFILE` is rejected.

## Data-quality problems the pipeline handles

The raw feed is intentionally dirty - the transform step deals with all of it:

| # | Issue in raw data | Handling | Count |
|---|-------------------|----------|-------|
| V1 | Duplicate order rows (double export) | `ROW_NUMBER() OVER (PARTITION BY order_id)` keeps first | 40 |
| V2 | Blank `customer_id` | Mapped to `UNKNOWN` member in `dim_customer` | 50 |
| V3 | Quantity <= 0 | Quarantined to `dq_rejected_orders` | 206 |
| V4 | Missing / unparseable dates | Quarantined; other dates parsed with `STR_TO_DATE` | 10 |
| V5 | Returns pointing to non-existent orders | Excluded from `fact_returns` | 12 |
| V6 | Mixed date formats (`YYYY-MM-DD`, `DD/MM/YYYY`) | `CASE` + `STR_TO_DATE` in transform | - |
| V7 | Inconsistent category casing (`electronics`) | `UPPER(TRIM(category))` in `dim_product` | - |

Row-count audit after every run:

```
+----------------------------+-----------+
| stage                      | row_count |
+----------------------------+-----------+
| raw orders (staging)       |    100040 |
| after de-duplication       |    100000 |
| rejected by business rules |       216 |
| fact_sales (loaded)        |     99784 |
+----------------------------+-----------+
```

## Reporting layer (Power BI / Excel)

| View | Purpose |
|------|---------|
| `v_monthly_revenue` | Month-by-month orders, revenue, AOV |
| `v_top_products` | Revenue ranking inside each category (`DENSE_RANK()`) |
| `v_channel_performance` | Revenue share by sales channel |
| `v_returns_summary` | Refunds by return reason |
| `v_kpi_summary` | Single-row headline KPIs for dashboard cards |

Verified headline KPIs on the generated dataset:

| KPI | Value |
|-----|-------|
| Total orders | 99,784 |
| Total revenue | 92,559,238 |
| Average order value | 9,275.96 |
| Known customers | 5,000 |
| Total refunds | 17,690,244 |

To build the dashboard: Power BI -> Get Data -> MySQL Database ->
`SELECT * FROM ecommerce_dw.v_monthly_revenue` (repeat for the other views),
then create KPI cards and a line chart on `sales_month`.

## Tech stack

**MySQL 8 (SQL)** - staging, transformation (`JOIN`, `CTE`-style window functions,
`STR_TO_DATE`, `CASE`, aggregate functions), data-quality validation, reporting
views - **Microsoft Excel / Power BI** - dashboard layer on top of the views.
