# Rebuild the main figures in R, straight from the Excel file, and compare them with the
# results saved by the SQL files. The two share no code, so a match means a mistake would
# have to be made twice.
# Author: Peter Thompson
# Run from the project folder: Rscript code/cross_check_sql.R

suppressMessages({library(readxl); library(data.table)})

workbook <- "data/raw/online_retail_ii/online_retail_II.xlsx"
types <- c("text", "text", "text", "numeric", "date", "numeric", "numeric", "text")
d <- rbindlist(lapply(1:2, function(i) as.data.table(read_excel(workbook, sheet = i, col_types = types))[, sheet := i]))
setnames(d, c("invoice", "code", "description", "quantity", "time", "price", "customer", "country", "sheet"))
d[, `:=`(code = toupper(trimws(code)), amount = quantity * price, month = format(time, "%Y-%m"),
         canceled = startsWith(invoice, "C"))]

not_products <- c("POST", "DOT", "C2", "C3", "23444", "23574", "M", "ADJUST", "ADJUST2", "B", "AMAZONFEE",
                  "BANK CHARGES", "CRUK", "S", "22016")
sales <- d[!(sheet == 1 & month == "2010-12") & month < "2011-12" & price != 0 &
           !code %in% not_products & !startsWith(code, "GIFT") & !startsWith(code, "TEST")]
# The one product order reversed by a manual credit. Other reversed orders net to zero.
sales <- sales[!(invoice == "556444" & price == 649.5)]
sales[, year := fifelse(month < "2010-12", 1L, 2L)]

compare <- function(name, r, sql) data.table(Figure = name, R = r, SQL = sql, Match = abs(r - sql) < 1)
steps  <- fread("outputs/12_cleaning_steps.csv")
months <- fread("outputs/13_revenue_by_month.csv")
years  <- fread("outputs/14_revenue_by_year.csv")
large  <- fread("outputs/15_customer_concentration.csv")

by_month <- sales[, .(net = sum(amount), unknown = sum(amount[is.na(customer)])), keyby = month]
# A few orders were placed on the last day of a month and reversed the next day. SQL sets
# aside both lines, so move those amounts out of the two months before comparing.
pairs <- fread("outputs/10_reversed_orders.csv")[`Reversed By` == "Cancellation"]
pairs[, `:=`(month_ordered = format(Ordered, "%Y-%m"), month_reversed = format(Reversed, "%Y-%m"))]
pairs <- pairs[month_ordered != month_reversed & month_reversed < "2011-12"]
cat(nrow(pairs), "reversed lines cross a month end, worth", sum(pairs$Amount), "in total\n")
for (i in seq_len(nrow(pairs))) {
  by_month[month == pairs$month_ordered[i],  net := net - pairs$Amount[i]]
  by_month[month == pairs$month_reversed[i], net := net + pairs$Amount[i]]
}
by_customer <- sales[!is.na(customer), .(revenue = sum(amount)), by = .(year, customer)][order(year, -revenue)]
top <- function(y, n) by_customer[year == y][seq_len(n), sum(revenue)]
sql_large <- function(y, g) large[Year == paste("Year", y) & Group == g, Revenue]

result <- rbind(
  compare("Rows as loaded", nrow(d), steps[Step == 0, `Rows Left`]),
  compare("Revenue as loaded", sum(d$amount), steps[Step == 0, `Revenue Left`]),
  compare("Final net revenue", sum(sales$amount), steps[Step == 9, `Revenue Left`]),
  compare("Largest monthly difference, net revenue", max(abs(by_month$net - months$`Net Revenue`)), 0),
  compare("Largest monthly difference, no customer number", max(abs(by_month$unknown - months$`No Customer Number`)), 0),
  compare("Year 1, no customer number", sales[year == 1 & is.na(customer), sum(amount)], years[1, `No Customer Number`]),
  compare("Year 2, no customer number", sales[year == 2 & is.na(customer), sum(amount)], years[2, `No Customer Number`]),
  compare("Year 1, top 10 customers", top(1, 10), sql_large(1, "Top 10 Customers")),
  compare("Year 2, top 10 customers", top(2, 10), sql_large(2, "Top 10 Customers")),
  compare("Year 1, top 1%", top(1, 43), sql_large(1, "Top 1% of Customers")),
  compare("Year 2, top 1%", top(2, 44), sql_large(2, "Top 1% of Customers"))
)
stopifnot(identical(by_month$month, months$Month))
print(result)
fwrite(result, "outputs/00_r_cross_check.csv")
if (!all(result$Match)) stop("At least one figure does not match.")
cat("Every figure matches.\n")
