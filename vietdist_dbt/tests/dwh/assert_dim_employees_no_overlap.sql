-- SCD2 (A-G05): no two periods of the same employee overlap.
-- Two closed ranges [from, to] overlap when each one starts on or before the other ends.
-- An overlap would make one order_date match two rows and double fact_sales revenue.
-- Returns each overlapping pair once (0 rows = pass).
select
    a.employee_id,
    a.valid_from    as valid_from_a,
    a.valid_to      as valid_to_a,
    b.valid_from    as valid_from_b,
    b.valid_to      as valid_to_b
from {{ ref('dim_employees') }} as a
inner join {{ ref('dim_employees') }} as b
    on  b.employee_id = a.employee_id
    and b.employee_sk > a.employee_sk          -- a different row, each pair counted once
    and a.valid_from <= b.valid_to
    and b.valid_from <= a.valid_to