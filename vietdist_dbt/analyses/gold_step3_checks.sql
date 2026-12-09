-- Step 3 (facts + bridge) figures in one result set: check_name | actual | expected.
-- The same figures are enforced by _facts.yml, _bridges.yml and tests/dwh/; this file is for reading them.
-- Run: dbt compile -s gold_step3_checks, then run the compiled SQL from
--      target/compiled/vietdist_dbt/analyses/gold_step3_checks.sql in psql.

with s as (select * from {{ ref('fact_sales') }}),
     d as (select * from {{ ref('fact_distributor_orders') }}),
     r as (select * from {{ ref('fact_returns') }}),
     t as (select * from {{ ref('fact_targets') }}),
     b as (select * from {{ ref('bridge_promotion_product') }})

select 'fact_sales rows'               as check_name, count(*)::text as actual, '119101' as expected from s
union all select 'fact_sales unknown FKs', count(*) filter (where customer_sk = '-1' or product_sk = '-1' or employee_sk = '-1')::text, '0' from s
union all select 'fact_sales net',          sum(net_amount)::text, '158957563200.00' from s
union all select 'fact_sales margin',       sum(margin_amount)::text, '(record)' from s
union all select 'is_post_resign_sale',     count(*) filter (where is_post_resign_sale)::text, '547' from s
union all select 'is_unassigned_customer',  count(*) filter (where is_unassigned_customer)::text, '4739' from s
union all select 'is_unassigned net',       sum(net_amount) filter (where is_unassigned_customer)::text, '6361734300.00' from s
union all select 'is_off_territory',        count(*) filter (where is_off_territory)::text, '0' from s

union all select 'fact_distributor_orders rows', count(*)::text, '35945' from d
union all select 'distributor unknown FKs', count(*) filter (where distributor_sk = '-1' or product_sk = '-1' or supervisor_employee_sk = '-1')::text, '0' from d
union all select 'distributor gross',       sum(gross_amount)::text, '176020881530.00' from d
union all select 'distributor delivered',   sum(delivered_amount)::text, '149284908690.00' from d
union all select 'is_cancelled',            count(*) filter (where is_cancelled)::text, '1740' from d
union all select 'is_on_time',              count(*) filter (where is_on_time)::text, '14628' from d
union all select 'source_ontime_flag',      count(*) filter (where source_ontime_flag)::text, '14451' from d

union all select 'fact_returns rows',       count(*)::text, '3665' from r
union all select 'returns unknown FKs',     count(*) filter (where sales_line_sk = '-1' or customer_sk = '-1' or product_sk = '-1' or employee_sk = '-1')::text, '0' from r
union all select 'returns amount',          sum(return_amount)::text, '1308971000.00' from r
union all select 'is_return_on_undelivered', count(*) filter (where is_return_on_undelivered)::text, '0' from r

union all select 'fact_targets rows',       count(*)::text, '1950' from t
union all select 'targets unknown employee', count(*) filter (where employee_sk = '-1')::text, '0' from t
union all select 'targets v1',              sum(target_revenue) filter (where plan_version = 'v1')::text, '279998400000.00' from t
union all select 'targets v2',              sum(target_revenue) filter (where plan_version = 'v2')::text, '139998000000.00' from t
union all select 'targets latest',          sum(target_revenue) filter (where is_latest)::text, '279996800000.00' from t
union all select 'targets latest rows',     count(*) filter (where is_latest)::text, '1284' from t

union all select 'bridge rows',             count(*)::text, '145' from b
union all select 'bridge unknown product',  count(*) filter (where product_sk = '-1')::text, '0' from b
