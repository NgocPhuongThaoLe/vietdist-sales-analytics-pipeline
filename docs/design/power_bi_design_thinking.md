# Dashboard Design Thinking

How the three Power BI pages were designed, starting from the people who use them. This file covers
**Stage 1 – Empathize**. The page structure that follows from it is in [`power_bi_layer.md`](../layers/power_bi_layer.md).

> **Note on stakeholders.** The source data comes with no stakeholder interviews. The personas below are
> assumptions, based on the roles that appear in the data (Sales Reps, Senior Sales Reps, Sales Supervisors,
> Area Managers, distributors) and on the business requirements BR1–BR3. Every pain point is backed by a
> verified data issue or a number from the warehouse.

---

## 1. 5W1H – the wide view

| | Question | Answer |
|---|---|---|
| **Who** | Who will look at this dashboard? | **Key stakeholder:** the National Sales Director. **Also:** the 3 Area Managers and 9 Sales Supervisors (their region and team, BR2), the Distribution / Supply Chain Manager (distributor service, BR3), Finance (margin, BR1). |
| **What** | What problem does it solve? | **In one sentence:** management cannot see in one trusted place whether sales are on target, where revenue comes from, and whether distributors deliver in full and on time, because the data is spread over 10 Excel files with known quality issues. |
| **When / Where** | When and where will they use it? | At the **monthly business review**, after month close (the data is monthly). On a laptop before the meeting and on the meeting-room screen during it. Area Managers also use it when preparing their regional review. |
| **Why** | Why does this analysis need to be done? | Company achievement is only **56.51 %** of the full-year target. Targets were **re-planned in July** (v1 → v2), reps transferred and resigned during the year, and distributors report their own on-time flag. Without one reconciled view, nobody can say whether the gap comes from the reps, the targets or the customers. |
| **How** | How does the stakeholder make decisions? | Compares actual vs target by region → team → rep; decides coaching, customer or target re-allocation, and next year's target setting. For distributors: picks the ones with the worst on-time delivery and follows up with them. Decisions are taken monthly, not daily. |

**Key stakeholder:** the **National Sales Director**. They own the revenue target, the sales organisation and the distributor network, so all three pages answer their questions.

---

## 2. Empathy map – the National Sales Director

| | |
|---|---|
| **Thinking and feeling** | "Are we going to make the year?" · "Is the target fair, or just too high?" · "Which region is dragging us down?" · Distrust: "Every report I get shows a different number." |
| **Seeing** | 10 separate Excel files. Two versions of the target (v1 and the July re-plan, DQ18). Reps who changed region in July (DQ11) and reps who resigned but still have sales (A-DQ08). An on-time flag filled in by distributors that does not match the dates on 177 lines (A-DQ20). |
| **Saying and doing** | Asks each Area Manager for a monthly Excel report, then reconciles the numbers by hand. Re-planned the H2 targets in July. Calls distributors when shops complain about late deliveries. |
| **Pains** | Numbers that disagree between files · Hours of manual reconciliation every month · Cannot tell a weak rep from an unrealistic target · 9 supervisors carry rep-sized targets with no customers (DQ22) · Sales after a rep resigned count against nobody (A-BR2-02) · The distributors' own on-time flag cannot be trusted |
| **Gains** | One number per KPI, reconciled to the raw files to the VND · Achievement by region, team and rep in one click · Sees what the July re-plan actually changed · A ranked list of late distributors · The monthly review starts from the same facts for everyone |

### Stakeholder need
A single, trusted monthly view of **sales, target achievement and distributor service**, where every number can be traced back to a documented rule and a SQL check.

### Key questions

| BR | Key question | Follow-up questions |
|---|---|---|
| BR1 | How much do we sell, and is it growing? | Where (region)? Through which channel? Which categories and products? At what margin? |
| BR2 | Did each rep hit the target? | Which regions and teams are behind? What did the H2 re-plan change? Are we winning new customers? |
| BR3 | Which distributors get full, on-time deliveries? | How late are deliveries on average? How many lines are cancelled? Is it getting better month by month? |

---

## 3. Explore dataset – what we have

The report reads the Gold layer only (schema `dwh`, read-only login). Business rules are already applied
in dbt, so Power BI only sums and divides.

| Table | Role in the report | Grain | Rows |
|---|---|---|---:|
| `mart_sales_monthly` | Fact for Page 1 (BR1) | month × region × channel × product | 9,936 |
| `mart_sales_vs_target` | Fact for Page 2 (BR2) | month × employee × plan scenario (v1, latest) | 2,622 |
| `mart_distributor_performance` | Fact for Page 3 (BR3) | month × distributor | 1,656 |
| `dim_date` | Shared date dimension | day | 368 |

They are built from 4 facts (`fact_sales`, `fact_targets`, `fact_distributor_orders`, `fact_returns`),
5 dimensions (`dim_date`, `dim_products`, `dim_customers`, `dim_distributors`, SCD2 `dim_employees`) and
one bridge; see [`gold_layer.md`](../layers/gold_layer.md).

### Descriptive groups – what can we slice by?

| Group | Content | Used on |
|---|---|---|
| Time | Day, month, quarter, year, weekday (`dim_date`) | All pages |
| Geography | Region (`region_en`), from the selling rep's SCD2 row on the order date (DQ11) | P1, P2 |
| Sales organisation | Employee (`full_name`), `position`, team, region | P2 |
| Product | Category (`category_en`), sub-category, product (`product_name`) | P1 |
| Sales channel | Traditional Trade, Modern Trade, E-commerce (`channel`) | P1 |
| Distributor | Name, tier, region, active / inactive (`is_inactive`) | P3 |
| Plan | Target scenario `v1` (original) or `latest` (after the July re-plan) | P2 |

### Measure groups – what can we measure?

| Group | Measures | Key for the stakeholder? |
|---|---|---|
| Sales volume and value | Net revenue, gross amount, discount, quantity, order lines | ★ Net revenue |
| Profitability | Margin amount, margin %, cost | ★ Margin % |
| Growth | Month-over-month change and % | ★ MoM % |
| Target | Target and actual revenue, achievement %, gap, v1 vs latest delta, post-resign revenue, new customers (actual vs target) | ★ Achievement %, gap |
| Distributor service | Quantity ordered / delivered, fill rate, on-time lines and %, average delay days, late lines, cancelled lines | ★ On-time %, fill rate |

---

## 4. Empathize once more – did we understand the problem?

Checked against the real data before designing the pages:

| Assumption | What the data says | Effect on the design |
|---|---|---|
| "The company is behind target." | Yes: 56.51 % of the latest target. | Achievement % is the first card on Page 2. |
| "Some reps are weak." | Partly. 9 of the lowest "reps" are supervisors with no customers (DQ22), and the top reps depend on one very large customer each (DQ23). | Supervisors shown in their own table (A-PBI-05); the findings explain the rest. |
| "The July re-plan lowered targets." | No. The company total is unchanged (delta 0.00 points); target was moved between reps. | Page 2 gets a "target v1 vs latest" chart and a "target change" column. |
| "Distributors deliver too little." | No. Fill rate is about 84.8 % for every distributor; the problem is timing (on-time 40.64 %). | Page 3 sorts distributors by on-time %, not fill rate (A-PBI-06). |

**Next stage:** Define → the page structure plan.