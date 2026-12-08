-- Grain: one row per employee x target month x plan version. 1,950 rows = stg_sales_targets_versioned
-- (v1 1,332 + v2 618, DQ18). Both versions are kept; is_latest marks the plan of record per month
-- (A-DQ18 option a: 1,284 latest rows; the 48 v1 H2 rows of resigned employees are superseded).
-- valid_from / valid_to = when the version row was the plan of record (version_date based).
-- employee_sk = the dim_employees SCD2 row valid on the first day of the target month,
-- so a July target of a transferred rep points to the new-region row.

with targets as (

    select * from {{ ref('stg_sales_targets_versioned') }}

),

employees as (

    select employee_id, employee_sk, valid_from, valid_to
    from {{ ref('dim_employees') }}
    where employee_sk <> '-1'

),

joined as (

    select
        t.*,
        e.employee_sk
    from targets as t
    left join employees as e
        on  e.employee_id = t.employee_id
        and t.target_month between e.valid_from and e.valid_to

),

final as (

    select
        -- primary key
        {{ dbt_utils.generate_surrogate_key(['employee_id', 'plan_version', 'target_month']) }} as target_sk,

        -- foreign keys
        to_char(target_month, 'YYYYMMDD')::int                              as target_month_key,
        coalesce(employee_sk, '-1')                                         as employee_sk,

        -- natural keys / period
        employee_id,
        plan_version,
        year,
        month,
        target_month,

        -- region / team the target was set for (equal to the employee version, tested in staging)
        plan_region,
        plan_team,

        -- measures
        target_revenue,
        target_quantity,
        target_new_customers,

        -- versioning (A-DQ18)
        is_latest,
        superseded_by_version,
        version_date,
        valid_from,
        valid_to

    from joined

)

select * from final
