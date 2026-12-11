# Conformance: the SHARED golden resolve cases (tests/cases_resolve.csv at
# repo level) must pass unmodified. Empty cells mean "omitted -> default per
# contract"; expect_error rows name the expected condition class suffix.
#
# Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/tests/testthat/test-conformance-resolve.R. This repository's Stata
# datalib_resolve was measured against the same corpus on 2026-11-21 and
# returned the same twelve answers.

test_that("shared resolve conformance cases pass unmodified", {
  cases <- read.csv(file.path(datalib_test_repo_tests(), "cases_resolve.csv"),
                    colClasses = "character")
  expect_gt(nrow(cases), 0)
  root <- datalib_test_fixture_root()
  expect_true(dir.exists(root))

  nz <- function(x) !is.na(x) && nzchar(x)
  for (i in seq_len(nrow(cases))) {
    cs <- cases[i, ]
    args <- list(country = cs$country, kind = cs$kind, root = root)
    if (nz(cs$year)) args$year <- cs$year
    if (nz(cs$survey)) args$survey <- cs$survey
    if (nz(cs$collection)) args$collection <- cs$collection
    if (nz(cs$master_version)) args$master_version <- cs$master_version
    if (nz(cs$adaptation_version)) args$adaptation_version <- cs$adaptation_version

    if (nz(cs$expect_error)) {
      expect_error(do.call(datalib_resolve, args),
                   class = paste0("datalib_error_", cs$expect_error),
                   info = paste("case", cs$case_id))
    } else {
      res <- do.call(datalib_resolve, args)
      expect_identical(res$vintage_folder, cs$expect_vintage_folder,
                       info = paste("case", cs$case_id))
    }
  }
})

test_that("a missing library root is not_found and names the path (Stata 601)", {
  missing <- file.path(tempdir(), "no-such-datalib-root")
  e <- tryCatch(datalib_resolve("ZWE", root = missing), error = function(e) e)
  expect_s3_class(e, "datalib_error_not_found")
  expect_identical(e$stata_rc, 601L)
  expect_match(conditionMessage(e), "library root not found", fixed = TRUE)
})

test_that("a failure names the defaults it applied itself (Stata LD-8)", {
  root <- datalib_test_fixture_root()
  e <- tryCatch(datalib_resolve("BRA", root = root), error = function(e) e)
  expect_s3_class(e, "datalib_error_input")
  msg <- conditionMessage(e)
  expect_match(msg, "No HLT adaptation found", fixed = TRUE)
  expect_match(msg, "applied as defaults", fixed = TRUE)
  expect_match(msg, "For the master vintage instead", fixed = TRUE)
})

test_that("and stays quiet when the caller supplied them (Stata LD-9)", {
  root <- datalib_test_fixture_root()
  e <- tryCatch(datalib_resolve("ZWE", 2019, "MICS", kind = "adaptation",
                                collection = "NOSUCH", root = root),
                error = function(e) e)
  expect_match(conditionMessage(e), "adaptation found", fixed = TRUE)
  expect_false(grepl("applied as", conditionMessage(e), fixed = TRUE))
  expect_false(grepl("For the master", conditionMessage(e), fixed = TRUE))
})
