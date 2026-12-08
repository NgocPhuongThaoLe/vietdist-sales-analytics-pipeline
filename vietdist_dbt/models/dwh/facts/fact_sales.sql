-- Grain: one row per sales order line (order_id + product_id, DQ01). 119,101 rows = stg_sales_transactions.
-- FKs: date_key -> dim_date; customer_sk, product_sk -> Type 1 dims;
--      employee_sk -> the dim_employees SCD2 row valid on order_date (A-G05).
-- Every dim is LEFT JOINed so no line is dropped; a missing match falls back to '-1' (A-G03)
-- and is caught by the "0 unknown FKs" test in _facts.yml.
-- Margin = net_amount - quantity * cost_price (cost from dim_products, Type 1).
-- Territory flags follow A-DQ09 (a mapping ends at the mapped rep's resign date):
--   is_unassigned_customer = customer's mapped rep resigned before order_date     (4,739 lines)
--   is_off_territory       = mapping still active on order_date and seller <> mapped rep (0 lines)

with sales as (

    select * from {{ ref('stg_sales_transactions') }}

),

customers as (

    select customer_id, customer_sk, mapped_employee_id
    from {{ ref('dim_customers') }}
    where customer_sk <> '-1'

),

products as (

    select product_id, product_sk, cost_price
    from {{ ref('dim_products') }}
    where product_sk <> '-1'

),

employees as (

    select employee_id, employee_sk, valid_from, valid_to
    from {{ ref('dim_employees') }}
    where employee_sk <> '-1'

),

-- resign_date of every rep (NULL if never resigned): one row per employee (the current row)
employee_resign as (

    select employee_id, resign_date
    from {{ ref('dim_employees') }}
    where is_current
      and employee_sk <> '-1'

),

joined as (

    select
        s.*,
        c.customer_sk,
        c.mapped_employee_id,
        mr.resign_date          as mapped_rep_resign_date,
        p.product_sk,
        p.cost_price,
        e.employee_sk
    from sales as s
    left join customers as c
        on c.customer_id = s.customer_id
    left join employee_resign as mr
        on mr.employee_id = c.mapped_employee_id
    left join products as p
        on p.product_id = s.product_id
    -- SCD2: the employee version valid on the order date.
    -- assert_dim_employees_no_overlap guarantees at most one match.
    left join employees as e
        on  e.employee_id = s.employee_id
        and s.order_date between e.valid_from and e.valid_to

),

final as (

    select
        -- primary key
        {{ dbt_utils.generate_surrogate_key(['order_id', 'product_id']) }}   as sales_line_sk,

        -- degenerate dimensions (natural keys of the line)
        order_id,
        product_id,

        -- foreign keys
        to_char(order_date, 'YYYYMMDD')::int                                as order_date_key,
        coalesce(customer_sk, '-1')                                         as customer_sk,
        coalesce(product_sk,  '-1')                                         as product_sk,
        coalesce(employee_sk, '-1')                                         as employee_sk,

        -- natural keys kept for readability and joins in tests
        order_date,
        customer_id,
        employee_id,

        -- line attributes (DQ15: channel/province order-level; status/payment line-level)
        channel,
        province,
        delivery_status,
        payment_method,
        payment_status,

        -- measures (DQ14: amounts kept as booked)
        quantity,
        unit_price,
        discount_pct,
        gross_amount,
        discount_amount,
        net_amount,
        (quantity * cost_price)::numeric(18,2)                              as cost_amount,
        (net_amount - quantity * cost_price)::numeric(18,2)                 as margin_amount,

        -- flags
        is_post_resign_sale,                                                -- A-DQ08: 547

        coalesce(
            mapped_rep_resign_date is not null
            and order_date > mapped_rep_resign_date,
            false
        )                                                                   as is_unassigned_customer,

        coalesce(
            mapped_employee_id is not null
            and (mapped_rep_resign_date is null or order_date <= mapped_rep_resign_date)
            and mapped_employee_id <> employee_id,
            false
        )                                                                   as is_off_territory

    from joined

)

select * from final
