-- Expect exactly 368 days (366 in leap-year 2024 + 2 in Jan 2025)
-- and no gaps: count must equal (max - min + 1).
select
    count(*)                              as row_count,
    max(date_day) - min(date_day) + 1     as expected_days
from {{ ref('dim_date') }}
having count(*) <> 368
    or count(*) <> max(date_day) - min(date_day) + 1