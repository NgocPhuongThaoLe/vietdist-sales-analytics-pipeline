-- Grain: one row per return (return_id). 3,665 rows = stg_returns.
-- Each return points to one sales line via original_order_id + product_id (DQ07: 0 orphans).
-- sales_line_sk, employee_sk and the sale's delivery_status come from fact_sales, so a return is
-- charged to the same rep version (SCD2 on the ORDER date) as the revenue it reverses.
-- return_date_key is the date of the return itself.
-- is_return_on_undelivered = the returned line is not 'Delivered' (DQ16: expected 0).

with returns as (

    select * from {{ ref('stg_returns') }}

),

sales_lines as (

    select
        order_id,
        product_id,
        sales_line_sk,
        employee_sk,
        order_date,
        delivery_status
    from {{ ref('fact_sales') }}

),

customers as (

    select customer_id, customer_sk
    from {{ ref('dim_customers') }}
    where customer_sk <> '-1'

),

products as (

    select product_id, product_sk
    from {{ ref('dim_products') }}
    where product_sk <> '-1'

),

joined as (

    select
        r.*,
        s.sales_line_sk,
        s.employee_sk,
        s.order_date,
        s.delivery_status       as sale_delivery_status,
        c.customer_sk,
        p.product_sk
    from returns as r
    left join sales_lines as s
        on  s.order_id   = r.original_order_id
        and s.product_id = r.product_id
    left join customers as c
        on c.customer_id = r.customer_id
    left join products as p
        on p.product_id = r.product_id

),

final as (

    select
        -- primary key
        {{ dbt_utils.generate_surrogate_key(['return_id']) }}               as return_sk,

        -- degenerate dimensions
        return_id,
        original_order_id,
        product_id,

        -- foreign keys
        coalesce(sales_line_sk, '-1')                                       as sales_line_sk,
        to_char(return_date, 'YYYYMMDD')::int                               as return_date_key,
        coalesce(customer_sk, '-1')                                         as customer_sk,
        coalesce(product_sk,  '-1')                                         as product_sk,
        coalesce(employee_sk, '-1')                                         as employee_sk,

        -- natural keys / dates kept for readability
        customer_id,
        employee_id,
        return_date,
        order_date,
        return_date - order_date                                            as days_after_order,

        -- attributes (Vietnamese values kept)
        return_reason,
        status,

        -- measures
        return_quantity,
        unit_price,
        return_amount,

        -- flag (DQ16)
        coalesce(sale_delivery_status <> 'Delivered', false)                as is_return_on_undelivered

    from joined

)

select * from final
