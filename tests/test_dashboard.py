"""Check the figures inside dashboard/customer_health.twbx against the SQL results.
Author: Peter Thompson. Usage: python tests/test_dashboard.py <project folder>. Needs pandas and tableauhyperapi."""
import re, sys, tempfile, zipfile
from pathlib import Path
import pandas as pd
from tableauhyperapi import Connection, HyperProcess, Telemetry

ROOT = Path(sys.argv[1]); out = lambda name, **k: pd.read_csv(next((ROOT / "outputs").glob(name)), **k)
book = zipfile.ZipFile(ROOT / "dashboard" / "customer_health.twbx"); data = {}
with tempfile.TemporaryDirectory() as tmp, HyperProcess(Telemetry.DO_NOT_SEND_USAGE_DATA_TO_TABLEAU, parameters={"log_config": ""}) as hyper:
    for n in book.namelist():
        if n.endswith(".hyper"):
            with Connection(hyper.endpoint, book.extract(n, tmp)) as con:
                names = [c.name.unescaped for c in con.catalog.get_table_definition(con.catalog.get_table_names("Extract")[0]).columns]
                data[Path(n).stem] = pd.DataFrame(con.execute_list_query('SELECT * FROM "Extract"."Extract"'), columns=names)
near = lambda a, b, by: abs(a - b) <= by
def check(name, ok):
    assert ok, name; print("ok ", name)

b = data["bridge"]; step = b.groupby("Step")[["Amount", "Customers", "Starts At"]].sum(); sql = out("24_*.csv").set_index("Step")
pairs = {"Year Before": [1], "Lost Customers": [2], "Spent Less": [3], "Spent More": [4], "New Customers": [5], "Other Changes": [6, 7], "Last Year": [8]}
check("bridge amounts match the SQL", all(near(step.Amount[k], sql.Amount[v].sum(), 1.5) for k, v in pairs.items()))
check("bridge customers match the SQL", all(step.Customers[k] == sql.Customers[v].sum() for k, v in pairs.items() if 2 <= v[0] <= 5))
moves = b[b["Step Order"].between(2, 6)]; ends = b.pivot_table(index=["Country", "Size Group"], columns="Step", values="Amount", aggfunc="sum")
change = moves.groupby(["Country", "Size Group"]).Amount.sum()
check("the bridge adds up for every country and size", (ends["Year Before"] + change - ends["Last Year"]).abs().max() < 0.05)
kept = sum(step.Customers[["Spent Less", "Spent More"]]) / sum(step.Customers[["Lost Customers", "Spent Less", "Spent More"]])
known = b["Known Revenue, Year Before"].sum(); revenue_kept = 1 + sum(step.Amount[["Lost Customers", "Spent Less", "Spent More"]]) / known
rates = out("25_*.csv").set_index("Group")
check(f"customers who ordered again {kept:.1%}, revenue kept {revenue_kept:.1%}", near(100 * kept, rates.loc["All Known Customers", "Customer Retention (%)"], .06) and near(100 * revenue_kept, rates.loc["All Known Customers", "Net Revenue Retention (%)"], .06))
for size in ("Large Account", "Small Account"):
    x = b[b["Size Group"] == size]; s = x.groupby("Step")[["Amount", "Customers"]].sum(); old = ["Lost Customers", "Spent Less", "Spent More"]
    r = 1 + s.Amount[old].sum() / x["Known Revenue, Year Before"].sum(); a = 1 - s.Customers["Lost Customers"] / s.Customers[old].sum()
    check(f"{size}: {a:.1%} ordered again, {r:.1%} of revenue kept", near(100 * r, rates.loc[size, "Net Revenue Retention (%)"], .06) and near(100 * a, rates.loc[size, "Customer Retention (%)"], .06))

c = data["cohorts"]; check("cohorts: 24 groups, 300 cells", c["First Seen"].nunique() == 24 and len(c) == 300)
firsts = c[c["Months Since"] == 0]; check("cohorts: 5,823 customers, all of the known customers with orders", firsts["Customers"].sum() == 5823)
first_year = pd.date_range("2009-12-01", "2010-11-01", freq="MS").strftime("%b %Y"); x = c[c["First Seen"].isin(first_year) & c["Months Since"].between(1, 12)].groupby("Months Since")[["Revenue", "First-Month Revenue"]].sum()
share = x["Revenue"] / x["First-Month Revenue"]; check(f"first-year groups brought in {share.min():.0%} to {share.max():.0%}", f"{share.min():.0%} {share.max():.0%}" == "27% 36%")

g = data["concentration_groups"]; s15 = out("15_*.csv"); s15 = s15[s15.Group != "Top 50% of Customers"]; s15["Year"] = s15.Year.map({"Year 1": "Year Before", "Year 2": "Last Year"})
m = g.merge(s15, on=["Year", "Group"]); check("concentration shares match the SQL", len(m) == 8 and ((100 * m["Share of Customer Revenue"] - m["% of Known-Customer Revenue"]).abs() < .06).all() and (m.Revenue_x == m.Revenue_y).all())
largest = data["largest_customers"].sort_values("Rank")
check("the 10 largest add up to the top 10 figure", near(largest["Last Year"][:10].sum(), 1321366, 2))

k = data["contact"]; on = k[(k["Past Spending"] >= 2000) & (k["Points Lost"] >= 10)]
check(f"{len(on)} customers on the starting list, past spending {on['Past Spending'].sum():,.0f}", len(on) == 192)
print(f"    average chance {on['Chance Six Months Ago'].mean():.0%} six months ago, {on['Chance Now'].mean():.0%} now")
check("points lost equals the difference between the two chances", ((100 * (k["Chance Six Months Ago"] - k["Chance Now"]) - k["Points Lost"]).abs() < .11).all())
t = out("31_*.csv").set_index(["Spent at Least", "Chance of Returning"]); f, n = t.loc[(1000, "Fell 10 Points or More")], t.loc[(1000, "Did Not Fall")]
check("warning sign test: 84 customers, 39% against 90%", f.Customers == 84 and round(f["Ordered Again (%)"]) == 39 and round(n["Ordered Again (%)"]) == 90)

new = pd.concat([k.Customer, largest.Customer]); check("only new customer numbers", new.str.fullmatch(r"C\d{4}").all())
twb = book.read("customer_health.twb").decode("utf-8")
menus = re.findall(r"<filter class='categorical' column='([^']*)' filter-group='(\d+)'", twb)
check("every menu names its data source and avoids group 2", len(menus) == 24 and all(c.startswith("[federated.") and int(n) > 2 for c, n in menus))
dots = twb[twb.index('<worksheet name="Spending and Chance"'):]; dots = dots[:dots.index("</worksheet>")]
check("the dot chart's pop-up uses the Under 1% wording", all(f"<[federated.contact].[none:{c}:nk]>" in dots for c in ("c_Was", "c_Is")) and "usr:c_Then" not in dots)
check("no order lines or product details", not any(re.search("invoice|stock|description", col, re.I) for d in data.values() for col in d.columns))
for d in data.values(): assert not d.isna().any().any()
print("all dashboard checks passed")
