# The three verbs under their full names (2.1.0): datalib_get, datalib_put,
# datalib_check. Stata spells them `datalib get|put|check` (qa/test_dispatch.do
# DSP-9, DSP-10); Python `datalib.get|put|check` (python/tests/test_verbs.py).

test_that("each verb is the function it names, not a copy that could drift", {
  expect_identical(datalib_get, datalib)
  expect_identical(datalib_put, dl_put)
  expect_identical(datalib_check, dl_check)
})

test_that("datalib_get is the front door, not dl_get's pinned shape", {
  # dl_get pins vm/va to 1; the front door takes the latest. Mixing them up
  # would load v01 where the reader asked for the latest.
  expect_false(identical(datalib_get, dl_get))
  expect_null(formals(datalib_get)$vm)
  expect_identical(formals(dl_get)$vm, 1)
})

test_that("datalib_get loads what datalib loads, announcements included", {
  root <- datalib_test_copy_library(
    file.path(datalib_test_repo_root(), "qa", "fixtures", "library"))
  m_front <- testthat::capture_messages(a <- datalib("XAA", 2015, "XHS", root = root))
  m_verb  <- testthat::capture_messages(b <- datalib_get("XAA", 2015, "XHS", root = root))
  expect_gt(nrow(a), 0)
  # the same frame but for the load time, which is to the second: two loads
  # that straddle a second differ there, so the stamp is checked, not compared
  unstamp <- function(x) { attr(x, "datalib_loaded") <- NULL; x }
  expect_true(nzchar(attr(a, "datalib_loaded")))
  expect_true(nzchar(attr(b, "datalib_loaded")))
  expect_identical(unstamp(b), unstamp(a))
  expect_identical(m_verb, m_front)
  expect_identical(attr(b, "datalib")$vintage, "v02")
})

test_that("datalib_check answers what dl_check answers on the fixture", {
  root <- file.path(datalib_test_repo_root(), "qa", "fixtures", "library")
  expect_identical(datalib_check(root = root), dl_check(root = root))
})
