-- DQ11 / A-DQ08: the 5 transferred reps change region between 2024-06-30 and 2024-07-01,
-- and the 1 Jul region is the Change_Log new_region.
-- Left joins so that a missing period on either date shows up as NULL and fails.
-- Also fails when the Change_Log does not hold exactly 5 transfers (guards an empty pass).
-- Returns the bad rows (0 rows = pass).
with transfers as (

    select employee_id, new_region
    from {{ ref('stg_employee_changes') }}
    where change_type = 'Chuyển vùng'

),

checked as (

    select
        t.employee_id,
        t.new_region,
        before_change.region    as region_30_jun,
        after_change.region     as region_1_jul
    from transfers as t
    left join {{ ref('dim_employees') }} as before_change
        on  before_change.employee_id = t.employee_id
        and date '2024-06-30' between before_change.valid_from and before_change.valid_to
    left join {{ ref('dim_employees') }} as after_change
        on  after_change.employee_id = t.employee_id
        and date '2024-07-01' between after_change.valid_from and after_change.valid_to

)

select employee_id, new_region, region_30_jun, region_1_jul
from checked
where region_30_jun is null
   or region_1_jul  is null
   or region_30_jun = region_1_jul
   or region_1_jul <> new_region

union all

select 'TRANSFER_COUNT', count(*)::text, null::text, null::text
from transfers
having count(*) <> 5