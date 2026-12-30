# Build next year's revenue plan (December 2011 to November 2012) and its range.
# Author: Peter Thompson
#
# Existing customers: last year's revenue x the share of revenue kept in the one full year we
# can check, by account size. New customers: last year's pattern repeated. Unidentified revenue:
# same month last year plus a growth rate.
source("code/forecast_tools.R")
d <- load_data(); test_date <- as.IDate("2010-12-01"); plan_date <- as.IDate("2011-12-01")
growth_low <- 0; growth_high <- d$other[month >= test_date & month < plan_date, sum(revenue)] / d$other[month < test_date, sum(revenue)] - 1
growth <- 0.16   # approved starting rate, halfway between no growth and last year's 32%
months <- d$months[month < plan_date]
by_customer <- months[, .(year_1 = sum(revenue[month < test_date]), year_2 = sum(revenue[month >= test_date])), by = customer_id]

# Share of revenue kept, by account size at the start of the year.
kept <- by_customer[customer_id %in% known_customers(d, test_date)][, size := fifelse(customer_id %in% large_accounts(d, test_date), "Large", "Small")]
rates <- kept[, .(kept = sum(year_2) / sum(year_1)), keyby = size]
base  <- copy(by_customer)[, size := fifelse(customer_id %in% large_accounts(d, plan_date), "Large", "Small")][, .(last_year = sum(year_2)), keyby = size]
existing <- merge(base, rates)[, plan := last_year * kept][]
# Month by month shape: how last year's existing customers spread their spending.
shape <- months[customer_id %in% kept$customer_id & month >= test_date, .(revenue = sum(revenue)), keyby = month][, share := revenue / sum(revenue)]

joined <- d$first[first_month >= test_date & first_month < plan_date]
new_months <- months[customer_id %in% joined$customer_id & month >= test_date, .(revenue = sum(revenue)), keyby = month]
other <- d$other[month >= test_date & month < plan_date, .(revenue = sum(revenue)), keyby = month]
plan <- data.table(month = as.IDate(seq(as.Date(plan_date), by = "month", length.out = 12)),
                   existing = sum(existing$plan) * shape$share, new = new_months$revenue, unidentified = other$revenue * (1 + growth))
plan[, total := existing + new + unidentified]

# Range: resample customers for existing and new revenue; unidentified growth anywhere from none to last year's.
set.seed(2026); draws <- 4000
new_total <- months[customer_id %in% joined$customer_id & month >= test_date, .(revenue = sum(revenue)), by = customer_id]$revenue
pick <- function(s) { x <- kept[size == s]; replicate(draws, { i <- sample.int(nrow(x), replace = TRUE); sum(x$year_2[i]) / sum(x$year_1[i]) }) }
sim <- data.table(existing = base["Large", last_year] * pick("Large") + base["Small", last_year] * pick("Small"),
                  new = replicate(draws, sum(sample(new_total, rpois(1, length(new_total)), replace = TRUE))),
                  unidentified = sum(other$revenue) * (1 + runif(draws, growth_low, growth_high)))
sim[, total := existing + new + unidentified]
range <- sim[, lapply(.SD, quantile, probs = c(0.05, 0.95))]
last_year <- by_customer[, sum(year_2)] + sum(other$revenue); target <- 1.1 * last_year
summary <- data.table(revenue_type = c("Existing", "New", "Unidentified", "Total"), amount = colSums(plan[, -1]),
                      lower = unlist(range[1]), upper = unlist(range[2]))
gap <- target - summary[4, amount]; per_new <- sum(new_total) / nrow(joined)
answers <- data.table(measure = c("Last Year", "Target", "Gap to Target", "New Customers in Plan", "Plan-Year Revenue per New Customer", "Extra New Customers Needed", "Points of Retained Revenue Needed", "Unidentified Growth Used"),
                      value = c(last_year, target, gap, nrow(joined), per_new, gap / per_new, 100 * gap / sum(base$last_year), 100 * growth))
tests <- rbindlist(lapply(Sys.glob("data/interim/tests/scores_*.csv"), fread), fill = TRUE)[order(horizon, date, method)]
chances <- rbindlist(lapply(Sys.glob("data/interim/tests/groups_*.csv"), fread))[order(horizon, date, method, group)]   # estimated chance of returning against what happened
fwrite(chances, "outputs/32_chance_test.csv"); fwrite(tests, "outputs/27_method_tests.csv"); fwrite(plan, "outputs/28_plan_by_month.csv"); fwrite(summary, "outputs/29_plan_summary.csv"); fwrite(answers, "outputs/30_target_gap.csv")
options(width = 160, scipen = 50); print(existing); print(plan, digits = 7); print(summary); print(answers)
