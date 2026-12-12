# helper-datalib.R -- test bootstrap (sourced automatically by testthat)
#
# Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/tests/testthat/helper-datalib.R, including its collection-registry pin:
# the source tree's inst/collections.yml when there is one, otherwise the
# installed package's.
#
# SOURCE TREE: the package may not be installed, so R/R/*.R is sourced, and the
# SHARED repo-level tests/ directory -- the golden conformance CSVs and the
# fixture library, one copy that Stata, R and Python all read -- is found by
# walking up from the working directory.
#
# INSTALLED PACKAGE (R CMD check): nothing needs sourcing, and the shared corpus
# may be absent, so the accessors SKIP rather than error.

datalib_test_pkg_root_or_null <- function() {
  p <- normalizePath(getwd(), winslash = "/")
  repeat {
    if (file.exists(file.path(p, "DESCRIPTION")) &&
        file.exists(file.path(p, "R", "datalib.R"))) return(p)
    parent <- dirname(p)
    if (parent == p) return(NULL)
    p <- parent
  }
}

datalib_test_pkg_root <- function() {
  pkg <- datalib_test_pkg_root_or_null()
  if (is.null(pkg)) testthat::skip("package source tree not available")
  pkg
}

datalib_test_repo_tests_or_null <- function() {
  p <- normalizePath(getwd(), winslash = "/")
  repeat {
    if (file.exists(file.path(p, "tests", "cases_resolve.csv"))) {
      return(normalizePath(file.path(p, "tests"), winslash = "/"))
    }
    parent <- dirname(p)
    if (parent == p) return(NULL)
    p <- parent
  }
}

datalib_test_repo_tests <- function() {
  rt <- datalib_test_repo_tests_or_null()
  if (is.null(rt)) {
    testthat::skip(paste(
      "shared conformance corpus not available: tests/cases_resolve.csv was not",
      "found above the working directory."))
  }
  rt
}

datalib_test_repo_root <- function() dirname(datalib_test_repo_tests())

datalib_test_fixture_root <- function() {
  file.path(datalib_test_repo_tests(), "fixtures", "library")
}

# A private copy of a fixture library, so a test may delete or add vintages.
datalib_test_copy_library <- function(src, env = parent.frame()) {
  dst <- withr::local_tempdir(.local_envir = env)
  file.copy(list.files(src, full.names = TRUE, all.files = TRUE, no.. = TRUE),
            dst, recursive = TRUE)
  dst
}

local({
  pkg <- datalib_test_pkg_root_or_null()
  if (!"datalib" %in% loadedNamespaces()) {
    if (is.null(pkg)) {
      stop("datalib is neither installed nor locatable as a source tree; ",
           "cannot run tests")
    }
    for (f in sort(list.files(file.path(pkg, "R"), pattern = "\\.[Rr]$",
                              full.names = TRUE))) {
      sys.source(f, envir = globalenv())
    }
  }
  cfg <- if (!is.null(pkg) && file.exists(file.path(pkg, "inst", "collections.yml"))) {
    file.path(pkg, "inst", "collections.yml")
  } else {
    system.file("collections.yml", package = "datalib")
  }
  if (nzchar(cfg) && file.exists(cfg)) options(datalib.collections.path = cfg)
})
