# The plan's arithmetic. The app, the tests, and the Excel file all use these functions.
# Author: Peter Thompson

load_plan <- function(folder = "data") {
  read <- function(name) read.csv(file.path(folder, name))
  totals <- read("totals.csv")
  p <- list(months = read("months.csv"), largest = read("largest.csv"), curve = read("new_customer_spending.csv"),
            methods = read("methods.csv"), trials = readRDS(file.path(folder, "trials.rds")))
  p$months$month <- as.Date(p$months$month)
  p <- c(p, as.list(setNames(totals$value, totals$name)))
  p$last_year <- p$known_last_year + p$unidentified_last_year
  p$first_year_spend <- round(sum(p$curve$spend), -1)          # shown as a round number in the app
  p$new_per_month <- p$new_customers / 12
  p
}

default_settings <- function(p) list(
  method = "recommended", retention = 0, frequency = 0, order_value = 0, lose_top = 0,
  new_per_month = p$new_per_month, first_year_spend = p$first_year_spend, cost_to_win = 250,
  growth = p$growth_start, margin = 40, margin_unidentified = 40, target = 10)

# Existing customers: start from the method's forecast, take out any large customers lost, add or
# remove points of last year's revenue, then apply changes in how often and how much they order.
existing_revenue <- function(s, p) {
  gone <- p$largest$rank <= s$lose_top
  forecast <- p$methods$existing[p$methods$id == s$method]
  base <- p$known_last_year - sum(p$largest$last_year[gone])
  orders <- (1 + s$frequency / 100) * (1 + s$order_value / 100)
  lost <- sum(p$largest[[s$method]][gone])
  list(forecast = forecast, lost = lost, base = base, orders = orders, point = base / 100 * orders,
       total = max(0, forecast - lost + base * s$retention / 100) * orders)
}

build_plan <- function(s, p) {
  e <- existing_revenue(s, p)
  scale <- c(existing = e$total / p$methods$existing[p$methods$id == "recommended"],
             new = s$new_per_month / p$new_per_month * s$first_year_spend / p$first_year_spend,
             unidentified = (1 + s$growth / 100) / (1 + p$growth_start / 100))
  m <- data.frame(month = p$months$month, last_year = p$months$last_year + p$months$unidentified_last_year,
                  existing = p$months$existing / sum(p$months$existing) * e$total, new = p$months$new * scale[["new"]],
                  unidentified = p$months$unidentified_last_year * (1 + s$growth / 100))
  m$total <- m$existing + m$new + m$unidentified
  trials <- p$trials$existing * scale[["existing"]] + p$trials$new * scale[["new"]] + p$trials$unidentified * scale[["unidentified"]]
  limits <- apply(trials, 2, quantile, probs = c(.05, .95), names = FALSE)
  m$lower <- limits[1, ]; m$upper <- limits[2, ]
  total <- sum(m$total); range <- quantile(rowSums(trials), c(.05, .95), names = FALSE)

  target <- p$last_year * (1 + s$target / 100); gap <- target - total
  new_customers <- s$new_per_month * 12
  per_new <- p$new_last_year / p$new_customers * s$first_year_spend / p$first_year_spend
  profit_curve <- cumsum(p$curve$spend) * s$first_year_spend / p$first_year_spend * s$margin / 100
  paid <- which(profit_curve >= s$cost_to_win)
  known <- sum(m$existing) + sum(m$new)
  profit <- known * s$margin / 100 + sum(m$unidentified) * s$margin_unidentified / 100
  list(months = m, existing = sum(m$existing), new = sum(m$new), unidentified = sum(m$unidentified), total = total,
       lower = range[1], upper = range[2], last_year = p$last_year, target = target, gap = gap,
       new_customers = new_customers, per_new = per_new, extra_new = if (per_new > 0) max(0, gap) / per_new else NA,
       point = e$point, extra_points = if (e$point > 0) max(0, gap) / e$point else NA,
       profit_curve = profit_curve, payback = if (length(paid)) paid[1] else NA,
       gross_profit = profit, cost_of_winning = new_customers * s$cost_to_win)
}

# Extra new customers needed if existing customers also keep a few more points of revenue.
ways_to_target <- function(plan, points = c(0, 1, 3, 5)) data.frame(
  points = points, revenue = points * plan$point,
  extra_new = if (plan$per_new > 0) ceiling(pmax(0, plan$gap - points * plan$point) / plan$per_new - 1e-9) else NA)

# From last year to the plan. "yours" marks steps that come from the user's assumptions.
build_bridge <- function(s, p) {
  plan <- build_plan(s, p); e <- existing_revenue(s, p)
  steps <- data.frame(
    step = c("Last Year", if (s$method == "lifetime") "Change Expected From Existing Customers" else "Revenue Existing Customers Don't Repeat", "Largest Customers Lost", "Retention and Order Changes",
             "New Customers, as Last Year", "New Customer Changes", "Growth, No Customer Number", "Plan"),
    amount = c(p$last_year, e$forecast - p$known_last_year, -e$lost, e$total - (e$forecast - e$lost),
               p$new_last_year, plan$new - p$new_last_year, plan$unidentified - p$unidentified_last_year, plan$total),
    kind = c("total", rep("change", 6), "total"),
    yours = c(FALSE, s$method != "recommended", TRUE, TRUE, FALSE, TRUE, s$growth != p$growth_start, FALSE))
  steps <- steps[steps$kind == "total" | abs(steps$amount) >= .5, ]
  end <- cumsum(ifelse(steps$step == "Plan", 0, steps$amount))
  steps$from <- ifelse(steps$kind == "total", 0, end - steps$amount); steps$to <- ifelse(steps$kind == "total", steps$amount, end)
  rownames(steps) <- NULL; steps
}

# Move one input at a time by the same small amount and see how far the plan moves.
what_matters <- function(s, p, size = 5) {
  start <- build_plan(s, p)$total
  move <- function(...) build_plan(modifyList(s, list(...)), p)$total - start
  more <- min(20, s$lose_top + 5)
  up <- c(move(retention = s$retention + size), move(frequency = (1 + s$frequency / 100) * (100 + size) - 100), move(new_per_month = s$new_per_month * (1 + size / 100)),
          move(first_year_spend = s$first_year_spend * (1 + size / 100)), move(growth = s$growth + size), NA)
  down <- c(move(retention = s$retention - size), move(frequency = (1 + s$frequency / 100) * (100 - size) - 100), move(new_per_month = s$new_per_month * (1 - size / 100)),
            move(first_year_spend = s$first_year_spend * (1 - size / 100)), move(growth = s$growth - size), move(lose_top = more))
  out <- data.frame(input = c("Revenue Kept From Existing Customers", "How Often or How Much They Order", "Number of New Customers", "First-Year Spend per New Customer",
                              "Growth, No Customer Number", if (s$lose_top > 0) sprintf("Losing %d More Large Customers", more - s$lose_top) else "Losing the 5 Largest Customers"),
                    words = c("The share of revenue kept from existing customers", "How often or how much existing customers order", "The number of new customers", "First-year spend per new customer",
                              "Growth in revenue with no customer number", if (s$lose_top > 0) sprintf("Losing %d more large customers", more - s$lose_top) else "Losing the 5 largest customers"),
                    change = c("5 points", "5%", "5%", "5%", "5 points", ""), up = up, down = down)
  out <- out[!(more == s$lose_top & is.na(out$up)), ]
  out[order(-pmax(abs(out$up), abs(out$down), na.rm = TRUE)), ]
}

pounds <- function(x, digits = 0) { r <- round(x, digits) + 0; paste0(ifelse(r < 0, "-", ""), "\u00a3", formatC(abs(r), format = "f", digits = max(0, digits), big.mark = ",")) }
short_pounds <- function(x) ifelse(abs(x) >= 999500, paste0(ifelse(x < 0, "-", ""), "\u00a3", formatC(abs(x) / 1e6, format = "f", digits = 2), " million"), pounds(x, -3))
plain <- function(x, digits = 0) formatC(round(x, digits) + 0, format = "f", digits = digits, big.mark = ",")

# The inputs that differ from the forecast's starting values, in words.
changed_settings <- function(s, p) {
  d <- default_settings(p); v <- character()
  add <- function(name, text) if (!isTRUE(all.equal(s[[name]], d[[name]]))) v <<- c(v, text)
  add("method", paste0("Method: ", p$methods$method[p$methods$id == s$method]))
  add("retention", sprintf("Change in retention: %+g points", s$retention))
  add("frequency", sprintf("Change in how often they order: %+g%%", s$frequency))
  add("order_value", sprintf("Change in average order value: %+g%%", s$order_value))
  add("lose_top", sprintf("Lose the %s", if (s$lose_top == 1) "largest customer" else paste(s$lose_top, "largest customers")))
  add("new_per_month", sprintf("New customers per month: %s", plain(s$new_per_month, if (s$new_per_month %% 1 == 0) 0 else 2)))
  add("first_year_spend", paste0("First-year spend per new customer: ", pounds(s$first_year_spend)))
  add("growth", sprintf("Growth in revenue with no customer number: %g%%", s$growth))
  v
}

# ---- Excel file, with working formulas ----
plan_workbook <- function(s, p) {
  plan <- build_plan(s, p); e <- existing_revenue(s, p)
  wb <- openxlsx::createWorkbook(creator = "Peter Thompson", title = "Customer Revenue Plan")
  style <- openxlsx::createStyle; add <- function(...) openxlsx::addStyle(wb, ..., gridExpand = TRUE, stack = TRUE)
  for (n in c("Summary", "Plan by Month", "Assumptions", "Forecast Data")) openxlsx::addWorksheet(wb, n, gridLines = FALSE)
  saved <- list()                                              # results for formula cells, so previews show numbers
  put <- function(sheet, x, row, col = 1) openxlsx::writeData(wb, sheet, x, startCol = col, startRow = row, colNames = FALSE)
  calc <- function(sheet, formula, value, row, col) {
    openxlsx::writeFormula(wb, sheet, formula, startCol = col, startRow = row)
    saved[[length(saved) + 1]] <<- data.frame(sheet = sheet, row = row, col = col, value = value)
  }
  heading <- style(textDecoration = "bold", fontSize = 14); head <- style(textDecoration = "bold", border = "bottom", wrapText = TRUE, valign = "bottom")
  right <- style(halign = "right"); money <- style(numFmt = "\u00a3#,##0;-\u00a3#,##0"); total <- style(textDecoration = "bold", border = "top"); quiet <- style(fontColour = "#666666", wrapText = TRUE, valign = "top")
  entry <- style(fontColour = "#1d4ed8", fgFill = "#eef5fd")

  # Assumptions
  a <- "Assumptions"; put(a, "Assumptions", 1); add(a, heading, 1, 1); put(a, "Change the blue cells. The other sheets update.", 2); add(a, quiet, 2, 1)
  put(a, t(c("Input", "Value", "What It Means")), 4); add(a, head, 4, 1:3)
  inputs <- list(
    list("Method Number", which(p$methods$id == s$method), "1 is Last Year Times Share Kept, 2 is Repeat Last Year, and 3 is Lifetime Value.", "0"),
    list("Change in Retention (Points)", s$retention, "Extra points of last year's revenue that existing customers keep.", "0.0"),
    list("Change in How Often They Order", s$frequency / 100, "Applies to existing customers.", "0.0%"),
    list("Change in Average Order Value", s$order_value / 100, "Applies to existing customers.", "0.0%"),
    list("Largest Customers Lost", s$lose_top, "From 0 to 20.", "0"),
    list("New Customers per Month", s$new_per_month, "Average for the year. Last year's was 132.25.", "0.00"),
    list("First-Year Spend per New Customer", s$first_year_spend, "Average revenue in the 12 months after the first order.", "\u00a3#,##0"),
    list("Growth, No Customer Number", s$growth / 100, "Growth from the same month last year.", "0.0%"),
    list("Revenue Target, Growth Over Last Year", s$target / 100, "Your target, not a forecast.", "0.0%"),
    list("Gross Margin, Known Customers", s$margin / 100, "An example. The data has no costs.", "0.0%"),
    list("Gross Margin, No Customer Number", s$margin_unidentified / 100, "An example. The data has no costs.", "0.0%"),
    list("Cost to Win a New Customer", s$cost_to_win, "An example. The data has no marketing costs.", "\u00a3#,##0"))
  for (i in seq_along(inputs)) { x <- inputs[[i]]; put(a, x[[1]], 4 + i); put(a, x[[2]], 4 + i, 2); put(a, x[[3]], 4 + i, 3); add(a, style(numFmt = x[[4]]), 4 + i, 2) }
  add(a, entry, 5:16, 2); add(a, quiet, 5:16, 3)

  # Forecast data
  f <- "Forecast Data"; put(f, "Forecast Data", 1); add(f, heading, 1, 1); put(f, "Saved forecasts and last year's totals. No order lines are included.", 2); add(f, quiet, 2, 1)
  put(f, t(c("Month", "Known Customers, Last Year", "No Customer Number, Last Year", "Existing Customers, Forecast", "New Customers, as Last Year")), 4)
  put(f, data.frame(p$months$month, p$months$last_year, p$months$unidentified_last_year, p$months$existing, p$months$new), 5)
  put(f, "Total", 17); for (j in 2:5) calc(f, sprintf("SUM(%1$s5:%1$s16)", LETTERS[j]), sum(p$months[[c("last_year", "unidentified_last_year", "existing", "new")[j - 1]]]), 17, j)
  put(f, t(c("Method Number", "Method", "Existing Customers, Forecast")), 19); put(f, data.frame(1:3, p$methods$method, p$methods$existing), 20)
  put(f, t(c("Largest Customers, by Rank", "Last Year", "Last Year Times Share Kept", "Repeat Last Year", "Lifetime Value")), 24)
  put(f, p$largest[c("rank", "last_year", "recommended", "repeated", "lifetime")], 25)
  put(f, t(c("Months Since First Order", "Average Spend per New Customer", "Gross Profit to Date")), 46); put(f, data.frame(p$curve$since, p$curve$spend), 47)
  put(f, "New Customers, Last Year", 60); put(f, p$new_customers, 60, 2); put(f, "First-Year Spend, Forecast", 61); put(f, p$first_year_spend, 61, 2)
  for (k in 1:12) calc(f, sprintf("SUM(B$47:B%d)*Assumptions!$B$11/$B$61*Assumptions!$B$14", 46 + k), plan$profit_curve[k], 46 + k, 3)
  put(f, "Existing Customers, Plan", 63)
  calc(f, "MAX(0,INDEX(C20:C22,Assumptions!B5)-SUMIF(A25:A44,\"<=\"&Assumptions!B9,INDEX(C25:E44,0,Assumptions!B5))+(B17-SUMIF(A25:A44,\"<=\"&Assumptions!B9,B25:B44))*Assumptions!B6/100)*(1+Assumptions!B7)*(1+Assumptions!B8)", plan$existing, 63, 2)
  put(f, "Value of One Point of Retention", 64)
  calc(f, "(B17-SUMIF(A25:A44,\"<=\"&Assumptions!B9,B25:B44))/100*(1+Assumptions!B7)*(1+Assumptions!B8)", plan$point, 64, 2)
  for (r in c(4, 19, 24, 46)) add(f, head, r, 1:5)
  add(f, money, c(5:17, 25:44), 2:5); add(f, money, 20:22, 3); add(f, money, 47:58, 2:3); add(f, money, c(61, 63, 64), 2); add(f, total, 17, 1:5); add(f, style(numFmt = "mmm yyyy", halign = "left"), 5:16, 1)
  add(f, style(numFmt = "#,##0"), 60, 2); add(f, style(halign = "left"), c(20:22, 25:44, 47:58), 1)

  # Plan by month
  m <- "Plan by Month"; put(m, "Revenue Plan by Month", 1); add(m, heading, 1, 1)
  put(m, "Low and high come from the app's 4,000 trials. They don't update when you change this file.", 2); add(m, quiet, 2, 1)
  put(m, t(c("Month", "Last Year", "Existing Customers", "New Customers", "No Customer Number", "Plan", "Low", "High")), 4); add(m, head, 4, 1:8)
  put(m, plan$months$month, 5)
  for (k in 1:12) { r <- 4 + k; x <- plan$months[k, ]
    calc(m, sprintf("'Forecast Data'!B%1$d+'Forecast Data'!C%1$d", r), x$last_year, r, 2)
    calc(m, sprintf("'Forecast Data'!D%d/'Forecast Data'!D$17*'Forecast Data'!B$63", r), x$existing, r, 3)
    calc(m, sprintf("'Forecast Data'!E%d*Assumptions!B$10*12/'Forecast Data'!B$60*Assumptions!B$11/'Forecast Data'!B$61", r), x$new, r, 4)
    calc(m, sprintf("'Forecast Data'!C%d*(1+Assumptions!B$12)", r), x$unidentified, r, 5)
    calc(m, sprintf("SUM(C%1$d:E%1$d)", r), x$total, r, 6) }
  put(m, data.frame(plan$months$lower, plan$months$upper), 5, 7); put(m, "Total", 17)
  sums <- c(plan$last_year, plan$existing, plan$new, plan$unidentified, plan$total)
  for (j in 2:6) calc(m, sprintf("SUM(%1$s5:%1$s16)", LETTERS[j]), sums[j - 1], 17, j)
  put(m, t(c(plan$lower, plan$upper)), 17, 7); add(m, money, 5:17, 2:8); add(m, total, 17, 1:8); add(m, style(numFmt = "mmm yyyy", halign = "left"), 5:16, 1); add(m, right, 4, 2:8)

  # Summary
  z <- "Summary"; put(z, "Customer Revenue Plan, December 2011 to November 2012", 1); add(z, heading, 1, 1)
  v <- changed_settings(s, p)
  put(z, if (length(v)) paste0("Uses your assumptions. ", paste(v, collapse = ". "), ".") else "Uses the forecast's starting values.", 2)
  lines <- list(
    list("Last Year", "'Plan by Month'!B17", plan$last_year, "\u00a3#,##0"), list("Plan", "'Plan by Month'!F17", plan$total, "\u00a3#,##0"),
    list("Change From Last Year", "B5/B4-1", plan$total / plan$last_year - 1, "0.0%"), list("Target", "B4*(1+Assumptions!B13)", plan$target, "\u00a3#,##0"),
    list("Gap to Target (Negative Means Above Target)", "B7-B5", plan$gap, "\u00a3#,##0;-\u00a3#,##0"),
    list("Extra New Customers Needed", "IF(B8<=0,0,ROUNDUP(B8/('Plan by Month'!D17/(Assumptions!B10*12)),0))", ceiling(plan$extra_new - 1e-9), "#,##0"),
    list("Or Extra Points of Revenue Kept", "MAX(0,B8)/'Forecast Data'!B64", plan$extra_points, "0.0"),
    list("Gross Profit, at Your Margins", "('Plan by Month'!C17+'Plan by Month'!D17)*Assumptions!B14+'Plan by Month'!E17*Assumptions!B15", plan$gross_profit, "\u00a3#,##0"),
    list("Cost of Winning New Customers", "Assumptions!B10*12*Assumptions!B16", plan$cost_of_winning, "\u00a3#,##0"),
    list("Payback, in Months (0 Means More Than 12)", "IFERROR(MATCH(TRUE,INDEX('Forecast Data'!C47:C58>=Assumptions!B16,0),0),0)", if (is.na(plan$payback)) 0 else plan$payback, "0"))
  put(z, t(c("Measure", "Value")), 3); add(z, head, 3, 1:2); add(z, right, 3, 2)
  for (i in seq_along(lines)) { x <- lines[[i]]; put(z, x[[1]], 3 + i); calc(z, x[[2]], x[[3]], 3 + i, 2); add(z, style(numFmt = x[[4]]), 3 + i, 2) }
  put(z, "By Peter Thompson. Data: Chen, D. (2012). Online Retail II. UCI Machine Learning Repository. https://doi.org/10.24432/C5CG6D (CC BY 4.0).", 15)
  put(z, "The range and the plan rest on one full year-to-year comparison. Margins and the cost to win a customer are your assumptions, not findings.", 16); add(z, quiet, c(2, 15, 16), 1)
  openxlsx::setColWidths(wb, z, 1:2, c(62, 18)); openxlsx::setColWidths(wb, m, 1:8, c(12, rep(15, 7))); openxlsx::setColWidths(wb, a, 1:3, c(40, 14, 78)); openxlsx::setColWidths(wb, f, 1:5, c(32, 30, 28, 28, 28))
  for (n in c(m, a, f)) openxlsx::freezePane(wb, n, firstActiveRow = 5)
  for (n in names(wb)) openxlsx::pageSetup(wb, n, orientation = "landscape", fitToWidth = TRUE, fitToHeight = FALSE)

  # Store each formula's result beside it, so the file shows numbers before Excel recalculates.
  saved <- do.call(rbind, saved)
  for (n in unique(saved$sheet)) { d <- wb$worksheets[[match(n, names(wb))]]$sheet_data; x <- saved[saved$sheet == n, ]
    at <- match(paste(x$row, x$col), paste(d$rows, d$cols)); d$v[at] <- format(x$value, digits = 15, scientific = FALSE, trim = TRUE); d$t[at] <- 0L }
  wb
}
