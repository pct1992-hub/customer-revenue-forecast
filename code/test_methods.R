# Test every method on one forecast date and save the scores.
# Usage: Rscript code/test_methods.R 2011-06-01 6
# Author: Peter Thompson
source("code/forecast_tools.R")
args <- commandArgs(TRUE); date <- as.IDate(args[1]); horizon <- as.integer(args[2])
d <- load_data(); actual <- actual_results(d, date, horizon)
large <- large_accounts(d, date); small <- setdiff(actual$customer_id, large)
methods <- list(
  "Repeat Last Year"             = repeat_last_year(d, date, horizon),
  "Lifetime Value"               = lifetime_value(d, date, horizon),
  "Lifetime Value, Split by Size" = rbind(lifetime_value(d, date, horizon, large), lifetime_value(d, date, horizon, small))
)
if (horizon == 6) methods[["Machine Learning"]] <- machine_learning(d, date, horizon)
scores <- rbindlist(lapply(methods, score, actual = actual), idcol = "method")
table  <- retention_table(d, date, horizon)$total; revised <- retention_table_revised(d, date, horizon)$total
total  <- sum(actual$actual)
scores <- rbind(scores, data.table(method = c("Retention Table", "Retention Table, Revised"), forecast = c(table, revised),
                                   actual = total, error_pct = 100 * (c(table, revised) / total - 1)), fill = TRUE)
chances <- Filter(function(m) "chance" %in% names(m), methods)
brier <- rbindlist(lapply(chances, function(m) merge(m, actual, by = "customer_id")[, .(chance_error = mean((chance - returned)^2), predicted_return = 100 * mean(chance), actual_return = 100 * mean(returned))]), idcol = "method")
scores <- merge(scores, brier, by = "method", all.x = TRUE)
scores[, `:=`(date = date, horizon = horizon, customers = nrow(actual))]
groups <- rbindlist(lapply(chances, calibration, actual = actual), idcol = "method")[, `:=`(date = date, horizon = horizon)]
people <- rbindlist(lapply(methods, function(m) m[, .(customer_id, forecast)]), idcol = "method")
people <- merge(people, actual, by = "customer_id")[, `:=`(date = date, horizon = horizon, large = customer_id %in% large)]
folder <- "data/interim/tests"; dir.create(folder, showWarnings = FALSE, recursive = TRUE)
tag <- paste0(date, "_", horizon)
fwrite(scores, file.path(folder, paste0("scores_", tag, ".csv"))); fwrite(groups, file.path(folder, paste0("groups_", tag, ".csv"))); fwrite(people, file.path(folder, paste0("people_", tag, ".csv")))
