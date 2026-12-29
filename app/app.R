# Revenue Plan Builder (Shiny)
# Author: Peter Thompson
# Run from the project folder: Rscript -e 'shiny::runApp("app")'
# The app reads only the saved forecasts in data/. It holds no order lines and refits nothing.

library(shiny); library(bslib)
source("plan_functions.R")
P <- load_plan("data"); START <- default_settings(P)
TYPES <- data.frame(id = c("existing", "new", "unidentified"), name = c("Existing Customers", "New Customers", "No Customer Number"), color = c("#257de0", "#f47230", "#00b894"))
LIMITS <- list(retention = c(-20, 20), frequency = c(-20, 20), order_value = c(-20, 20), lose_top = c(0, 20), new_per_month = c(0, 1000), first_year_spend = c(0, 20000),
               cost_to_win = c(0, 20000), growth = c(-20, 50), margin = c(0, 100), margin_unidentified = c(0, 100), target = c(-10, 30))

# ---- Pieces of the page ----
signed <- function(x) paste0(ifelse(round(x) > 0, "+", ""), pounds(x))
hint <- function(...) div(class = "hint", ...)
note <- function(kind, ...) div(class = paste("note", kind), role = "status", ...)
badge <- function(yours) span(class = paste("badge-kind", if (yours) "yours"), if (yours) "Your Assumptions" else "Forecast")
box <- function(label, value, detail = NULL, yours = FALSE, lead = FALSE) div(class = paste("result", if (lead) "lead"),
  div(class = "result-label", label), div(class = "result-value", value), div(class = "result-note", detail), badge(yours))
boxes <- function(...) div(class = "results", ...)
data_table <- function(head, rows, caption, bold_last = FALSE) div(class = "table-responsive", tabindex = "0", tags$table(class = paste("table plan-table", if (bold_last) "bold-last"),
  tags$caption(class = "visually-hidden", caption), tags$thead(tags$tr(lapply(head, tags$th, scope = "col"))), tags$tbody(lapply(rows, function(r) tags$tr(lapply(r, tags$td))))))
legend <- function(names, colors, ...) div(class = "key", Map(function(n, k) span(span(class = "dot", style = paste0("background:", k)), n), names, colors), ...)

# Columns by month. Each column is a stack, with an optional line for the range.
column_chart <- function(labels, stacks, colors, tips, describe, lower = NULL, upper = NULL, line = NULL, line_name = NULL, axis = pounds) {
  top <- max(rowSums(stacks), upper, line, 1); ticks <- pretty(c(0, top), 4); top <- max(ticks); at <- function(v) sprintf("%.3f%%", 100 * v / top)
  div(class = "columns", role = "img", `aria-label` = describe,
    div(class = "plot", lapply(ticks, function(t) div(class = "grid-line", style = paste0("bottom:", at(t)), span(axis(t)))),
      div(class = "cols", lapply(seq_along(labels), function(i) div(class = paste("col-slot", if (i > length(labels) / 2) "late"), tabindex = "0",
        div(class = "stack", lapply(rev(seq_along(colors)), function(j) div(class = "part", style = sprintf("height:%s;background:%s", at(max(0, stacks[i, j])), colors[j])))),
        if (!is.null(lower)) div(class = "range-line", style = sprintf("bottom:%s;height:%s", at(lower[i]), at(upper[i] - lower[i]))),
        div(class = "tip", tips[[i]])))),
      if (!is.null(line)) div(class = "target-line", style = paste0("bottom:", at(line)), span(line_name))),
    div(class = "col-names", lapply(labels, span)))
}
bridge_chart <- function(b) {
  top <- max(b$from, b$to); at <- function(v) sprintf("%.3f%%", 100 * v / top)
  div(class = "rows", lapply(seq_len(nrow(b)), function(i) { x <- b[i, ]; color <- if (x$kind == "total") "#6b7280" else if (x$amount > 0) "#257de0" else "#ec4647"
    div(class = "row-line", div(class = "row-name", x$step, if (x$yours) badge(TRUE)),
      div(class = "row-track", div(class = "row-bar", style = sprintf("left:%s;width:%s;background:%s", at(min(x$from, x$to)), at(abs(x$to - x$from)), color))),
      div(class = "row-value", if (x$kind == "total") pounds(x$amount) else signed(x$amount))) }))
}
matters_chart <- function(m) {
  top <- max(abs(m$up), abs(m$down), 1, na.rm = TRUE); size <- function(v) sprintf("%.3f%%", 50 * abs(v) / top)
  bar <- function(v, color) if (!is.na(v)) div(class = "row-bar", style = sprintf("%s:50%%;width:%s;background:%s", if (v < 0) "right" else "left", size(v), color))
  div(class = "rows middle", lapply(seq_len(nrow(m)), function(i) { x <- m[i, ]
    div(class = "row-line", div(class = "row-name", x$input, if (nzchar(x$change)) div(class = "row-small", paste("Moved by", x$change))),
      div(class = "row-track", bar(x$up, "#257de0"), bar(x$down, "#f47230")),
      div(class = "row-value", if (is.na(x$up)) pounds(x$down) else paste0("\u00b1", pounds(max(abs(x$up), abs(x$down)))))) }))
}

css <- "
body{font-family:system-ui,-apple-system,'Segoe UI',Roboto,sans-serif;color:#191919}
.app-head{padding:1rem 1.5rem .9rem;border-bottom:1px solid #e3e5e8;width:100%}.app-title{font-size:1.25rem;font-weight:650;margin:0}.app-sub{color:#595959;font-size:.85rem}
.hint{color:#595959;font-size:.8rem;line-height:1.35;margin:-.55rem 0 1rem}.shiny-input-container{margin-bottom:.8rem}.control-label{font-weight:550;font-size:.9rem}
.results{display:grid;grid-template-columns:repeat(auto-fit,minmax(175px,1fr));gap:.75rem;margin:1rem 0}
.result{border:1px solid #e3e5e8;border-radius:.6rem;padding:.8rem 1rem;background:#fff}.result.lead{border-color:#257de0;background:#f3f8fe}
.result-label{font-size:.8rem;color:#555}.result-value{font-size:1.45rem;font-weight:650;line-height:1.3;font-variant-numeric:tabular-nums}.result-note{font-size:.8rem;color:#595959;margin-bottom:.4rem}
.badge-kind{display:inline-block;font-size:.7rem;font-weight:600;padding:.05rem .45rem;border-radius:1rem;background:#eceef1;color:#444;white-space:nowrap}.badge-kind.yours{background:#fff0d6;color:#7a4a00}
.note{border-radius:.5rem;padding:.65rem .9rem;margin:.75rem 0;font-size:.9rem;border-left:4px solid}.note.changed{background:#fff8eb;border-color:#d28e05}.note.warn{background:#fdf1f0;border-color:#c93636}.note ul{margin:.25rem 0 0;padding-left:1.1rem}
.plan-table{font-variant-numeric:tabular-nums;font-size:.9rem;margin-bottom:.5rem}.plan-table th{font-weight:600;color:#555;font-size:.8rem;vertical-align:bottom}
.plan-table th:not(:first-child),.plan-table td:not(:first-child){text-align:right}.plan-table.bold-last tr:last-child td{font-weight:650;border-top:2px solid #bbb}
h2{font-size:1.2rem;font-weight:650;margin-top:1rem}h3{font-size:1rem;font-weight:650;margin-top:1.6rem}.read{max-width:46rem}
.key{display:flex;flex-wrap:wrap;gap:.25rem 1.25rem;font-size:.85rem;margin:.5rem 0;color:#444}.dot{display:inline-block;width:.7rem;height:.7rem;border-radius:50%;margin-right:.4rem;vertical-align:-1px}
.dash{display:inline-block;width:2px;height:.9rem;background:#191919;margin-right:.45rem;vertical-align:-2px}
.columns{margin:.5rem 0 1rem}.plot{position:relative;height:270px;margin:1rem 0 0 4.2rem;border-bottom:1px solid #9aa0a6}
.grid-line{position:absolute;left:0;right:0;border-top:1px solid #ececec}.grid-line span{position:absolute;right:calc(100% + .5rem);top:-.6rem;font-size:.75rem;color:#595959;white-space:nowrap}
.cols{position:absolute;inset:0;display:flex}.col-slot{position:relative;flex:1;height:100%;display:flex;justify-content:center;outline-offset:-2px}
.stack{width:min(26px,68%);height:100%;display:flex;flex-direction:column;justify-content:flex-end;gap:2px}.part:first-child{border-radius:4px 4px 0 0}
.range-line{position:absolute;left:50%;width:2px;margin-left:-1px;background:#191919}.range-line::before,.range-line::after{content:'';position:absolute;left:-3px;width:8px;height:2px;background:#191919}.range-line::before{top:0}.range-line::after{bottom:0}
.tip{display:none;position:absolute;bottom:40%;left:60%;z-index:5;background:#fff;border:1px solid #cfd3d8;border-radius:.4rem;box-shadow:0 3px 12px rgba(0,0,0,.12);padding:.5rem .7rem;font-size:.8rem;white-space:nowrap;pointer-events:none}
.late .tip{left:auto;right:60%}.col-slot:hover .tip,.col-slot:focus .tip{display:block}.col-slot:hover{background:rgba(0,0,0,.035)}
.tip table td{padding:0 0 0 .9rem;text-align:right;font-variant-numeric:tabular-nums}.tip table td:first-child{padding:0;text-align:left}
.col-names{display:flex;margin-left:4.2rem;font-size:.75rem;color:#595959}.col-names span{flex:1;text-align:center;padding-top:.3rem}
.target-line{position:absolute;left:0;right:0;border-top:1.5px dashed #595959}.target-line span{position:absolute;left:.25rem;bottom:.15rem;font-size:.75rem;color:#444;background:rgba(255,255,255,.85);padding:0 .2rem}
.rows{margin:1rem 0}.row-line{display:grid;grid-template-columns:minmax(11rem,17rem) 1fr 7rem;gap:.9rem;align-items:center;min-height:2.5rem;font-size:.9rem}.row-name .badge-kind{margin-left:.4rem}.row-small{font-size:.78rem;color:#595959}
.row-track{position:relative;height:1.35rem}.row-bar{position:absolute;top:0;bottom:0;border-radius:3px;min-width:2px}.middle .row-track::before{content:'';position:absolute;left:50%;top:-.5rem;bottom:-.5rem;border-left:1px solid #9aa0a6}
.row-value{text-align:right;font-variant-numeric:tabular-nums;font-weight:550}.recalculating{opacity:.55;transition:opacity .2s}
@media(max-width:575px){.bslib-sidebar-layout>.collapse-toggle{width:auto!important;padding:0 .75rem;display:flex;align-items:center;gap:.5rem;font-size:.95rem;font-weight:600;white-space:nowrap}
.bslib-sidebar-layout.sidebar-collapsed>.collapse-toggle::after{content:'Change the Inputs'}.bslib-sidebar-layout:not(.sidebar-collapsed)>.collapse-toggle::after{content:'Show the Results'}}
@media(max-width:700px){.plot,.col-names{margin-left:3.4rem}.row-line{grid-template-columns:1fr auto;gap:.15rem .75rem;padding:.35rem 0}.row-track{grid-column:1/3;grid-row:2}.col-names{font-size:.65rem}.result-value{font-size:1.25rem}.results{grid-template-columns:repeat(auto-fit,minmax(140px,1fr))}}
"
percent_slider <- function(id, label, post = "%", step = 1) sliderInput(id, label, LIMITS[[id]][1], LIMITS[[id]][2], START[[id]], step, post = post, ticks = FALSE)
number_box <- function(id, label, step) numericInput(id, label, START[[id]], LIMITS[[id]][1], LIMITS[[id]][2], step)

# ---- Page ----
ui <- page_sidebar(
  window_title = "Revenue Plan Builder", theme = bs_theme(version = 5, primary = "#1d6ac4"), fillable = FALSE, lang = "en",
  title = div(class = "app-head", h1(class = "app-title", "Revenue Plan Builder"), div(class = "app-sub", "A UK online gift seller's plan for December 2011 to November 2012. By Peter Thompson.")),
  tags$head(tags$style(HTML(css)), tags$link(rel = "icon", href = "data:,"), tags$meta(name = "author", content = "Peter Thompson")),
  sidebar = sidebar(width = 340, open = "desktop",
    actionButton("reset", "Reset All Inputs", class = "btn-sm btn-outline-secondary"),
    accordion(open = c("Existing Customers", "New Customers"),
      accordion_panel("Existing Customers",
        percent_slider("retention", "Change in Retention", " points"), hint("Extra points of last year's revenue that existing customers keep. The forecast is 80.4 points."),
        percent_slider("frequency", "Change in How Often They Order"), hint("Raises or lowers the number of orders from existing customers."),
        percent_slider("order_value", "Change in Average Order Value"), hint("Raises or lowers how much existing customers spend on each order.")),
      accordion_panel("Large Accounts",
        percent_slider("lose_top", "Largest Customers Lost", ""), hint("Removes this many of last year's biggest customers from the plan.")),
      accordion_panel("New Customers",
        number_box("new_per_month", "New Customers per Month", 1), hint("The average for the year. Last year's was 132.25 a month, or 1,587 in total."),
        number_box("first_year_spend", "First-Year Spend per New Customer (\u00a3)", 10), hint("Average revenue in the 12 months after a customer's first order."),
        number_box("cost_to_win", "Cost to Win Each New Customer (\u00a3)", 10), hint("An example, because the data has no marketing costs. Enter your own.")),
      accordion_panel("Revenue With No Customer Number",
        percent_slider("growth", "Growth From Last Year"), hint("The forecast is 16%, halfway between no growth and last year's 32%.")),
      accordion_panel("Finance",
        percent_slider("target", "Revenue Target, Growth Over Last Year"), hint("The growth you want, not a forecast."),
        percent_slider("margin", "Gross Margin, Known Customers"), hint("An example, because the data has no costs. Enter your own."),
        percent_slider("margin_unidentified", "Gross Margin, No Customer Number"), hint("A separate example, because these orders may earn a different margin.")),
      accordion_panel("Forecast Method",
        radioButtons("method", span(class = "visually-hidden", "Forecast Method"), setNames(P$methods$id, P$methods$method), START$method),
        hint("How the plan forecasts existing customers. The first option corrects for how far every method missed in testing. Machine learning isn't offered, because it could only be tested 6 months ahead.")))),
  uiOutput("changed"), uiOutput("headline"),
  navset_underline(id = "tab",
    nav_panel("Revenue Plan", h2("Revenue by Month"), uiOutput("months"),
      downloadButton("excel", "Download the Plan in Excel", class = "btn-primary btn-sm", icon = NULL), hint(style = "margin-top:.4rem", "The file has working formulas, so you can keep changing the inputs in Excel.")),
    nav_panel("Bridge", h2("From Last Year to the Plan"), uiOutput("bridge")),
    nav_panel("Reach the Target", uiOutput("reach")),
    nav_panel("What Matters Most", h2("Which Input Changes the Plan Most?"), p(class = "read", "Each bar shows how far the yearly plan moves when one input changes by 5% or 5 points, starting from your settings. One more bar shows the effect of losing large customers."), uiOutput("matters")),
    nav_panel("About", div(class = "read", h2("How It Works"),
      p("The plan adds three kinds of revenue. ", strong("Existing customers"), " ordered before December 2011. ", strong("New customers"), " order for the first time during the year. ", strong("No customer number"), " covers real orders that can't be tied to a customer."),
      tags$ul(tags$li("Existing customers: last year's revenue times the share customers kept in the one full year that can be checked. Large accounts kept 81.9% and small accounts kept 77.4%."),
        tags$li("New customers: last year's pattern, repeated."), tags$li("No customer number: the same month last year, plus growth."),
        tags$li("Ranges: the middle 90% of 4,000 trials that redraw the customers at random and move revenue between months. They don't cover errors in your assumptions.")),
      h3("How the Methods Did in Testing"), p("Each method forecast 12 months from December 1, 2010, using only what was known on that date. All of them ran too high."),
      data_table(c("Method", "Error in Total Revenue"), Map(function(m, e) list(m, sprintf("%+.1f%%", e)), P$methods$method[-1], P$methods$test_error[-1]), "Error in total revenue for each method in the 12-month test"),
      p("Last Year Times Share Kept uses the result of that same test, so it can't be checked over a full year."),
      h3("What It Can't Tell You"), tags$ul(tags$li("This is one UK gift seller, from 2009 to 2011. Its retention isn't a guide to other businesses."), tags$li("With two years of data, there is only one full year-to-year comparison."),
        tags$li("A lost customer is one with no more recorded orders. They may have moved to a different account number."), tags$li("The data has no costs, marketing spending, or reasons for leaving. Margins and the cost to win a customer are your assumptions."),
        tags$li("The year after the data ends can't be checked.")),
      h3("Data"), p("Chen, D. (2012). Online Retail II [Dataset]. UCI Machine Learning Repository. ", a("doi.org/10.24432/C5CG6D", href = "https://doi.org/10.24432/C5CG6D", target = "_blank", rel = "noopener"),
        ". Used under CC BY 4.0. Revenue is product sales, net of cancellations and discounts. The app holds only forecasts and totals, with no order lines or customer numbers."))))
)

server <- function(input, output, session) {
  raw <- reactive({ req(input$method)
    s <- START; s$method <- input$method
    for (n in names(LIMITS)) { v <- input[[n]]; if (length(v) == 1 && is.finite(v)) s[[n]] <- min(max(v, LIMITS[[n]][1]), LIMITS[[n]][2]) }
    s })
  settings <- debounce(raw, 350)
  plan <- reactive(build_plan(settings(), P))
  changes <- reactive(changed_settings(settings(), P)); yours <- reactive(length(changes()) > 0)

  observeEvent(input$reset, {
    for (n in setdiff(names(LIMITS), c("new_per_month", "first_year_spend", "cost_to_win"))) updateSliderInput(session, n, value = START[[n]])
    for (n in c("new_per_month", "first_year_spend", "cost_to_win")) updateNumericInput(session, n, value = START[[n]])
    updateRadioButtons(session, "method", selected = START$method)
  })

  output$changed <- renderUI({ s <- settings(); error <- P$methods$test_error[P$methods$id == s$method]
    tagList(if (yours()) note("changed", strong("These results use your assumptions, not only the forecast."), tags$ul(lapply(changes(), tags$li))),
      if (!is.na(error)) note("warn", sprintf("This method ran %.1f%% too high in the 12-month test, and this plan doesn't correct for that.", error))) })

  output$headline <- renderUI({ b <- plan(); s <- settings()
    boxes(box("Planned Revenue", short_pounds(b$total), paste("Range:", short_pounds(b$lower), "to", short_pounds(b$upper)), yours(), TRUE),
      box("Change From Last Year", sprintf("%+.1f%%", 100 * (b$total / b$last_year - 1)), paste("Last year:", short_pounds(b$last_year)), yours()),
      box(if (b$gap > 0) "Gap to Target" else "Above Target", short_pounds(abs(b$gap)), sprintf("Target: %s (%+g%%)", short_pounds(b$target), s$target), TRUE),
      box("From Existing Customers", sprintf("%.0f%%", 100 * b$existing / b$total), paste(short_pounds(b$existing), "of the plan"), yours())) })

  output$months <- renderUI({ b <- plan(); m <- b$months
    tips <- lapply(1:12, function(i) tagList(strong(format(m$month[i], "%B %Y")), tags$table(
      lapply(3:1, function(j) tags$tr(tags$td(TYPES$name[j]), tags$td(pounds(m[[TYPES$id[j]]][i])))), tags$tr(tags$td(strong("Total")), tags$td(strong(pounds(m$total[i])))),
      tags$tr(tags$td("Range"), tags$td(paste(pounds(m$lower[i]), "to", pounds(m$upper[i])))))))
    peak <- which.max(m$total)
    tagList(badge(yours()), legend(TYPES$name, TYPES$color, span(span(class = "dash"), "Range for the Total")),
      column_chart(format(m$month, "%b"), as.matrix(m[TYPES$id]), TYPES$color, tips, sprintf("Planned revenue by month. The highest month is %s, at %s. The table below has every value.", format(m$month[peak], "%B %Y"), pounds(m$total[peak])),
        m$lower, m$upper, axis = function(v) if (v >= 1e6) paste0("\u00a3", v / 1e6, "M") else if (v == 0) "\u00a30" else paste0("\u00a3", v / 1e3, "K")),
      data_table(c("Month", "Existing Customers", "New Customers", "No Customer Number", "Plan", "Low", "High", "Last Year"),
        c(lapply(1:12, function(i) c(format(m$month[i], "%b %Y"), pounds(unlist(m[i, c("existing", "new", "unidentified", "total", "lower", "upper", "last_year")])))),
          list(c("Total", pounds(c(b$existing, b$new, b$unidentified, b$total, b$lower, b$upper, b$last_year))))), "Revenue plan by month", TRUE),
      hint(style = "margin-top:0", "Low and high for the year aren't the sums of the months, because every month is unlikely to run low or high together.")) })

  output$bridge <- renderUI({ b <- build_bridge(settings(), P); kept <- b$amount[b$step == "Revenue Existing Customers Don't Repeat"]
    tagList(badge(yours()), if (length(kept)) p(class = "read", style = "margin-top:.5rem", sprintf("Before any changes of yours, existing customers are expected to spend %s less than all known customers spent last year.", short_pounds(-kept))),
      legend(c("Yearly Total", "Adds Revenue", "Removes Revenue"), c("#6b7280", "#257de0", "#ec4647")), bridge_chart(b)) })

  output$reach <- renderUI({ b <- plan(); s <- settings(); w <- ways_to_target(b)
    top <- if (b$gap > 0) tagList(
        p(class = "read", sprintf("The plan is %s short of your target. Either change below would close the gap by itself.", short_pounds(b$gap))),
        boxes(box("Your Target", short_pounds(b$target), sprintf("Last year %+g%%", s$target), TRUE), box("Gap to Target", short_pounds(b$gap), paste("Plan:", short_pounds(b$total)), TRUE, TRUE),
          box("Extra New Customers Needed", if (is.na(b$extra_new)) "Not Possible" else plain(w$extra_new[1]), sprintf("On top of %s in the plan", plain(b$new_customers)), TRUE),
          box("Or Extra Points of Revenue Kept", if (is.na(b$extra_points)) "Not Possible" else plain(b$extra_points, 1), paste("Each point is worth", pounds(b$point)), TRUE)),
        h3("A Mix of Both"), p(class = "read", "If existing customers also keep a few more points of last year's revenue, fewer new customers are needed."),
        data_table(c("Extra Points of Revenue Kept", "Revenue Added", "Extra New Customers Still Needed"), lapply(seq_len(nrow(w)), function(i) list(w$points[i], pounds(w$revenue[i]), if (is.na(w$extra_new[i])) "Not possible" else plain(w$extra_new[i]))), "Ways to reach the target"))
      else tagList(p(class = "read", sprintf("The plan is %s above your target.", short_pounds(-b$gap))),
        boxes(box("Your Target", short_pounds(b$target), sprintf("Last year %+g%%", s$target), TRUE), box("Above Target", short_pounds(-b$gap), paste("Plan:", short_pounds(b$total)), TRUE, TRUE)))
    paid <- if (is.na(b$payback)) "More Than 12 Months" else if (b$payback == 1) "1 Month" else paste(b$payback, "Months")
    tagList(h2("What It Would Take to Reach the Target"), top, h2("Payback on a New Customer"),
      p(class = "read", "Payback is how many months of gross profit it takes to recover the cost of winning one new customer. It rests on the margin and cost you enter."),
      boxes(box("Payback", paid, sprintf("At %s per customer and a %g%% margin", pounds(s$cost_to_win), s$margin), TRUE, TRUE), box("Gross Profit in the Plan", short_pounds(b$gross_profit), "At the margins you entered", TRUE),
        box("Cost of Winning New Customers", short_pounds(b$cost_of_winning), sprintf("%s customers at %s", plain(b$new_customers), pounds(s$cost_to_win)), TRUE)),
      h3("Gross Profit to Date per New Customer"),
      column_chart(as.character(1:12), matrix(b$profit_curve, 12), "#f47230", lapply(1:12, function(k) tagList(strong(paste("Month", k)), div(pounds(b$profit_curve[k]), " to date"))),
        sprintf("Gross profit to date per new customer, by month. It reaches %s by month 12. The cost to win a customer is %s.", pounds(b$profit_curve[12]), pounds(s$cost_to_win)), line = s$cost_to_win, line_name = paste("Cost to Win:", pounds(s$cost_to_win))),
      hint(style = "margin-top:0", "Months since the first order, counting the month of that order as 1. The later months rest on few customers: only 76 were followed for all 12.")) })

  output$matters <- renderUI({ m <- what_matters(settings(), P)
    tagList(badge(TRUE), legend(c("Input Goes Up", "Input Goes Down or Customers Are Lost"), c("#257de0", "#f47230")), matters_chart(m),
      p(class = "read", sprintf("%s would change the plan the most.", m$words[1]), "The bars compare equal-sized moves. They don't show how likely each one is."))})

  output$excel <- downloadHandler("revenue_plan.xlsx", function(file) openxlsx::saveWorkbook(plan_workbook(raw(), P), file, overwrite = TRUE))
  outputOptions(output, "excel", suspendWhenHidden = FALSE)
}

shinyApp(ui, server)
