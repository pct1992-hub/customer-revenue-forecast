# Save the files behind the Tableau dashboard, with only what it shows and new customer numbers.
# Run after code/export_app_data.R. Takes about a minute.
# Author: Peter Thompson
source("code/forecast_tools.R")
d <- load_data(); test_date <- as.IDate("2010-12-01"); plan_date <- as.IDate("2011-12-01")
folder <- "data/processed/tableau"; dir.create(folder, showWarnings = FALSE)
save <- function(x, name) fwrite(x, file.path(folder, name))
key <- fread("data/interim/customer_key.csv"); none <- "No Customer Number"
people <- merge(d$customers, key, by = "customer_id")

# ---- 1. Revenue kept by the month customers were first seen. ----
cohorts <- fread("data/processed/cohorts.csv")
cohorts[, start := revenue[months_since == 0], by = first_seen_month]
save(cohorts[, .(`First Seen` = format(as.Date(paste0(first_seen_month, "-01")), "%b %Y"), `Months Since` = months_since, `Customers` = customers_in_group,
  `Customers Ordering` = customers, Revenue = revenue, `First-Month Revenue` = start)], "cohorts.csv")

# ---- 2. Bridge from the year before to last year. Start and end points are saved for each country and
#         size group, so they still add up after a filter. ----
people[, step := fcase(orders_year_1 > 0 & orders_year_2 == 0, "Lost Customers", orders_year_1 > 0 & revenue_year_2 < revenue_year_1, "Spent Less",
  orders_year_1 > 0, "Spent More", orders_year_2 > 0, "New Customers", default = "Other Changes")]
people[, size := fifelse(size_year_1 != "", size_year_1, fifelse(size_year_2 != "", size_year_2, "Credits Only"))]
other <- d$other[, .(year_1 = sum(revenue[month < test_date]), year_2 = sum(revenue[month >= test_date & month < plan_date]))]
parts <- rbind(people[, .(step, country, size, n = 1L, year_1 = revenue_year_1, year_2 = revenue_year_2, known = fifelse(orders_year_1 > 0, revenue_year_1, 0))],
  data.table(step = "Other Changes", country = none, size = none, n = 0L, other, known = 0))
steps <- c("Year Before", "Lost Customers", "Spent Less", "Spent More", "New Customers", "Other Changes", "Last Year")
grid <- unique(parts[, .(country, size)])[, .(step = steps), by = .(country, size)]
changes <- parts[, .(amount = sum(year_2 - year_1), customers = sum(n)), by = .(country, size, step)]
starts <- parts[, .(amount = sum(year_1), customers = 0L, known = sum(known)), by = .(country, size)][, step := "Year Before"]
bridge <- merge(grid, rbind(changes, starts, fill = TRUE), by = c("country", "size", "step"), all.x = TRUE)
setnafill(bridge, fill = 0, cols = c("amount", "customers", "known"))
bridge[, order := match(step, steps)]; setorder(bridge, country, size, order)
bridge[, end := cumsum(amount), by = .(country, size)][, start := end - amount]
bridge[step == "Last Year", `:=`(start = 0, amount = end)]
save(bridge[, .(Country = country, `Size Group` = size, `Step Order` = order, Step = step, Customers = customers, `Starts At` = round(start, 2), Amount = round(amount, 2),
  `Known Revenue, Year Before` = round(known, 2))], "bridge.csv")

# ---- 3. How much revenue depends on the largest accounts. ----
shares <- rbindlist(lapply(1:2, function(y) {
  in_year <- if (y == 1) d$months[month < test_date] else d$months[month >= test_date & month < plan_date]
  x <- in_year[, .(revenue = sum(revenue)), by = customer_id][, sort(revenue, decreasing = TRUE)]
  data.table(Year = c("Year Before", "Last Year")[y], `Share of Customers` = 0:100 / 100, `Share of Revenue` = round(c(0, cumsum(x)[ceiling(round(length(x) * 1:100 / 100, 6))]) / sum(x), 5))
}))
groups <- fread("outputs/15_customer_concentration.csv")
groups <- groups[Group != "Top 50% of Customers", .(Year = fifelse(Year == "Year 1", "Year Before", "Last Year"), Group, Customers, Revenue, `Share of Customer Revenue` = `% of Known-Customer Revenue` / 100, `Share of All Revenue` = `% of All Revenue` / 100)]
save(groups, "concentration_groups.csv")
largest <- people[order(-revenue_year_2)][1:20]
save(largest[, .(Rank = .I, Customer = customer, Country = country, `Last Year` = round(revenue_year_2, 2), `Year Before` = round(revenue_year_1, 2),
  `Share of Customer Revenue` = round(revenue_year_2 / people[, sum(revenue_year_2)], 5))], "largest_customers.csv")

# ---- 4. Who to contact: the chance of ordering in the next 12 months, now and six months ago. ----
near <- function(p) qlogis(pmin(pmax(p, 0.001), 0.999))
dates <- list(now = plan_date, before = months_later(plan_date, -6), test_now = test_date, test_before = months_later(test_date, -6))
chance <- lapply(dates, function(x) lifetime_value(d, x, 12)[, .(customer_id, chance)])
test <- merge(chance$test_now, actual_results(d, test_date, 12), by = "customer_id")
adjust <- glm(returned ~ near(chance), data = test, family = binomial)        # the same adjustment the app uses
chance <- lapply(chance, function(x) x[, chance := predict(adjust, newdata = data.frame(chance = chance), type = "response")])
both <- merge(chance$now, chance$before[, .(customer_id, before = chance)], by = "customer_id")
contact <- merge(people, both, by = "customer_id")[revenue >= 1000]
contact[, size_now := fifelse(customer_id %in% large_accounts(d, plan_date), "Large Account", "Small Account")]
save(contact[order(customer), .(Customer = customer, Country = country, `Size Group` = size_now, `Last Order` = last_order, Orders = orders, `Past Spending` = round(revenue, 2),
  `Chance Six Months Ago` = round(before, 3), `Chance Now` = round(chance, 3), `Points Lost` = round(100 * (before - chance), 1))], "contact.csv")

# ---- Does a falling chance mean anything? Check it on last year. ----
spent <- d$months[month < test_date, .(spent = sum(revenue)), by = customer_id]
t <- merge(merge(merge(chance$test_now, chance$test_before[, .(customer_id, before = chance)], by = "customer_id"), spent, by = "customer_id"), test[, .(customer_id, actual, returned)], by = "customer_id")
t[, signal := fcase(before - chance >= 0.1, "Fell 10 Points or More", before > chance, "Fell Less Than 10 Points", default = "Did Not Fall")]
results <- rbindlist(lapply(c(1000, 2000), function(m) t[spent >= m, .(`Spent at Least` = m, Customers = .N, `Ordered Again (%)` = round(100 * mean(returned), 1), `Estimated Chance (%)` = round(100 * mean(chance), 1),
  `Next Year's Revenue as % of Past Spending` = round(100 * sum(actual) / sum(spent), 1)), keyby = .(`Chance of Returning` = signal)]))
fwrite(results, "outputs/31_falling_chance_test.csv")

# ---- Checks against the SQL results and the files already published. ----
total <- bridge[, .(amount = sum(amount), start = sum(start), customers = sum(customers)), keyby = .(order, step)]
sql <- fread("outputs/24_revenue_bridge.csv")
expect <- c(sql$Amount[1:5], sum(sql$Amount[6:7]), sql$Amount[8])
stopifnot(all(abs(total$amount - expect) < 1.5), all(total$customers[2:5] == sql$Customers[2:5]), total[order == 7, abs(start)] < 0.01)
stopifnot(abs(total[order <= 6, sum(amount)] - total[order == 7, amount]) < 0.01)
published <- fread("data/processed/customers.csv")
same <- merge(contact[, .(customer, chance, size_now, revenue)], published, by = "customer")
stopifnot(all(abs(same$chance - same$chance_of_returning) < 0.002), all(same$size_now == same$size_group))
stopifnot(all(abs(shares[Year == "Last Year" & `Share of Customers` %in% c(0.01, 0.1), `Share of Revenue`] - groups[Year == "Last Year" & Group %in% c("Top 1% of Customers", "Top 10% of Customers"), `Share of Customer Revenue`]) < 0.001))
stopifnot(!any(d$customers$customer_id %in% suppressWarnings(as.integer(contact$customer))))
options(width = 150); print(total); print(results); print(groups); print(largest[1:3, .(customer, country, revenue_year_2)])
listed <- contact[revenue >= 2000 & before - chance >= 0.1]
cat("Customers in the contact file:", nrow(contact), " on the starting list:", nrow(listed), " past spending:", round(sum(listed$revenue)), " share of customers spending 2,000 or more:", round(mean(d$customers$revenue >= 2000), 3), "\n")
print(head(listed[order(-revenue * (before - chance)), .(customer, country, last_order, revenue, before, chance)], 5)); print(file.size(list.files(folder, full.names = TRUE)))
