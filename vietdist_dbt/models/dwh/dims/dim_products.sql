-- Grain: one row per product, plus one unknown member row (product_sk = '-1').
-- Type 1: rebuilt from staging on every run, no history kept (A-G02 style).

with products as (

    select * from {{ ref('stg_products') }}

),

final as (

    select
        {{ dbt_utils.generate_surrogate_key(['product_id']) }} as product_sk,
        product_id,
        product_name,
        category,
        case category
            when 'Thực phẩm'        then 'Food'
            when 'Thức uống'        then 'Beverages'
            when 'Gia dụng'         then 'Household'
            when 'Chăm sóc cá nhân' then 'Personal Care'
        end                                                as category_en,
        sub_category,
        unit,
        unit_price                                         as list_price,
        cost_price,
        weight_gram,
        status,
        launch_date
    from products

),

unknown_member as (

    select
        '-1'        as product_sk,
        'UNKNOWN'   as product_id,
        'UNKNOWN'   as product_name,
        'Unknown'   as category,
        'Unknown'   as category_en,
        'Unknown'   as sub_category,
        'Unknown'   as unit,
        null::numeric(18,2) as list_price,
        null::numeric(18,2) as cost_price,
        null::integer       as weight_gram,
        'Unknown'   as status,
        null::date          as launch_date

)

select * from final
union all
select * from unknown_member