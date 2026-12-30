# dl_put()'s refusals carry the taxonomy's classes (2.4.0,
# config/error_taxonomy.csv): until then they were plain errors. Each keeps
# "error" in its class vector, so a handler written for the plain error still
# fires. The condition is captured with tryCatch so the class and the Stata rc
# it carries can both be checked.

put_cond <- function(expr) tryCatch(expr, error = function(e) e)

test_that("an archived file is datalib_error_exists, Stata rc 602", {
  root <- withr::local_tempdir()
  df <- data.frame(id = 1)
  dl_put(df, "BRA", 2023, "SAEB", root = root)
  e <- put_cond(dl_put(df, "BRA", 2023, "SAEB", root = root))
  expect_s3_class(e, "datalib_error_exists")
  expect_s3_class(e, "datalib_error")
  expect_identical(e$stata_rc, 602L)
  expect_match(conditionMessage(e), "already archived")
})

test_that("a read-only file to overwrite is datalib_error_unreadable, Stata rc 603", {
  root <- withr::local_tempdir()
  df <- data.frame(id = 1)
  p <- dl_put(df, "BRA", 2023, "SAEB", root = root)
  Sys.chmod(p, "0444")
  withr::defer(Sys.chmod(p, "0666"))
  e <- put_cond(dl_put(df, "BRA", 2023, "SAEB", root = root, overwrite = TRUE))
  expect_s3_class(e, "datalib_error_unreadable")
  expect_identical(e$stata_rc, 603L)
})

test_that("a vintage folder that cannot be made is datalib_error_unreadable, Stata rc 693", {
  # A file stands where the survey folder goes.
  root <- withr::local_tempdir()
  dir.create(file.path(root, "BRA"))
  writeLines("not a folder", file.path(root, "BRA", "BRA_2023_SAEB"))
  e <- put_cond(dl_put(data.frame(id = 1), "BRA", 2023, "SAEB", root = root))
  expect_s3_class(e, "datalib_error_unreadable")
  expect_identical(e$stata_rc, 693L)
})

test_that("a strict put into a non-conformant tree is datalib_error_conformance, Stata rc 459", {
  # A stray folder whose name is not an IHSN version sits in the survey folder.
  root <- withr::local_tempdir()
  dir.create(file.path(root, "BRA", "BRA_2023_SAEB", "notes"), recursive = TRUE)
  e <- put_cond(dl_put(data.frame(id = 1), "BRA", 2023, "SAEB", root = root))
  expect_s3_class(e, "datalib_error_conformance")
  expect_identical(e$stata_rc, 459L)
  expect_match(conditionMessage(e), "notes")
})
