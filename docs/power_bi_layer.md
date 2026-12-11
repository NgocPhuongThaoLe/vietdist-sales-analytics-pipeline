# Power BI Layer – Page Structure Plan

Three report pages, one per business requirement, designed from the stakeholder analysis in
[`dashboard_design_thinking.md`](dashboard_design_thinking.md). Each page reads one Gold mart plus `dim_date`
(Import mode, read-only login `powerbi_reader`). Every rate is a DAX measure that divides two sums, and every
card is checked against [`pbi_expected_values.sql`](../vietdist_dbt/analyses/pbi_expected_values.sql).
KPI definitions: [README §VI.A](../README.md#a-gold-tables-and-kpi-definitions). Report decisions:
[A-PBI-01 to A-PBI-06](assumptions_log.md#a-pbi-01--default-plan-scenario-on-the-target-page).

---

## 1. Data model

- **Tables:** `mart_sales_monthly`, `mart_sales_vs_target`, `mart_distributor_performance`, `dim_date`, `_Measures`.
- **Relationships:** each mart `month_key` → `dim_date[date_key]`, many-to-one, single direction. The marts do not join to each other.
- **Hidden from report view:** keys (`month_key`, `date_key`, `*_sk`), row-level rates (`*_pct`, averages), the marts' own date columns, and Vietnamese labels that have an `*_en` twin.
- **`dim_date`** is marked as the date table; `month_name` is sorted by `month_num`, `day_name` by `day_of_week`.

## 2. Design rules for all pages

| Rule | Detail |
|---|---|
| Canvas | 16:9, 1280 × 720 |
| Reading order | Header → KPI cards → trend → breakdown → detail (top-left to bottom-right) |
| Header | Page title with the BR number and the business question in one line under it |
| Visual titles | Written as the question the visual answers (e.g. "Where do we sell? Net revenue by region") |
| Period | Month slicer from `dim_date[month_name]`, **synced across the 3 pages**; default = full year (A-PBI-04) |
| Numbers | Cards in bn VND with 2 decimals; tables in full VND with thousands separators; rates as % with 2 decimals |
| Colour | Neutral by default. Colour carries meaning only: achievement bands green ≥ 100 %, amber 70 to < 100 %, red < 70 % (A-PBI-02) |
| Labels | English (`*_en` columns) |
| Filters | Visual-level filters where a page shows two populations (Pages 2 and 3), so one population does not hide the other |

## 3. Traceability: business requirement → visual → check

| BR | Question | Page / visual | Measure(s) | Rule | Check |
|---|---|---|---|---|---|
| BR1 | How much do we sell? | P1 cards | Net Revenue, Margin %, Order Lines | A-BR1-01 | P1-01, P1-02, P1-04 |
| BR1 | Is it growing? | P1 line by month, MoM card | Net Revenue, MoM % | A-PBI-04 | P1-03 |
| BR1 | Where? | P1 bar by region | Net Revenue | DQ11 (SCD2 region) | P1-05 region |
| BR1 | Through which channel? | P1 bar by channel | Net Revenue | – | P1-05 channel |
| BR1 | Which products? | P1 matrix category → product, Top/Bottom 10 | Net Revenue, Margin %, MoM % | – | P1-05 category |
| BR2 | Did we hit the target? | P2 cards | Target Revenue, Actual Revenue, Achievement %, Revenue Gap | A-PBI-01, A-BR2-02 | P2-01 – P2-04 |
| BR2 | What is not credited? | P2 card | Post-resign Revenue | A-BR2-02 | P2-05 |
| BR2 | Did each rep hit it? | P2 rep table, colour bands | Achievement % per rep | A-PBI-02, A-PBI-05, DQ22 | P2-10 – P2-16 |
| BR2 | What did the H2 re-plan change? | P2 column chart v1 vs latest; rep table columns | Target Revenue v1, Target Change vs v1, v1 Achievement %, Achievement Delta pp | A-PBI-01, A-DQ18 | P2-01 (v1 row), P2-06, P2-09 |
| BR2 | Are we winning new customers? | P2 two cards, no % | New Customers Actual, New Customers Target | A-BR2-01, DQ21 | P2-07, P2-08 |
| BR3 | Full deliveries? | P3 card, line, table, scatter | Fill Rate | A-DQ20, A-PBI-03 | P3-01 |
| BR3 | On-time deliveries? | P3 cards, line, table, scatter | On-time %, Avg Delay Days | A-DQ20,