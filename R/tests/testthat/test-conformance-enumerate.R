# Shared enumerator conformance cases (contract v1).
#
# Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/tests/testthat/test-conformance-enumerate.R and test-enumerators.R. This
# repository's Stata enumerators were measured against the same corpus on
# 2026-11-21 and returned the same ten answers.
#
# The contract pins the VALUE SET an enumerator returns, not the container, so
# R's data frames are normalised to the space-separated list in
# tests/cases_enumerate.csv; vintages sort NUMERICALLY ("9 10", not "10 9").

cases <- read.csv(file.path(datalib_test_repo_tests(), "cases_enumerate.csv"),
                  colClasses = "character")
fixture <- datalib_test_fixture_root()

dl_normalise <- function(fn, country, year, survey, root) {
  suppressMessages({
    if (fn == "countries") {
      return(paste(sort(datalib_countries(root = root)$country), collapse = " "))
    }
    if (fn == "surveys") {
      return(paste(sort(datalib_surveys(country, root = root)$folder), collapse = " "))
    }
    if (fn == "vintages") {
      v <- datalib_vintages(country, year, survey, root = root)
      return(paste(sort(unique(v$master_version[v$kind == "master"])), collapse = " "))
    }
    if (fn == "adaptations") {
      a <- datalib_adaptations(country, year, survey, root = root)
      return(paste(sort(a$collection), collapse = " "))
    }
  })
  stop("unknown fn in cases_enumerate.csv: ", fn)
}

for (i in seq_len(nrow(cases))) {
  case <- cases[i, ]
  test_that(paste0("enumerate ", case$case_id, " (", case$fn, ")"), {
    got <- dl_normalise(case$fn, case$country, case$year, case$survey, fixture)
    expect_identical(got, case$expect_values)
  })
}

test_that("every enumerator is covered by the shared corpus", {
  expect_setequal(unique(cases$fn),
                  c("countries", "surveys", "vintages", "adaptations"))
})

test_that("country is uppercased and trimmed at the boundary", {
  expect_identical(suppressMessages(datalib_surveys("  zwe ", root = fixture))$folder,
                   "ZWE_2019_MICS")
})

test_that("latest master is the numeric maximum, not alphabetical", {
  got <- suppressMessages(datalib_vintages("BRA", 2015, "PNAD", root = fixture))
  expect_identical(got$folder[got$is_latest], "BRA_2015_PNAD_v10_M")
})

test_that("an unknown country is a typed not_found error", {
  expect_error(datalib_surveys("XXX", root = fixture), class = "datalib_error_not_found")
})

test_that("a root that exists but holds no countries is an empty listing", {
  tmp <- withr::local_tempdir()
  expect_identical(nrow(suppressMessages(datalib_countries(root = tmp))), 0L)
})

test_that("dot-directories are machinery, not countries", {
  tmp <- withr::local_tempdir()
  dir.create(file.path(tmp, ".datalib"))
  dir.create(file.path(tmp, "ZWE"))
  expect_identical(suppressMessages(datalib_countries(root = tmp))$country, "ZWE")
})

test_that("each enumerator says what it found (the Stata receipt)", {
  expect_message(datalib_countries(root = fixture), "3 countries in")
  expect_message(datalib_surveys("KEN", root = fixture), "KEN: 2 surveys \\(latest MICS 2022\\)")
  expect_message(datalib_vintages("ZWE", 2019, "MICS", root = fixture),
                 "ZWE_2019_MICS: 2 masters \\(latest v02\\), 2 adaptations")
  expect_message(datalib_adaptations("ZWE", 2019, "MICS", root = fixture),
                 "2 adaptation collections: HLT IPUMS")
})

test_that("all seven file sections are accepted, and data lists the modules", {
  for (s in c("data", "data-original", "data-r", "data-other", "data-dat", "doc", "programs")) {
    res <- suppressMessages(datalib_files("ZWE", 2019, "MICS", section = s,
                                          collection = "HLT", root = fixture))
    expect_s3_class(res, "data.frame")
    expect_true(all(res$section == s))
  }
  d <- suppressMessages(datalib_files("ZWE", 2019, "MICS", collection = "HLT", root = fixture))
  expect_identical(sort(d$module), c("adult", "children", "hhmembers", "household"))
  p <- suppressMessages(datalib_files("ZWE", 2019, "MICS", collection = "HLT",
                                      pattern = "*_adult.dta", root = fixture))
  expect_identical(p$module, "adult")
  expect_error(datalib_files("ZWE", section = "nope", root = fixture),
               class = "datalib_error_input")
})

test_that("provenance sidecars are never listed, whatever the pattern", {
  # The fixture carries <household>.dta.provenance.json beside the HLT
  # household module, as the NAS library does beside every file.
  sc <- "ZWE_2019_MICS_v02_M_v01_A_HLT_household.dta.provenance.json"
  expect_true(file.exists(file.path(fixture, "ZWE", "ZWE_2019_MICS",
                                    "ZWE_2019_MICS_v02_M_v01_A_HLT",
                                    "Data", "Stata", sc)))
  d <- suppressMessages(datalib_files("ZWE", 2019, "MICS", collection = "HLT", root = fixture))
  expect_identical(nrow(d), 4L)
  expect_false(any(grepl("provenance", d$file, ignore.case = TRUE)))
  j <- suppressMessages(datalib_files("ZWE", 2019, "MICS", collection = "HLT",
                                      pattern = "*.json", root = fixture))
  expect_identical(nrow(j), 0L)
  expect_message(datalib_files("ZWE", 2019, "MICS", collection = "HLT", root = fixture),
                 "4 files in data")
})

test_that("data-dat lists Data/dat, the original fixed-width .dat files", {
  lib <- file.path(tempfile("datdat"), "lib")
  dir.create(lib, recursive = TRUE)
  file.copy(list.files(fixture, full.names = TRUE), lib, recursive = TRUE)
  d <- file.path(lib, "ZWE", "ZWE_2019_MICS", "ZWE_2019_MICS_v02_M", "Data", "dat")
  dir.create(d, recursive = TRUE, showWarnings = FALSE)
  for (f in c("zw2019a_hh.dat", "zw2019a_hh.dat.provenance.json", "zw2019b_hh.dat")) {
    writeLines("P0001", file.path(d, f))
  }
  r <- datalib_resolve("ZWE", 2019, "MICS", kind = "master", root = lib)
  expect_true(endsWith(r$data_dat, "/Data/dat"))
  got <- suppressMessages(datalib_files("ZWE", 2019, "MICS", kind = "master",
                                        section = "data-dat", root = lib))
  expect_identical(sort(got$file), c("zw2019a_hh.dat", "zw2019b_hh.dat"))
  expect_true(all(is.na(got$module)))
  expect_error(datalib_files("ZWE", 2019, "MICS", kind = "master", section = "dat",
                             root = lib), class = "datalib_error_input")
})

test_that("datalib_surveys takes Stata's options, in the shared order", {
  expect_identical(names(formals(datalib_surveys)), c("country", "survey", "root"))
  got <- suppressMessages(datalib_surveys("KEN", "DHS", fixture))
  expect_identical(got$folder, "KEN_2014_DHS")
})

test_that("the receipts are worded as the Stata .ado files print them", {
  m <- function(expr) paste(testthat::capture_messages(expr), collapse = "")
  expect_identical(m(datalib_countries(root = fixture)),
                   sprintf("  3 countries in %s\n", normalizePath(fixture, winslash = "/")))
  expect_identical(m(datalib_surveys("KEN", root = fixture)),
                   "  KEN: 2 surveys (latest MICS 2022)\n    datalib_vintages(\"KEN\", 2022, \"MICS\")\n")
  expect_identical(m(datalib_vintages("ZWE", 2019, "MICS", root = fixture)),
                   "  ZWE_2019_MICS: 2 masters (latest v02), 2 adaptations\n")
  expect_identical(m(datalib_adaptations("ZWE", 2019, "MICS", root = fixture)),
                   paste0("  ZWE_2019_MICS: 2 masters (latest v02), 2 adaptations\n",
                          "  2 adaptation collections: HLT IPUMS\n"))
  expect_identical(m(datalib_adaptations("BRA", 2015, "PNAD", root = fixture)),
                   paste0("  BRA_2015_PNAD: 2 masters (latest v10), 0 adaptations\n",
                          "  No adaptation collections for this vintage.\n"))

  empty <- withr::local_tempdir()
  root <- datalib_root(empty)
  expect_identical(m(datalib_countries(root = empty)),
                   sprintf("  No country folders in %s.\n    Expected CCC folders.\n", root))
  dir.create(file.path(empty, "QQQ", "QQQ_2020_XHS"), recursive = TRUE)
  dir.create(file.path(empty, "QQZ"))
  expect_identical(m(datalib_surveys("QQZ", root = empty)),
                   sprintf("  QQZ holds no survey folders in %s\n    Expected CCC_YYYY_SURVEY folders.\n    datalib_countries()\n", root))
  expect_identical(m(datalib_vintages("QQQ", 2020, "XHS", root = empty)),
                   "  QQQ_2020_XHS holds no vintage folders.\n    Expected CCC_YYYY_SURVEY_vNN_M folders.\n")
  # silenced the R way, as -quietly- silences Stata's
  expect_silent(suppressMessages(datalib_surveys("KEN", root = fixture)))
})
