# Build the portfolio page (index.html) and its cover image from the saved results.
# Run from the project folder: Rscript report/portfolio_page.R
source("report/setup.R")   # the same results, formats, and checks as the reports

b <- build_bridge(s, p); lost <- b$amount[2]; fresh <- b$amount[3]; growth <- b$amount[4]
types <- c("Existing", "New", "Unidentified"); part_share <- 100 * sapply(types, part) / plan$total

# Claims made in words. The page won't build if one of them stops being true.
stopifnot(nrow(b) == 5, lost < 0, fresh > 0, fresh < -lost, growth > 0, abs(part_share[1] - 200 / 3) < 3, abs(plan$total / plan$last_year - 1) < .01, sum(near(part_share)) == 100,
  error_12("Repeat Last Year") < error_12("Lifetime Value"), abs(over_6("Repeat Last Year") - over_6("Lifetime Value")) < 2, nrow(listed) == 192)

# The chart, drawn as HTML so that it stays readable on a phone
top_value <- 1.04e7; pos <- function(v) sprintf("%.2f%%", 100 * v / top_value)
d <- data.frame(name = c("Last Year", "Spending Known Customers Don't Repeat", "New Customers, as Last Year", "Growth, No Customer Number", "Plan"), amount = b$amount, low = pmin(b$from, b$to), high = pmax(b$from, b$to),
  kind = c("total", "removes", "adds", "adds", "total"),
  tip = c("December 2010 to November 2011",
    sprintf("Known customers spent %s last year. The plan assumes %s of it repeats.", gbp(p$known_last_year), pct(100 * part("Existing") / p$known_last_year)),
    sprintf("%s new customers, with the same spending as last year", num(plan$new_customers)),
    sprintf("%s%% growth on last year's %s", s$growth, gbp(p$unidentified_last_year)),
    sprintf("December 2011 to November 2012, with a 90%% range of %s to %s", gbp_m(plan$lower), gbp_m(plan$upper))))
d$short <- ifelse(d$kind == "total", gbp_short(d$amount), signed(d$amount, gbp_short)); d$full <- ifelse(d$kind == "total", gbp(d$amount), signed(d$amount))
row <- sprintf('<div class="row" tabindex="0"><span class="name">%s</span><span class="track"><i class="bar %s" style="left:%s;width:%s"></i><b class="%s" style="right:%s">%s</b></span><span class="tip"><strong>%s</strong><br>%s<br>%s</span></div>',
  d$name, d$kind, pos(d$low), pos(d$high - d$low), ifelse(d$kind == "total", "inside", ""), ifelse(d$kind == "total", pos(top_value - d$high), pos(top_value - d$low)), d$short, d$name, d$full, d$tip)
ticks <- seq(0, 1e7, 2.5e6); grid <- paste0(sprintf('<i style="left:%s"></i>', pos(ticks)), collapse = ""); axis <- paste0(sprintf('<span style="left:%s">%s</span>', pos(ticks), ifelse(ticks == 0, "\u00a30", paste0("\u00a3", ticks / 1e6, "M"))), collapse = "")
cells <- sprintf("<tr><td>%s</td><td>%s</td></tr>", d$name, d$full)
button <- function(label, url, main = FALSE) sprintf('<a class="button%s" href="%s">%s</a>', if (main) " main" else "", url, label)
stat <- function(type, label, class = "") sprintf('<div><strong%s>%s</strong><span>%s</span></div>', class, pct(part_share[[type]]), label)
point <- function(lead, rest) sprintf("<li><strong>%s</strong> %s</li>", lead, rest)

body <- c('<p class="over">A Customer Revenue Forecast for a UK Online Gift Seller</p>', "<h1>How Much of Next Year's Revenue Is Already on the Books?</h1>", '<p class="by">By Peter Thompson</p>',
sprintf('<p class="lead">About two-thirds. Existing customers should bring in %s of a %s plan, if they repeat as much of their spending as they did last year.</p>', gbp_m(part("Existing")), gbp_m(plan$total)),
'<p>I used two years of real orders to build a revenue plan from the customer up, find which customers may stop buying, and test whether advanced models forecast better than simple ones. The plan covers December 2011 to November 2012, the first year after the data ends.</p>',
'<div class="buttons">', button("Try the App", APP, TRUE), button("Open the Dashboard", DASHBOARD), button("Read the Report", "report/customer_revenue_forecast_report.html"), button("One-Page Summary", "report/one_page_summary.pdf"), button("GitHub", CODE), '</div>',
'<p class="note wake">In the app, change retention, order size, large accounts, new customers, or the target, and see a new plan. If the app has been idle, it needs a moment to start.</p>',
"<h2>Where Next Year's Revenue Should Come From</h2>",
'<div class="stats">', stat("Existing", "existing customers", ' class="hit"'), stat("New", "new customers"), stat("Unidentified", "orders with no customer number"), '</div>',
sprintf('<p class="note">Shares of the %s plan. The 90%% range for the total is %s to %s.</p>', gbp_m(plan$total), gbp_m(plan$lower), gbp_m(plan$upper)),
'<h2>New Customers Mostly Replace What Known Customers Stop Spending</h2>',
sprintf("<p>Known customers aren't expected to repeat %s of last year's spending. New customers should replace %s of that. With some growth in orders that have no customer number, the plan ends up %s above last year.</p>", gbp_m(-lost), gbp_m(fresh), pct(100 * (plan$total / plan$last_year - 1), 1)),
'<p class="title">From Last Year to the Plan</p>', '<p class="legend"><i class="total"></i>Total <i class="removes"></i>Removes <i class="adds"></i>Adds</p>',
sprintf('<div class="chart"><div class="plot"><div class="lines">%s</div>', grid), row, sprintf('</div><div class="axis"><div>%s</div></div></div>', axis),
sprintf("<p class=\"note\">The %s%% growth in orders with no customer number is an assumption, halfway between no growth and last year's %s.</p>", s$growth, pct(p$growth_high)),
'<details><summary>Show the Numbers as a Table</summary><table><thead><tr><th>Step</th><th>Revenue</th></tr></thead><tbody>', cells, '</tbody></table></details>',
'<h2>What I Found</h2>', '<ul>',
point(sprintf("Growing 10%% would take about %s more new customers.", num(plan$extra_new)), sprintf("Last year brought in %s, so that would be a %s increase.", num(plan$new_customers), pct(100 * plan$extra_new / plan$new_customers))),
point("A few accounts matter a lot.", sprintf("Losing the 5 largest customers would cut the plan by %s, or %s.", gbp_k(lose_5), pct(100 * lose_5 / plan$total))),
point(sprintf("%s high spenders are the first to contact.", nrow(listed)), sprintf("Their average chance of ordering in the next 12 months fell from %s to %s in six months.", pct(100 * mean(listed$`Chance Six Months Ago`)), pct(100 * mean(listed$`Chance Now`)))),
point("Advanced models didn't forecast total revenue better.", sprintf("In the 12-month test, repeating last year's revenue ran %s too high and the customer lifetime value model ran %s too high. The lifetime value model was better at picking out the best customers six months ahead.", pct(error_12("Repeat Last Year")), pct(error_12("Lifetime Value")))), '</ul>',
'<h2>How I Built It</h2>', '<ul>',
point("PostgreSQL", sprintf("cleans %s rows of orders and records the revenue that each step removes.", num(loaded("Rows in Both Sheets")))),
point("R", "compares simple methods, a customer lifetime value model, and machine learning, using only what was known on each forecast date. Then it builds the plan."),
point("The Shiny app", "lets you change the assumptions, see a new plan, and export it to Excel."),
point("The Tableau dashboard", "shows customer groups, the revenue bridge, the largest customers, and who to contact."), '</ul>',
'<h2>Before You Use These Numbers</h2>', '<ul>',
point("The data is old and covers one company,", "a UK gift seller from 2009 to 2011. Its retention rates aren't a guide for other businesses."),
point("The plan rests on one year's retention.", "With only two years of data, that rate can't be tested on another year."),
point("The range is narrower than the real uncertainty.", "It doesn't cover a shift in the market or a different retention rate."),
point("The data doesn't show why customers leave.", "The chance of ordering again is an estimate from past orders. The data also has no costs or marketing spending."), '</ul>',
'<h2>Data Source</h2>', '<p>Chen, D. (2012). <em>Online Retail II</em> [Dataset]. UCI Machine Learning Repository. <a href="https://doi.org/10.24432/C5CG6D">https://doi.org/10.24432/C5CG6D</a>. CC BY 4.0.</p>')

style <- '* { box-sizing: border-box; }
body { margin: 0; background: #fff; color: #191919; font: 17px/1.6 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; }
main { max-width: 800px; margin: 0 auto; padding: 56px 24px 72px; }
.over { color: #666; margin: 0 0 6px; }
h1 { font-size: 2.5rem; line-height: 1.15; margin: 0 0 8px; letter-spacing: -.01em; }
.by { color: #666; margin: 0 0 28px; }
.lead { font-size: 1.25rem; line-height: 1.45; font-weight: 600; margin: 0 0 14px; }
h2 { font-size: 1.4rem; line-height: 1.3; margin: 48px 0 12px; }
p { margin: 0 0 14px; } li { margin: 0 0 10px; } ul { padding-left: 22px; }
a { color: #1d6ac4; overflow-wrap: anywhere; } a:focus-visible, .row:focus-visible, summary:focus-visible { outline: 2px solid #257de0; outline-offset: 3px; }
.stats { display: grid; grid-template-columns: repeat(3, 1fr); gap: 20px; margin: 10px 0 8px; }
.stats strong { display: block; font-size: 2.3rem; line-height: 1.15; font-weight: 700; }
.stats .hit { color: #1d6ac4; }
.stats span, .note { color: #666; font-size: .92rem; }
.buttons { display: flex; flex-wrap: wrap; gap: 10px; margin: 28px 0 0; }
.button { display: inline-block; padding: 9px 16px; border: 1px solid #c9ced6; border-radius: 8px; text-decoration: none; color: #191919; font-size: .97rem; }
a.button:hover { border-color: #1d6ac4; color: #1d6ac4; } a.main { background: #1d6ac4; border-color: #1d6ac4; color: #fff; } a.main:hover { background: #175aa8; color: #fff; }
.wake { margin-top: 12px; }
.chart { margin: 6px 0; font-size: .92rem; }
.row, .axis { display: grid; grid-template-columns: 215px 1fr; position: relative; }
.row { height: 46px; align-items: center; } .name { line-height: 1.25; padding-right: 12px; } .row:hover .name, .row:focus .name { color: #1d6ac4; }
.track { position: relative; height: 100%; }
.track i, .track b { position: absolute; }
.bar { height: 24px; top: 11px; } .bar.adds, .bar.removes { min-width: 3px; }
.total { background: #6b7280; } .removes { background: #ec4647; } .adds { background: #257de0; }
.track b { top: 11px; height: 24px; line-height: 24px; padding: 0 7px; font-size: .86rem; font-weight: 600; background: #fff; } .track b.inside { color: #fff; background: none; }
.legend { color: #666; font-size: .86rem; margin: 2px 0 0; } .legend i { display: inline-block; width: 11px; height: 11px; margin: 0 5px 0 12px; } .legend i:first-child { margin-left: 0; }
.lines { position: absolute; left: 215px; right: 0; top: 0; bottom: 0; } .lines i { position: absolute; top: 0; bottom: 0; border-left: 1px solid #e7e7e7; }
.plot { position: relative; } .axis { height: 24px; color: #666; font-size: .84rem; } .axis div { position: relative; grid-column: 2; } .axis span { position: absolute; transform: translateX(-50%); top: 4px; }
.tip { display: none; position: absolute; z-index: 2; left: 215px; top: 44px; background: #191919; color: #fff; border-radius: 8px; padding: 9px 12px; font-size: .85rem; line-height: 1.45; pointer-events: none; max-width: 340px; }
.row:hover .tip, .row:focus .tip { display: block; } .row:nth-last-of-type(-n+2) .tip { top: auto; bottom: 44px; }
.title { font-weight: 600; margin: 0; } details { margin: 10px 0 0; font-size: .92rem; } summary { cursor: pointer; color: #1d6ac4; }
table { border-collapse: collapse; width: 100%; margin-top: 10px; font-variant-numeric: tabular-nums; } th, td { text-align: right; padding: 6px 0 6px 12px; border-bottom: 1px solid #e7e7e7; } th:first-child, td:first-child { text-align: left; padding-left: 0; } th { color: #555; font-weight: 600; vertical-align: bottom; }
@media (max-width: 600px) { main { padding: 32px 18px 56px; } h1 { font-size: 2rem; } .stats { gap: 12px; } .stats strong { font-size: 1.75rem; } .stats span { font-size: .82rem; line-height: 1.35; display: block; }
  .row, .axis { grid-template-columns: 118px 1fr; } .row { height: 56px; } .name { font-size: .82rem; line-height: 1.2; padding-right: 8px; } .bar, .track b { top: 16px; } .track b { font-size: .8rem; padding: 0 5px; } .axis { font-size: .74rem; } .lines { left: 118px; } .tip { left: 0; right: 0; max-width: none; top: 54px; } .row:nth-last-of-type(-n+2) .tip { bottom: 54px; } }'

head <- c('<!DOCTYPE html>', '<html lang="en">', '<head>', '<meta charset="utf-8">', '<meta name="viewport" content="width=device-width, initial-scale=1">', "<title>How Much of Next Year's Revenue Is Already on the Books? A Customer Revenue Forecast</title>", '<meta name="author" content="Peter Thompson">',
  sprintf("<meta name=\"description\" content=\"Existing customers should bring in %s of next year's revenue. A customer revenue forecast in PostgreSQL, R, Shiny, and Tableau, using two years of real orders.\">", pct(part_share[[1]])))
words <- function(x) gsub("'", "&rsquo;", x, fixed = TRUE)
writeLines(enc2utf8(c(words(head), "<style>", style, "</style>", "</head>", "<body>", "<main>", words(body), "</main>", "</body>", "</html>")), at("index.html"), useBytes = TRUE)

# The cover image, 1,600 by 480, the same shape as the other project covers
labels <- c("Existing customers", "New customers", "No customer number"); bars <- data.frame(who = factor(labels, rev(labels)), share = part_share)
cover <- ggplot(bars, aes(share, who)) + geom_col(aes(fill = share == max(share)), width = .62) + geom_text(aes(label = pct(share)), hjust = -.18, size = 8.2, fontface = "bold", colour = INK) +
  scale_fill_manual(values = c("#a9adb3", BLUE), guide = "none") + scale_x_continuous(limits = c(0, 78), expand = c(0, 0)) +
  labs(title = "How Much of Next Year\u2019s Revenue Is Already on the Books?", subtitle = sprintf("Where a %s revenue plan should come from", gbp_m(plan$total)), caption = "Forecast for a UK online gift seller, December 2011 to November 2012. Data: Online Retail II, UCI Machine Learning Repository.", x = NULL, y = NULL) +
  theme_minimal(base_size = 20) + theme(panel.grid = element_blank(), axis.text.x = element_blank(), axis.text.y = element_text(size = 19, colour = INK, hjust = 0, margin = margin(r = 14)), plot.title = element_text(size = 29, face = "bold", colour = INK),
    plot.subtitle = element_text(size = 18, colour = "#555555", margin = margin(b = 8)), plot.caption = element_text(size = 13.5, colour = "#666666", hjust = 0, margin = margin(t = 6)), plot.title.position = "plot", plot.caption.position = "plot",
    plot.margin = margin(14, 24, 10, 30), plot.background = element_rect(fill = "white", colour = NA))
ggsave(at("report", "portfolio_cover.png"), cover, width = 16, height = 4.8, dpi = 100)
cat("Wrote index.html and report/portfolio_cover.png\n")
