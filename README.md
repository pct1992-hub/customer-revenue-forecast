# Customer Revenue Forecast

**By Peter Thompson**

**[Open the Revenue Plan Builder](https://pct1992-revenue-plan-builder.share.connect.posit.cloud/)** to change the assumptions and see a new plan. It runs in your browser with nothing to install and no login. If nobody has used it for a while, it may need a moment to start.

**[Open the Customer Health Dashboard](https://public.tableau.com/app/profile/peter.thompson3425/viz/CustomerHealth_17985899414070/CustomerGroups)** on Tableau Public to see customer groups, the revenue bridge, the largest customers, and who to contact first.

**See the [project page](https://pct1992-hub.github.io/customer-revenue-forecast/), or read the [one-page summary](report/one_page_summary.pdf) or the [full report](report/customer_revenue_forecast_report.pdf).**

Next year's revenue plan comes to £9.35 million, 0.5% above last year. Existing customers bring in 68% of it. Growing 10% instead would take £883,000 more, or about 1,025 extra new customers on top of last year's 1,587.

This project builds a revenue plan from the customer up, using two years of real orders from a UK online gift seller. It uses PostgreSQL, R, Shiny, and Tableau. The plan covers December 2011 to November 2012.

## Main Findings

- **Customers spent less the next year.** Customers from the first year brought in 80.5% as much revenue in the second.
- **A few accounts matter a lot.** The top 10 customers made up 16.7% of revenue from known customers last year. Losing the 5 largest would cut the plan by about £777,000.
- **Advanced models didn't forecast total revenue better.** In the 12-month test, repeating last year's revenue ran 24% too high and the customer lifetime value model ran 34% too high.
- **The lifetime value model helps choose customers.** Over 6 months, the 10% of customers it ranked highest brought in 63% of revenue, against 57% when ranking by last year's revenue. Over 12 months the two were about equal.

## The Plan

| Revenue Type | Last Year | Plan | Low | High |
| --- | --- | --- | --- | --- |
| Existing Customers | £6,533,379 | £6,355,912 | £5,976,031 | £6,782,965 |
| New Customers | £1,368,412 | £1,368,412 | £1,239,756 | £1,509,124 |
| No Customer Number | £1,403,715 | £1,628,309 | £1,424,753 | £1,830,127 |
| **Total** | **£9,305,504** | **£9,352,633** | **£8,895,948** | **£9,854,501** |

Rows may differ from the total by a pound or two because of rounding.

## The App

The Revenue Plan Builder lets you change retention, order size, large accounts, new customers, margins, and the target, and see a new plan. It also makes an Excel file with working formulas.

## The Dashboard

The [Customer Health dashboard](https://public.tableau.com/app/profile/peter.thompson3425/viz/CustomerHealth_17985899414070/CustomerGroups) is on Tableau Public and has five pages:

- **Customer Groups:** how much revenue each month's new customers kept bringing in
- **Revenue Bridge:** what changed from one year to the next, by country and account size
- **Concentration:** how much revenue depends on the largest customers
- **Who to Contact:** customers with high past spending and a falling chance of ordering again
- **Method and Limitations:** how the figures were made and what they can't show

The same workbook is in `dashboard/customer_health.twbx`, which opens in the free Tableau Public app. Customer numbers in it are new ones, not the originals. The pages have a fixed size, so they're easier to read on a computer than on a phone.

## The Reports

- **[One-Page Summary](report/one_page_summary.pdf):** next year's revenue, how much is at risk, and what the plan depends on, written for a finance leader
- **[Full Report](report/customer_revenue_forecast_report.pdf):** the plan, the tests of each method, recommendations, and limitations

The full report is also a [web page](https://pct1992-hub.github.io/customer-revenue-forecast/report/customer_revenue_forecast_report.html).

## How It Works

1. **Clean the data in SQL.** Remove orders that appear in both source sheets, the partial last month, and lines that aren't products. Every step records the rows and revenue it removes.
2. **Explain the past.** Follow customers by the month they were first seen, and bridge revenue from one year to the next.
3. **Test the methods.** Compare simple methods, a customer lifetime value model, and machine learning, using only what was known on each forecast date.
4. **Build the plan.** Add existing customers, new customers, and revenue with no customer number, with a range.

## Limitations

- This is one UK gift seller, from 2009 to 2011. Its retention isn't a guide to other businesses.
- With two years of data, there is only one full year-to-year comparison. The plan's correction for forecasts that ran too high can't be tested over another year.
- About 23% of the original rows have no customer number, so that revenue is forecast separately.
- The data has no costs, marketing spending, or reasons for leaving. Margins and the cost to win a customer are assumptions that the user sets.
- A lost customer is one with no more recorded orders. They may have moved to a different account number.
- The range covers which customers happen to buy, not a shift in the market.
- The year after the data ends can't be checked.

## What Is in This Repository

| Folder | Contents |
| --- | --- |
| `sql/` | Numbered SQL files that load, check, and clean the data in PostgreSQL |
| `code/` | R code for the forecasts, tests of each method, and the plan |
| `app/` | The Shiny app and its saved forecasts |
| `dashboard/` | The Tableau workbook and the Python code that builds it |
| `report/` | The full report (PDF and HTML), the one-page summary, and the Quarto files that build them |
| `index.html` | The project page, built by `report/portfolio_page.R` |
| `outputs/` | Result tables from each step |
| `data/processed/` | Summary files for the dashboard, with new customer numbers |
| `tests/` | Tests for the app, the dashboard, and the published files |

The raw orders aren't included. `data/raw/download_note.txt` says where to get them. Two result files are also left out because they list original customer or order numbers: `outputs/10_reversed_orders.csv` and `outputs/16_largest_customers.csv`. The SQL files rebuild them.

## Run It

1. Download the data, then run `code/prepare_load_files.R` and the SQL files in order.
2. Run `code/test_methods.R` for each forecast date, such as `Rscript code/test_methods.R 2010-12-01 12`. Then run `code/build_plan.R` and `code/export_app_data.R`.
3. Start the app with `Rscript -e 'shiny::runApp("app")'`.
4. Build the dashboard with `Rscript code/export_dashboard_data.R`, then `python dashboard/build_workbook.py .`. The Python code needs `pandas` and `tableauhyperapi`.
5. Run the tests with `Rscript tests/test_app.R` and `python tests/test_dashboard.py .`.
6. Build the reports with `quarto render report/customer_revenue_forecast_report.qmd` and `quarto render report/one_page_summary.qmd`. The PDFs need LaTeX. Run `quarto install tinytex` once if it isn't installed.
7. Build the project page with `Rscript report/portfolio_page.R`.

The app, reports, and tests work without the raw data.

## Data

Chen, D. (2012). Online Retail II [Dataset]. UCI Machine Learning Repository. https://doi.org/10.24432/C5CG6D. Used under CC BY 4.0.
