# List the files and R packages the hosted app needs, in app/manifest.json. Posit Connect Cloud installs them.
# Author: Peter Thompson
# Run from the project folder after changing the app or its packages: Rscript code/write_manifest.R
used <- c("app.R", "plan_functions.R", file.path("data", list.files("app/data")))
rsconnect::writeManifest(appDir = "app", appFiles = used)
