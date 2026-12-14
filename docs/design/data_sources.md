# Data Sources

The 10 source files of VietDist: what they contain, how big they are, and the scope rules that apply to all of them. Known quality issues in these files are in [`data_issues.md`](../quality/data_issues.md); how to download the files is in [`setup.md`](../setup.md).

## Overview

| Item | Value |
|---|---|
| Company | VietDist, a fictional Vietnamese FMCG distributor (synthetic dataset) |
| Systems | Simulated exports from the company's ERP, CRM and HR systems |
| Files | 10 (CSV and XLSX) |
| Period | 01/01/2024 to 31/12/2024 |
| Rows | 165,023 |
| Size | About 25 MB |
| Currency | VND |

## Scope

- One company, Vietnam only, currency VND, calendar year 2024.
- Sales to retail customers (SRC01) and orders from distributors (SRC05) are separate processes and get separate fact tables.
- **Language.** Text values are in Vietnamese with diacritics (for example region `Miền Nam`, payment method `Công nợ`, return status `Đã xử lý`, customer and employee names). Column names are already in English `snake_case`.
  - All files are read and stored as UTF-8, and text is normalised to Unicode NFC in staging, so values that look the same also match in joins and group-bys.
  - Names, addresses and other free text stay in Vietnamese. Low-cardinality categories (region, customer type, payment method, return reason, return status, promotion type, product category) get an English label next to the original value, for the dashboard and an English-speaking audience.

## Source files and volume

| ID | File | Type | Sheets loaded | Rows | Cols | Size (MB) | Raw table |
|---|---|---|---|---|---|---|---|
| SRC01 | `SRC01_sales_transactions.csv` | Fact | – | 119,101 (50,000 orders) | 21 | 20.62 | `raw.src01_sales_transactions` |
| SRC02 | `SRC02_sales_target_plan.xlsx` | Fact (plan) | `Plan_v1_Original`, `Plan_v2_Adjustment_H2` | 1,950 (1,332 + 618) | 13 | 0.11 | `raw.src02_sales_target` |
| SRC03 | `SRC03_customer_master.csv` | Dimension | – | 2,000 | 12 | 0.38 | `raw.src03_customer_master` |
| SRC04 | `SRC04_product_master.xlsx` | Dimension | `Products` | 100 | 10 | 0.01 | `raw.src04_product_master` |
| SRC05 | `SRC05_distributor_orders.xlsx` | Fact | `Orders` | 35,945 (8,000 orders) | 21 | 3.53 | `raw.src05_distributor_orders` |
| SRC06 | `SRC06_distributor_master.csv` | Dimension | – | 138 | 14 | 0.03 | `raw.src06_distributor_master` |
| SRC07 | `SRC07_employee_master.xlsx` | Dimension | `Employee_v1_StartYear`, `Employee_v2_Adjustment` | 228 (114 + 114) | 15 | 0.03 | `raw.src07_employee_master` |
| | | | `Change_Log` | 13 | 8 | | `raw.src07_employee_change_log` |
| SRC08 | `SRC08_territory_mapping.xlsx` | Mapping | `Sheet1` | 1,843 | 8 | 0.07 | `raw.src08_territory_mapping` |
| SRC09 | `SRC09_return_transactions.csv` | Fact | – | 3,665 | 14 | 0.49 | `raw.src09_return_transactions` |
| SRC10 | `SRC10_promotion_program.xlsx` | Dimension | `Sheet1` | 40 | 14 | 0.01 | `raw.src10_promotion_program` |
| **Total** | **10 files** | | | **165,023** | | **25.3** | **11 tables** |

Report sheets (`Summary` in SRC02, `Category_Summary` in SRC04) are not loaded and not counted. They hold aggregates that can be recomputed from the detail sheets, so they are used only as reconciliation checks.

**Observations**
- The three transaction facts (SRC01, SRC05, SRC09) hold 158,711 rows, about 96% of all data. SRC01 alone is about 82% of the size on disk.
- The dimensions are small: from 40 promotions to 2,000 customers.
- At about 165k rows and 25 MB, the whole dataset fits in memory and a full reload takes seconds. Incremental loading is not needed for performance; it is planned for SRC01 later to show the pattern for a growing sales table. Today every source is a full refresh.
- SRC02 and SRC07 have two versions (v1 at the start of the year, v2 from July). Both versions are loaded into the same raw table, and the `_sheet_name` column records the version.

## Columns and inferred types

Column names and the data types pandas infers by default, from [`notebooks/01_source_columns.ipynb`](../../notebooks/01_source_columns.ipynb). Bronze ignores these types and loads every column as text (see [`bronze_layer.md`](../layers/bronze_layer.md)); the table shows why: `phone` read as `int` and `tax_code` read as `float` would lose leading zeros.

| ID | File | Sheet | Cols | Columns (data type) |
|---|---|---|---|---|
| SRC01 | SRC01_sales_transactions.csv | – | 21 | `order_id` text, `order_date` text, `order_month` int, `order_quarter` int, `order_year` int, `customer_id` text, `region` text, `province` text, `channel` text, `employee_id` text, `product_id` text, `product_category` text, `quantity` int, `unit_price` int, `discount_pct` int, `discount_amount` float, `gross_amount` int, `net_amount` float, `delivery_status` text, `payment_method` text, `payment_status` text |
| SRC02 | SRC02_sales_target_plan.xlsx | `Plan_v1_Original` / `Plan_v2_Adjustment_H2` | 13 | `plan_version` text, `version_date` text, `effective_from` text, `effective_to` text, `employee_id` text, `employee_name` text, `region` text, `team` text, `year` int, `month` int, `target_revenue` int, `target_quantity` int, `target_new_customers` int |
| SRC03 | SRC03_customer_master.csv | – | 12 | `customer_id` text, `customer_name` text, `customer_type` text, `channel` text, `province` text, `region` text, `address` text, `phone` int, `tax_code` float, `join_date` text, `credit_limit` int, `status` text |
| SRC04 | SRC04_product_master.xlsx | `Products` | 10 | `product_id` text, `product_name` text, `category` text, `sub_category` text, `unit` text, `unit_price` int, `cost_price` int, `weight_gram` int, `status` text, `launch_date` text |
| SRC05 | SRC05_distributor_orders.xlsx | `Orders` | 21 | `order_id` text, `order_date` text, `order_month` int, `order_quarter` int, `distributor_id` text, `region` text, `channel` text, `product_id` text, `product_category` text, `qty_ordered` int, `qty_delivered` int, `fill_rate_pct` float, `unit_price_list` int, `distributor_price` int, `gross_amount` int, `delivered_amount` int, `expected_delivery_date` text, `actual_delivery_date` text, `ontime_delivery` text, `delivery_status` text, `payment_terms` text |
| SRC06 | SRC06_distributor_master.csv | – | 14 | `distributor_id` text, `distributor_name` text, `tier` text, `channel` text, `province` text, `region` text, `contact_person` text, `phone` int, `email` text, `tax_code` int, `join_date` text, `credit_limit` int, `status` text, `assigned_supervisor_id` text |
| SRC07 | SRC07_employee_master.xlsx | `Employee_v1_StartYear` | 15 | `employee_id` text, `full_name` text, `gender` text, `date_of_birth` text, `join_date` text, `position` text, `region` text, `team` text, `email` text, `phone` int, `status` text, `version` text, `effective_date` text, `resign_date` float, `transfer_note` float |
| SRC07 | SRC07_employee_master.xlsx | `Employee_v2_Adjustment` | 15 | Same columns as v1; `resign_date` text, `transfer_note` text |
| SRC07 | SRC07_employee_master.xlsx | `Change_Log` | 8 | `employee_id` text, `employee_name` text, `change_type` text, `effective_date` text, `old_region` text, `new_region` text, `old_team` text, `new_team` text |
| SRC08 | SRC08_territory_mapping.xlsx | `Sheet1` | 8 | `territory_id` text, `employee_id` text, `customer_id` text, `region` text, `team` text, `effective_date` text, `expiry_date` text, `version` text |
| SRC09 | SRC09_return_transactions.csv | – | 14 | `return_id` text, `original_order_id` text, `return_date` text, `return_month` int, `customer_id` text, `employee_id` text, `product_id` text, `region` text, `province` text, `return_quantity` int, `unit_price` int, `return_amount` int, `return_reason` text, `status` text |
| SRC10 | SRC10_promotion_program.xlsx | `Sheet1` | 14 | `promotion_id` text, `promotion_name` text, `promotion_type` text, `target_channel` text, `target_region` text, `start_date` text, `end_date` text, `applicable_products` text, `discount_pct` int, `min_order_quantity` int, `budget_vnd` int, `actual_cost_vnd` int, `status` text, `created_by` text |