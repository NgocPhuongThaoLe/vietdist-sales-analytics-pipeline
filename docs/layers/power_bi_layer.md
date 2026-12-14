# Power BI Layer – Page Structure Plan

Three report pages, one per business requirement, plus an insights page (section 7), designed from the stakeholder analysis in
[`power_bi_design_thinking.md`](../design/power_bi_design_thinking.md). Each page reads one Gold mart plus `dim_date`
(Import mode, read-only login `powerbi_reader`). Every rate is a DAX measure that divides two sums, and every
card is checked against [`pbi_expected_values.sql`](../../vietdist_dbt/analyses/pbi_expected_values.sql).
KPI definitions: [README §VI.A](../../README.md#a-gold-tables-and-kpi-definitions). Report decisions:
[A-PBI-01 to A-PBI-06](../quality/assumptions_log.md#a-pbi-01--default-plan-scenario-on-the-target-page).

Pages were scaffolded by `scripts/build_pbi_pages.py` and then refined in Power BI Desktop; the PBIP in `power_bi/` is the source of truth.

---

## 1. Data model

- **Tables:** `mart_sales_monthly`, `mart_sales_vs_target`, `mart_distributor_performance`, `dim_date`, `_Measures`.
- **Relationships:** each mart `month_key` → `dim_date[date_key]`, many-to-one, single direction. The marts do not join to each other.
- **Hidden from report view:** keys (`month_key`, `date_key`, `*_sk`), row-level rates (`*_pct`, averages), the marts' own date columns, and Vietnamese labels that have an `*_en` twin.
- **`dim_date`** is marked as the date table; `month_name` is sorted by `month_num`, `day_name` by `day_of_week`. A calculated column `month_short` (Jan–Dec, sorted by `month_num`) is the month axis of the charts.
- **Measures:** 43 in `_Measures` (21 KPI measures + 22 helper / VND bn measures), in display folders by page.

![Navigator: the read-only login sees only the 13 tables of schema dwh](../../images/vietdist_pbi_navigator_readonly.png)

![Model view: three marts, each joined to dim_date (many-to-one, single direction)](../../images/vietdist_pbi_model.png)

![Measures: DAX measures in display folders by page (screenshot taken at 21 measures)](../../images/vietdist_pbi_measures.png)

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

## 4. Page 1 – BR1 · Sales performance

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

## 5. Page 2 – BR2 · Sales vs target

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

## 6. Page 3 – BR3 · Distributor service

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

## 7. Page 4 – Insights & recommendations (static text, full year 2024)

**Question:** What should managers act on?
**Audience:** Sales Director, Distribution / Supply Chain Manager.

Six text boxes, each with a headline number, one line of evidence and one recommendation (→). The text is
static: it is written for the full year 2024 and does not react to slicers. Numbers come from the cards on
Pages 1–3 and from DQ22 / DQ23 in `data_issues.md`. The same findings are in README §VI.C.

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

## 8. Not covered

- No year-over-year comparison: the data covers one year, so growth is month over month.
- Net revenue is before returns; returns are BR4 (planned for v1.2.0).
- Why reps differ (customers per rep, DQ22, DQ23) is not in the marts; see the findings in README §VI.C and
  the scripts in `sql/profiling/`.