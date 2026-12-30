"""Build customer_health.twbx, the Tableau workbook, from the files in data/processed/tableau.
Author: Peter Thompson. Usage: python dashboard/build_workbook.py <project folder> [output file] [first page, 0 to 4]
Needs pandas and tableauhyperapi."""
import datetime, sys, uuid, zipfile, tempfile
from pathlib import Path
from xml.sax.saxutils import escape, quoteattr
import xml.etree.ElementTree as ET
import pandas as pd

ROOT = Path(sys.argv[1]); OUT = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "dashboard" / "customer_health.twbx"
FIRST = int(sys.argv[3]) if len(sys.argv) > 3 else 0
DATA = ROOT / "data" / "processed" / "tableau"; W, H = 1200, 1000
BLUE, ORANGE, RED, TOTAL, INK, MUTED, GREY = "#257de0", "#f47230", "#ec4647", "#6b7280", "#191919", "#595959", "#cfd3d8"
APP = "https://pct1992-revenue-plan-builder.share.connect.posit.cloud/"
uid = lambda name: "{" + str(uuid.uuid5(uuid.NAMESPACE_URL, "customer-health/" + name)).upper() + "}"
A = lambda v: quoteattr(str(v)); NL = "\u00c6&#10;"
MONEY, THOUSANDS, WHOLE, PCT = '*"£"#,##0;-"£"#,##0', '*"£"#,##0,"K";-"£"#,##0,"K"', "*#,##0", "p0%"

# ---------- parameters ----------
def listed(caption, n, kind, value, members, fmt=None):
    q = (lambda v: f'"{v}"') if kind == "string" else str
    return (f"<column caption={A(caption)} datatype='{kind}'{' default-format=' + A(fmt) if fmt else ''} name='[Parameter {n}]' param-domain-type='list' role='measure' type='{'nominal' if kind == 'string' else 'quantitative'}' value={A(q(value))}>"
            f"<calculation class='tableau' formula={A(q(value))} /><members>" + "".join(f"<member value={A(q(m))} />" for m in members) + "</members></column>")
PARAMS = (listed("Spent at Least", 1, "integer", 2000, [1000, 2000, 5000, 10000], MONEY)
          + listed("Points Lost at Least", 2, "integer", 10, [5, 10, 15, 20, 30])
          + listed("Show", 3, "string", "Revenue Kept", ["Revenue Kept", "Customers Ordering"]))
P = lambda n: f"[Parameters].[Parameter {n}]"

# ---------- data sources: fields as (name, kind, role, format), then calculated fields ----------
on_list = f"[Past Spending] >= {P(1)} AND [Points Lost] >= {P(2)}"
step_sum = lambda *names: "SUM(IF " + " OR ".join(f"[Step] = '{n}'" for n in names) + " THEN [{}] END)"
dim = lambda name, kind="string", fmt=None: (name, kind, "dimension", fmt)
mea = lambda name, kind="real", fmt=None: (name, kind, "measure", fmt)
SOURCES = {
 "cohorts": dict(fields=[dim("First Seen"), dim("Months Since", "integer"), dim("Customers", "integer", WHOLE), mea("Customers Ordering", "integer", WHOLE), mea("Revenue", fmt=MONEY), mea("First-Month Revenue", fmt=MONEY)],
    calcs=[("Share", "Share", f"IF {P(3)} = 'Revenue Kept' THEN SUM([Revenue]) / SUM([First-Month Revenue]) ELSE SUM([Customers Ordering]) / SUM([Customers]) END", "real", PCT),
           ("Later", "After the First Month", "[Months Since] > 0", "boolean", None)]),
 "bridge": dict(fields=[dim("Country"), dim("Size Group"), dim("Step Order", "integer"), dim("Step"), mea("Customers", "integer", WHOLE), mea("Starts At", fmt=MONEY), mea("Amount", fmt=THOUSANDS), mea("Known Revenue, Year Before", fmt=MONEY)],
    calcs=[("Kind", "Effect", "IF MIN([Step]) = 'Year Before' OR MIN([Step]) = 'Last Year' THEN 'Total' ELSEIF SUM([Amount]) >= 0 THEN 'Adds' ELSE 'Removes' END", "string", None),
           ("People", "Customers", "IF MIN([Step Order]) = 1 OR MIN([Step Order]) >= 6 OR SUM([Customers]) = 0 THEN ' ' ELSEIF SUM([Customers]) >= 1000 THEN STR(INT(SUM([Customers]) / 1000)) + ',' + RIGHT('000' + STR(SUM([Customers]) % 1000), 3) ELSE STR(SUM([Customers])) END", "string", None),
           ("Again", "Customers Who Ordered Again", f"{step_sum('Spent Less', 'Spent More').format('Customers')} / {step_sum('Lost Customers', 'Spent Less', 'Spent More').format('Customers')}", "real", "p0.0%"),
           ("Kept", "Revenue Kept", f"1 + {step_sum('Lost Customers', 'Spent Less', 'Spent More').format('Amount')} / SUM([Known Revenue, Year Before])", "real", "p0.0%"),
           ("Before", "Year Before", step_sum("Year Before").format("Amount"), "real", MONEY), ("After", "Last Year", step_sum("Last Year").format("Amount"), "real", MONEY),
           ("Change", "Change", f"{step_sum('Last Year').format('Amount')} - {step_sum('Year Before').format('Amount')}", "real", '*+"£"#,##0;-"£"#,##0'),
           ("Growth", "Change From the Year Before", f"{step_sum('Last Year').format('Amount')} / {step_sum('Year Before').format('Amount')} - 1", "real", "*+0.0%;-0.0%"),
           ("Gone", "Customers Lost", step_sum("Lost Customers").format("Customers"), "integer", WHOLE)]),
 "concentration_groups": dict(fields=[dim("Year"), dim("Group"), mea("Customers", "integer", WHOLE), mea("Revenue", "integer", MONEY), mea("Share of Customer Revenue", fmt="p0.0%"), mea("Share of All Revenue", fmt="p0.0%")], calcs=[]),
 "largest_customers": dict(fields=[dim("Rank", "integer"), dim("Customer"), dim("Country"), mea("Last Year", fmt=MONEY), mea("Year Before", fmt=MONEY), mea("Share of Customer Revenue", fmt="p0.0%")], calcs=[]),
 "contact": dict(fields=[dim("Customer"), dim("Country"), dim("Size Group"), dim("Last Order", "date", "*mmm yyyy"), mea("Orders", "integer", WHOLE), dim("Past Spending", "real", MONEY), dim("Chance Six Months Ago", "real", PCT), dim("Chance Now", "real", PCT), mea("Points Lost", fmt="*0.0")],
    calcs=[("Flag", "On the List", on_list, "boolean", None), ("Group", "Contact List", f"IF {on_list} THEN 'Listed' ELSE 'Not Listed' END", "string-row", None),
           ("Risk", "At Risk", "SUM([Past Spending] * [Points Lost] / 100)", "real", MONEY), ("Count", "Customers on the List", "COUNT([Customer])", "integer", WHOLE),
           *[(n, cap, f"IF [{f}] < 0.01 THEN 'Under 1%' ELSE STR(INT(100 * [{f}] + 0.500001)) + '%' END", "string-row", None) for n, cap, f in [("Was", "June Chance", "Chance Six Months Ago"), ("Is", "Dec Chance", "Chance Now")]],
           ("Spent", "Their Past Spending", "SUM([Past Spending])", "real", MONEY), ("Then", "Average Chance Six Months Ago", "AVG([Chance Six Months Ago])", "real", PCT), ("Today", "Average Chance Now", "AVG([Chance Now])", "real", PCT)])}
AGGREGATE_TEXT = {"Kind"}
def column(name, kind, role, fmt):
    f = f" default-format={A(fmt)}" if fmt else ""
    if role == "dimension":
        return f"<column datatype='{kind}'{f} name={A('[' + name + ']')} role='dimension' type='{'nominal' if kind == 'string' else 'ordinal'}' />"
    return f"<column aggregation='Sum' datatype='{kind}'{f} name={A('[' + name + ']')} role='measure' type='quantitative' />"
def calc(name, caption, formula, kind, fmt):
    f = f" default-format={A(fmt)}" if fmt else ""; row_text = kind == "string-row"
    role = "role='dimension' type='nominal'" if kind == "boolean" or row_text else "role='measure' type='nominal'" if kind == "string" else "role='measure' type='quantitative'"
    return f"<column caption={A(caption)} datatype='{'string' if row_text else kind}'{f} name='[c_{name}]' {role}><calculation class='tableau' formula={A(formula)} /></column>"
def columns(s):
    return "".join(column(*f) for f in SOURCES[s]["fields"]) + "".join(calc(*c) for c in SOURCES[s]["calcs"])
def instance(code):
    d, name, k = code.split(":")
    return f"<column-instance column={A('[' + name + ']')} derivation='{dict(none='None', sum='Sum', avg='Avg', usr='User')[d]}' name={A('[' + code + ']')} pivot='key' type='{dict(nk='nominal', ok='ordinal', qk='quantitative')[k]}' />"
COLORS = {"bridge": [("usr:c_Kind:nk", [("Total", TOTAL), ("Adds", BLUE), ("Removes", RED)])],
          "concentration_groups": [("none:Year:nk", [("Last Year", BLUE), ("Year Before", "#9aa0a6")])],
          "contact": [("none:c_Group:nk", [("Listed", ORANGE), ("Not Listed", GREY)])]}
def datasource(s):
    cols = "".join(f"<column datatype='{k}' name={A(n)} ordinal='{i}' />" for i, (n, k, *_) in enumerate(SOURCES[s]["fields"]))
    maps = "".join(f"<encoding attr='color' field='[{f}]' type='palette'>" + "".join(f"<map to='{c}'><bucket>{escape(chr(34) + b + chr(34))}</bucket></map>" for b, c in m) + "</encoding>" for f, m in COLORS.get(s, []))
    return (f"<datasource caption='{s}' inline='true' name='federated.{s}' version='18.1'><connection class='federated'><named-connections><named-connection caption='{s}' name='textscan.{s}'>"
            f"<connection class='textscan' directory='Data' filename='{s}.csv' password='' server='' /></named-connection></named-connections>"
            f"<relation connection='textscan.{s}' name='{s}.csv' table='[{s}#csv]' type='table'><columns character-set='UTF-8' header='yes' locale='en_US' separator=','>{cols}</columns></relation></connection>"
            f"<aliases enabled='yes' />{columns(s)}{''.join(instance(c) for c, _ in COLORS.get(s, []))}"
            f"<extract count='-1' enabled='true' units='records'><connection access_mode='readonly' authentication='auth-none' author-locale='en_US' class='hyper' dbname='Data/Extracts/{s}.hyper' default-settings='hyper' "
            f"schema='Extract' sslmode='' tablename='Extract' update-time='12/29/2026 11:30:00 PM' username='tableau_internal_user'><relation name='Extract' table='[Extract].[Extract]' type='table' /></connection></extract>"
            f"<layout dim-ordering='alphabetic' dim-percentage='0.5' measure-percentage='0.4' measure-ordering='alphabetic' show-structure='true' /><style><style-rule element='mark'>{maps}</style-rule></style></datasource>")

# ---------- worksheets ----------
def run(text, size=10, color="#333333", bold=False):
    return f"<run{' bold=' + chr(39) + 'true' + chr(39) if bold else ''} fontcolor='{color}' fontsize='{size}'>{text}</run>"
ref = lambda s, code: f"[federated.{s}].[{code}]"
value = lambda s, code: f"<![CDATA[<{ref(s, code)}>]]>"
def tooltip(s, first, rows):
    body = run(value(s, first), 10, INK, True) if first else ""
    for i, (name, code) in enumerate(rows):
        body += run((NL if body else "") + escape(name) + ": ", 9, MUTED) + run(value(s, code), 9, INK, True)
    return f"<customized-tooltip show-buttons='false'><formatted-text>{body}</formatted-text></customized-tooltip>"
def sheet(name, s, title, subtitle, codes, rows, cols, mark, encodings="", label="", tip="", style="", true=None, shared=(), sorts="", labels=False, size=None, fill=None):
    head = run(escape(title), 12, INK, True) + (run(NL + escape(subtitle), 9, MUTED) if subtitle else "")
    flt, sl = "", ""
    if true:
        flt = f"<filter class='categorical' column='{ref(s, f'none:{true}:nk')}'><groupfilter function='member' level='[none:{true}:nk]' member='true' user:ui-domain='database' user:ui-enumeration='inclusive' user:ui-marker='enumerate' /></filter>"
        sl = f"<column>{ref(s, f'none:{true}:nk')}</column>"
    for code, group in shared:
        flt += f"<filter class='categorical' column='{ref(s, code)}' filter-group='{group}'><groupfilter function='level-members' level='[{code}]' user:ui-enumeration='all' user:ui-marker='enumerate' /></filter>"
        sl += f"<column>{ref(s, code)}</column>"
    used = list(dict.fromkeys(list(codes) + ([f"none:{true}:nk"] if true else []) + [c for c, _ in shared]))
    return name, (f"<worksheet name={A(name)}><layout-options><title><formatted-text>{head}</formatted-text></title></layout-options><table><view><datasources><datasource caption='{s}' name='federated.{s}' /><datasource name='Parameters' /></datasources>"
            f"<datasource-dependencies datasource='Parameters'>{PARAMS}</datasource-dependencies><datasource-dependencies datasource='federated.{s}'>{columns(s)}{''.join(map(instance, used))}</datasource-dependencies>"
            f"{flt}{sorts}{f'<slices>{sl}</slices>' if sl else ''}<aggregation value='true' /></view><style>{style}</style><panes><pane><view><breakdown value='auto' /></view><mark class='{mark}' />"
            f"<encodings>{encodings}</encodings>{tip}{label}<style><style-rule element='mark'><format attr='mark-labels-show' value='{'true' if label or labels else 'false'}' /><format attr='mark-labels-cull' value='false' />{f"<format attr='size' value='{size}' />" if size else ''}{f"<format attr='mark-color' value='{fill}' />" if fill else ''}</style-rule></style></pane></panes>"
            f"<rows>{rows}</rows><cols>{cols}</cols></table><simple-id uuid='{uid('ws/' + name)}' /></worksheet>")
def tile(name, s, title, subtitle, code, **more):
    lab = f"<customized-label><formatted-text>{run(value(s, code), 20, BLUE, True)}</formatted-text></customized-label>"
    return sheet(name, s, title, subtitle, [code], "", "", "Text", f"<text column='{ref(s, code)}' />", lab, tooltip(s, None, [(title, code)]),
                 "<style-rule element='cell'><format attr='text-align' value='left' /><format attr='vertical-align' value='top' /></style-rule>", **more)
axis = lambda field, scope, text: f"<format attr='title' class='0' field='{field}' scope='{scope}' value={A(text)} />"
no_axis = lambda field: f"<format attr='display' class='0' field='{field}' scope='cols' value='false' />"
axes = lambda *parts: "<style-rule element='axis'>" + "".join(parts) + "</style-rule>"
manual = lambda field, vals: f"<manual-sort column='{field}' direction='ASC'><dictionary>" + "".join(f"<bucket>{escape(chr(34) + v + chr(34))}</bucket>" for v in vals) + "</dictionary></manual-sort>"
by = lambda field, using, way="DESC": f"<computed-sort column='{field}' direction='{way}' using='{using}' />"
enc = lambda s, **k: "".join(f"<{n} column='{ref(s, c)}' />" for n, cs in k.items() for c in (cs if isinstance(cs, (list, tuple)) else [cs]))
nest = lambda parts: parts[0] if len(parts) == 1 else f"({parts[0]} / {nest(parts[1:])})"
width = lambda s, code, w: f"<format attr='width' field='{ref(s, code)}' value='{w}' />"
MONTHS = [d.strftime("%b %Y") for d in pd.date_range("2009-12-01", "2011-11-01", freq="MS")]
STEPS = ["Year Before", "Lost Customers", "Spent Less", "Spent More", "New Customers", "Other Changes", "Last Year"]
GROUPS = ["Largest Customer", "Top 10 Customers", "Top 1% of Customers", "Top 10% of Customers"]
c, b, g, l, k = "cohorts", "bridge", "concentration_groups", "largest_customers", "contact"
COLS = ["none:Customer:nk", "none:Country:nk", "none:Last Order:ok", "none:Past Spending:ok", "none:c_Was:nk", "none:c_Is:nk", "usr:c_Risk:ok"]
# Menu groups start at 12: Tableau drops the data source from group 2 when it saves, and the menu then stops changing the four figures.
BF = (("none:Country:nk", 12), ("none:Size Group:nk", 13)); KF = (("none:Country:nk", 14), ("none:Size Group:nk", 15))
SHEETS = dict([
 sheet("Group Heatmap", c, "Share of Each Group's First Month, by Months Since First Seen", "Each row is the customers first seen in one month. The number beside the month is how many there were.",
       ["none:First Seen:nk", "none:Customers:ok", "none:Months Since:ok", "usr:c_Share:qk", "sum:Revenue:qk", "sum:Customers Ordering:qk"], f"({ref(c, 'none:First Seen:nk')} / {ref(c, 'none:Customers:ok')})", ref(c, "none:Months Since:ok"), "Square",
       enc(c, color="usr:c_Share:qk", text="usr:c_Share:qk", tooltip=["sum:Revenue:qk", "sum:Customers Ordering:qk"]), labels=True,
       tip=tooltip(c, "none:First Seen:nk", [("Months since first seen", "none:Months Since:ok"), ("Share of the first month", "usr:c_Share:qk"), ("Revenue", "sum:Revenue:qk"), ("Customers ordering", "sum:Customers Ordering:qk")]),
       style=f"<style-rule element='mark'><encoding attr='color' field='{ref(c, 'usr:c_Share:qk')}' max='0.85' min='0.0' type='custom-interpolated'><color-palette custom='true' name='' type='ordered-sequential'><color>#f3f8fe</color><color>#5b9fe8</color></color-palette></encoding></style-rule>"
             f"<style-rule element='cell'><format attr='text-align' value='center' /><format attr='font-size' value='8' /></style-rule><style-rule element='header'><format attr='font-size' value='8' />{width(c, 'none:First Seen:nk', 85)}{width(c, 'none:Customers:ok', 98)}</style-rule>",
       true="c_Later", sorts=manual(ref(c, "none:First Seen:nk"), MONTHS)),
 tile("Revenue Change", b, "Change in Revenue", "From the year before", "usr:c_Growth:qk", shared=BF),
 tile("Ordered Again", b, "Ordered Again", "Of the year before's customers", "usr:c_Again:qk", shared=BF),
 tile("Revenue Kept", b, "Revenue Kept", "From those same customers", "usr:c_Kept:qk", shared=BF),
 tile("Customers Lost", b, "Customers Lost", "No orders recorded last year", "usr:c_Gone:qk", shared=BF),
 sheet("Bridge Chart", b, "From the Year Before to Last Year", None, ["none:Step:nk", "usr:c_People:nk", "sum:Starts At:qk", "sum:Amount:qk", "usr:c_Kind:nk"], f"({ref(b, 'none:Step:nk')} / {ref(b, 'usr:c_People:nk')})", ref(b, "sum:Starts At:qk"), "GanttBar",
       enc(b, color="usr:c_Kind:nk", size="sum:Amount:qk", text="sum:Amount:qk"), labels=True, tip=tooltip(b, "none:Step:nk", [("Revenue", "sum:Amount:qk"), ("Customers", "usr:c_People:nk")]),
       style=axes(axis(ref(b, "sum:Starts At:qk"), "cols", "Revenue")) + f"<style-rule element='header'>{width(b, 'none:Step:nk', 150)}{width(b, 'usr:c_People:nk', 105)}</style-rule>", shared=BF, sorts=manual(ref(b, "none:Step:nk"), STEPS)),
 sheet("Revenue by Country", b, "Change in Revenue by Country", "Largest countries first. Scroll for more.", ["none:Country:nk", "usr:c_After:ok", "usr:c_Change:ok", "usr:c_Change:qk", "usr:c_After:qk", "usr:c_Before:qk"],
       nest([ref(b, x) for x in ("none:Country:nk", "usr:c_After:ok", "usr:c_Change:ok")]), ref(b, "usr:c_Change:qk"), "Bar", enc(b, tooltip="usr:c_Before:qk"), fill=BLUE,
       tip=tooltip(b, "none:Country:nk", [("Year before", "usr:c_Before:qk"), ("Last year", "usr:c_After:ok"), ("Change", "usr:c_Change:qk")]),
       style=axes(no_axis(ref(b, "usr:c_Change:qk"))) + f"<style-rule element='header'>{width(b, 'none:Country:nk', 192)}{width(b, 'usr:c_After:ok', 114)}{width(b, 'usr:c_Change:ok', 104)}</style-rule>",
       shared=BF, sorts=by(ref(b, "none:Country:nk"), ref(b, "usr:c_After:qk"))),
 sheet("Share by Group", g, "Share of Customer Revenue", "Revenue from customers with a customer number", ["none:Group:nk", "none:Year:nk", "sum:Share of Customer Revenue:qk", "sum:Customers:qk", "sum:Revenue:qk", "sum:Share of All Revenue:qk"],
       f"({ref(g, 'none:Group:nk')} / {ref(g, 'none:Year:nk')})", ref(g, "sum:Share of Customer Revenue:qk"), "Bar", enc(g, color="none:Year:nk", text="sum:Share of Customer Revenue:qk", tooltip=["sum:Customers:qk", "sum:Revenue:qk", "sum:Share of All Revenue:qk"]), labels=True,
       tip=tooltip(g, "none:Group:nk", [("Year", "none:Year:nk"), ("Customers", "sum:Customers:qk"), ("Revenue", "sum:Revenue:qk"), ("Share of customer revenue", "sum:Share of Customer Revenue:qk"), ("Share of all revenue", "sum:Share of All Revenue:qk")]),
       style=axes(axis(ref(g, "sum:Share of Customer Revenue:qk"), "cols", "Share of Customer Revenue")) + f"<style-rule element='header'>{width(g, 'none:Group:nk', 170)}{width(g, 'none:Year:nk', 118)}</style-rule>", sorts=manual(ref(g, "none:Group:nk"), GROUPS) + manual(ref(g, "none:Year:nk"), ["Last Year", "Year Before"])),
 sheet("Largest Customers", l, "The 20 Largest Customers", "Revenue last year. Customer numbers are not the originals.", ["none:Rank:ok", "none:Customer:nk", "none:Country:nk", "sum:Last Year:ok", "sum:Last Year:qk", "sum:Year Before:qk", "sum:Share of Customer Revenue:qk"],
       nest([ref(l, x) for x in ("none:Rank:ok", "none:Customer:nk", "none:Country:nk", "sum:Last Year:ok")]), ref(l, "sum:Last Year:qk"), "Bar", enc(l, tooltip=["sum:Year Before:qk", "sum:Share of Customer Revenue:qk"]), 
       tip=tooltip(l, "none:Customer:nk", [("Country", "none:Country:nk"), ("Last year", "sum:Last Year:qk"), ("Year before", "sum:Year Before:qk"), ("Share of customer revenue", "sum:Share of Customer Revenue:qk")]),
       style=axes(no_axis(ref(l, "sum:Last Year:qk"))) + f"<style-rule element='header'>{width(l, 'none:Rank:ok', 50)}{width(l, 'none:Customer:nk', 100)}{width(l, 'none:Country:nk', 146)}{width(l, 'sum:Last Year:ok', 95)}</style-rule>", fill=BLUE),
 tile("List Size", k, "Customers on the List", "Meet both limits above", "usr:c_Count:qk", true="c_Flag", shared=KF),
 tile("List Spending", k, "Their Past Spending", "Over the two years", "usr:c_Spent:qk", true="c_Flag", shared=KF),
 tile("Chance Before", k, "Average Chance Before", "On June 1, 2011", "usr:c_Then:qk", true="c_Flag", shared=KF),
 tile("Chance Today", k, "Average Chance Now", "On December 1, 2011", "usr:c_Today:qk", true="c_Flag", shared=KF),
 sheet("Contact List", k, "Who to Contact First", "Ranked by spending at risk: past spending times the drop in chance. Not a forecast.",
       COLS + ["usr:c_Risk:qk"], nest([ref(k, x) for x in COLS]), ref(k, "usr:c_Risk:qk"), "Bar", fill=ORANGE,
       tip=tooltip(k, "none:Customer:nk", [("Past spending", "none:Past Spending:ok"), ("Chance before", "none:c_Was:nk"), ("Chance now", "none:c_Is:nk"), ("Spending at risk", "usr:c_Risk:qk")]),
       style=axes(no_axis(ref(k, "usr:c_Risk:qk"))) + "<style-rule element='header'>" + "".join(width(k, x, w) for x, w in zip(COLS, (92, 145, 95, 132, 112, 112, 80))) + "</style-rule>",
       true="c_Flag", shared=KF, sorts=by(ref(k, "none:Customer:nk"), ref(k, "usr:c_Risk:qk"))),
 sheet("Spending and Chance", k, "Spending and Chance", "Each dot spent £1,000 or more", ["none:Customer:nk", "usr:c_Today:qk", "usr:c_Spent:qk", "none:c_Group:nk", "none:Country:nk", "none:c_Was:nk", "none:c_Is:nk"], ref(k, "usr:c_Spent:qk"), ref(k, "usr:c_Today:qk"), "Circle",
       enc(k, color="none:c_Group:nk", lod=["none:Customer:nk", "none:Country:nk", "none:c_Was:nk", "none:c_Is:nk"]),
       tip=tooltip(k, "none:Customer:nk", [("Country", "none:Country:nk"), ("Past spending", "usr:c_Spent:qk"), ("Chance before", "none:c_Was:nk"), ("Chance now", "none:c_Is:nk")]),
       style=axes(f"<encoding attr='space' class='0' field='{ref(k, 'usr:c_Spent:qk')}' field-type='quantitative' max='1000000' min='700' range-type='fixed' scale='log' scope='rows' type='space' />", axis(ref(k, "usr:c_Spent:qk"), "rows", "Past Spending (Log Scale)"), axis(ref(k, "usr:c_Today:qk"), "cols", "Chance Now")),
       shared=KF, sorts=manual(ref(k, "none:c_Group:nk"), ["Listed", "Not Listed"]), size="0.6"),
])
for x in SHEETS.values(): ET.fromstring(x.replace("user:", "user_"))

# ---------- dashboards ----------
PAGES = ["Customer Groups", "Revenue Bridge", "Concentration", "Who to Contact", "Method and Limitations"]
counter = iter(range(10, 900))
def zone(x, y, w, h, attrs, inner=""):
    return f"<zone h='{round(h / H * 1e5)}' id='{next(counter)}' w='{round(w / W * 1e5)}' x='{round(x / W * 1e5)}' y='{round(y / H * 1e5)}' {attrs}>{inner}<zone-style><format attr='margin' value='4' /></zone-style></zone>"
text = lambda x, y, w, h, body: zone(x, y, w, h, "forceUpdate='true' type-v2='text'", f"<formatted-text>{body}</formatted-text>")
param = lambda x, y, w, h, n: zone(x, y, w, h, f"mode='compact' param='{P(n)}' type-v2='paramctrl'")
ws = lambda x, y, w, h, name: zone(x, y, w, h, f"name={A(name)}")
pick = lambda x, y, w, h, name, s, code: zone(x, y, w, h, f"mode='checkdropdown' name={A(name)} param='{ref(s, code)}' type-v2='filter' values='database'")
legend = lambda x, y, w, h, name, s, code: zone(x, y, w, h, f"name={A(name)} pane-specification-id='0' param='{ref(s, code)}' type-v2='color'")
def nav(current):
    out, x = "", 10
    for page, w in zip(PAGES, (190, 165, 155, 165, 240)):
        fc, bg = ("#ffffff", BLUE) if page == current else (INK, "#e8eef5")
        out += zone(x, 4, w, 34, "type-v2='dashboard-object'", f"<button action='tabdoc:goto-sheet window-id=&quot;{uid('win/' + page)}&quot;' button-type='text'><button-visual-state><caption>{page}</caption>"
                    f"<button-caption-font-style bold='true' fontcolor='{fc}' fontname='Tableau Book' fontsize='9' /><format attr='background-color' value='{bg}' /></button-visual-state></button>"); x += w + 5
    return out
SOURCE = text(10, 960, 1180, 36, run("Source: Chen, D. (2012), Online Retail II, UCI Machine Learning Repository, CC BY 4.0. An independent project by Peter Thompson.", 8, MUTED))
top = lambda title, sub: text(10, 40, 1180, 38, run("Customer Health: " + escape(title), 15, INK, True)) + text(10, 78, 1180, 68, run(escape(sub), 10, "#444444"))
note = lambda title, body, y=838, h=120: text(10, y, 1180, h, run(title, 11, INK, True) + run(NL + escape(body), 10))
def dashboard(name, body):
    return (f"<dashboard name={A(name)}><style /><size maxheight='{H}' maxwidth='{W}' minheight='{H}' minwidth='{W}' sizing-mode='fixed' /><zones><zone h='100000' id='4' type-v2='layout-basic' w='100000' x='0' y='0'>"
            f"{nav(name)}{body}{SOURCE}</zone></zones><simple-id uuid='{uid('db/' + name)}' /></dashboard>")
bullets = lambda title, lines: run(escape(title), 12, INK, True) + "".join(run(NL + escape(t), 10) for t in lines)
tiles = lambda names, y=218, h=130: "".join(ws(10 + 295 * i, y, 295, h, n) for i, n in enumerate(names))
groups = (top("Spending Drops After the First Month, Then Picks Up Each Fall", "Together, the groups first seen in the first 12 months brought in 27% to 36% of their first-month revenue in each of the next 12 months.")
    + param(10, 146, 330, 58, 3) + legend(900, 146, 290, 58, "Group Heatmap", c, "usr:c_Share:qk") + ws(10, 206, 1180, 616, "Group Heatmap")
    + note("Read This with Care", "The data starts in December 2009, so many customers in the first groups had probably ordered before. Compare months a year apart, because sales rise sharply before Christmas. Customers first seen in November 2011 aren't shown, because the data has no later month for them.", 824, 134))
bridge = (top("Existing Customers Spent £1.6 Million Less", "Across all customers, new ones made up most of it. This compares December 2010 to November 2011 (last year) with the year before. Pick a country or size to see its own bridge. Large accounts placed at least 4 orders in a year, averaging £300 or more.")
    + pick(10, 146, 280, 70, "Bridge Chart", b, "none:Country:nk") + pick(295, 146, 280, 70, "Bridge Chart", b, "none:Size Group:nk") + legend(640, 146, 550, 70, "Bridge Chart", b, "usr:c_Kind:nk")
    + tiles(["Revenue Change", "Ordered Again", "Revenue Kept", "Customers Lost"]) + ws(10, 350, 635, 468, "Bridge Chart") + ws(650, 350, 540, 468, "Revenue by Country")
    + note("Read This with Care", "Lost means no orders were recorded last year. A customer may have moved to a different account number. Other Changes is revenue with no customer number (up £340,488), which can't be split by country or size, and 23 customers with credits but no orders (£1,404).", 820, 138))
concentration = (top("The Top 10% Bring In 60% of Customer Revenue", "The 10 largest customers made up 16.7% of it last year (December 2010 to November 2011), about the same as the year before (16.4%).")
    + ws(10, 146, 560, 690, "Share by Group") + ws(575, 146, 615, 690, "Largest Customers")
    + note("What It Means for the Plan", "Losing the 5 largest customers would cut next year's plan by about £777,000, or 8%. These shares leave out revenue with no customer number, which was 15% of all revenue last year."))
contact = (top("192 High Spenders Are Less Likely to Order Again", "That's the starting list: they spent £2,000 or more over the two years, and their chance of ordering in the next 12 months fell at least 10 points in six months. Change the limits below to see a different list. If it's blank, no one meets both limits.")
    + param(10, 146, 210, 70, 1) + param(225, 146, 230, 70, 2) + pick(460, 146, 190, 70, "Contact List", k, "none:Country:nk") + pick(655, 146, 190, 70, "Contact List", k, "none:Size Group:nk") + legend(850, 146, 340, 70, "Spending and Chance", k, "none:c_Group:nk")
    + tiles(["List Size", "List Spending", "Chance Before", "Chance Today"]) + ws(10, 350, 870, 468, "Contact List") + ws(885, 350, 305, 468, "Spending and Chance")
    + note("Read This with Care", "The chance is an estimate from past orders. It doesn't explain why a customer went quiet or show who would respond to a call. In last year's test, 39% of the 84 customers who had spent £1,000 or more and dropped at least 10 points ordered again, against 90% of those with no drop.", 820, 138))
method = (top("Method and Limitations", "How the numbers were made, and what they can't tell you.")
    + text(10, 146, 1180, 268, bullets("How It Works", [
        "1. Revenue is product sales after cancellations and discounts. It leaves out postage, fees, and adjustments.",
        "2. The bridge compares December 2009 to November 2010 (the year before) with December 2010 to November 2011 (last year), customer by customer.",
        "3. A customer lifetime value model (Pareto/NBD) estimates each customer's chance of ordering in the next 12 months from how often and how recently they ordered.",
        "4. In the 12-month test, the model's chances averaged 80% and 64% of customers ordered again. The chances are adjusted to correct for that.",
        "5. The contact list compares the chance on December 1, 2011 with the chance the model would have given on June 1, 2011."]))
    + text(10, 414, 1180, 336, bullets("Limitations", [
        "1. There are only two years of data, from one UK online gift seller. Don't treat these rates as normal for other businesses.",
        "2. First seen is not the same as first purchase. The data starts in December 2009, so many early customers were probably already buying.",
        "3. About 15% of last year's revenue has no customer number. It counts in the yearly totals but not in any customer figure.",
        "4. Lost means no orders were recorded for a year. The customer may still buy under another account number.",
        "5. The warning sign was tested on one year, and the adjustment to the chances comes from that same year. Treat the list as a place to start.",
        "6. Customers first seen after June 1, 2011 aren't on the contact list, because they have no earlier chance to compare.",
        "7. The model doesn't know about holidays, one-off orders, or anything outside the order history."]))
    + text(10, 753, 1180, 205, bullets("Related Work", ["Revenue Plan Builder, to change the assumptions and see a new plan: " + APP, "Code and method: https://github.com/pct1992-hub/customer-revenue-forecast",
        "Customer numbers were replaced with new ones. Data credit: Chen, D. (2012). Online Retail II [Dataset]. UCI Machine Learning Repository. https://doi.org/10.24432/C5CG6D"])))
BODIES = [groups, bridge, concentration, contact, method]
ON = [["Group Heatmap"], ["Revenue Change", "Ordered Again", "Revenue Kept", "Customers Lost", "Bridge Chart", "Revenue by Country"], ["Share by Group", "Largest Customers"],
      ["List Size", "List Spending", "Chance Before", "Chance Today", "Contact List", "Spending and Chance"], []]
assert sorted(sum(ON, [])) == sorted(SHEETS)
SCROLL = {"Revenue by Country", "Contact List"}

# ---------- windows ----------
def win_dash(i, page):
    views = "".join(f"<viewpoint name={A(n)}><zoom type='{'fit-width' if n in SCROLL else 'entire-view'}' /></viewpoint>" for n in ON[i])
    return f"<window class='dashboard'{' maximized=' + chr(39) + 'true' + chr(39) if i == FIRST else ''} name={A(page)}><viewpoints>{views}</viewpoints><active id='-1' /><simple-id uuid='{uid('win/' + page)}' /></window>"
def win_sheet(n):
    return (f"<window class='worksheet' hidden='true' name={A(n)}><cards><edge name='left'><strip size='160'><card type='pages' /><card type='filters' /><card type='marks' /></strip></edge><edge name='top'>"
            f"<strip size='2147483647'><card type='columns' /></strip><strip size='2147483647'><card type='rows' /></strip><strip size='31'><card type='title' /></strip></edge></cards><simple-id uuid='{uid('win/' + n)}' /></window>")
TWB = ("<?xml version='1.0' encoding='utf-8' ?>\n<workbook original-version='18.1' source-build='2024.1.0 (20241.24.0312.1557)' source-platform='win' version='18.1' xmlns:user='http://www.tableausoftware.com/xml/user'>\n"
       "<document-format-change-manifest><BasicButtonObject /><BasicButtonObjectTextSupport /><IntuitiveSorting /><IntuitiveSorting_SP2 /><SheetIdentifierTracking /><SortTagCleanup /><WindowsPersistSimpleIdentifiers /></document-format-change-manifest>"
       "<preferences><preference name='ui.encoding.shelf.height' value='24' /></preferences>\n<datasources>"
       f"<datasource hasconnection='false' inline='true' name='Parameters' version='18.1'><aliases enabled='yes' />{PARAMS}</datasource>{''.join(map(datasource, SOURCES))}</datasources>\n"
       f"<worksheets>{''.join(SHEETS.values())}</worksheets>\n<dashboards>{''.join(dashboard(p, x) for p, x in zip(PAGES, BODIES))}</dashboards><windows source-height='30'>{''.join(win_dash(i, p) for i, p in enumerate(PAGES))}{''.join(map(win_sheet, SHEETS))}</windows></workbook>")
ET.fromstring(TWB)

# ---------- data extracts ----------
def make_hyper(s, folder, hyper):
    from tableauhyperapi import Connection, CreateMode, Inserter, SqlType, TableDefinition, TableName
    kinds = {"string": SqlType.text(), "integer": SqlType.big_int(), "real": SqlType.double(), "date": SqlType.date()}
    cast = {"string": str, "integer": int, "real": float, "date": datetime.date.fromisoformat}
    fields = SOURCES[s]["fields"]; data = pd.read_csv(DATA / f"{s}.csv", keep_default_na=False)
    assert list(data.columns) == [f[0] for f in fields], list(data.columns)
    table = TableDefinition(TableName("Extract", "Extract"), [TableDefinition.Column(n, kinds[t]) for n, t, *_ in fields]); path = folder / f"{s}.hyper"
    with Connection(hyper.endpoint, path, CreateMode.CREATE_AND_REPLACE) as con:
        con.catalog.create_schema("Extract"); con.catalog.create_table(table)
        with Inserter(con, table) as ins:
            ins.add_rows([[cast[t](x) for x, (_, t, *_r) in zip(row, fields)] for row in data.itertuples(index=False)]); ins.execute()
        assert con.execute_scalar_query(f"SELECT COUNT(*) FROM {table.table_name}") == len(data)
    return path
if __name__ == "__main__":
    from tableauhyperapi import HyperProcess, Telemetry
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        with HyperProcess(Telemetry.DO_NOT_SEND_USAGE_DATA_TO_TABLEAU, parameters={"log_config": ""}) as hyper:
            files = {s: make_hyper(s, folder, hyper) for s in SOURCES}
        with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr(OUT.stem + ".twb", TWB.encode("utf-8"))
            for s, path in files.items():
                z.write(DATA / f"{s}.csv", f"Data/{s}.csv"); z.write(path, f"Data/Extracts/{s}.hyper")
    print(OUT.name, OUT.stat().st_size, "bytes,", len(SHEETS), "sheets,", len(PAGES), "pages")
