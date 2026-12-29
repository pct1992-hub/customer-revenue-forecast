# Turn the two Excel sheets into two CSV files that PostgreSQL can load.
# Author: Peter Thompson
# Run from the project folder: Rscript code/prepare_load_files.R
#
# Nothing is cleaned here. Every row, extra space, and blank is kept, and each row
# keeps its position in the sheet, so any row in the database can be traced back.

library(readxl)
library(data.table)

workbook <- "data/raw/online_retail_ii/online_retail_II.xlsx"
sheets   <- c("Year 2009-2010" = "data/raw/sheet_2009_2010.csv",
              "Year 2010-2011" = "data/raw/sheet_2010_2011.csv")
stopifnot(identical(excel_sheets(workbook), names(sheets)))

# Numbers stored in text columns (such as invoice 489434) are written without decimals.
as_text <- function(cells) {
  vapply(cells, function(x) {
    if (is.na(x)) NA_character_
    else if (is.numeric(x)) format(x, digits = 15, scientific = FALSE, trim = TRUE)
    else as.character(x)
  }, character(1))
}

for (sheet in names(sheets)) {
  rows <- as.data.table(read_excel(
    workbook, sheet = sheet, trim_ws = FALSE,
    col_types = c("list", "list", "list", "numeric", "date", "numeric", "numeric", "text")
  ))
  stopifnot(identical(names(rows), c("Invoice", "StockCode", "Description", "Quantity",
                                     "InvoiceDate", "Price", "Customer ID", "Country")))

  # Excel stores times as fractions of a day, so round to the second and confirm that
  # every invoice time falls on a whole minute, as published.
  seconds <- round(as.numeric(rows$InvoiceDate))
  stopifnot(!anyNA(seconds), all(seconds %% 60 == 0),
            all(rows$Quantity == round(rows$Quantity)),
            all(rows$`Customer ID` == round(rows$`Customer ID`), na.rm = TRUE))

  out <- data.table(
    sheet_row     = seq_len(nrow(rows)) + 1L,   # row 1 of the sheet holds the headings
    Invoice       = as_text(rows$Invoice),
    StockCode     = as_text(rows$StockCode),
    Description   = as_text(rows$Description),
    Quantity      = rows$Quantity,
    InvoiceDate   = format(as.POSIXct(seconds, origin = "1970-01-01", tz = "UTC"),
                           "%Y-%m-%d %H:%M:%S", tz = "UTC"),
    Price         = rows$Price,
    `Customer ID` = rows$`Customer ID`,
    Country       = rows$Country
  )
  fwrite(out, sheets[[sheet]], na = "", quote = "auto", scipen = 50)
  cat(sheet, ":", nrow(out), "rows written to", sheets[[sheet]], "\n")
}
