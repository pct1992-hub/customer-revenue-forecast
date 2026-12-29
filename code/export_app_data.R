# Save what the app and dashboard need: forecasts, ranges, and customer summaries.
# Customer numbers are replaced with new ones. No order lines are saved.
# Author: Peter Thompson
source("code/forecast_tools.R")
d <- load_data(); test_date <- as.IDate("2010-12-01"); plan_date <- as.IDate("2011-12-01")
money <- function(x) round(x, 2)
plan <- fread("outputs/28_plan_by_month.csv")[, month := as.IDate(month)]
months <- d$months[month < plan_date]

# ---- New customer numbers. The key stays on this computer, outside the published files. ----
key_file <- "data/interim/customer_key.csv"
if (!file.exists(key_file)) {
  ids <- sort(d$customers$customer_id)
  fwrite(data.table(customer_id = ids, customer = sprintf("C%04d", sample(length(ids)))), key_file)
}
key <- fread(key_file); stopifnot(setequal(key$customer_id, d$customers$customer_id), !anyDuplicated(key$customer))

# ---- The same 4,000 trials as code/build_plan.R, kept month by month. ----
by_customer <- months[, .(year_1 = sum(revenue[month < test_date]), year_2 = sum(revenue[month >= test_date])), by = customer_id]
large_now <- large_accounts(d, plan_date)
base <- copy(by_customer)[, size := fifelse(customer_id %in% large_now, "Large", "Small")]
base_size <- base[, .(last_year = sum(year_2)), keyby = size]
kept <- by_customer[customer_id %in% known_customers(d, test_date)][, size := fifelse(customer_id %in% large_accounts(d, test_date), "Large", "Small")]
rates <- kept[, .(kept = sum(year_2) / sum(year_1)), keyby = size]
by_month <- function(ids) {                                    # customers in rows, the 12 months of last year in columns
  x <- months[month >= test_date & customer_id %in% ids, .(revenue = sum(revenue)), by = .(customer_id, m = month_gap(month, test_date) + 1L)]
  out <- matrix(0, length(ids), 12); out[cbind(match(x$customer_id, ids), x$m)] <- x$revenue; out
}
set.seed(2026); draws <- 4000
pick <- function(s) {
  x <- kept[size == s]; m <- by_month(x$customer_id)
  t(replicate(draws, { i <- sample.int(nrow(x), replace = TRUE); c(sum(x$year_2[i]) / sum(x$year_1[i]), colSums(m[i, , drop = FALSE])) }))
}
large <- pick("Large"); small <- pick("Small")
joined <- d$first[first_month >= test_date & first_month < plan_date]
new_total <- months[customer_id %in% joined$customer_id & month >= test_date, .(revenue = sum(revenue)), by = customer_id]
new_month <- by_month(new_total$customer_id)
new <- t(replicate(draws, colSums(new_month[sample(length(new_total$revenue), rpois(1, nrow(joined)), replace = TRUE), , drop = FALSE])))
other <- d$other[month >= test_date & month < plan_date, .(revenue = sum(revenue)), keyby = month]$revenue
before <- d$other[month < test_date, .(revenue = sum(revenue)), keyby = month]$revenue
high <- sum(other) / sum(before) - 1; growth <- runif(draws, 0, high)

# Months move around more than years do. Shift revenue between months by as much as each month's
# year-over-year change differed from the full year's, without changing a trial's yearly total.
old <- months[customer_id %in% kept$customer_id, .(revenue = sum(revenue)), keyby = month]$revenue
moves <- (old[13:24] / old[1:12]) / (sum(old[13:24]) / sum(old[1:12]))
other_moves <- (other / before) / (1 + high)
spread <- function(total, shape, moves) {
  x <- shape * matrix(sample(moves, length(shape), replace = TRUE), nrow(shape)); x / rowSums(x) * total
}
set.seed(2027)
existing_draws <- spread(base_size["Large", last_year] * large[, 1] + base_size["Small", last_year] * small[, 1], large[, -1] + small[, -1], moves)
new_draws      <- spread(rowSums(new), new, moves)
other_draws    <- spread(sum(other) * (1 + growth), matrix(other, draws, 12, byrow = TRUE), other_moves)
saveRDS(list(existing = signif(existing_draws, 6), new = signif(new_draws, 6), unidentified = signif(other_draws, 6)), "app/data/trials.rds")

# ---- Lifetime value forecast and chance of returning, for each customer. ----
value <- lifetime_value(d, plan_date, 12)
check <- merge(lifetime_value(d, test_date, 12), actual_results(d, test_date, 12), by = "customer_id")
near <- function(p) qlogis(pmin(pmax(p, 0.001), 0.999))
adjust <- glm(returned ~ near(chance), data = check, family = binomial)   # chances ran high in the 12-month test
value[, returning := predict(adjust, newdata = data.frame(chance = chance), type = "response")]
people <- merge(merge(base, rates, by = "size"), value[, .(customer_id, lifetime = forecast, returning)], by = "customer_id", all.x = TRUE)
people[is.na(lifetime), lifetime := 0]                         # credits only, no orders
people[, recommended := year_2 * kept]

# ---- App files ----
fwrite(plan[, .(month, last_year = money(months[month >= test_date, sum(revenue), keyby = month]$V1), existing = money(existing), new = money(new),
                unidentified_last_year = money(other))], "app/data/months.csv")
top <- people[order(-year_2)][1:20]
fwrite(top[, .(rank = .I, last_year = money(year_2), recommended = money(recommended), repeated = money(year_2), lifetime = money(lifetime))], "app/data/largest.csv")
spending <- merge(months[customer_id %in% joined$customer_id & month >= test_date], joined, by = "customer_id")[, since := month_gap(month, first_month)]
seen <- sapply(0:11, function(k) joined[month_gap(as.IDate("2011-11-01"), first_month) >= k, .N])
curve <- data.table(since = 0:11, customers = seen, spend = sapply(0:11, function(k) spending[since == k, sum(revenue)]) / seen)
fwrite(curve[, spend := money(spend)], "app/data/new_customer_spending.csv")
tests <- fread("outputs/27_method_tests.csv")
error_12 <- function(m) tests[horizon == 12 & method == m, error_pct]
fwrite(data.table(id = c("recommended", "repeated", "lifetime"),
  method = c("Last Year Times Share Kept", "Repeat Last Year", "Lifetime Value"),
  existing = money(c(sum(people$recommended), sum(people$year_2), sum(people$lifetime))),
  test_error = round(c(NA, error_12("Repeat Last Year"), error_12("Lifetime Value")), 1)), "app/data/methods.csv")
fwrite(data.table(name = c("known_last_year", "existing_last_year", "unidentified_last_year", "new_last_year", "new_customers", "growth_start", "growth_high"),
  value = c(sum(people$year_2), sum(old[13:24]), sum(other), sum(new_total$revenue), nrow(joined), 16, 100 * high)), "app/data/totals.csv")

# ---- Dashboard files ----
info <- merge(merge(d$customers, key, by = "customer_id"), people[, .(customer_id, recommended, returning, size)], by = "customer_id", all.x = TRUE)
fwrite(info[order(customer), .(customer, country, size_group = fifelse(size == "Large", "Large Account", "Small Account"), first_seen, last_order, orders, revenue = money(revenue),
  revenue_last_year = money(revenue_year_2), chance_of_returning = round(returning, 3), forecast_revenue = money(recommended))], "data/processed/customers.csv")
cohorts <- fread("outputs/23_cohorts.csv", skip = "First Seen")
fwrite(cohorts[, .(first_seen_month = `First Seen`, months_since = `Months Since`, customers_in_group = `Customers in Group`, customers = `Customers Ordering`, revenue = Revenue)], "data/processed/cohorts.csv")
steps <- copy(d$customers)[, type := fcase(orders_year_1 > 0 & orders_year_2 == 0, "Lost", orders_year_1 > 0 & revenue_year_2 < revenue_year_1, "Spent Less",
  orders_year_1 > 0, "Spent More", orders_year_2 > 0, "New", default = "Credits Only")]
steps[, group := fifelse(size_year_1 != "", size_year_1, fifelse(size_year_2 != "", size_year_2, "None"))]
bridge <- rbind(steps[, .(customers = .N, amount = money(sum(revenue_year_2 - revenue_year_1))), by = .(type, country, size_group = group)],
  data.table(type = "No Customer Number", country = "All", size_group = "None", customers = NA, amount = money(sum(other) - sum(before))))
fwrite(bridge, "data/processed/bridge.csv")
limits <- function(m, scale = 1) as.data.table(t(apply(m * scale, 2, quantile, c(.05, .95))))
rows <- function(type, method, amount, m, scale = 1) { q <- limits(m, scale); data.table(month = plan$month, revenue_type = type, method = method, amount = money(amount), lower = money(q[[1]]), upper = money(q[[2]])) }
total <- sum(plan$existing)
fwrite(rbind(rows("Existing", "Last Year Times Share Kept", plan$existing, existing_draws),
  rows("Existing", "Repeat Last Year", plan$existing * sum(people$year_2) / total, existing_draws, sum(people$year_2) / total),
  rows("Existing", "Lifetime Value", plan$existing * sum(people$lifetime) / total, existing_draws, sum(people$lifetime) / total),
  rows("New", "Last Year's Pattern", plan$new, new_draws), rows("Unidentified", "Same Month Last Year Plus Growth", plan$unidentified, other_draws)), "data/processed/forecast.csv")
fwrite(tests[, .(method, horizon_months = horizon, forecast_date = date, forecast = money(forecast), actual = money(actual), error_percent = round(error_pct, 2))], "data/processed/backtest.csv")

# ---- Checks ----
saved <- fread("outputs/29_plan_summary.csv"); all_draws <- rowSums(existing_draws) + rowSums(new_draws) + rowSums(other_draws)
options(scipen = 50, width = 150)
print(rbind(saved = unlist(saved[4, .(lower, upper)]), app = quantile(all_draws, c(.05, .95))))
print(fread("app/data/methods.csv")); print(fread("app/data/totals.csv")); print(fread("app/data/months.csv")); print(fread("app/data/largest.csv")[c(1, 2, 20)])
cat("Chance of returning, before and after adjustment:", round(mean(value$chance), 3), round(mean(value$returning), 3), " test:", round(mean(check$chance), 3), round(mean(check$returned), 3), "\n")
cat("Bridge total:", sum(bridge$amount), "\n"); print(file.size(list.files("app/data", full.names = TRUE)))
