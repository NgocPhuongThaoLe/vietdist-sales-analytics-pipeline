-- Grain: one row per employee per period (SCD Type 2), plus one unknown member (employee_sk = '-1').
-- Built in a model, not a dbt snapshot (A-G01): the 2024 history is already in SRC07.
-- Periods:
--   initial  - every employee from v1 effective_date (2024-01-01) with the v1 region/team
--   transfer - the 5 'Chuyển vùng' Change_Log rows: new region/team from effective_date (DQ11)
--   resigned - the 8 employees with a resign_date: closing 'Resigned' row from resign_date + 1
--              (the resign day counts as worked; Change_Log effective_date is NOT used, A-DQ08, A-G05)
-- valid_to = next period's valid_from - 1, so periods never overlap or leave a gap.
-- The last period is open (valid_to = 9999-12-31, DQ19) and is the is_current row.
-- Expected: 114 + 5 + 8 = 127 rows + 1 unknown = 128 (gold_decisions_check.sql query 7).

with employees as (

    select * from {{ ref('stg_employees') }}

),

changes as (

    select * from {{ ref('stg_employee_changes') }}

),

labels as (

    select * from {{ ref('label_translations') }}

),

v1 as (

    select * from employees where employee_version = 'v1'

),

v2 as (

    select * from employees where employee_version = 'v2'

),

-- 1. Initial period: the state on 2024-01-01 (v1)
initial_periods as (

    select
        employee_id,
        effective_date          as valid_from,
        region,
        team,
        status,
        null::text              as change_type
    from v1

),

-- 2. Transfer: for transfers the Change_Log effective_date is the real change date (A-DQ08)
transfer_periods as (

    select
        employee_id,
        effective_date          as valid_from,
        new_region              as region,
        new_team                as team,
        'Active'::text          as status,     -- a transfer keeps the employee active
        change_type
    from changes
    where change_type = 'Chuyển vùng'

),

-- 3. Resigned: closing row from the day after resign_date (A-G05)
resigned_periods as (

    select
        v2.employee_id,
        v2.resign_date + 1      as valid_from,
        v2.region,
        v2.team,
        v2.status,                             -- 'Resigned' in v2 (assert_stg_employees_8_resigned_in_v2)
        c.change_type
    from v2
    left join changes as c
        on  c.employee_id = v2.employee_id
        and c.change_type = 'Nghỉ việc'
    where v2.resign_date is not null

),

all_periods as (

    select * from initial_periods
    union all
    select * from transfer_periods
    union all
    select * from resigned_periods

),

-- Each period ends the day before the next one starts; the last one stays open
periods as (

    select
        *,
        coalesce(
            lead(valid_from) over (partition by employee_id order by valid_from) - 1,
            date '9999-12-31'
        )                       as valid_to
    from all_periods

),

final as (

    select
        {{ dbt_utils.generate_surrogate_key(['p.employee_id', 'p.valid_from']) }} as employee_sk,
        p.employee_id,
        v2.full_name,
        v2.position,
        p.region,
        lr.value_en                         as region_en,
        p.team,
        p.status,
        p.change_type,
        lc.value_en                         as change_type_en,
        v2.join_date,
        v2.resign_date,
        p.valid_from,
        p.valid_to,
        p.valid_to = date '9999-12-31'      as is_current
    from periods as p
    inner join v2
        on v2.employee_id = p.employee_id
    left join labels as lr
        on  lr.domain   = 'region'
        and lr.value_vi = p.region
    left join labels as lc
        on  lc.domain   = 'change_type'
        and lc.value_vi = p.change_type

),

unknown_member as (

    select
        '-1'                    as employee_sk,
        'UNKNOWN'               as employee_id,
        'UNKNOWN'               as full_name,
        'Unknown'               as position,
        'Unknown'               as region,
        'Unknown'               as region_en,
        'Unknown'               as team,
        'Unknown'               as status,
        null::text              as change_type,
        null::text              as change_type_en,
        null::date              as join_date,
        null::date              as resign_date,
        date '1900-01-01'       as valid_from,
        date '9999-12-31'       as valid_to,
        true                    as is_current

)

select * from final
union all
select * from unknown_member