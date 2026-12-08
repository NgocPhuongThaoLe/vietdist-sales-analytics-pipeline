-- Grain: one row per promotion x product. 145 rows = stg_promotion_products (DQ17: the '|' list split).
-- Resolves the many-to-many between promotions and products. product_sk -> dim_products.
-- promotion_id stays a natural key: there is no dim_promotions yet; the promotion attributes
-- (name, type, dates, discount) are copied from stg_promotions so the bridge can be used on its own.

with promotion_products as (

    select * from {{ ref('stg_promotion_products') }}

),

promotions as (

    select * from {{ ref('stg_promotions') }}

),

products as (

    select product_id, product_sk
    from {{ ref('dim_products') }}
    where product_sk <> '-1'

),

final as (

    select
        {{ dbt_utils.generate_surrogate_key(['pp.promotion_id', 'pp.product_id']) }} as promotion_product_sk,
        pp.promotion_id,
        coalesce(p.product_sk, '-1')        as product_sk,
        pp.product_id,
        pp.position_in_list,
        pr.promotion_name,
        pr.promotion_type,
        pr.target_channel,
        pr.target_region,
        pr.start_date,
        pr.end_date,
        to_char(pr.start_date, 'YYYYMMDD')::int  as start_date_key,
        to_char(pr.end_date,   'YYYYMMDD')::int  as end_date_key,
        pr.discount_pct,
        pr.min_order_quantity,
        pr.status                           as promotion_status
    from promotion_products as pp
    left join promotions as pr
        on pr.promotion_id = pp.promotion_id
    left join products as p
        on p.product_id = pp.product_id

)

select * from final
