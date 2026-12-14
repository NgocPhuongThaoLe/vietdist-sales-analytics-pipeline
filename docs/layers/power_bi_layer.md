# Power BI Layer – Page Structure Plan

Three report pages, one per business requirement, plus an insights page (section 8), designed from the stakeholder analysis in
[`power_bi_design_thinking.md`](../design/power_bi_design_thinking.md). Each page reads one Gold mart plus `dim_date`
(Import mode, read-only login `powerbi_reader`). Every rate is a DAX measure that divides two sums, and every
card is checked against [`pbi_expected_values.sql`](../../vietdist_dbt/analyses/pbi_expected_values.sql).
KPI definitions: [section 2](#2-kpi-definitions). Report decisions:
[A-PBI-01 to A-PBI-06](../quality/assumptions_log.md#a-pbi-01--default-plan-scenario-on-the-target-page).

Pages were scaffolded by `scripts/build_pbi_pages.py` and then refined in Power BI Desktop; the PBIP in `power_bi/` is the source of truth.

---

## 1. Data model

- **Pages:** three BR pages, one per business requirement (BR1 sales, BR2 sales vs target, BR3 distributor service), plus an insights page with the key findings and recommendations (section 8). The stakeholder analysis is in [`power_bi_design_thinking.md`](../design/power_bi_design_thinking.md).
- **Tables:** `mart_sales_monthly`, `mart_sales_vs_target`, `mart_distributor_performance`, `dim_date`, `_Measures`.
- **Relationships:** each mart `month_key` → `dim_date[date_key]`, many-to-one, single direction. The marts do not join to each other.
- **Hidden from report view:** keys (`month_key`, `date_key`, `*_sk`), row-level rates (`*_pct`, averages), the marts' own date columns, and Vietnamese labels that have an `*_en` twin.
- **`dim_date`** is marked as the date table; `month_name` is sorted by `month_num`, `day_name` by `day_of_week`. A calculated column `month_short` (Jan–Dec, sorted by `month_num`) is the month axis of the charts.
- **Measures:** 43 in `_Measures` (21 KPI measures + 22 helper / VND bn measures), in display folders by page.
- **Saved as a Power BI Project** (`power_bi/`), so the model and measures are text files under version control.

![Navigator: the read-only login sees only the 13 tables of schema dwh](../../images/power_bi/vietdist_pbi_navigator_readonly.png)
*Logged in as `powerbi_reader`, the Navigator lists only the 13 tables of schema `dwh`; the `raw` and `staging` schemas are not visible.*

![Model view: three marts, each joined to dim_date (many-to-one, single direction)](../../images/power_bi/vietdist_pbi_model.png)
*Three marts, each joined to `dim_date` on `month_key` (many-to-one, single direction); the marts never join each other.*

![43 DAX measures in display folders by page](../../images/power_bi/vietdist_pbi_measures.png)
*The 43 measures in the `_Measures` table, grouped in one display folder per page.*

## 2. KPI definitions

- **Tables:** Power BI imports the three marts and `dim_date` from schema `dwh`: `mart_sales_monthly` (Page 1), `mart_sales_vs_target` (Page 2), `mart_distributor_performance` (Page 3). Each mart joins `dim_date` on `month_key` → `date_key`; the marts do not join to each other. Mart grains and rules: [`gold_layer.md`](gold_layer.md#marts).
- **Login:** the read-only role `powerbi_reader` (`SELECT` on schema `dwh` only), in Import mode. Setup and connection: [`setup.md`](../setup.md#4-postgresql-setup), step 6.
- **Ratio of sums:** every rate below is a DAX measure that divides two sums. The row-level `*_pct` columns in the marts are never averaged.
- **Report decisions:** default plan scenario, colour bands, inactive distributors, default period, Sales Supervisors: [A-PBI-01 to A-PBI-05](../quality/assumptions_log.md#a-pbi-01--default-plan-scenario-on-the-target-page).
- **Expected values:** [`pbi_expected_values.sql`](../../vietdist_dbt/analyses/pbi_expected_values.sql) returns, in one result set, the value every card and total must show for the full year and for July 2024. The *Checks* line of each page section below refers to it.

| Page | KPI | Formula | Mart columns | Rule |
|---|---|---|---|---|
| 1 Sales | Net revenue | Σ `net_revenue` | `net_revenue` | After discount, before returns; includes the 547 post-resign lines ([A-BR1-01](../quality/assumptions_log.md#a-br1-01--region-and-mom--in-mart_sales_monthly)). Region = the selling rep's SCD2 region on the order date |
| 1 Sales | Margin % | Σ `margin_amount` / Σ `net_revenue` | `margin_amount`, `net_revenue` | Margin = net − quantity × cost price (today's cost price for the whole year) |
| 1 Sales | MoM % | Σ `net_revenue` / Σ `prev_month_net_revenue` − 1, for the last month of the selection | `net_revenue`, `prev_month_net_revenue` | Dense month grid, so it is correct at any level (A-BR1-01); full year = December vs November ([A-PBI-04](../quality/assumptions_log.md#a-pbi-04--default-period-and-month-over-month-)) |
| 1 Sales | Order lines | Σ `order_lines` | `order_lines` | Sales order lines (`order_id` + `product_id`) |
| 2 Target | Target revenue | Σ `target_revenue` for one plan scenario | `plan_scenario`, `target_revenue` | Default scenario `latest`: the measure uses `SELECTEDVALUE(plan_scenario, "latest")`, so with no or several scenarios selected the page falls back to `latest`; the scenario slicer is single-select, so both scenarios are never summed ([A-PBI-01](../quality/assumptions_log.md#a-pbi-01--default-plan-scenario-on-the-target-page)) |
| 2 Target | Actual revenue | Σ `actual_revenue` | `actual_revenue` | Same scenario rule as Target revenue. Credited to the selling rep; post-resign sales excluded ([A-BR2-02](../quality/assumptions_log.md#a-br2-02--post-resign-sales-and-targets)) |
| 2 Target | Achievement % | Σ `actual_revenue` / Σ `target_revenue`, both for the same scenario (falls back to `latest` like Target revenue; never blank because of the scenario) | `actual_revenue`, `target_revenue`, `plan_scenario` | Colour bands ≥ 100 % / 70–< 100 % / < 70 % ([A-PBI-02](../quality/assumptions_log.md#a-pbi-02--achievement-colour-bands)) |
| 2 Target | Revenue gap | Σ `actual_revenue` − Σ `target_revenue` | `actual_revenue`, `target_revenue` | Negative = below target |
| 2 Target | Post-resign revenue | Σ `post_resign_revenue` | `post_resign_revenue` | Same scenario rule as Target revenue. Shown on its own card, not credited to any target (A-BR2-02) |
| 2 Target | v1 achievement % | Achievement % on `plan_scenario = 'v1'` rows | `actual_revenue`, `target_revenue`, `plan_scenario` | Not from `target_revenue_v1` on `latest` rows, which misses the resigned reps' v1 H2 targets (A-PBI-01) |
| 2 Target | Delta vs v1 (points) | Achievement % (`latest`) − v1 achievement % | as above | Effect of the H2 re-plan (v2) |
| 2 Target | New customers, actual vs target | Σ `actual_new_customers` and Σ `target_new_customers`, side by side | `actual_new_customers`, `target_new_customers` | Actual by `join_date`; **no %** because the target is not plausible ([A-BR2-01](../quality/assumptions_log.md#a-br2-01--new-customer-actual), DQ21); `join_date` is not fully reliable: 42 of the 82 new customers ordered before it ([DQ24](../quality/data_issues.md#issues)). `UNKNOWN` rows = new customers who never ordered |
| 3 Distributor | Fill rate | Σ `qty_delivered` / Σ `qty_ordered` | `qty_delivered`, `qty_ordered` | Cancelled lines excluded ([A-DQ20](../quality/assumptions_log.md#a-dq20--distributor-fill-rate-and-on-time-kpis)); active distributors only ([A-PBI-03](../quality/assumptions_log.md#a-pbi-03--inactive-distributors-on-the-service-page)) |
| 3 Distributor | On-time % | Σ `on_time_lines` / Σ `service_lines` | `on_time_lines`, `service_lines` | On-time recomputed from the dates; cancelled lines excluded (A-DQ20) |
| 3 Distributor | Average delay days | Σ `delay_days_sum` / Σ `service_lines` | `delay_days_sum`, `service_lines` | Signed: negative = delivered early |
| 3 Distributor | Cancelled lines | Σ `cancelled_lines` | `cancelled_lines` | Counted on their own, never in the rates |

## 3. Design rules for all pages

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

## 4. Traceability: business requirement → visual → check

| BR | Question | Page / visual | Measure(s) | Rule | Check |
|---|---|---|---|---|---|
| BR1 | How much do we sell? | P1 cards | Net Revenue, Margin %, Order Lines | A-BR1-01 | P1-01, P1-02, P1-04 |
| BR1 | Is it growing? | P1 line by month, MoM card | Net Revenue, MoM % | A-PBI-04 | P1-03 |
| BR1 | Where? | P1 bar by region | Net Revenue | DQ11 (SCD2 region) | P1-05 region |
| BR1 | Through which channel? | P1 bar by channel | Net Revenue | – | P1-05 channel |
| BR1 | Which products? | P1 matrix category → product (expand +) | Net Revenue, Margin %, MoM % | – | P1-05 category |
| BR2 | Did we hit the target? | P2 cards | Target Revenue, Actual Revenue, Achievement %, Revenue Gap | A-PBI-01, A-BR2-02 | P2-01 – P2-04 |
| BR2 | What is not credited? | P2 card | Post-resign Revenue | A-BR2-02 | P2-05 |
| BR2 | Did each rep hit it? | P2 rep table, colour bands | Achievement % per rep | A-PBI-02, A-PBI-05, DQ22 | P2-10 – P2-16 |
| BR2 | What did the H2 re-plan change? | P2 column chart v1 vs latest; rep table columns | Target Revenue v1, Target Change vs v1, v1 Achievement %, Achievement Delta pp | A-PBI-01, A-DQ18 | P2-01 (v1 row), P2-06, P2-09 |
| BR2 | Are we winning new customers? | P2 two cards, no % | New Customers Actual, New Customers Target | A-BR2-01, DQ21 | P2-07, P2-08 |
| BR3 | Full deliveries? | P3 card, line, table, scatter | Fill Rate | A-DQ20, A-PBI-03 | P3-01 |
| BR3 | On-time deliveries? | P3 cards, line, table, scatter | On-time %, Avg Delay Days | A-DQ20, A-PBI-06 | P3-02, P3-03 |
| BR3 | How much is cancelled? | P3 card, table | Cancelled Lines | A-DQ20 | P3-04 |
| BR3 | Which distributors? | P3 table, inactive list | all P3 measures | A-PBI-03, A-PBI-06 | P3-05 – P3-08 |

---

## 5. Page 1 – BR1 · Sales performance

![Page 1 – Sales performance](../../images/power_bi/vietdist_pbi_p1_sales.png)
*Full year 2024: four cards on top, the monthly trend against its average, then net revenue by region and channel and the category → product matrix.*

**How to read this page**
- **Question:** how much do we sell, where, through which channel, which products, and is it growing?
- **Reading order:** slicers (month, region, channel, category) → 4 cards (Net revenue, Margin %, MoM %, Order lines) → net revenue by month against the monthly average → bars by region and by channel → category matrix (expand + to see products).
- **Full year 2024:** net revenue 159.0 bn VND, margin 34.7 %, December +36.1 % month over month, 119,101 order lines.
- **Rules:** net revenue is after discount and before returns and includes the 547 post-resign lines; region is the selling rep's region on the order date ([A-BR1-01](../quality/assumptions_log.md#a-br1-01--region-and-mom--in-mart_sales_monthly)). MoM % compares the last month of the selection with the month before; for the full year that is December vs November ([A-PBI-04](../quality/assumptions_log.md#a-pbi-04--default-period-and-month-over-month-)).

**Question:** How much do we sell, where, through which channel, which products, and is it growing?
**Audience:** Sales Director, Finance. **Source:** `mart_sales_monthly`.

```
┌ BR1 · Sales performance — How much do we sell, where, through which channel, which products, and is it growing? ┐
[Month ▼] [Region ▼] [Channel ▼] [Category ▼]
┌ Net Revenue ┐ ┌ Margin % ┐ ┌ MoM % (Dec 2024) ┐ ┌ Order Lines ┐
┌──────── ② Is it growing? Net revenue by month ────────┐ ┌ ③ Where? by region ┐
│                                                         │ ├ ④ Which channel?   ┤
└─────────────────────────────────────────────────────────┘ └────────────────────┘
┌──────────── ⑤ Which products? Category → product (Net Revenue, Margin %, MoM %) ────────────┐
```

| # | Visual | Fields / measures | Settings |
|---|---|---|---|
| ① | 4 cards | Net Revenue, Margin %, MoM % (label from MoM Month), Order Lines | Subtitle on Net Revenue: "net of discounts, before returns" |
| ② | Line chart | X `dim_date[month_short]` (sorted by `month_num`), Y Net Revenue | Data labels off; markers on |
| ③ | Bar chart | `region_en`, Net Revenue | Sorted descending |
| ④ | Bar chart | `channel`, Net Revenue | Sorted descending |
| ⑤ | Matrix | Rows `category_en` → `product_name`; values Net Revenue, Margin %, MoM % | Collapsed to category by default; expand (+) a category to see its products |

**Decision – matrix detail:** the matrix uses expand (+) from category to product instead of a Top / Bottom 10 filter, so every product stays reachable and the category totals always add up to the Net Revenue card.

**Filters:** slicers for month (synced), `region_en`, `channel`, `category_en`. No hidden filters.
**Interactions:** clicking a region or channel bar cross-filters the line, the matrix and the cards.
**Checks:** P1-01 – P1-05 (full year and July 2024).

---

## 6. Page 2 – BR2 · Sales vs target

![Page 2 – Sales vs target](../../images/power_bi/vietdist_pbi_p2_target.png)
*Scenario `latest`, full year: the cards show 56.51 % achievement, the region bars show Central above target and South far below, and the rep table starts with the weakest reps.*

**How to read this page**
- **Question:** did each rep and region hit the revenue target, and what did the H2 re-plan change?
- **Reading order:** scenario slicer (single select, default `latest`) → 5 cards (Target, Actual, Achievement %, Revenue gap, Post-resign revenue) → achievement % by region and by team → monthly target, original v1 vs the selected scenario → rep table, worst first, with the new-customer cards and the supervisor table beside it.
- **Full year 2024, `latest`:** credited actual 158.2 bn VND against a target of 280.0 bn, so 56.51 % achieved; the H2 re-plan left the total target almost unchanged (−1.6 m VND). Post-resign sales (736,436,300 VND) are on their own card and not credited.
- **Rules:** post-resign sales are not credited to any target ([A-BR2-02](../quality/assumptions_log.md#a-br2-02--post-resign-sales-and-targets)); colour bands are green ≥ 100 %, gold 70 to < 100 %, red < 70 % ([A-PBI-02](../quality/assumptions_log.md#a-pbi-02--achievement-colour-bands)); the 9 Sales Supervisors have targets but no customers, so they are in their own table, not in the rep table or the bars ([A-PBI-05](../quality/assumptions_log.md#a-pbi-05--sales-supervisors-on-the-target-page), [DQ22](../quality/data_issues.md#issues)).
- **New customers:** 82 actual against a target of 10,744, shown side by side with no %, because the target is not reachable ([A-BR2-01](../quality/assumptions_log.md#a-br2-01--new-customer-actual), [DQ21](../quality/data_issues.md#issues)); `join_date` is not fully reliable ([DQ24](../quality/data_issues.md#issues)).

**Question:** Did each rep hit the target? What did the H2 re-plan change?
**Audience:** Sales Director, Area Managers, Sales Supervisors. **Source:** `mart_sales_vs_target`.

```
┌ BR2 · Sales vs target — Did each rep hit the target? What did the H2 re-plan change? ┐
[Scenario: latest ▼ single] [Month ▼] [Region ▼]
┌ Target ┐ ┌ Actual ┐ ┌ Achievement % ┐ ┌ Gap ┐ ┌ Post-resign (not credited) ┐
┌ ② Achievement by region ┐ ┌ ③ by team ┐ ┌ ④ What did the re-plan change? Target v1 vs latest by month ┐
┌──────────── ⑤ Did each rep hit it? Rep table (colour bands) ────────────┐ ┌ ⑥ New customers ┐
│                                                                          │ ├ ⑦ Supervisors   ┤
└──────────────────────────────────────────────────────────────────────────┘ └─────────────────┘
```

| # | Visual | Fields / measures | Visual-level filter | Settings |
|---|---|---|---|---|
| ① | 5 cards | Target Revenue, Actual Revenue, Achievement %, Revenue Gap, Post-resign Revenue | none (all employees, A-PBI-05) | Target, Actual and Post-resign Revenue use `SELECTEDVALUE(plan_scenario, "latest")`: with no or several scenarios selected they fall back to `latest`, so Achievement % is never blank because of the scenario; the slicer is single-select, so both scenarios are never summed |
| ② | Bar chart | `region_en`, Achievement % | `position` ≠ Sales Supervisor | Bar colour by band (A-PBI-02) |
| ③ | Bar chart | team, Achievement % | `position` ≠ Sales Supervisor | Bar colour by band |
| ④ | Clustered column | X `dim_date[month_short]` (sorted by `month_num`); Target Revenue v1, Target Revenue | none | Shows the total is unchanged in H2 |
| ⑤ | Table | `full_name`, `region_en`, team, Target Revenue, Actual Revenue, Achievement %, v1 Achievement %, Achievement Delta pp, Target Change vs v1 | `position` ≠ Sales Supervisor | Sorted by Achievement % ascending; background colour on Achievement % by band |
| ⑥ | 2 cards side by side | New Customers Actual, New Customers Target | none | No %; note: "Target not reachable with 2,000 customers (DQ21). UNKNOWN = new customers with no order." |
| ⑦ | Table | `full_name`, `region_en`, Target Revenue, Actual Revenue | `position` = Sales Supervisor | Note: "Supervisors have targets but no mapped customers (DQ22)." |

**Filters:** plan scenario slicer (single select, default `latest`); month (synced); `region_en`.
**Interactions:** clicking a region bar filters the rep table; the cards keep showing the company total for the selected region.
**Checks:** P2-01 – P2-16; full year, `latest`: Target Revenue v1 = 279,998,400,000 and Target Change vs v1 = −1,600,000.

---

## 7. Page 3 – BR3 · Distributor service

![Page 3 – Distributor service](../../images/power_bi/vietdist_pbi_p3_distributor.png)
*Active distributors, full year: fill rate stays steady while on-time % stays far lower; the table puts the worst on-time distributor first, and the 13 inactive distributors are listed apart.*

**How to read this page**
- **Question:** which distributors get full, on-time deliveries?
- **Reading order:** slicers (month, region, tier) → 4 cards (Fill rate, On-time %, Avg delay, Cancelled lines) → fill rate and on-time % by month → scatter of fill rate vs on-time %, one dot per distributor → table, worst on-time first, with the inactive list beside it.
- **Full year 2024:** fill rate 84.82 %, on-time 40.64 %, average delay 0.97 days, 1,740 cancelled lines.
- **Rules:** cancelled lines are kept out of every rate and on-time is recomputed from the dates ([A-DQ20](../quality/assumptions_log.md#a-dq20--distributor-fill-rate-and-on-time-kpis)); the 13 inactive distributors (no orders in 2024) appear only in their own list ([A-BR3-01](../quality/assumptions_log.md#a-br3-01--inactive-distributors), [A-PBI-03](../quality/assumptions_log.md#a-pbi-03--inactive-distributors-on-the-service-page)); the table is sorted by on-time %, not fill rate ([A-PBI-06](../quality/assumptions_log.md#a-pbi-06--sort-order-of-the-distributor-table)).

**Question:** Which distributors get full, on-time deliveries?
**Audience:** Distribution / Supply Chain Manager, Sales Director. **Source:** `mart_distributor_performance`.

```
┌ BR3 · Distributor service — Which distributors get full, on-time deliveries? ┐
[Month ▼] [Region ▼] [Tier ▼]
┌ Fill Rate ┐ ┌ On-time % ┐ ┌ Avg Delay Days ┐ ┌ Cancelled Lines ┐
┌──── ② Is service improving? Fill rate & on-time % by month ────┐ ┌ ③ Full vs on time (scatter) ┐
┌──────────── ④ Which distributors deliver late? (worst on-time first) ────────────┐ ┌ ⑤ Inactive (13) ┐
```

| # | Visual | Fields / measures | Visual-level filter | Settings |
|---|---|---|---|---|
| ① | 4 cards | Fill Rate, On-time %, Avg Delay Days, Cancelled Lines | `is_inactive` = false | – |
| ② | Line chart | X `dim_date[month_short]` (sorted by `month_num`); Fill Rate, On-time % | `is_inactive` = false | Two lines, one axis (both %) |
| ③ | Scatter | Details `distributor_name`; X Fill Rate, Y On-time % | `is_inactive` = false | Tooltip: tier, region, Cancelled Lines |
| ④ | Table | `distributor_name`, tier, region, On-time %, Fill Rate, Avg Delay Days, Cancelled Lines | `is_inactive` = false | Sorted by On-time % ascending (A-PBI-06) |
| ⑤ | Table | `distributor_id`, `distributor_name`, tier, region | `is_inactive` = true | Note: "No orders in 2024 (A-BR3-01)." |

**Filters:** month (synced); region; tier. No page-level filter, because it would also hide visual ⑤.
**Interactions:** clicking a point in the scatter highlights the distributor in the table.
**Checks:** P3-01 – P3-08; P3-08 is the worst on-time distributor (first row of ④).

---

## 8. Page 4 – Insights & recommendations (static text, full year 2024)

![Page 4 – Insights and recommendations](../../images/power_bi/vietdist_pbi_p4_insights.png)
*Six findings for the full year 2024, each with a headline number, one line of evidence and a recommendation (→).*

**How to read this page**
- **Question:** what should managers act on?
- **Reading order:** six text boxes, left to right and top to bottom: target achievement, customers per rep, supervisor targets, customer concentration, on-time delivery, margin. Each box reads headline number → evidence → recommendation (→).
- **Headline numbers:** 56.5 % of the revenue target achieved, 40.6 % of distributor lines on time, 34.7 % margin on 159.0 bn VND net revenue.
- **Rules:** the text is static for the full year 2024 and does not react to slicers; after a reload every number is re-checked against the cards (rule below). Supervisor targets and customer concentration come from [DQ22](../quality/data_issues.md#issues) and [DQ23](../quality/data_issues.md#issues).

**Question:** What should managers act on?
**Audience:** Sales Director, Distribution / Supply Chain Manager.

Six text boxes, each with a headline number, one line of evidence and one recommendation (→). The text is
static: it is written for the full year 2024 and does not react to slicers. Numbers come from the cards on
Pages 1–3 and from DQ22 / DQ23 in `data_issues.md`. The same findings are in README §VI.A, [Key Findings](../../README.md#a-key-findings).

| # | Headline | Source |
|---|---|---|
| 1 | 56.5 % of the revenue target achieved | Page 2 cards |
| 2 | 11 vs 37 customers per rep, South vs Central | Page 2 region bars; customers per rep (not in the marts) |
| 3 | 24.2 bn of target on 9 supervisors | Page 2 supervisor table, DQ22 |
| 4 | 59.6 % of revenue from the top 10 % of customers | DQ23 |
| 5 | 40.6 % of distributor lines on time | Page 3 cards |
| 6 | 34.7 % margin on 159.0 bn VND net revenue | Page 1 cards |

**Rule:** when the data is reloaded, re-check every number on this page against the cards; it is not recalculated.

---

## 9. Not covered

- No year-over-year comparison: the data covers one year, so growth is month over month.
- Net revenue is before returns; returns are BR4 (planned for v1.2.0).
- Why reps differ (customers per rep, DQ22, DQ23) is not in the marts; see the findings in README §VI.A, [Key Findings](../../README.md#a-key-findings), and
  the scripts in `sql/profiling/`.