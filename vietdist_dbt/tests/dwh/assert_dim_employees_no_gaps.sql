-- SCD2 (A-G05): each employee's periods are continuous and the last one is open.
--   - the next period starts the day after this one ends (no gap, no overlap)
--   - the period with no successor ends on 9999-12-31 (DQ19)
-- A gap would leave sales on those days with no employee row (orphan FK in fact_sales).
-- Returns the bad periods (0 rows = pass).
with ordered as (

    select
        employee_id,
        valid_from,
        valid_to,
        lead(valid_from) over (partition by employee_id order by valid_from) as next_valid_from
    from {{ ref('dim_employees') }}

)

select *
from ordered
where (next_valid_from is not null and next_valid_from <> valid_to + 1)
   or (next_valid_from is null     and valid_to <> date '9999-12-31')