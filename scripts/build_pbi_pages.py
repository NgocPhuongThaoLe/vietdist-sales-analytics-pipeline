"""One-off scaffold of the VietDist Power BI report (PBIR pages + retro theme + measures). KEPT FOR REFERENCE ONLY.

This script generated the first version of the report pages and the measures file. Since v0.4.3 the
PBIP in power_bi/ (edited in Power BI Desktop) is the source of truth: the pages were refined there,
and this script does not contain those changes. Running it would OVERWRITE all report pages and the
measures file, losing every edit made in Desktop. It therefore refuses to run unless the flag
--i-know-this-overwrites-the-report is passed.

Usage (Power BI Desktop CLOSED, repo committed first), from the repo root:
    python scripts/build_pbi_pages.py --i-know-this-overwrites-the-report "power_bi/vietdist dashboard.Report"

What it writes:
  1. <name>.SemanticModel/definition/tables/_Measures.tmdl - the KPI measures, KPI helper measures
     and "VND bn" measures for chart labels and tables
     (plan scenario defaults to 'latest' when none or several are selected, so no card is blank)
  2. <name>.SemanticModel/definition/tables/dim_date.tmdl - adds calculated column month_short (Jan..Dec)
     for chart axes (once; click Refresh in Desktop after the first run)
  3. <name>.Report/StaticResources/RegisteredResources/VietDistTheme.json - theme, set in report.json
  4. <name>.Report/definition/pages/ - 4 pages, layout from docs/layers/power_bi_layer.md:
     p1_sales (BR1), p2_target (BR2), p3_distributor (BR3), p4_insights
Style v4: 12-column grid (24 px margin, 16 px gutter), compact header with page navigator, filter chips,
bordered KPI cards, medium-weight titles, colours from STYLE ('retro' brand colours or 'enterprise'),
amounts in VND bn, rank-shaded bars, trend line with monthly average. Data, measures, filters unchanged.
Standard library only.
"""
import uuid
import json
import shutil
import sys
from pathlib import Path

M = "_Measures"                      # measure table name in the semantic model
W, H = 1280, 720                     # canvas
# ---------------------------------------------------------------- colours
# STYLE picks the colour set; layout, spacing and typography are the same for both.
#   "retro"      - VietDist brand colours: espresso header, maroon title bands, cream canvas (default)
#   "enterprise" - white canvas, forest green / sage / gold
STYLE = "retro"
PALETTES = {
    "retro": dict(
        canvas="#EFE4D2", card="#FBF6EE", border="#E2D3BC", gridline="#EADFCC",
        text="#4E2C22", muted="#8A7564", axis="#A08C7A",
        primary="#2F4A44", secondary="#5A7A72", accent="#D4952A", alert="#B04524",
        good="#5E6234", watch="#D4952A", bad="#B04524", neutral="#5A7A72",
        shades=["#2F4A44", "#4F6F67", "#7A968F", "#A3B9B3", "#C6D4D0"],
        header_bg="#4E2C22", header_rule="#4E2C22", logo="#D4952A", page_title="#EFE4D2", question="#D9C7AE",
        nav_fill=("#4E2C22", "#6B3A1F", "#B8801F", "#D4952A"), nav_text=("#EFE4D2", "#FFFFFF", "#4E2C22"),
        nav_outline="#A88B6E",
        title_text="#FFFFFF", title_band="#7D3628",
        th_bg="#5A7A72", th_text="#FFFFFF", total_bg="#F4EADB", label="#5A7A72", v1="#C9B48F",
        insight=["#5A7A72", "#D4952A", "#B04524", "#5E6234", "#C9671F", "#7D3628"],
        data=["#5A7A72", "#D4952A", "#B04524", "#5E6234", "#C9671F", "#6B3A1F", "#7D3628", "#4E2C22"]),
    "enterprise": dict(
        canvas="#FFFFFF", card="#FFFFFF", border="#E3E6E3", gridline="#EEF0EE",
        text="#303632", muted="#6B736E", axis="#9AA29D",
        primary="#29483E", secondary="#829B90", accent="#D6A23A", alert="#B5563C",
        good="#29483E", watch="#D6A23A", bad="#B5563C", neutral="#829B90",
        shades=["#29483E", "#4D6A60", "#829B90", "#A9BCB3", "#CDD8D3"],
        header_bg="#F7F8F7", header_rule="#E3E6E3", logo="#29483E", page_title="#303632", question="#6B736E",
        nav_fill=("#F7F8F7", "#E9EDEA", "#DDE4DF", "#29483E"), nav_text=("#6B736E", "#303632", "#FFFFFF"),
        nav_outline=None,
        title_text="#303632", title_band=None,
        th_bg="#F7F8F7", th_text="#303632", total_bg="#F7F8F7", label="#6B736E", v1="#C9D3CE",
        insight=["#29483E", "#D6A23A", "#B5563C", "#829B90", "#D6A23A", "#29483E"],
        data=["#29483E", "#829B90", "#D6A23A", "#5E7D72", "#B5563C", "#A9BCB3", "#303632", "#C9D3CE"]),
}
C = PALETTES[STYLE]
CANVAS, CARD, BORDER, GRIDLINE = C["canvas"], C["card"], C["border"], C["gridline"]
CHARCOAL, GREY, LIGHT_GREY = C["text"], C["muted"], C["axis"]       # main text, supporting text, axis text
PRIMARY, SAGE, GOLD, BRICK = C["primary"], C["secondary"], C["accent"], C["alert"]
GOOD, WATCH, BAD, NEUTRAL = C["good"], C["watch"], C["bad"], C["neutral"]   # A-PBI-02 bands (logic unchanged)
SHADES = C["shades"]                                  # bar colour by rank: 1 (dark) .. 5+ (light)
# fonts: Inter when installed on the viewer's machine, otherwise Segoe UI (Power BI default)
F_REG = "'Inter', 'Segoe UI', wf_segoe-ui_normal, helvetica, arial, sans-serif"
F_MED = "'Inter Medium', 'Inter', 'Segoe UI Semibold', wf_segoe-ui_semibold, helvetica, arial, sans-serif"
F_SEMI = "'Inter SemiBold', 'Inter', 'Segoe UI Semibold', wf_segoe-ui_semibold, helvetica, arial, sans-serif"
# 12-column grid on the 1280 x 720 canvas
MARGIN, GUTTER = 24, 16
COL = (1280 - 2 * MARGIN - 11 * GUTTER) / 12          # 88 px


def span(n):
    """Width of n grid columns (incl. the gutters between them)."""
    return n * COL + (n - 1) * GUTTER


def gx(c):
    """x of grid column c (0-based)."""
    return MARGIN + c * (COL + GUTTER)
SCHEMA = "https://developer.microsoft.com/json-schemas/fabric/item/report/definition"
PAGES = [("p1_sales", "Sales"), ("p2_target", "Target"),
         ("p3_distributor", "Distributors"), ("p4_insights", "Recommendations")]   # = page-navigator tab labels
THEME_FILE = "VietDistTheme.json"
OLD_THEMES = ["VietDistRetro.json", "VietDistEnterprise.json"]   # removed from RegisteredResources on build

# ======================================================================== measures (TMDL)
SC = "mart_sales_vs_target[plan_scenario]"
SCENARIO = f'VAR sc = SELECTEDVALUE ( {SC}, "latest" )'          # A-PBI-01: default 'latest'
MEASURES = [
    # name, folder, format, description, expression lines
    ("Net Revenue", "1. Sales (BR1)\\Revenue", "#,0",
     "Net revenue in VND: after discount, before returns (A-BR1-01; returns are BR4).",
     ["SUM ( mart_sales_monthly[net_revenue] )"]),
    ("Order Lines", "1. Sales (BR1)\\Revenue", "#,0", "Number of sales order lines.",
     ["SUM ( mart_sales_monthly[order_lines] )"]),
    ("Margin Amount", "1. Sales (BR1)\\Margin", "#,0", "Margin in VND = net revenue - cost.",
     ["SUM ( mart_sales_monthly[margin_amount] )"]),
    ("Margin %", "1. Sales (BR1)\\Margin", "0.00%", "Margin / net revenue (ratio of sums).",
     ["DIVIDE ( [Margin Amount], [Net Revenue] )"]),
    ("MoM %", "1. Sales (BR1)\\Growth", "+0.00%;-0.00%;0.00%",
     "A-PBI-04: last month in the selection vs the month before (dense grid, A-BR1-01). Blank for the first month.",
     ["VAR LastMonth = MAX ( mart_sales_monthly[month_start] )",
      "VAR Curr = CALCULATE ( SUM ( mart_sales_monthly[net_revenue] ), mart_sales_monthly[month_start] = LastMonth )",
      "VAR Prev = CALCULATE ( SUM ( mart_sales_monthly[prev_month_net_revenue] ), mart_sales_monthly[month_start] = LastMonth )",
      "RETURN DIVIDE ( Curr - Prev, Prev )"]),
    ("MoM Month", "1. Sales (BR1)\\Growth", None, "The month that MoM % compares (e.g. Dec 2024).",
     ['FORMAT ( MAX ( mart_sales_monthly[month_start] ), "mmm yyyy" )']),
    ("Target Revenue", "2. Target (BR2)\\Achievement", "#,0",
     "Target revenue in VND for the selected plan scenario; 'latest' when none or several are selected (A-PBI-01).",
     [SCENARIO, "RETURN CALCULATE ( SUM ( mart_sales_vs_target[target_revenue] ), " + SC + " = sc )"]),
    ("Actual Revenue", "2. Target (BR2)\\Achievement", "#,0",
     "Credited actual revenue in VND, post-resign lines excluded (A-BR2-02). Counted on one scenario only.",
     [SCENARIO, "RETURN CALCULATE ( SUM ( mart_sales_vs_target[actual_revenue] ), " + SC + " = sc )"]),
    ("Achievement %", "2. Target (BR2)\\Achievement", "0.00%",
     "Actual / target. Bands: >= 100 % good, 70 to < 100 % watch, < 70 % behind (A-PBI-02).",
     ["DIVIDE ( [Actual Revenue], [Target Revenue] )"]),
    ("Revenue Gap", "2. Target (BR2)\\Achievement", "#,0;-#,0;0", "Actual - target in VND (negative = below target).",
     ["[Actual Revenue] - [Target Revenue]"]),
    ("Post-resign Revenue", "2. Target (BR2)\\Achievement", "#,0",
     "Sales booked on a rep after the resign date: in company totals, not credited (A-BR2-02).",
     [SCENARIO, "RETURN CALCULATE ( SUM ( mart_sales_vs_target[post_resign_revenue] ), " + SC + " = sc )"]),
    ("Target Revenue v1", "2. Target (BR2)\\Re-plan v1", "#,0",
     "Original v1 plan target, read from the v1 rows (not the target_revenue_v1 column, A-DQ18).",
     ['CALCULATE ( SUM ( mart_sales_vs_target[target_revenue] ), ' + SC + ' = "v1" )']),
    ("Target Change vs v1", "2. Target (BR2)\\Re-plan v1", "#,0;-#,0;0",
     "Selected-scenario target - v1 target in VND (0 when v1 is selected). Full year latest: -1,600,000.",
     ["[Target Revenue] - [Target Revenue v1]"]),
    ("v1 Achievement %", "2. Target (BR2)\\Re-plan v1", "0.00%", "Achievement against the original v1 plan.",
     ["CALCULATE (",
      "    DIVIDE ( SUM ( mart_sales_vs_target[actual_revenue] ), SUM ( mart_sales_vs_target[target_revenue] ) ),",
      "    " + SC + ' = "v1"', ")"]),
    ("Achievement Delta pp", "2. Target (BR2)\\Re-plan v1", '"+0.00"" pp"";-0.00"" pp"";0.00"" pp"""',
     "Achievement % - v1 Achievement %, in percentage points (0 when v1 is selected).",
     ["( [Achievement %] - [v1 Achievement %] ) * 100"]),
    ("New Customers Actual", "2. Target (BR2)\\New customers", "#,0",
     "New customers by join month; UNKNOWN = new customer with no order yet (A-BR2-01).",
     [SCENARIO, "RETURN CALCULATE ( SUM ( mart_sales_vs_target[actual_new_customers] ), " + SC + " = sc )"]),
    ("New Customers Target", "2. Target (BR2)\\New customers", "#,0",
     "New-customer target; shown without a %, not reachable with 2,000 customers (DQ21).",
     [SCENARIO, "RETURN CALCULATE ( SUM ( mart_sales_vs_target[target_new_customers] ), " + SC + " = sc )"]),
    ("Fill Rate", "3. Distributor (BR3)\\Service", "0.00%",
     "Delivered qty / ordered qty on non-cancelled lines (A-DQ20).",
     ["DIVIDE ( SUM ( mart_distributor_performance[qty_delivered] ), SUM ( mart_distributor_performance[qty_ordered] ) )"]),
    ("On-time %", "3. Distributor (BR3)\\Service", "0.00%",
     "On-time lines / non-cancelled lines; on time = actual <= expected date (A-DQ20).",
     ["DIVIDE ( SUM ( mart_distributor_performance[on_time_lines] ), SUM ( mart_distributor_performance[service_lines] ) )"]),
    ("Avg Delay Days", "3. Distributor (BR3)\\Service", "0.00",
     "Average signed delay in days on non-cancelled lines (negative = early) (A-DQ20).",
     ["DIVIDE ( SUM ( mart_distributor_performance[delay_days_sum] ), SUM ( mart_distributor_performance[service_lines] ) )"]),
    ("Cancelled Lines", "3. Distributor (BR3)\\Cancellations", "#,0",
     "Cancelled order lines; never enter the service rates (A-DQ20).",
     ["SUM ( mart_distributor_performance[cancelled_lines] )"]),
    # ---------------------------------------------------------------- KPI helpers (text / colour)
    ("MoM Arrow", "0. KPI helpers", None, "Arrow for the MoM % direction.",
     ["VAR m = [MoM %]", 'RETURN IF ( ISBLANK ( m ), "●", IF ( m >= 0, "▲", "▼" ) )']),
    ("MoM Colour", "0. KPI helpers", None, "Colour for the MoM % direction.",
     ["VAR m = [MoM %]", f'RETURN IF ( ISBLANK ( m ), "{NEUTRAL}", IF ( m >= 0, "{GOOD}", "{BAD}" ) )']),
    ("MoM Label", "0. KPI helpers", None, "Sub-line under MoM %.",
     ['IF ( ISBLANK ( [MoM %] ), "No previous month in the selection", [MoM Month] & " vs previous month" )']),
    ("Net Revenue Sub", "0. KPI helpers", None, "Sub-line under Net Revenue.",
     ['IF ( ISBLANK ( [MoM %] ), "Net of discounts, before returns",',
      '    FORMAT ( [MoM %], "+0.00%;-0.00%;0.00%" ) & " MoM · " & [MoM Month] )']),
    ("Margin Sub", "0. KPI helpers", None, "Sub-line under Margin %.",
     ['"Margin " & FORMAT ( DIVIDE ( [Margin Amount], 1000000000 ), "#,0.00" ) & " bn VND"']),
    ("Order Lines Sub", "0. KPI helpers", None, "Sub-line under Order Lines.",
     ['"Net revenue per line " & FORMAT ( DIVIDE ( [Net Revenue], [Order Lines] ) / 1000000, "#,0.00" ) & " m VND"']),
    ("Achievement Colour", "0. KPI helpers", None, "A-PBI-02 band colour for Achievement %.",
     ["VAR a = [Achievement %]",
      f'RETURN SWITCH ( TRUE (), ISBLANK ( a ), "{NEUTRAL}", a >= 1, "{GOOD}", a >= 0.7, "{WATCH}", "{BAD}" )']),
    ("Achievement Arrow", "0. KPI helpers", None, "Arrow for the achievement band.",
     ["VAR a = [Achievement %]",
      'RETURN SWITCH ( TRUE (), ISBLANK ( a ), "●", a >= 1, "▲", a >= 0.7, "●", "▼" )']),
    ("Target Sub", "0. KPI helpers", None, "Sub-line under Target Revenue.",
     ['"v1 plan " & FORMAT ( DIVIDE ( [Target Revenue v1], 1000000000 ), "#,0.00" ) & " bn · change "',
      '    & FORMAT ( DIVIDE ( [Target Change vs v1], 1000000 ), "+#,0.0;-#,0.0;0.0" ) & " m"']),
    ("Actual Sub", "0. KPI helpers", None, "Sub-line under Actual Revenue.",
     ['"Goal: " & FORMAT ( DIVIDE ( [Target Revenue], 1000000000 ), "#,0.00" ) & " bn VND"']),
    ("Achievement Sub", "0. KPI helpers", None, "Sub-line under Achievement %.",
     ['"v1 plan " & FORMAT ( [v1 Achievement %], "0.00%" ) & " · delta "',
      '    & FORMAT ( [Achievement Delta pp], "+0.00;-0.00;0.00" ) & " pp"']),
    ("Gap Sub", "0. KPI helpers", None, "Sub-line under Revenue Gap.",
     ['FORMAT ( DIVIDE ( [Revenue Gap], [Target Revenue] ), "+0.00%;-0.00%;0.00%" ) & " of target"']),
    ("Post-resign Sub", "0. KPI helpers", None, "Sub-line under Post-resign Revenue.",
     ['FORMAT ( DIVIDE ( [Post-resign Revenue], [Actual Revenue] + [Post-resign Revenue] ), "0.00%" )',
      '    & " of booked sales, not credited"']),
    ("On-time Sub", "0. KPI helpers", None, "Sub-line under On-time %.",
     ['"Late lines " & FORMAT ( 1 - [On-time %], "0.00%" ) & " · fill rate " & FORMAT ( [Fill Rate], "0.00%" )']),
    ("Sales Bar Colour", "0. KPI helpers", None,
     "Bar colour by rank of net revenue in the chart: rank 1 darkest green, lower ranks lighter.",
     ["VAR r =",
      "    SWITCH ( TRUE (),",
      "        ISINSCOPE ( mart_sales_monthly[region_en] ), RANKX ( ALLSELECTED ( mart_sales_monthly[region_en] ), [Net Revenue], , DESC, DENSE ),",
      "        ISINSCOPE ( mart_sales_monthly[channel] ), RANKX ( ALLSELECTED ( mart_sales_monthly[channel] ), [Net Revenue], , DESC, DENSE ),",
      "        ISINSCOPE ( mart_sales_monthly[category_en] ), RANKX ( ALLSELECTED ( mart_sales_monthly[category_en] ), [Net Revenue], , DESC, DENSE ),",
      "        1 )",
      "RETURN SWITCH ( r, " + ", ".join(f'{i + 1}, "{c}"' for i, c in enumerate(SHADES[:-1]))
      + f', "{SHADES[-1]}" )']),
    # ---------------------------------------------------------------- VND bn (chart labels, tables)
    ("Net Revenue bn", "1. Sales (BR1)\\Revenue (VND bn)", "#,0.00", "Net revenue in VND billions.",
     ["DIVIDE ( [Net Revenue], 1000000000 )"]),
    ("Margin Amount bn", "1. Sales (BR1)\\Revenue (VND bn)", "#,0.00", "Margin in VND billions.",
     ["DIVIDE ( [Margin Amount], 1000000000 )"]),
    ("Avg Monthly Net Revenue bn", "1. Sales (BR1)\\Revenue (VND bn)", "#,0.00",
     "Average monthly net revenue over the months in the selection (dashed line on the trend chart).",
     ["AVERAGEX ( ALLSELECTED ( dim_date[month_num], dim_date[month_short] ), [Net Revenue bn] )"]),
    ("Target Revenue bn", "2. Target (BR2)\\VND bn", "#,0.00", "Target revenue in VND billions.",
     ["DIVIDE ( [Target Revenue], 1000000000 )"]),
    ("Target Revenue v1 bn", "2. Target (BR2)\\VND bn", "#,0.00", "Original v1 target in VND billions.",
     ["DIVIDE ( [Target Revenue v1], 1000000000 )"]),
    ("Actual Revenue bn", "2. Target (BR2)\\VND bn", "#,0.00", "Credited actual revenue in VND billions.",
     ["DIVIDE ( [Actual Revenue], 1000000000 )"]),
    ("Target Change vs v1 bn", "2. Target (BR2)\\VND bn", "+#,0.00;-#,0.00;0.00",
     "Target change vs v1 in VND billions.",
     ["DIVIDE ( [Target Change vs v1], 1000000000 )"]),
]
MONTH_SHORT_TMDL = (  # calculated column added to dim_date.tmdl (before the partition)
    "\t/// Jan..Dec for chart axes (sorted by month_num).\n"
    "\tcolumn month_short = LEFT ( dim_date[month_name], 3 )\n"
    "\t\tdataType: string\n"
    "\t\tlineageTag: {tag}\n"
    "\t\tsummarizeBy: none\n"
    "\t\tsortByColumn: month_num\n\n"
    "\t\tannotation SummarizationSetBy = Automatic\n\n")


def add_month_short(model_dir):
    """Add dim_date[month_short] once; keeps the file's own line endings."""
    p = model_dir / "definition" / "tables" / "dim_date.tmdl"
    raw = p.read_bytes().decode("utf-8")
    if "column month_short" in raw:
        return False
    nl = "\r\n" if "\r\n" in raw else "\n"
    t = raw.replace("\r\n", "\n")
    anchor = "\tpartition dim_date = m\n"
    if anchor not in t:
        sys.exit(f"Cannot find '{anchor.strip()}' in {p}")
    t = t.replace(anchor, MONTH_SHORT_TMDL.format(tag=uuid.uuid4()) + anchor, 1)
    p.write_bytes(t.replace("\n", nl).encode("utf-8"))
    return True
KEEP_TAGS = {  # lineage tags of the measures that already exist (keeps report bindings stable)
    "Net Revenue": "3e8a656b-d675-4267-a5d3-d0cc7f5b4534", "Order Lines": "4965760d-9b64-46b4-8a5f-5c9f7bee780d",
    "Margin Amount": "fcff4ebd-7252-42b5-9e6b-5abc65a38b08", "Margin %": "76555075-8b98-47e1-a682-1bc219050c3c",
    "MoM %": "4100d61f-10f0-46c4-a0aa-74587a3c546c", "MoM Month": "e3e537c4-d223-4498-beea-df9bfe57dace",
    "Target Revenue": "2dfa4b24-4a1e-466a-b3ef-053497f7abc7", "Actual Revenue": "14ec8d78-af0c-4bf6-9be0-c9055b2eb60b",
    "Achievement %": "a4e6bc46-d0ca-4239-9dad-860905ed70dd", "Revenue Gap": "7be3abbc-ce2a-4d68-be40-dabcc37aad7a",
    "Post-resign Revenue": "2768c613-e991-4c99-b56e-9337d15bccdc",
    "Target Revenue v1": "8547a4c0-dc94-431b-b5c3-a42723116dd7",
    "Target Change vs v1": "8bd0d838-6821-482d-830f-24b54797b5b9",
    "v1 Achievement %": "9f93c3d3-cab7-488d-9f24-a96493721516",
    "Achievement Delta pp": "f8fcffb8-4bd1-4cd9-933f-0a963d434b42",
    "New Customers Actual": "c91ed64b-d808-4d34-93e2-50a33df87d73",
    "New Customers Target": "84a6f685-a752-44ff-be0d-739b38f33684", "Fill Rate": "41790dc8-980d-47c3-8af9-8ce9533e34c2",
    "On-time %": "e62eda65-0b01-4377-8e8f-16106ac5b071", "Avg Delay Days": "562d9012-c1e5-4721-a32d-fd6062823560",
    "Cancelled Lines": "2803556f-3d23-4ce2-86e7-fe28cdb9c29f"}


def measure_tmdl():
    out = ["table _Measure", "\tlineageTag: 6d8aaff6-4f48-43c2-9907-9f0741a1b64c", ""]
    for name, folder, fmt, desc, expr in MEASURES:
        out.append(f"\t/// {desc}")
        if len(expr) == 1:
            out.append(f"\tmeasure '{name}' = {expr[0]}")
        else:
            out.append(f"\tmeasure '{name}' =")
            out += [f"\t\t\t{line}" for line in expr]
        if fmt:
            out.append(f"\t\tformatString: {fmt}")
        out.append(f"\t\tdisplayFolder: {folder}")
        if name in KEEP_TAGS:
            out.append(f"\t\tlineageTag: {KEEP_TAGS[name]}")
        out.append("")
    out += ["\tcolumn Column", "\t\tisHidden", "\t\tformatString: 0",
            "\t\tlineageTag: ea265cce-bfd9-4abc-8a88-973f667317e6", "\t\tsummarizeBy: sum",
            "\t\tisNameInferred", "\t\tsourceColumn: [Column]", "",
            "\t\tannotation SummarizationSetBy = Automatic", "",
            "\tpartition _Measure = calculated", "\t\tmode: import", '\t\tsource = ROW("Column", BLANK())', "",
            "\tannotation PBI_Id = e3cec88dfcbe4fcd8236e8eb71d33f29", ""]
    return "\n".join(out)


# ======================================================================== PBIR helpers
def lit(v):
    if isinstance(v, bool):
        s = "true" if v else "false"
    elif isinstance(v, int):
        s = f"{v}L"
    elif isinstance(v, float):
        s = f"{v}D"
    else:
        s = "'" + str(v).replace("'", "''") + "'"
    return {"expr": {"Literal": {"Value": s}}}


def num(v):
    return {"expr": {"Literal": {"Value": f"{v}D"}}}


def color(hex_):
    return {"solid": {"color": lit(hex_)}}


def measure(name):
    return {"Measure": {"Expression": {"SourceRef": {"Entity": M}}, "Property": name}}


def mcolor(name):          # colour from a measure that returns a hex code ("fx" field value)
    return {"solid": {"color": {"expr": measure(name)}}}


def column(table, name):
    return {"Column": {"Expression": {"SourceRef": {"Entity": table}}, "Property": name}}


def proj(field, display=None):
    kind = "Measure" if "Measure" in field else "Column"
    ent, prop = field[kind]["Expression"]["SourceRef"]["Entity"], field[kind]["Property"]
    p = {"field": field, "queryRef": f"{ent}.{prop}", "nativeQueryRef": prop}
    if display:
        p["displayName"] = display
    return p


def obj(**props):
    return [{"properties": {k: (v if isinstance(v, dict) else lit(v)) for k, v in props.items()}}]


def cat_filter(name, table, col, values, negate=False):
    cond = {"In": {"Expressions": [{"Column": {"Expression": {"SourceRef": {"Source": "t"}}, "Property": col}}],
                   "Values": [[lit(v)["expr"]] for v in values]}}
    if negate:
        cond = {"Not": {"Expression": cond}}
    return {"name": name, "field": column(table, col), "type": "Categorical",
            "filter": {"Version": 2, "From": [{"Name": "t", "Entity": table, "Type": 0}],
                       "Where": [{"Condition": cond}]}}


def series_colors(fields, colours):
    return [{"properties": {"fill": color(c)}, "selector": {"metadata": proj(f)["queryRef"]}}
            for f, c in zip(fields, colours)]


# vertical grid (16 px between sections, 24 px page margin)
HEADER_H = 52
FILTER_Y, FILTER_H = 68, 36
KPI_Y, KPI_H = 120, 96
ROW2_Y, ROW2_H = 232, 224
ROW3_Y, ROW3_H = 472, 224                    # ends at 696 = 720 - margin
S, T, D = "mart_sales_monthly", "mart_sales_vs_target", "mart_distributor_performance"
MONTH = column("dim_date", "month_name")          # slicers (synced across pages)
MONTH_AXIS = column("dim_date", "month_short")    # chart axes: Jan..Dec, no rotated labels
MONTH_START = column("dim_date", "month_start")   # sparklines: continuous axis
BN = 1000000000


CARD_STYLE = {"background": obj(show=True, color=color(CARD), transparency=num(0)),
              "border": obj(show=True, color=color(BORDER), radius=num(10)),
              "dropShadow": obj(show=False)}
NOPAD = obj(top=num(0), bottom=num(0), left=num(0), right=num(0))
FLAT = {"background": obj(show=False), "border": obj(show=False), "dropShadow": obj(show=False), "padding": NOPAD}
PAD_CHART = obj(top=num(12), bottom=num(12), left=num(16), right=num(16))
# with a title band the band runs edge to edge, so no top/side padding
PAD_BANDED = obj(top=num(0), bottom=num(10), left=num(0), right=num(0))


class Page:
    def __init__(self, name, display):
        self.name, self.display, self.visuals = name, display, []

    def add(self, vname, x, y, w, h, visual, filters=None, style=None, z=None):
        z = z or (len(self.visuals) + 1) * 1000
        base = dict(CARD_STYLE)
        base.update({"visualHeader": obj(show=False, showFilterRestatementButton=False),
                     "subTitle": obj(show=False), "padding": PAD_CHART})
        base.update(style or {})
        vco = visual.setdefault("visualContainerObjects", {})
        for k, v in base.items():
            vco.setdefault(k, v)
        vc = {"$schema": f"{SCHEMA}/visualContainer/2.4.0/schema.json", "name": vname,
              "position": {"x": round(x, 2), "y": round(y, 2), "z": z, "width": round(w, 2),
                           "height": round(h, 2), "tabOrder": z},
              "visual": visual}
        if filters:
            vc["filterConfig"] = {"filters": filters}
        self.visuals.append(vc)


def title(text):
    """Chart/table title, 11 pt medium, same height on every visual; on a colour band if the palette has one."""
    t = obj(show=True, text=text, fontColor=color(C["title_text"]), fontSize=num(11), bold=False,
            fontFamily=F_MED, alignment="left", titleWrap=False)
    if C["title_band"]:
        t[0]["properties"]["background"] = color(C["title_band"])
        return {"title": t, "padding": PAD_BANDED}
    return {"title": t}


NOTITLE = {"title": obj(show=False)}


def sort_def(field, direction):
    return {"sort": [{"field": field, "direction": direction}], "isDefaultSort": False}


def card(m, size=20, units=None, decimals=2, colour=CHARCOAL, colour_measure=None, font=F_SEMI):
    labels = {"color": mcolor(colour_measure) if colour_measure else color(colour), "fontSize": num(size),
              "labelPrecision": lit(decimals), "bold": lit(False), "fontFamily": lit(font),
              "labelDisplayUnits": num(units or 1)}
    return {"visualType": "card",
            "query": {"queryState": {"Values": {"projections": [proj(measure(m))]}}},
            "objects": {"labels": [{"properties": labels}], "categoryLabels": obj(show=False)},
            "visualContainerObjects": dict(NOTITLE)}


WEIGHT = {False: F_REG, "regular": F_REG, "medium": F_MED, True: F_SEMI, "semibold": F_SEMI}


def textbox(paragraphs):
    """paragraphs: list of (text, size_pt, hex_colour, weight, align); weight False/'medium'/True(semibold).
    text may be a list of (text, size_pt, hex_colour, weight) runs for mixed styles on one line."""
    def run(t, s, c, w):
        return {"value": t, "textStyle": {"fontSize": f"{s}pt", "color": c, "fontFamily": WEIGHT[w]}}
    paras = []
    for t, s, c, w, a in paragraphs:
        runs = [run(*r) for r in t] if isinstance(t, list) else [run(t, s, c, w)]
        paras.append({"textRuns": runs, "horizontalTextAlignment": a})
    return {"visualType": "textbox", "objects": {"general": [{"properties": {"paragraphs": paras}}]},
            "visualContainerObjects": dict(NOTITLE)}


def labels_obj(show=True, precision=None):
    p = {"show": lit(show), "color": color(CHARCOAL), "fontSize": num(9), "fontFamily": lit(F_MED),
         "bold": lit(False), "labelDisplayUnits": num(1)}
    if precision is not None:
        p["labelPrecision"] = lit(precision)
    return [{"properties": p}]


def axes(value_axis=False, grid=False, cat_show=True):
    cat = obj(show=cat_show, labelColor=color(GREY), fontSize=num(9), fontFamily=F_REG, bold=False,
              showAxisTitle=False)
    va = {"show": lit(value_axis), "gridlineShow": lit(grid), "showAxisTitle": lit(False)}
    if value_axis:
        va.update(labelColor=color(LIGHT_GREY), fontSize=num(8), fontFamily=lit(F_REG))
    if grid:
        va.update(gridlineColor=color(GRIDLINE), gridlineStyle=lit("solid"), gridlineThickness=num(1))
    return {"categoryAxis": cat, "valueAxis": [{"properties": va}]}


def chart(vtype, category, values, title_text, sort=None, colours=(PRIMARY,), fill_measure=None,
          labels=True, legend=False, value_axis=False, precision=1, displays=None):
    displays = displays or [None] * len(values)
    v = {"visualType": vtype,
         "query": {"queryState": {"Category": {"projections": [proj(category)]},
                                  "Y": {"projections": [proj(f, d) for f, d in zip(values, displays)]}}},
         "objects": {"labels": labels_obj(labels, precision if labels else None),
                     "legend": obj(show=legend, position="TopRight", labelColor=color(GREY),
                                   fontSize=num(9), fontFamily=F_REG, showTitle=False),
                     **axes(value_axis=value_axis, grid=value_axis)},
         "visualContainerObjects": title(title_text)}
    if fill_measure:
        v["objects"]["dataPoint"] = [{"properties": {"fill": mcolor(fill_measure)},
                                      "selector": {"data": [{"dataViewWildcard": {"matchingOption": 1}}]}}]
    else:
        v["objects"]["dataPoint"] = series_colors(values, colours)
    if sort:
        v["query"]["sortDefinition"] = sort_def(*sort)
    return v


def bar_layout(v):
    """Thinner bars with air between them."""
    v["objects"]["layout"] = obj(barPadding=num(45))
    v["objects"]["categoryAxis"][0]["properties"]["innerPadding"] = num(45)
    return v


def line_styles(values, width=2, dashed=()):
    """Straight lines with small markers; series in `dashed` get a thin dashed line, no markers."""
    out = []
    for f in values:
        ref = proj(f)["queryRef"]
        if ref in dashed:
            props = obj(strokeWidth=1, lineStyle="dashed", showMarker=False)[0]["properties"]
        else:
            props = obj(lineChartType="linear", strokeWidth=width, showMarker=True, markerShape="circle",
                        markerSize=num(4))[0]["properties"]
        out.append({"properties": props, "selector": {"metadata": ref}})
    return out


def sparkline(m, colour=SAGE):
    """Area sparkline on a continuous date axis (month_start), so no scrollbar inside the card."""
    v = chart("areaChart", MONTH_START, [measure(m)], "", sort=(MONTH_START, "Ascending"), colours=(colour,),
              labels=False)
    v["objects"]["categoryAxis"] = obj(show=False, axisType="Scalar")
    v["objects"]["legend"] = obj(show=False)
    v["objects"]["lineStyles"] = obj(strokeWidth=2)
    v["visualContainerObjects"] = dict(NOTITLE)
    return v


HEADER_OBJ = obj(fontColor=color(C["th_text"]), backColor=color(C["th_bg"]), fontSize=num(9), bold=False,
                 fontFamily=F_SEMI, wordWrap=True, outline="BottomOnly", outlineColor=color(BORDER))
VALUES_OBJ = obj(fontSize=num(9), fontFamily=F_REG, fontColorPrimary=color(CHARCOAL), fontColorSecondary=color(CHARCOAL),
                 backColorPrimary=color(CARD), backColorSecondary=color(CARD))
GRID_OBJ = obj(gridVertical=False, gridHorizontal=True, gridHorizontalColor=color(GRIDLINE),
               gridHorizontalWeight=num(1), rowPadding=num(5), outlineColor=color(BORDER))


def table(fields, title_text, sort=None, band_on=None, vtype="tableEx"):
    v = {"visualType": vtype,
         "query": {"queryState": {"Values": {"projections": [proj(f, d) for f, d in fields]}}},
         "objects": {"columnHeaders": HEADER_OBJ, "values": [dict(e) for e in VALUES_OBJ], "grid": GRID_OBJ},
         "visualContainerObjects": title(title_text)}
    if sort:
        v["query"]["sortDefinition"] = sort_def(*sort)
    if band_on:   # A-PBI-02 band colour on one column (text colour, not a heavy fill)
        v["objects"]["values"].append({
            "properties": {"fontColor": mcolor("Achievement Colour")},
            "selector": {"data": [{"dataViewWildcard": {"matchingOption": 1}}], "metadata": f"{M}.{band_on}"}})
    return v


def matrix(rows, values, title_text):
    """rows / values: lists of (field, display name or None)."""
    return {"visualType": "pivotTable",
            "query": {"queryState": {"Rows": {"projections": [proj(f, d) for f, d in rows]},
                                     "Values": {"projections": [proj(f, d) for f, d in values]}},
                      "sortDefinition": sort_def(values[0][0], "Descending")},
            "objects": {"columnHeaders": HEADER_OBJ,
                        "rowHeaders": obj(fontSize=num(9), fontFamily=F_REG, fontColor=color(CHARCOAL),
                                          stepped=True, steppedLayoutIndentation=num(14)),
                        "values": [dict(e) for e in VALUES_OBJ], "grid": GRID_OBJ,
                        "subTotals": obj(rowSubtotals=True, fontFamily=F_SEMI, fontColor=color(CHARCOAL),
                                         backColor=color(C["total_bg"])),
                        "total": obj(fontFamily=F_SEMI, fontColor=color(CHARCOAL), backColor=color(C["total_bg"]))},
            "visualContainerObjects": title(title_text)}


def slicer(field, label, sync=None, single=False):
    """Compact dropdown; its label sits in the chip drawn behind it by slicer_row."""
    v = {"visualType": "slicer",
         "query": {"queryState": {"Values": {"projections": [proj(field, label)]}}},
         "objects": {"data": obj(mode="Dropdown"),
                     "header": obj(show=False),
                     "items": obj(fontColor=color(CHARCOAL), textSize=num(9), fontFamily=F_REG,
                                  background=color(CARD), outline="None")},
         "visualContainerObjects": dict(NOTITLE)}
    if single:
        v["objects"]["selection"] = obj(strictSingleSelect=True)
    if sync:
        v["syncGroup"] = {"groupName": sync, "fieldChanges": True, "filterChanges": True}
    return v


def page_navigator():
    """Built-in page navigator: quiet tabs; current page = solid pill (palette nav_fill[3])."""
    def st(state, **props):
        return {"properties": obj(**props)[0]["properties"], "selector": {"id": state}}
    return {"visualType": "pageNavigator",
            "objects": {
                "shape": obj(tileShape="rectangleRounded", roundEdge=8),
                "fill": [st(s, show=True, fillColor=color(c), transparency=num(0))
                         for s, c in zip(("default", "hover", "press", "selected"), C["nav_fill"])],
                "text": [st("default", show=True, fontColor=color(C["nav_text"][0]), fontSize=num(9.5),
                            fontFamily=F_MED, bold=False),
                         st("hover", fontColor=color(C["nav_text"][1])),
                         st("selected", fontColor=color(C["nav_text"][2]), fontFamily=F_SEMI)],
                "outline": ([st("default", show=True, lineColor=color(C["nav_outline"]), weight=num(1),
                                transparency=num(0)),
                             st("selected", lineColor=color(C["nav_fill"][3]))]
                            if C["nav_outline"] else [st("default", show=False)]),
                "glow": obj(show=False), "shadow": obj(show=False)},
            "visualContainerObjects": dict(NOTITLE)}


def header(page, title_text, question):
    """Compact 52 px header: brand | page title · question ........ tabs."""
    page.add("header_bar", 0, 0, W, HEADER_H, textbox([("", 8, CHARCOAL, False, "left")]),
             style={"background": obj(show=True, color=color(C["header_bg"]), transparency=num(0)),
                    "border": obj(show=False), "padding": NOPAD}, z=0)
    page.add("header_rule", 0, HEADER_H, W, 1, textbox([("", 1, C["header_rule"], False, "left")]),
             style={"background": obj(show=True, color=color(C["header_rule"]), transparency=num(0)),
                    "border": obj(show=False), "padding": NOPAD}, z=500)
    page.add("logo", MARGIN, 14, 96, 24, textbox([("VIETDIST", 13, C["logo"], True, "left")]), style=FLAT)
    page.add("page_title", MARGIN + 104, 14, 620, 24,
             textbox([([(title_text, 12, C["page_title"], True), ("   ·   " + question, 9, C["question"], False)],
                       12, C["page_title"], True, "left")]), style=FLAT)
    nav_w = 4 * 112
    page.add("nav_pages", W - MARGIN - nav_w, 11, nav_w, 30, page_navigator(), style=FLAT, z=40000)


def slicer_row(page, specs, y=None, h=36, cols=None):
    """Filter chips: label left, compact dropdown right; one chip per grid span."""
    y = FILTER_Y if y is None else y
    cols = cols or 12 // len(specs)
    for i, spec in enumerate(specs):
        x, w = gx(i * cols), span(cols)
        label = spec[1]
        lw = 24 + 6.6 * len(label)
        page.add(f"slicerlbl_{i}", x, y, w, h, textbox([(label, 9, C["label"], "medium", "left")]),
                 style={"border": obj(show=True, color=color(BORDER), radius=num(8)),
                        "padding": obj(top=num(9), bottom=num(0), left=num(12), right=num(8))})
        page.add(f"slicer_{i}", x + lw, y + 4, w - lw - 6, h - 8, slicer(*spec), style=FLAT)


def kpi_tile(page, key, x, y, w, h, label, value, spark, *, units=None, decimals=2, arrow=None,
             sub_measure=None, sub_text=None, sub_colour=None, spark_colour=SAGE, filters=None, size=20):
    """KPI card (16 px inset): label top-left, value below, sparkline right, sub-line bottom."""
    page.add(f"{key}_tile", x, y, w, h, textbox([(label, 9, C["label"], "medium", "left")]),
             style={"padding": obj(top=num(12), bottom=num(0), left=num(16), right=num(16))})
    sw = round(0.34 * w)
    vx = x + 16
    if arrow:
        page.add(f"{key}_arrow", vx - 2, y + 34, 18, 30, card(arrow[0], size=10, colour_measure=arrow[1],
                                                               font=F_REG), filters=filters, style=FLAT)
        vx += 16
    page.add(f"{key}_value", vx, y + 30, w - (vx - x) - sw - 20, 38,
             card(value, size=size, units=units, decimals=decimals), filters=filters, style=FLAT)
    page.add(f"{key}_spark", x + w - sw - 16, y + 22, sw, 44, sparkline(spark, spark_colour),
             filters=filters, style=FLAT)
    if sub_measure:
        page.add(f"{key}_sub", x + 12, y + h - 28, w - 24, 20,
                 card(sub_measure, size=8, colour=sub_colour or GREY, font=F_REG), filters=filters, style=FLAT)
    elif sub_text:
        page.add(f"{key}_sub", x + 16, y + h - 28, w - 32, 20,
                 textbox([(sub_text, 8, GREY, False, "left")]), style=FLAT)


def kpi_row(page, tiles, y=None, h=KPI_H):
    y = KPI_Y if y is None else y
    n = len(tiles)
    w = (W - 2 * MARGIN - (n - 1) * GUTTER) / n
    for i, t in enumerate(tiles):
        kw = dict(t)
        if w < 280 and kw.get("units"):          # narrow cards: 1 decimal so "-121.8bn" fits
            kw.setdefault("decimals", 1)
        kpi_tile(page, f"kpi{i}", MARGIN + i * (w + GUTTER), y, w, h, kw.pop("label"), kw.pop("value"),
                 kw.pop("spark"), size=20 if w >= 280 else 18, **kw)


# ======================================================================== pages
def page_sales():
    p = Page(*PAGES[0])
    header(p, "Sales performance", "How much do we sell, where, and is it growing?")
    slicer_row(p, [(MONTH, "Month", "month"), (column(S, "region_en"), "Region"),
                   (column(S, "channel"), "Channel"), (column(S, "category_en"), "Category")])
    kpi_row(p, [
        dict(label="Net revenue (VND)", value="Net Revenue", spark="Net Revenue", units=BN,
             arrow=("MoM Arrow", "MoM Colour"), sub_measure="Net Revenue Sub"),
        dict(label="Margin %", value="Margin %", spark="Margin %", sub_measure="Margin Sub"),
        dict(label="MoM %", value="MoM %", spark="MoM %",
             arrow=("MoM Arrow", "MoM Colour"), sub_measure="MoM Label"),
        dict(label="Order lines", value="Order Lines", spark="Order Lines", decimals=0,
             sub_measure="Order Lines Sub")])
    # row 2: trend (8 cols) + region (4); row 3: channel (4) + product matrix (8)
    nr, avg = measure("Net Revenue bn"), measure("Avg Monthly Net Revenue bn")
    line = chart("lineChart", MONTH_AXIS, [nr, avg], "Net revenue by month (VND bn)",
                 sort=(MONTH_AXIS, "Ascending"), colours=(PRIMARY, GOLD), legend=True,
                 displays=["Net revenue", "Monthly average"])
    avg_ref = proj(avg)["queryRef"]
    line["objects"]["labels"].append({"properties": {"showSeries": lit(False)}, "selector": {"metadata": avg_ref}})
    line["objects"]["lineStyles"] = line_styles([nr, avg], dashed=(avg_ref,))
    p.add("line_month", gx(0), ROW2_Y, span(8), ROW2_H, line)
    p.add("bar_region", gx(8), ROW2_Y, span(4), ROW2_H,
          bar_layout(chart("clusteredBarChart", column(S, "region_en"), [nr], "Net revenue by region (VND bn)",
                           sort=(nr, "Descending"), fill_measure="Sales Bar Colour",
                           displays=["Net revenue (VND bn)"])))
    p.add("bar_channel", gx(0), ROW3_Y, span(4), ROW3_H,
          bar_layout(chart("clusteredBarChart", column(S, "channel"), [nr], "Net revenue by channel (VND bn)",
                           sort=(nr, "Descending"), fill_measure="Sales Bar Colour",
                           displays=["Net revenue (VND bn)"])))
    p.add("matrix_product", gx(4), ROW3_Y, span(8), ROW3_H,
          matrix([(column(S, "category_en"), "Category / product"), (column(S, "product_name"), None)],
                 [(nr, "Net revenue (bn)"), (measure("Margin Amount bn"), "Margin (bn)"),
                  (measure("Margin %"), "Margin %"), (measure("MoM %"), "MoM % (last month)"),
                  (measure("Order Lines"), "Order lines")],
                 "Category and product performance (VND bn) · expand + for products"))
    return p


def page_target():
    p = Page(*PAGES[1])
    header(p, "Sales vs target", "Did each rep hit the target after the H2 re-plan?")
    not_sup = lambda n: [cat_filter(n, T, "position", ["Sales Supervisor"], negate=True)]
    slicer_row(p, [(column(T, "plan_scenario"), "Scenario", None, True),
                   (MONTH, "Month", "month"), (column(T, "region_en"), "Region")], cols=4)
    ach = ("Achievement Arrow", "Achievement Colour")
    kpi_row(p, [
        dict(label="Target revenue (VND)", value="Target Revenue", spark="Target Revenue", units=BN,
             sub_measure="Target Sub"),
        dict(label="Actual revenue (VND)", value="Actual Revenue", spark="Actual Revenue", units=BN, arrow=ach,
             sub_measure="Actual Sub"),
        dict(label="Achievement %", value="Achievement %", spark="Achievement %", arrow=ach,
             sub_measure="Achievement Sub"),
        dict(label="Revenue gap (VND)", value="Revenue Gap", spark="Revenue Gap", units=BN, arrow=ach,
             sub_measure="Gap Sub"),
        dict(label="Post-resign revenue (not credited)", value="Post-resign Revenue", spark="Post-resign Revenue",
             units=BN, sub_measure="Post-resign Sub")])
    # achievement bars keep the A-PBI-02 band logic (green >= 100 %, gold 70-100 %, red < 70 %)
    p.add("bar_region", gx(0), ROW2_Y, span(3), ROW2_H,
          bar_layout(chart("clusteredBarChart", column(T, "region_en"), [measure("Achievement %")],
                           "Achievement % by region", sort=(measure("Achievement %"), "Descending"),
                           fill_measure="Achievement Colour", precision=None)), filters=not_sup("f_region"))
    p.add("bar_team", gx(3), ROW2_Y, span(3), ROW2_H,
          bar_layout(chart("clusteredBarChart", column(T, "team"), [measure("Achievement %")],
                           "Achievement % by team", sort=(measure("Achievement %"), "Descending"),
                           fill_measure="Achievement Colour", precision=None)), filters=not_sup("f_team"))
    p.add("col_replan", gx(6), ROW2_Y, span(6), ROW2_H,
          chart("clusteredColumnChart", MONTH_AXIS, [measure("Target Revenue v1 bn"), measure("Target Revenue bn")],
                "Monthly target: original v1 vs selected scenario (VND bn)",
                sort=(MONTH_AXIS, "Ascending"), colours=(C["v1"], PRIMARY), labels=False, legend=True,
                value_axis=True, displays=["Original plan v1", "Selected scenario"]))
    rep_fields = [(column(T, "full_name"), "Rep"), (column(T, "region_en"), "Region"), (column(T, "team"), "Team"),
                  (measure("Target Revenue bn"), "Target (bn)"), (measure("Actual Revenue bn"), "Actual (bn)"),
                  (measure("Achievement %"), "Achievement %"), (measure("v1 Achievement %"), "v1 achievement %"),
                  (measure("Achievement Delta pp"), "Delta pp"),
                  (measure("Target Change vs v1 bn"), "Target change (bn)")]
    p.add("table_reps", gx(0), ROW3_Y, span(8), ROW3_H,
          table(rep_fields, "Rep achievement, worst first (VND bn) · green ≥100% · gold 70–100% · red <70%",
                sort=(measure("Achievement %"), "Ascending"), band_on="Achievement %"),
          filters=not_sup("f_reps") + [cat_filter("f_unknown", T, "employee_id", ["UNKNOWN"], negate=True)])
    rx, rw = gx(8), span(4)
    cw = (rw - GUTTER) / 2
    for i, (m, lab) in enumerate([("New Customers Actual", "New customers: actual"),
                                  ("New Customers Target", "New customers: target")]):
        x = rx + i * (cw + GUTTER)
        p.add(f"newcust_{i}_tile", x, ROW3_Y, cw, 64, textbox([(lab, 9, C["label"], "medium", "left")]),
              style={"padding": obj(top=num(10), bottom=num(0), left=num(14), right=num(8))})
        p.add(f"newcust_{i}_value", x + 12, ROW3_Y + 28, cw - 24, 30, card(m, size=16, decimals=0), style=FLAT)
    p.add("note_dq21", rx, ROW3_Y + 68, rw, 18,
          textbox([("Customer target not reachable with 2,000 customers (DQ21) · UNKNOWN = new customer, no order",
                    7.5, GREY, False, "left")]), style=FLAT)
    p.add("table_supervisors", rx, ROW3_Y + 90, rw, ROW3_H - 90,
          table([(column(T, "full_name"), "Supervisor"), (column(T, "region_en"), "Region"),
                 (measure("Target Revenue bn"), "Target (bn)"), (measure("Actual Revenue bn"), "Actual (bn)")],
                "Supervisors (DQ22): target but no customers",
                sort=(measure("Target Revenue bn"), "Descending")),
          filters=[cat_filter("f_sup", T, "position", ["Sales Supervisor"])])
    return p


def page_distributor():
    p = Page(*PAGES[2])
    header(p, "Distributor service", "Which distributors deliver in full and on time?")
    active = lambda n: [cat_filter(n, D, "is_inactive", [False])]
    slicer_row(p, [(MONTH, "Month", "month"), (column(D, "region_en"), "Region"), (column(D, "tier_en"), "Tier")],
               cols=4)
    kpi_row(p, [
        dict(label="Fill rate", value="Fill Rate", spark="Fill Rate", filters=active("f_k0"),
             sub_text="Delivered ÷ ordered qty, non-cancelled lines"),
        dict(label="On-time %", value="On-time %", spark="On-time %", filters=active("f_k1"),
             sub_measure="On-time Sub"),
        dict(label="Avg delay (days)", value="Avg Delay Days", spark="Avg Delay Days", filters=active("f_k2"),
             sub_text="Signed: negative = early"),
        dict(label="Cancelled lines", value="Cancelled Lines", spark="Cancelled Lines", decimals=0,
             filters=active("f_k3"), sub_text="Kept out of every service rate (A-DQ20)")])
    svc = [measure("Fill Rate"), measure("On-time %")]
    line = chart("lineChart", MONTH_AXIS, svc, "Fill rate and on-time % by month",
                 sort=(MONTH_AXIS, "Ascending"), colours=(PRIMARY, GOLD), labels=False, legend=True,
                 value_axis=True)
    line["objects"]["lineStyles"] = line_styles(svc)
    p.add("line_service", gx(0), ROW2_Y, span(8), ROW2_H, line, filters=active("f_line"))
    sc_obj = {"dataPoint": obj(fill=color(PRIMARY)), "markers": obj(markerSize=num(5)),
              **axes(value_axis=True, grid=True)}
    for ax in ("categoryAxis", "valueAxis"):
        sc_obj[ax][0]["properties"].update(showAxisTitle=lit(True), titleColor=color(GREY),
                                           titleFontSize=num(8), titleFontFamily=lit(F_REG))
    p.add("scatter", gx(8), ROW2_Y, span(4), ROW2_H,
          {"visualType": "scatterChart",
           "query": {"queryState": {"Category": {"projections": [proj(column(D, "distributor_name"))]},
                                    "X": {"projections": [proj(measure("Fill Rate"))]},
                                    "Y": {"projections": [proj(measure("On-time %"))]},
                                    "Tooltips": {"projections": [proj(column(D, "tier_en")),
                                                                 proj(column(D, "region_en")),
                                                                 proj(measure("Avg Delay Days")),
                                                                 proj(measure("Cancelled Lines"))]}}},
           "objects": sc_obj,
           "visualContainerObjects": title("Fill rate vs on-time %, one dot per distributor")},
          filters=active("f_scatter"))
    p.add("table_dist", gx(0), ROW3_Y, span(8), ROW3_H,
          table([(column(D, "distributor_name"), "Distributor"), (column(D, "tier_en"), "Tier"),
                 (column(D, "region_en"), "Region"), (measure("On-time %"), "On-time %"),
                 (measure("Fill Rate"), "Fill rate"), (measure("Avg Delay Days"), "Avg delay (days)"),
                 (measure("Cancelled Lines"), "Cancelled lines")],
                "Distributor service, worst on-time first",
                sort=(measure("On-time %"), "Ascending")), filters=active("f_table"))
    p.add("table_inactive", gx(8), ROW3_Y, span(4), ROW3_H,
          table([(column(D, "distributor_id"), "ID"), (column(D, "distributor_name"), "Distributor"),
                 (column(D, "tier_en"), "Tier"), (column(D, "region_en"), "Region")],
                "Inactive distributors: no orders in 2024"),
          filters=[cat_filter("f_inactive", D, "is_inactive", [True])])
    return p


INSIGHTS = [
    (C["insight"][0], "56.5 %", "of the revenue target was achieved",
     "Credited actual 158.2 bn VND vs latest target 280.0 bn. The H2 re-plan moved resigned reps' targets "
     "to other reps, so the total target did not change.",
     "Re-base 2025 targets on each rep's customer base and sales trend, not a flat split."),
    (C["insight"][1], "11 vs 37", "customers per rep: South vs Central",
     "South reps carry 77 % of Central's target with a third of the customers: South reaches 41.3 %, "
     "Central 122.5 % (supervisors excluded).",
     "Rebalance customer portfolios or set regional targets from customers per rep."),
    (C["insight"][2], "24.2 bn", "of target sits on 9 supervisors",
     "Supervisors get rep-sized targets but no mapped customers (DQ22); they sold 0.54 bn (2.2 %).",
     "Remove supervisor targets from rep quotas, or map customers to them."),
    (C["insight"][3], "59.6 %", "of revenue comes from the top 10 % of customers",
     "One customer (CUS00573) is 76 % of rep EMP1041's sales (DQ23).",
     "Run a key-account plan and track concentration risk per rep."),
    (C["insight"][4], "40.6 %", "of distributor lines arrive on time",
     "Fill rate is steady at 84.8 %, but deliveries are late: average delay 0.97 days, 1,740 lines cancelled.",
     "Agree a delivery-date SLA with distributors and review the worst on-time list monthly."),
    (C["insight"][5], "34.7 %", "margin on 159.0 bn VND net revenue",
     "December grew 36.1 % month over month; July fell 22.6 %, the month of the H2 re-plan and the transfers.",
     "Investigate the July dip before planning H2 2025 promotions."),
]


def page_insights():
    p = Page(*PAGES[3])
    header(p, "Insights & recommendations", "What should management do next? (full year 2024)")
    top = HEADER_H + GUTTER
    w, h = span(6), (H - MARGIN - top - 2 * GUTTER) / 3
    for i, (c, big, head, body, rec) in enumerate(INSIGHTS):
        col, row = i % 2, i // 2
        x, y = gx(col * 6), top + row * (h + GUTTER)
        p.add(f"insight_{i}", x, y, w, h, textbox([
            (big, 20, c, True, "left"), (head, 11, CHARCOAL, "medium", "left"), ("", 4, CHARCOAL, False, "left"),
            (body, 9.5, GREY, False, "left"), ("", 4, CHARCOAL, False, "left"),
            ("→ " + rec, 9.5, PRIMARY, "medium", "left")]),
              style={"padding": obj(top=num(14), bottom=num(12), left=num(22), right=num(18))})
        p.add(f"insight_{i}_bar", x, y + 14, 4, h - 28, textbox([("", 4, c, False, "left")]),
              style={"background": obj(show=True, color=color(c), transparency=num(0)),
                     "border": obj(show=True, color=color(c), radius=num(2)), "padding": NOPAD})
    return p


# ======================================================================== theme + write
THEME = {"name": f"VietDist {STYLE.title()}",
         "dataColors": C["data"],
         "background": CARD, "foreground": CHARCOAL, "tableAccent": SAGE,
         "good": GOOD, "neutral": WATCH, "bad": BAD,
         "maximum": SHADES[0], "center": SHADES[2], "minimum": SHADES[4],
         "textClasses": {"callout": {"fontFace": "Segoe UI Semibold", "color": CHARCOAL, "fontSize": 20},
                         "title": {"fontFace": "Segoe UI Semibold", "color": CHARCOAL, "fontSize": 11},
                         "header": {"fontFace": "Segoe UI Semibold", "color": CHARCOAL, "fontSize": 9},
                         "label": {"fontFace": "Segoe UI", "color": CHARCOAL, "fontSize": 9}},
         "visualStyles": {"*": {"*": {
             "title": [{"fontColor": {"solid": {"color": C["title_text"]}}, "bold": False, "fontSize": 11}
                       | ({"background": {"solid": {"color": C["title_band"]}}} if C["title_band"] else {})],
             "border": [{"show": True, "color": {"solid": {"color": BORDER}}, "radius": 10}],
             "dropShadow": [{"show": False}]}}}}


def write_theme(report_dir):
    res = report_dir / "StaticResources" / "RegisteredResources"
    res.mkdir(parents=True, exist_ok=True)
    (res / THEME_FILE).write_text(json.dumps(THEME, indent=2), encoding="utf-8")
    for old in OLD_THEMES:
        (res / old).unlink(missing_ok=True)
    rpath = report_dir / "definition" / "report.json"
    rep = json.loads(rpath.read_text(encoding="utf-8"))
    base = rep["themeCollection"]["baseTheme"]
    rep["themeCollection"]["customTheme"] = {"name": THEME_FILE, "type": "RegisteredResources",
                                             "reportVersionAtImport": base["reportVersionAtImport"]}
    pkgs = [pk for pk in rep.get("resourcePackages", []) if pk["name"] != "RegisteredResources"]
    pkgs.append({"name": "RegisteredResources", "type": "RegisteredResources",
                 "items": [{"name": THEME_FILE, "path": THEME_FILE, "type": "CustomTheme"}]})
    rep["resourcePackages"] = pkgs
    rpath.write_text(json.dumps(rep, indent=2), encoding="utf-8")


def write_page(pages_dir, page):
    pdir = pages_dir / page.name
    (pdir / "visuals").mkdir(parents=True)
    pj = {"$schema": f"{SCHEMA}/page/2.1.0/schema.json", "name": page.name, "displayName": page.display,
          "displayOption": "FitToPage", "height": H, "width": W,
          "objects": {"background": obj(color=color(CANVAS), transparency=num(0)),
                      "outspace": obj(color=color(CANVAS), transparency=num(0))}}
    (pdir / "page.json").write_text(json.dumps(pj, indent=2, ensure_ascii=False), encoding="utf-8")
    for v in page.visuals:
        (pdir / "visuals" / v["name"]).mkdir()
        (pdir / "visuals" / v["name"] / "visual.json").write_text(
            json.dumps(v, indent=2, ensure_ascii=False), encoding="utf-8")


OVERWRITE_FLAG = "--i-know-this-overwrites-the-report"


def main(report_dir):
    if OVERWRITE_FLAG not in sys.argv:
        print("Refusing to run: this one-off scaffold would overwrite every report page and the measures\n"
              "file in power_bi/. Since v0.4.3 the PBIP edited in Power BI Desktop is the source of truth.\n"
              f"Pass {OVERWRITE_FLAG} only if you really mean to replace it.")
        sys.exit(1)
    report_dir = Path(report_dir)
    pages_dir = report_dir / "definition" / "pages"
    model_dir = report_dir.with_name(report_dir.name.replace(".Report", ".SemanticModel"))
    tmdl = model_dir / "definition" / "tables" / f"{M}.tmdl"
    if not pages_dir.is_dir() or not tmdl.is_file():
        sys.exit(f"Not found: {pages_dir} or {tmdl}")
    tmdl.write_text(measure_tmdl(), encoding="utf-8")
    if add_month_short(model_dir):
        print("Added dim_date[month_short]: open the .pbip and click Refresh once")
    write_theme(report_dir)
    for old in pages_dir.iterdir():
        if old.is_dir():
            shutil.rmtree(old)
    pages = [page_sales(), page_target(), page_distributor(), page_insights()]
    for pg in pages:
        write_page(pages_dir, pg)
    meta = {"$schema": f"{SCHEMA}/pagesMetadata/1.1.0/schema.json",
            "pageOrder": [pg.name for pg in pages], "activePageName": pages[0].name}
    (pages_dir / "pages.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(f"Measures: {len(MEASURES)} -> {tmdl}")
    print(f"Theme: {THEME_FILE}; pages: {len(pages)}; visuals: {sum(len(pg.visuals) for pg in pages)}")


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if a != OVERWRITE_FLAG]
    main(args[0] if args else "power_bi/vietdist dashboard.Report")