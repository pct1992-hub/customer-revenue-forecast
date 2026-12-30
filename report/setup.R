# Shared by the full report and the one-page summary: saved results, chart style, and number formats.
# Author: Peter Thompson
library(ggplot2); library(knitr)
root <- if (dir.exists("../outputs")) ".." else "."
at <- function(...) file.path(root, ...)
read <- function(name, folder = "outputs") read.csv(at(folder, name), check.names = FALSE, fileEncoding = "UTF-8")
source(at("app", "plan_functions.R"))                                   # the app's own arithmetic, so the report and the app agree

APP <- "https://pct1992-revenue-plan-builder.share.connect.posit.cloud/"
DASHBOARD <- "https://public.tableau.com/app/profile/peter.thompson3425/viz/CustomerHealth_17985899414070/CustomerGroups"
CODE <- "https://github.com/pct1992-hub/customer-revenue-forecast"

BLUE <- "#257de0"; ORANGE <- "#f47230"; GREEN <- "#00b894"; RED <- "#ec4647"; TOTAL <- "#6b7280"; INK <- "#191919"; QUIET <- "#595959"
theme_set(theme_minimal(base_size = 11) + theme(text = element_text(colour = INK), axis.text = element_text(colour = QUIET, size = 9.5),
  axis.title = element_text(colour = QUIET, size = 9.5), panel.grid.minor = element_blank(), panel.grid.major.y = element_blank(),
  panel.grid.major.x = element_line(colour = "#e7e7e7"), legend.position = "top", legend.justification = "left", legend.title = element_blank(),
  legend.text = element_text(size = 9.5), plot.margin = margin(4, 12, 4, 4)))

near <- function(x, d = 0) round(x + sign(x) * 1e-9, d) + 0
gbp <- function(x, d = 0) { r <- near(x, d); paste0(ifelse(r < 0, "-", ""), "\u00a3", formatC(abs(r), format = "f", digits = max(0, d), big.mark = ",")) }
gbp_k <- function(x) gbp(x, -3)                                         # to the nearest thousand
gbp_m <- function(x) paste0("\u00a3", formatC(near(x / 1e6, 2), format = "f", digits = 2), " million")
gbp_short <- function(x) ifelse(abs(x) >= 999500, paste0(ifelse(x < 0, "-", ""), "\u00a3", formatC(near(abs(x) / 1e6, 2), format = "f", digits = 2), "M"), paste0(ifelse(x < 0, "-", ""), "\u00a3", near(abs(x) / 1e3), "K"))
signed <- function(x, f = gbp) paste0(ifelse(x > 0, "+", ""), f(x))
num <- function(x) formatC(near(x), format = "f", digits = 0, big.mark = ",")
pct <- function(x, d = 0) paste0(formatC(near(x, d), format = "f", digits = d), "%")
show <- function(d, align) kable(d, align = align, row.names = FALSE)

# ---- Results ----
p <- load_plan(at("app", "data")); s <- default_settings(p); plan <- build_plan(s, p)
parts <- read("29_plan_summary.csv"); goal <- with(read("30_target_gap.csv"), setNames(value, measure))
bridge <- read("24_revenue_bridge.csv"); keep <- read("25_retention_measures.csv"); years <- read("14_revenue_by_year.csv")
top <- read("15_customer_concentration.csv"); tests <- read("27_method_tests.csv"); warning_sign <- read("31_falling_chance_test.csv")
chances <- read("32_chance_test.csv"); steps <- read("12_cleaning_steps.csv"); load_check <- read("04_check_load.csv")
customers <- read("customers.csv", "data/processed"); contact <- read("contact.csv", "data/processed/tableau")

part <- function(type, col = "amount") parts[parts$revenue_type == type, col]
step_of <- function(n, col = "Amount") bridge[bridge$Step == n, col]
kept <- function(group, col) keep[keep$Group == group, col]
share <- function(group, year = "Year 2") top[top$Year == year & top$Group == group, "% of Known-Customer Revenue"]
matters <- what_matters(s, p); ways <- ways_to_target(plan)
lose_5 <- -matters$down[matters$input == "Losing the 5 Largest Customers"]; move <- function(x) matters$up[matters$input == x]
error_12 <- function(m) tests$error_pct[tests$horizon == 12 & tests$method == m]
over_6 <- function(m, col = "error_pct", f = function(x) mean(abs(x))) f(tests[tests$horizon == 6 & tests$method == m, col])
active <- customers[customers$revenue_last_year > 0, ]; unlikely <- active[active$chance_of_returning < .5, ]
loaded <- function(item) as.numeric(load_check$Loaded[load_check$Item == item])
contact$`At Risk` <- contact$`Past Spending` * contact$`Points Lost` / 100
listed <- contact[contact$`Past Spending` >= 2000 & contact$`Points Lost` >= 10, ]; listed <- listed[order(-listed$`At Risk`), ]
flagged <- warning_sign[warning_sign$`Spent at Least` == 1000 & warning_sign$`Chance of Returning` == "Fell 10 Points or More", ]
steady <- warning_sign[warning_sign$`Spent at Least` == 1000 & warning_sign$`Chance of Returning` == "Did Not Fall", ]
known <- setNames(years$`With Customer Number`, years$Year); all_revenue <- setNames(years$`Net Revenue`, years$Year); other <- setNames(years$`No Customer Number`, years$Year)
fall <- sum(plan$months$total[plan$months$month >= as.Date("2012-09-01")]) / plan$total

# ---- Claims made in words. Neither report builds if one of them stops being true. ----
stopifnot(abs(plan$total - part("Total")) < 5, abs(plan$gap - goal[["Gap to Target"]]) < 5, round(plan$extra_new) == round(goal[["Extra New Customers Needed"]]),
  nrow(listed) == 192, known[["Year 2"]] < known[["Year 1"]], other[["Year 2"]] - other[["Year 1"]] > all_revenue[["Year 2"]] - all_revenue[["Year 1"]],
  step_of(5, "Customers") > step_of(2, "Customers"), step_of(5) < -(step_of(2) + step_of(3) + step_of(4)), min(tests$error_pct[tests$horizon == 12]) > 24,
  which.min(tests$error_pct[tests$horizon == 12]) == which(tests$method[tests$horizon == 12] == "Repeat Last Year"),
  tapply(abs(tests$error_pct[tests$horizon == 6]), tests$date[tests$horizon == 6], mean)[["2010-12-01"]] > 2 * tapply(abs(tests$error_pct[tests$horizon == 6]), tests$date[tests$horizon == 6], mean)[["2011-06-01"]],
  over_6("Lifetime Value", "top_10_pct_share", mean) - over_6("Repeat Last Year", "top_10_pct_share", mean) > 5,
  tests$top_10_pct_share[tests$horizon == 12 & tests$method == "Lifetime Value"] - tests$top_10_pct_share[tests$horizon == 12 & tests$method == "Repeat Last Year"] < 1,
  matters$input[1] == "Losing the 5 Largest Customers", matters$input[2] == "Revenue Kept From Existing Customers", all(plan$months$lower < plan$months$total & plan$months$total < plan$months$upper))
