-- Grain: one row per distributor, plus one unknown member (distributor_sk = '-1').
-- Type 1 (A-G02): the source has one snapshot, no change history.
-- is_inactive = status 'Inactive' (A-BR3-01): 13 distributors, none ever ordered.
-- supervisor_employee_id is a natural key: dim_employees is SCD2, so the right
-- employee row depends on a date and is picked in the facts/marts, not here.

with distributors as (

    select * from {{ ref('stg_distributors') }}

),

labels as (

    select * from {{ ref('label_translations') }}

),

final as (

    select
        {{ dbt_utils.generate_surrogate_key(['d.distributor_id']) }} as distributor_sk,
        d.distributor_id,
        d.distributor_name,
        d.tier,
        lt.value_en                       as tier_en,
        d.channel,
        d.province,
        d.region,
        lr.value_en                       as region_en,
        d.join_date,
        d.credit_limit,
        d.status,
        d.status = 'Inactive'             as is_inactive,
        d.supervisor_employee_id
    from distributors as d
    left join labels as lt
        on  lt.domain   = 'distributor_tier'
        and lt.value_vi = d.tier
    left join labels as lr
        on  lr.domain   = 'region'
        and lr.value_vi = d.region

),

unknown_member as (

    select
        '-1'                  as distributor_sk,
        'UNKNOWN'             as distributor_id,
        'UNKNOWN'             as distributor_name,
        'Unknown'             as tier,
        'Unknown'             as tier_en,
        'Unknown'             as channel,
        'Unknown'             as province,
        'Unknown'             as region,
        'Unknown'             as region_en,
        null::date            as join_date,
        null::numeric(18,2)   as credit_limit,
        'Unknown'             as status,
        false                 as is_inactive,
        null::text            as supervisor_employee_id

)

select * from final
union all
select * from unknown_member