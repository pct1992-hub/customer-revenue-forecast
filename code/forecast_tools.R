# Shared functions: read the data, forecast each customer's revenue, and score forecasts.
# Author: Peter Thompson
#
# Every method takes a forecast date and uses only what was known before that date.
# Revenue means product sales, net of cancellations and discounts.

suppressMessages({library(data.table); library(CLVTools); library(xgboost)})

months_later <- function(date, n) {
  as.IDate(seq(as.Date(date), by = paste(n, "months"), length.out = 2)[2])
}
month_start <- function(date) as.IDate(format(date, "%Y-%m-01"))
month_gap   <- function(later, earlier) (year(later) - year(earlier)) * 12L + month(later) - month(earlier)

load_data <- function(folder = "data/interim") {
  days   <- fread(file.path(folder, "customer_days.csv"));   days[, order_date := as.IDate(order_date)]
  months <- fread(file.path(folder, "customer_months.csv")); months[, month := as.IDate(month)]
  orders <- fread(file.path(folder, "orders.csv"));          orders[, ordered := as.IDate(ordered)]
  other  <- fread(file.path(folder, "unidentified_months.csv")); other[, month := as.IDate(month)]
  customers <- fread(file.path(folder, "customers.csv"))
  first <- days[, .(first_month = month_start(min(order_date))), by = customer_id]
  list(days = days, months = months, orders = orders, other = other, customers = customers, first = first)
}

known_customers <- function(d, date) d$days[order_date < date, sort(unique(customer_id))]

# What actually happened in the forecast period, for customers known on the forecast date.
actual_results <- function(d, date, horizon) {
  end <- months_later(date, horizon)
  revenue <- d$months[month >= date & month < end, .(actual = sum(revenue)), by = customer_id]
  ordered <- d$days[order_date >= date & order_date < end, .(returned = 1L), by = customer_id]
  out <- merge(data.table(customer_id = known_customers(d, date)), revenue, by = "customer_id", all.x = TRUE)
  out <- merge(out, ordered, by = "customer_id", all.x = TRUE)
  setnafill(out, fill = 0, cols = c("actual", "returned"))
  out[]
}

# A large account placed at least 4 orders averaging at least 300 pounds in the last 12 months.
large_accounts <- function(d, date) {
  d$orders[ordered < date & ordered >= months_later(date, -12), .(n = .N, average = mean(order_value)), by = customer_id
  ][n >= 4 & average >= 300, customer_id]
}

# Share of a year's sales that normally falls in the forecast months, relative to an even spread.
season_factor <- function(d, date, horizon, reference = date) {
  if (horizon == 12) return(1)
  index <- d$days[order_date < reference & order_date >= months_later(reference, -12),
                  .(sales = sum(sales)), by = .(m = month(order_date))]
  wanted <- month(as.IDate(seq(as.Date(date), by = "month", length.out = horizon)))
  index[m %in% wanted, sum(sales)] / index[, sum(sales)] * 12 / horizon
}

# Revenue left after cancellations and discounts, as a share of sales, over the last year.
net_share <- function(d, date) d$months[month < date & month >= months_later(date, -12), sum(revenue) / sum(sales)]

# Method 1. Repeat last year: each customer's revenue from the same months a year earlier.
repeat_last_year <- function(d, date, horizon) {
  start <- months_later(date, -12); end <- months_later(start, horizon)
  last <- d$months[month >= start & month < end, .(forecast = sum(revenue)), by = customer_id]
  out <- merge(data.table(customer_id = known_customers(d, date)), last, by = "customer_id", all.x = TRUE)
  setnafill(out, fill = 0, cols = "forecast")
  out[]
}

# Method 2. Retention table: the version a finance team would build in a spreadsheet.
# Group customers by the month they were first seen. For each group and month:
#   revenue = customers in the group x share ordering that month x revenue per ordering customer
# The share ordering depends on months since first seen. The opening group (first seen in the
# first month of data) has its own curve, because it includes customers who were already buying.
# Past the last month on a curve, the average of its last 3 months is held.
# This version was fixed before any test results were seen.
retention_table <- function(d, date, horizon) {
  first <- d$first[customer_id %in% known_customers(d, date)]
  opening <- min(first$first_month)
  first[, type := fifelse(first_month == opening, "Opening Group", "Later Groups")]
  sizes <- first[, .(size = .N), by = .(first_month, type)]
  past <- merge(d$months[month < date], first, by = "customer_id")
  last_month <- months_later(date, -1)
  table <- sizes[, .(month = as.IDate(seq(as.Date(first_month), as.Date(last_month), by = "month"))), by = .(first_month, size, type)]
  active <- past[orders > 0, .(ordering = uniqueN(customer_id)), by = .(first_month, month)]
  table <- merge(table, active, by = c("first_month", "month"), all.x = TRUE)
  setnafill(table, fill = 0, cols = "ordering")
  table[, since := month_gap(month, first_month)]
  curve <- table[since >= 1, .(share = sum(ordering) / sum(size)), keyby = .(type, since)]
  held  <- curve[, .(held = mean(tail(share, 3))), by = type]
  spend <- past[month >= months_later(date, -12), .(spend = sum(revenue) / sum(orders > 0), n = sum(orders > 0)), by = .(type, m = month(month))][n > 0]
  spend_all <- past[month >= months_later(date, -12), .(spend_all = sum(revenue) / sum(orders > 0)), by = type]
  ahead <- sizes[, .(month = as.IDate(seq(as.Date(date), by = "month", length.out = horizon))), by = .(first_month, size, type)]
  ahead[, `:=`(since = month_gap(month, first_month), m = month(month))]
  ahead <- merge(ahead, curve, by = c("type", "since"), all.x = TRUE)
  ahead <- merge(merge(ahead, held, by = "type"), spend_all, by = "type")
  ahead <- merge(ahead, spend[, .(type, m, spend)], by = c("type", "m"), all.x = TRUE)
  ahead[is.na(share), share := held][is.na(spend), spend := spend_all]
  ahead[, forecast := size * share * spend]
  list(groups = ahead[order(first_month, month), .(first_month, month, size, share, spend, forecast)], total = ahead[, sum(forecast)])
}

# Method 2, revised. Written after seeing one test result for an earlier draft of the retention
# table, so its test scores are not a clean test. It is always reported separately.
# The share ordering is the group's own share in the same month last year, times the
# year-over-year change seen so far (1 until a change can be measured). A group with no share
# for that month last year uses the average for newer groups, adjusted for the time of year.
retention_table_revised <- function(d, date, horizon) {
  first <- d$first[customer_id %in% known_customers(d, date)]
  opening <- min(first$first_month)
  sizes <- first[, .(size = .N), by = first_month]
  sizes[, type := fifelse(first_month == opening, "Opening Group", "Later Groups")]
  past <- merge(d$months[month < date], first, by = "customer_id")
  last_month <- months_later(date, -1)

  table <- sizes[, .(month = as.IDate(seq(as.Date(first_month), as.Date(last_month), by = "month"))), by = .(first_month, size, type)]
  active <- past[orders > 0, .(ordering = uniqueN(customer_id)), by = .(first_month, month)]
  table <- merge(table, active, by = c("first_month", "month"), all.x = TRUE)
  setnafill(table, fill = 0, cols = "ordering")
  table[, `:=`(since = month_gap(month, first_month), share = ordering / size)]

  # Year-over-year change in the share ordering, comparing each group with itself.
  pairs <- merge(table[since >= 1], table[since >= 1, .(first_month, month = as.IDate(sapply(month, months_later, 12)), before = ordering)],
                 by = c("first_month", "month"))
  change <- pairs[, .(change = sum(ordering) / sum(before)), by = type]
  change <- merge(data.table(type = c("Opening Group", "Later Groups")), change, by = "type", all.x = TRUE)
  setnafill(change, fill = 1, cols = "change")

  # Time-of-year pattern in ordering, from the opening group over the last 12 months.
  season <- table[type == "Opening Group" & since >= 1 & month >= months_later(date, -12), .(m = month(month), s = share / mean(share))]
  if (!12 %in% season$m) season <- rbind(season, data.table(m = 12L, s = 1))
  later <- merge(table[type == "Later Groups" & since >= 1 & month >= months_later(date, -12)][, m := month(month)], season, by = "m")
  later_share <- later[, sum(ordering) / sum(size * s)]

  # Revenue per ordering customer, by month over the last year.
  spend <- merge(past[month >= months_later(date, -12)], sizes[, .(first_month, type)], by = "first_month")
  spend_month <- spend[, .(spend = sum(revenue) / sum(orders > 0), ordering = sum(orders > 0)), by = .(type, m = month(month))][ordering > 0]
  spend_all <- spend[, .(spend_all = sum(revenue) / sum(orders > 0)), by = type]

  ahead <- sizes[, .(month = as.IDate(seq(as.Date(date), by = "month", length.out = horizon))), by = .(first_month, size, type)]
  ahead[, `:=`(m = month(month), last_year = as.IDate(sapply(month, months_later, -12)))]
  ahead <- merge(ahead, table[since >= 1, .(first_month, last_year = month, share)], by = c("first_month", "last_year"), all.x = TRUE)
  ahead <- merge(ahead, change, by = "type"); ahead <- merge(ahead, season, by = "m")
  ahead[, share := fifelse(is.na(share), later_share * s, share * change)]
  ahead <- merge(ahead, spend_month[, .(type, m, spend)], by = c("type", "m"), all.x = TRUE)
  ahead <- merge(ahead, spend_all, by = "type")
  ahead[is.na(spend), spend := spend_all]
  ahead[, forecast := size * share * spend]
  list(groups = ahead[order(first_month, month), .(first_month, month, size, share, spend, forecast)], change = change, total = ahead[, sum(forecast)])
}

# Method 3. Customer lifetime value: Pareto/NBD for how often each customer orders, and
# Gamma-Gamma for how much they spend each time.
lifetime_value <- function(d, date, horizon, customers = NULL) {
  history <- d$days[order_date < date]
  if (!is.null(customers)) history <- history[customer_id %in% customers]
  data <- clvdata(history[, .(Id = as.character(customer_id), Date = as.Date(order_date), Price = sales)],
                  date.format = "ymd", time.unit = "weeks", estimation.split = NULL,
                  name.id = "Id", name.date = "Date", name.price = "Price")
  starts <- list(c(r = 1, alpha = 10, s = 0.5, beta = 20), c(r = 0.5, alpha = 5, s = 1, beta = 50), c(r = 2, alpha = 20, s = 0.1, beta = 10))
  fits <- lapply(starts, function(start) tryCatch(suppressWarnings(
    pnbd(data, start.params.model = start, optimx.args = list(method = "Nelder-Mead", control = list(maxit = 5000)), verbose = FALSE)),
    error = function(e) NULL))
  fits <- Filter(function(f) !is.null(f) && all(is.finite(coef(f))), fits)
  if (!length(fits)) stop("The Pareto/NBD model did not converge.")
  orders_model <- fits[[which.max(sapply(fits, function(f) as.numeric(logLik(f))))]]
  spend_model  <- gg(data, remove.first.transaction = FALSE, verbose = FALSE)
  weeks <- as.integer(months_later(date, horizon) - as.IDate(date)) / 7
  p <- predict(orders_model, prediction.end = floor(weeks), predict.spending = spend_model, verbose = FALSE)
  factor <- season_factor(d, date, horizon) * weeks / floor(weeks)   # add back the part week
  out <- p[, .(customer_id = as.integer(Id), alive = PAlive, expected_orders = CET * factor, spend = predicted.mean.spending)]
  # Chance of at least one order, using each customer's own range of likely order rates.
  k <- coef(orders_model)
  counts <- history[, .(x = .N - 1L, age = as.numeric(as.IDate(date) - min(order_date)) / 7), by = customer_id]
  out <- merge(out, counts, by = "customer_id")
  out[, chance := alive * (1 - ((k[["alpha"]] + age) / (k[["alpha"]] + age + floor(weeks) * factor))^(k[["r"]] + x))]
  out[, forecast := expected_orders * spend * net_share(d, date)]
  attr(out, "coefficients") <- c(k, coef(spend_model)); attr(out, "log_likelihood") <- as.numeric(logLik(orders_model))
  out[]
}

# Method 4. Machine learning (gradient boosting) in two parts: will this customer order in
# the forecast period, and if so, how much will they spend?
customer_features <- function(d, date) {
  half <- months_later(date, -6); quarter <- months_later(date, -3)
  base <- d$days[order_date < date, .(
    days_quiet   = as.numeric(as.IDate(date) - max(order_date)),
    days_known   = pmin(as.numeric(as.IDate(date) - min(order_date)), 183),
    order_days_6 = sum(order_date >= half), order_days_3 = sum(order_date >= quarter),
    sales_6      = sum(sales[order_date >= half]), sales_3 = sum(sales[order_date >= quarter]),
    average_sale = mean(sales), largest_sale = max(sales), last_sale = sales[which.max(order_date)],
    usual_gap    = if (.N > 1) as.numeric(max(order_date) - min(order_date)) / (.N - 1) else NA_real_
  ), by = customer_id]
  extra <- d$months[month < date & month >= half, .(products_6 = max(products), returns_6 = sum(sales) - sum(revenue)), by = customer_id]
  base <- merge(base, extra, by = "customer_id", all.x = TRUE)
  setnafill(base, fill = 0, cols = c("products_6", "returns_6"))
  base[, late := days_quiet / usual_gap][]
}

machine_learning <- function(d, date, horizon = 6, seed = 2026) {
  # Learn from earlier forecast dates whose results were already known on this date.
  last <- months_later(date, -horizon)
  dates <- as.IDate(seq(as.Date("2010-06-01"), as.Date(last), by = "month"))
  learn <- rbindlist(lapply(as.list(dates), function(x) {
    f <- merge(customer_features(d, x), actual_results(d, x, horizon), by = "customer_id")
    f[, season := season_factor(d, x, horizon, reference = date)][]
  }))
  columns <- setdiff(names(learn), c("customer_id", "actual", "returned"))
  fold <- learn[, customer_id %% 5L + 1L]                    # a customer stays in one fold
  folds <- lapply(1:5, function(i) which(fold == i))
  settings <- list(eta = 0.03, max_depth = 3, min_child_weight = 20, subsample = 0.8, colsample_bytree = 0.8, nthread = 2)
  fit <- function(rows, label, objective, metric) {
    set.seed(seed)
    x <- xgb.DMatrix(as.matrix(learn[rows, ..columns]), label = label)
    use <- lapply(folds, function(f) which(rows %in% f))
    cv <- xgb.cv(c(settings, objective = objective, eval_metric = metric), x, nrounds = 800, folds = use, early_stopping_rounds = 30, verbose = 0)
    rounds <- cv$early_stop$best_iteration; if (is.null(rounds)) rounds <- cv$best_iteration
    xgb.train(c(settings, objective = objective, eval_metric = metric), x, nrounds = rounds, verbose = 0)
  }
  buyers <- learn[, which(returned == 1)]
  will_order <- fit(seq_len(nrow(learn)), learn$returned, "binary:logistic", "logloss")
  how_much   <- fit(buyers, learn[buyers, pmax(actual / season, 1)], "reg:gamma", "gamma-nloglik")
  now <- customer_features(d, date); now[, season := season_factor(d, date, horizon)]
  x <- xgb.DMatrix(as.matrix(now[, ..columns]))
  now[, chance := predict(will_order, x)][, spend := predict(how_much, x) * season]
  now[, forecast := chance * spend]
  out <- now[, .(customer_id, chance, spend, forecast)]
  attr(out, "importance") <- xgb.importance(model = will_order)
  attr(out, "learning_rows") <- nrow(learn)
  out[]
}

# How good is a forecast? Total error, ranking of customers, and the chance of returning.
score <- function(forecast, actual) {
  x <- merge(actual, forecast, by = "customer_id")
  top <- ceiling(nrow(x) * 0.1)
  data.table(
    forecast = sum(x$forecast), actual = sum(x$actual), error_pct = 100 * (sum(x$forecast) / sum(x$actual) - 1),
    average_miss = mean(abs(x$forecast - x$actual)),
    rank_match = cor(x$forecast, x$actual, method = "spearman"),
    top_10_pct_share = 100 * x[order(-forecast)][seq_len(top), sum(actual)] / sum(x$actual),
    best_possible_share = 100 * x[order(-actual)][seq_len(top), sum(actual)] / sum(x$actual)
  )
}
calibration <- function(forecast, actual) {
  x <- merge(actual, forecast, by = "customer_id")
  x[, group := pmin(floor(chance * 10), 9) / 10]
  x[, .(customers = .N, predicted = 100 * mean(chance), returned = 100 * mean(returned)), keyby = group]
}
