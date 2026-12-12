# R's column of the declared public surface (config/surface.yml).
#
# Provenance: ported in purpose from unicef-drp/datalib-unicef-dev @ v0.9.33
# (a66b6b6) r/tests/testthat/test-surface.R; rewritten for this repository's
# file, which adds r_aliases and r_helpers for the dl_* vocabulary.
#
# The invariant: at every commit the implemented R surface EQUALS the declared
# one. Ordered comparison, not set -- R matches arguments positionally.
# python/tests/test_surface.py checks only that declared commands are
# exported; the argument lists are checked here, where R can read formals().

surface_path <- file.path(datalib_test_repo_root(), "config", "surface.yml")
surface <- yaml::read_yaml(surface_path)
ns <- readLines(file.path(datalib_test_pkg_root(), "NAMESPACE"), warn = FALSE)
exports <- sub("^export\\(([^)]+)\\)$", "\\1", grep("^export\\(", ns, value = TRUE))

declared <- c(
  Filter(length, lapply(surface$commands, function(c) unlist(c$r))),
  lapply(surface$r_aliases, function(a) unlist(a$r)),
  lapply(surface$r_helpers, unlist)
)

test_that("every declared R function exists with exactly the declared arguments, in order", {
  for (fn in names(declared)) {
    f <- get0(fn, mode = "function")
    expect_false(is.null(f), info = paste(fn, "is declared but not defined"))
    if (is.null(f)) next
    expect_identical(names(formals(f)), declared[[fn]], info = fn)
  }
})

test_that("the declared R surface is exactly the exported surface", {
  expect_setequal(exports, names(declared))
})

test_that("each r_alias names what it delegates to or mirrors", {
  for (a in names(surface$r_aliases)) {
    expect_true(nzchar(surface$r_aliases[[a]][["for"]] %||% ""), info = a)
  }
})
