-- SCD2: exactly one is_current row per employee (115 = 114 employees + unknown member).
-- A unique test filtered on is_current would miss an employee with 0 current rows; this does not.
-- Returns employees with 0 or more than 1 current row (0 rows = pass).
select
    employee_id,
    count(*) filter (where is_current)  as current_rows
from {{ ref('dim_employees') }}
group by employee_id
having count(*) filter (where is_current) <> 1