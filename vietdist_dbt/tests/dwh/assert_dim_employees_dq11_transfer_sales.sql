-- DQ11: the 5 transferred reps' sales from their transfer date land on the new region.
-- Expected (territory_vs_transfers.sql): 2,272 lines, 2,921,796,400 VND net, 0 on another region.
-- Returns one row when any figure differs (0 rows = pass).
with transfers as (

    select employee_id, effective_date, new_region
    from {{ ref('stg_employee_changes') }}
    where change_type = 'Chuyển vùng'

),

transfer_sales as (

    select
        s.net_amount,
        t.new_region,
        e.region    as scd2_region
    from {{ ref('stg_sales_transactions') }} as s
    inner join transfers as t
        on  t.employee_id = s.employee_id
        and s.order_date >= t.effective_date
    left join {{ ref('dim_employees') }} as e
        on  e.employee_id = s.employee_id
        and s.order_date between e.valid_from and e.valid_to

)

select
    count(*)                                                            as lines,
    sum(net_amount)                                                     as net_vnd,
    count(*) filter (where scd2_region is distinct from new_region)     as lines_wrong_region,
    2272                                                                as expected_lines,
    2921796400                                                          as expected_net_vnd
from transfer_sales
having count(*) <> 2272
    or sum(net_amount) <> 2921796400
    or count(*) filter (where scd2_region is distinct from new_region) <> 0