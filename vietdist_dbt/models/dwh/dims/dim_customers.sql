-- Grain: one row per customer, plus one unknown member (customer_sk = '-1').
-- Type 1, rebuilt from staging on every run.
-- Territory = stg_territory_mapping v1 (as of 2024-01-01, reference only - DQ09/DQ11).
-- 157 customers have no mapping, all Inactive (DQ10) -> territory 'Unmapped'.

with customers as (

    select * from {{ ref('stg_customers') }}

),

territory as (

    select * from {{ ref('stg_territory_mapping') }}

),

labels as (

    select * from {{ ref('label_translations') }}

),

final as (

    select
        {{ dbt_utils.generate_surrogate_key(['c.customer_id']) }} as customer_sk,
        c.customer_id,
        c.customer_name,
        c.customer_type,
        lt.value_en                               as customer_type_en,
        c.channel,
        c.province,
        c.region,
        lr.value_en                               as region_en,
        c.join_date,
        c.credit_limit,
        c.status,
        coalesce(t.territory_id, 'Unmapped')      as territory_id,
        coalesce(t.team, 'Unmapped')              as territory_team,
        t.employee_id                             as mapped_employee_id,
        t.customer_id is not null                 as is_mapped
    from customers as c
    left join territory as t
        on t.customer_id = c.customer_id
    left join labels as lt
        on  lt.domain   = 'customer_type'
        and lt.value_vi = c.customer_type
    left join labels as lr
        on  lr.domain   = 'region'
        and lr.value_vi = c.region

),

unknown_member as (

    select
        '-1'        as customer_sk,
        'UNKNOWN'   as customer_id,
        'UNKNOWN'   as customer_name,
        'Unknown'   as customer_type,
        'Unknown'   as customer_type_en,
        'Unknown'   as channel,
        'Unknown'   as province,
        'Unknown'   as region,
        'Unknown'   as region_en,
        null::date          as join_date,
        null::numeric(18,2) as credit_limit,
        'Unknown'   as status,
        'Unknown'   as territory_id,
        'Unknown'   as territory_team,
        null::text          as mapped_employee_id,
        false       as is_mapped

)

select * from final
union all
select * from unknown_member