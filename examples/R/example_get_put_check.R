# datalib example (R): put / get / check.
# Self-contained - each run deposits into a NEW folder under tempdir(), so it is
# safe to run as-is, and again; R removes tempdir() when the session ends.
# Requires: haven, yaml and fs. Run from the REPO ROOT so the source() calls
# below resolve:
#   Rscript examples/R/example_get_put_check.R

for (p in c("haven", "yaml", "fs")) {
  if (!requireNamespace(p, quietly = TRUE)) {
    stop(sprintf("This example needs the '%s' package:  install.packages(\"%s\")", p, p))
  }
}
for (f in list.files("R/R", pattern = "[.]R$", full.names = TRUE)) source(f)

# A fresh folder per run: a master is immutable, so a second run into the same
# folder would be refused at step 1.
demo_root <- tempfile("datalib_demo_")
dir.create(demo_root)
cat("demo archive root:", demo_root, "\n")

df <- data.frame(
  hhid   = 1:4,
  region = c(1, 1, 2, 3),
  poor   = c(0, 1, 1, 0)
)

# 1. PUT a MASTER: original data as provided (immutable once archived)
target <- datalib_put(df, country = "BRA", year = 2023, survey = "DEMO", root = demo_root)
cat("  deposited MASTER    ->", target, "\n")

# 2. PUT a HARMONIZED adaptation: its own _A_ folder, never mixed in
target <- datalib_put(df[, c("hhid", "poor")], country = "BRA", year = 2023,
                      survey = "DEMO", collection = "GMD", module = "adult",
                      root = demo_root)
cat("  deposited HARMONIZED ->", target, "\n")

# 3. GET them back by coordinates - no file paths needed
master <- datalib_get(country = "BRA", year = 2023, survey = "DEMO", root = demo_root)
adult  <- datalib_get(country = "BRA", year = 2023, survey = "DEMO",
                      collection = "GMD", module = "adult", latest = TRUE,
                      root = demo_root)
cat("  get MASTER:", nrow(master), "x", ncol(master),
    "  get HARMONIZED (latest):", nrow(adult), "x", ncol(adult), "\n")

# 4. CHECK: validate the archive against the IHSN template
violations <- datalib_check(root = demo_root)
cat("  check violations:",
    if (length(violations)) paste(violations, collapse = "; ") else "NONE (conformant)", "\n")

# 5. MASTER immutability: a second put without overwrite=TRUE is refused
res <- tryCatch(
  { datalib_put(df, country = "BRA", year = 2023, survey = "DEMO", root = demo_root); "OVERWROTE (bug!)" },
  error = function(e) "re-deposit refused (MASTER is immutable) - as designed"
)
cat(" ", res, "\n")

# To use a real library instead of the demo root:
#   Sys.setenv(DATALIB_ROOT = "/path/to/your/datalib")   # then omit root =
