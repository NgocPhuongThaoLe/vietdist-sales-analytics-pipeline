-- fact_sales SCD2 spot checks (error). Returns one row per failing check (0 rows = pass).
--   1. the 547 post-resign lines (A-DQ08) sit on a 'Resigned' employee row, and no other line does
--   2. DQ11: the 5 transferred reps' lines from 2024-07-01 land on the new region:
--      2,272 lines / 2,921,796,400 VND
--   3. is_unassigned_customer amount = 6,361,734,300 VND (A-DQ09)
with f as (

    select f.*, e.status as employee_status, e.region as employee_region, e.valid_from as employee_valid_from
    from {{ ref('fact_sales') }} as f
    left join {{ ref('dim_employees') }} as e
        on e.employee_sk = f.employee_sk

),

transfers as (

    select employee_id, effective_date, new_region
    from {{ ref('stg_employee_changes') }}
    where change_type = 'Chuyển vùng'

),

checks as (

    select 'post-resign lines on Resigned row'       as check_name,
           count(*) filter (where is_post_resign_sale <> (employee_status = 'Resigned'))::numeric as actual,
           0::numeric                                as expected
    from f

    union all
    select 'DQ11 transfer lines',
           count(*)::numeric, 2272::numeric
    from f
    join transfers t on t.employee_id = f.employee_id and f.order_date >= t.effective_date
    where f.employee_region = t.new_region

    union all
    select 'DQ11 transfer net',
           sum(f.net_amount), 2921796400::numeric
    from f
    join transfers t on t.employee_id = f.employee_id and f.order_date >= t.effective_date
    where f.employee_region = t.new_region

    union all
    select 'unassigned customer net',
           sum(net_amount) filter (where is_unassigned_customer), 6361734300::numeric
    from f

)

select *
from checks
where actual is distinct from expected
