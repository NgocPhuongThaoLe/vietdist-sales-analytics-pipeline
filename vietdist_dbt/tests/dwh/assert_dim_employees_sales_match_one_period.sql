-- SCD2 join used by fact_sales (Step 3): every sales line matches exactly one dim_employees row
-- on employee_id and order_date between valid_from and valid_to.
--   0 matches  -> orphan FK          more than 1 -> duplicated revenue
-- A-G05: a line matches a 'Resigned' row exactly when is_post_resign_sale is true
-- (547 lines, A-DQ08; the count itself is guarded by warn_stg_sales_transactions_post_resign_sale).
-- Returns the bad sales lines (0 rows = pass).
with matches as (

    select
        s.order_id,
        s.product_id,
        s.employee_id,
        s.order_date,
        s.is_post_resign_sale,
        count(e.employee_sk)                        as matched_rows,
        coalesce(bool_or(e.status = 'Resigned'), false) as on_resigned_row
    from {{ ref('stg_sales_transactions') }} as s
    left join {{ ref('dim_employees') }} as e
        on  e.employee_id = s.employee_id
        and s.order_date between e.valid_from and e.valid_to
    group by s.order_id, s.product_id, s.employee_id, s.order_date, s.is_post_resign_sale

)

select *
from matches
where matched_rows <> 1
   or is_post_resign_sale <> on_resigned_row