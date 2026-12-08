-- Grain: one row per distributor order line (order_id + product_id, DQ02). 35,945 rows = stg_distributor_orders.
-- FKs: three date keys -> dim_date (expected_delivery_date reaches 2025-01-02, DQ19);
--      distributor_sk, product_sk -> Type 1 dims;
--      supervisor_employee_sk -> the dim_employees SCD2 row of the distributor's supervisor valid on order_date.
-- A-DQ20:
--   is_cancelled       = delivery_status 'Cancelled' (1,740 lines). Kept in the fact; the mart excludes
--                        them from fill rate and on-time.
--   is_on_time         = actual_delivery_date <= expected_delivery_date (recomputed, 14,628 lines)
--   source_ontime_flag = stored ontime_delivery = 'Yes' (14,451 lines); differs on 177 lines (DQ20)
-- Fill rate is NOT stored per line as a KPI: the mart computes sum(qty_delivered) / sum(qty_ordered).

with orders as (

    select * from {{ ref('stg_distributor_orders') }}

),

distributors as (

    select distributor_id, distributor_sk, supervisor_employee_id
    from {{ ref('dim_distributors') }}
    where distributor_sk <> '-1'

),

products as (

    select product_id, product_sk
    from {{ ref('dim_products') }}
    where product_sk <> '-1'

),

employees as (

    select employee_id, employee_sk, valid_from, valid_to
    from {{ ref('dim_employees') }}
    where employee_sk <> '-1'

),

joined as (

    select
        o.*,
        d.distributor_sk,
        d.supervisor_employee_id,
        p.product_sk,
        e.employee_sk           as supervisor_employee_sk
    from orders as o
    left join distributors as d
        on d.distributor_id = o.distributor_id
    left join products as p
        on p.product_id = o.product_id
    left join employees as e
        on  e.employee_id = d.supervisor_employee_id
        and o.order_date between e.valid_from and e.valid_to

),

final as (

    select
        -- primary key
        {{ dbt_utils.generate_surrogate_key(['order_id', 'product_id']) }}   as distributor_order_line_sk,

        -- degenerate dimensions
        order_id,
        product_id,

        -- foreign keys
        to_char(order_date, 'YYYYMMDD')::int                                as order_date_key,
        to_char(expected_delivery_date, 'YYYYMMDD')::int                    as expected_delivery_date_key,
        to_char(actual_delivery_date, 'YYYYMMDD')::int                      as actual_delivery_date_key,
        coalesce(distributor_sk, '-1')                                      as distributor_sk,
        coalesce(product_sk, '-1')                                          as product_sk,
        coalesce(supervisor_employee_sk, '-1')                              as supervisor_employee_sk,

        -- natural keys / dates kept for readability
        distributor_id,
        order_date,
        expected_delivery_date,
        actual_delivery_date,

        -- line attributes
        channel,
        delivery_status,
        payment_terms,

        -- measures (DQ20: stored values match their base columns, kept as delivered)
        qty_ordered,
        qty_delivered,
        unit_price_list,
        distributor_price,
        gross_amount,
        delivered_amount,
        actual_delivery_date - expected_delivery_date                       as delay_days,

        -- flags (A-DQ20)
        delivery_status = 'Cancelled'                                       as is_cancelled,
        coalesce(actual_delivery_date <= expected_delivery_date, false)     as is_on_time,
        ontime_delivery = 'Yes'                                             as source_ontime_flag

    from joined

)

select * from final
