# Tests for the Revenue Plan Builder. Run from the project folder: Rscript tests/test_app.R
# Author: Peter Thompson
library(testthat); source("app/plan_functions.R")
p <- load_plan("app/data"); s <- default_settings(p); start <- build_plan(s, p)
with <- function(...) build_plan(modifyList(s, list(...)), p)
near <- function(a, b, by = .02) expect_lt(max(abs(a - b)), by)

test_that("the starting plan matches the approved plan", {
  saved <- read.csv("outputs/29_plan_summary.csv")
  near(c(start$existing, start$new, start$unidentified, start$total), saved$amount)
  near(c(start$lower, start$upper), unlist(saved[4, c("lower", "upper")]), 5)
  gap <- read.csv("outputs/30_target_gap.csv"); value <- function(m) gap$value[gap$measure == m]
  near(start$last_year, value("Last Year")); near(start$gap, value("Gap to Target")); near(start$extra_new, value("Extra New Customers Needed"), .001)
  near(start$extra_points, value("Points of Retained Revenue Needed"), .001); expect_equal(ways_to_target(start)$extra_new, c(1025, 933, 750, 567)) })
test_that("months add up, and ranges surround the plan", { m <- start$months
  near(colSums(m[c("existing", "new", "unidentified", "total")]), c(start$existing, start$new, start$unidentified, start$total))
  expect_true(all(m$lower < m$total & m$total < m$upper)); near(sum(m$last_year), start$last_year) })
test_that("last year matches the SQL results", { sql <- read.csv("outputs/13_revenue_by_month.csv", check.names = FALSE)[13:24, ]
  near(start$months$last_year, sql[["Net Revenue"]], 1); near(p$known_last_year, sum(sql[["With Customer Number"]]), 7) })
test_that("each input does what its label says", {
  near(with(retention = 1)$total - start$total, p$known_last_year / 100); near(with(retention = -1)$total - start$total, -p$known_last_year / 100)
  near(with(frequency = 10)$existing, start$existing * 1.1); near(with(order_value = -10)$existing, start$existing * .9); near(with(frequency = 10, order_value = 10)$existing, start$existing * 1.21)
  near(with(lose_top = 3)$existing, start$existing - sum(p$largest$recommended[1:3])); near(with(new_per_month = 264.5)$new, start$new * 2); near(with(first_year_spend = 715)$new, start$new / 2)
  near(with(growth = 0)$unidentified, p$unidentified_last_year); near(with(target = 0)$target, start$last_year)
  near(with(method = "repeated")$existing, p$known_last_year); near(with(method = "repeated", lose_top = 20)$existing, p$known_last_year - sum(p$largest$last_year)) })
test_that("closing the gap with either answer reaches the target", {
  near(with(new_per_month = s$new_per_month + start$extra_new / 12)$gap, 0); near(with(retention = start$extra_points)$gap, 0)
  mine <- modifyList(s, list(frequency = 5, order_value = -3, lose_top = 4, first_year_spend = 1200, retention = 2)); b <- build_plan(mine, p)
  near(build_plan(modifyList(mine, list(retention = 2 + b$extra_points)), p)$gap, 0); near(build_plan(modifyList(mine, list(new_per_month = mine$new_per_month + b$extra_new / 12)), p)$gap, 0) })
test_that("the bridge always ends at the plan", for (change in list(list(), list(method = "lifetime", lose_top = 7, retention = 3, growth = -5, new_per_month = 90), list(method = "repeated"), list(new_per_month = 0, retention = -20, lose_top = 20))) {
  mine <- modifyList(s, change); b <- build_bridge(mine, p); near(sum(b$amount[b$kind == "change"]) + p$last_year, build_plan(mine, p)$total, 2) })
test_that("payback uses the margin, cost, and spending entered", { profit <- cumsum(p$curve$spend) * .4
  expect_equal(start$payback, which(profit >= 250)[1]); expect_equal(with(cost_to_win = 0)$payback, 1); expect_true(is.na(with(cost_to_win = 5000)$payback)); expect_true(is.na(with(margin = 0)$payback)) })
test_that("extreme inputs give an answer, not an error", { for (change in list(list(new_per_month = 0), list(first_year_spend = 0), list(margin = 0, margin_unidentified = 0), list(retention = -20, frequency = -20, order_value = -20, lose_top = 20))) {
    b <- build_plan(modifyList(s, change), p); expect_true(is.finite(b$total) && b$total > 0); expect_s3_class(what_matters(modifyList(s, change), p), "data.frame"); expect_silent(ways_to_target(b)) } })
test_that("only changed inputs are labeled as the user's", { expect_length(changed_settings(s, p), 0); expect_length(changed_settings(modifyList(s, list(retention = 2, growth = 10)), p), 2)
  expect_false(any(build_bridge(s, p)$yours)); expect_true(any(build_bridge(modifyList(s, list(retention = 2)), p)$yours)) })
test_that("money is written cleanly", { expect_equal(short_pounds(883421), "\u00a3883,000"); expect_equal(short_pounds(9352633), "\u00a39.35 million"); expect_equal(pounds(-1234.6), "-\u00a31,235"); expect_equal(short_pounds(999600), "\u00a31.00 million") })
test_that("the Excel file has formulas, saved results, and the right author", { file <- tempfile(fileext = ".xlsx"); wb <- plan_workbook(s, p); openxlsx::saveWorkbook(wb, file)
  expect_equal(wb$sheet_names, c("Summary", "Plan by Month", "Assumptions", "Forecast Data")); out <- openxlsx::read.xlsx(file, "Summary", startRow = 3); near(as.numeric(out$Value[2]), start$total)
  folder <- tempfile(); utils::unzip(file, exdir = folder); text <- function(f) paste(readLines(file.path(folder, f), warn = FALSE), collapse = "")
  expect_match(text("docProps/core.xml"), "<dc:creator>Peter Thompson</dc:creator>", fixed = TRUE); expect_gt(lengths(regmatches(text("xl/worksheets/sheet2.xml"), gregexpr("<f>", text("xl/worksheets/sheet2.xml")))), 60) })
test_that("published files hold no original customer numbers or order lines", { files <- list.files(c("app/data", "data/processed"), full.names = TRUE)
  expect_true(all(file.size(files) < 1e6)); for (f in grep("csv$", files, value = TRUE)) expect_false(any(c("customer_id", "invoice", "stock_code", "description") %in% tolower(names(read.csv(f, nrows = 1)))), info = f)
  people <- read.csv("data/processed/customers.csv"); expect_true(all(grepl("^C[0-9]{4}$", people$customer))); expect_false(anyDuplicated(people$customer) > 0) })
test_that("result files with original numbers stay out of the repository", { ignored <- readLines(".gitignore"); files <- list.files("outputs", "csv$", full.names = TRUE)
  first <- lapply(files, function(f) names(read.csv(f, nrows = 1, check.names = FALSE))); listed <- files[sapply(first, function(n) any(c("Customer", "Order", "Reversal", "Invoice", "customer_id") %in% n))]
  expect_true(all(listed %in% ignored), info = paste(setdiff(listed, ignored), collapse = ", ")) })
test_that("the dashboard files add up", { bridge <- read.csv("data/processed/bridge.csv"); f <- read.csv("data/processed/forecast.csv"); sql <- read.csv("outputs/14_revenue_by_year.csv", check.names = FALSE)
  near(sum(bridge$amount), sql[["Net Revenue"]][2] - sql[["Net Revenue"]][1], 2); near(sum(f$amount[f$revenue_type != "Existing" | f$method == "Last Year Times Share Kept"]), start$total, 1) })
test_that("no input shares its name with an output", { code <- paste(readLines("app/app.R", warn = FALSE), collapse = "\n"); ids <- function(pattern) unique(regmatches(code, gregexpr(pattern, code, perl = TRUE))[[1]])
  inputs <- ids('(?<=percent_slider\\(")\\w+|(?<=number_box\\(")\\w+|(?<=radioButtons\\(")\\w+|(?<=actionButton\\(")\\w+'); outputs <- ids("(?<=output\\$)\\w+")
  expect_gte(length(inputs), 13); expect_gte(length(outputs), 7); expect_length(intersect(inputs, outputs), 0) })
cat("all app tests passed\n")
