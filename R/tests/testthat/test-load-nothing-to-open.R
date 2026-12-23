# #245: a load that finds nothing to open says what the vintage holds, and
# names the call that opens a file no module opens. The same cases and the
# same sentences as Stata's LD-12 to LD-17 (qa/test_loaddefaults.do) and
# Python's test_load_nothing_to_open.py; only the call in the hint is R's own.

S15 <- "XAA_2015_XHS_v01_M"
FIVE <- "It holds 5 .dta files: AFHR70FL.DTA, Zeta.dta, alpha.dta, my file.dta, producer_file.dta."
HINT <- sprintf("To open a file not named %s_<module>.dta, give its name: filename = \"AFHR70FL.DTA\"", S15)

# A scratch library: each vintage's Data/Stata holds copies of one small .dta
# under the names given; `extra` adds what must not be listed.
nto_library <- function() {
  root <- tempfile("dl_nto_")
  dir.create(root)
  src <- file.path(root, "src.dta")
  haven::write_dta(data.frame(x = 1:3), src)
  fill <- function(folder, names) {
    d <- file.path(root, "XAA", sub("_v01_M.*$", "", folder), folder, "Data", "Stata")
    dir.create(d, recursive = TRUE)
    for (n in names) file.copy(src, file.path(d, n))
    d
  }
  d15 <- fill("XAA_2015_XHS_v01_M",
              c("AFHR70FL.DTA", "Zeta.dta", "alpha.dta", "my file.dta", "producer_file.dta", ".hidden.dta"))
  writeLines("not data", file.path(d15, "notes.txt"))
  dir.create(file.path(d15, "sub.dta"))
  fill("XAA_2016_XHS_v01_M", "XAA_2016_XHS_v01_M_hh.dta")
  fill("XAA_2018_XHS_v01_M", c(sprintf("XAA_2018_XHS_v01_M_m%02d.dta", 1:11), "zz_other.dta"))
  d19 <- fill("XAA_2019_XHS_v01_M", character())
  writeLines("not data", file.path(d19, "notes.txt"))
  fill("XAA_2017_XHS_v01_M_v01_A_IPUMS", "producer.dta")
  fill("XAA_2020_XHS_v01_M", "XAA_2020_XHS_v01_M.dta")
  unlink(src)
  root
}

# the condition a call raises, and its message split into its lines
nto_error <- function(expr) {
  e <- tryCatch({ force(expr); NULL }, error = function(e) e)
  if (is.null(e)) return(NULL)
  list(rc = e$stata_rc, class = class(e)[1],
       lines = strsplit(conditionMessage(e), "\n  ", fixed = TRUE)[[1]])
}

test_that("no module asked for: what was looked for, the files there, filename (#245)", {
  root <- nto_library()
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  e <- nto_error(datalib("XAA", 2015, "XHS", vm = 1, root = root))
  expect_identical(e$rc, 601L)
  expect_identical(e$class, "datalib_error_not_found")
  expect_length(e$lines, 3L)
  expect_true(startsWith(e$lines[1], sprintf("No data for %s available: ", S15)))
  expect_true(endsWith(e$lines[1], sprintf(" holds neither %s.dta nor any %s_<module>.dta.", S15, S15)))
  expect_identical(e$lines[2:3], c(FIVE, HINT))
})

test_that("a module asked for that is not there gets the same listing (#245)", {
  root <- nto_library()
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  e <- nto_error(datalib("XAA", 2015, "XHS", vm = 1, module = "producer_file", root = root))
  expect_identical(e$rc, 601L)
  expect_length(e$lines, 3L)
  expect_true(startsWith(e$lines[1], sprintf("File %s_producer_file.dta not found under ", S15)))
  expect_identical(e$lines[2:3], c(FIVE, HINT))
})

test_that("the call the hint names opens the file (#245)", {
  root <- nto_library()
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  df <- suppressMessages(datalib("XAA", 2015, "XHS", vm = 1, filename = "AFHR70FL.DTA", root = root))
  expect_identical(nrow(df), 3L)
})

test_that("one module file, not the one asked for: listed, and no hint (#245)", {
  root <- nto_library()
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  e <- nto_error(datalib("XAA", 2016, "XHS", vm = 1, module = "hl", root = root))
  expect_identical(e$rc, 601L)
  expect_identical(e$lines[-1], "It holds 1 .dta file: XAA_2016_XHS_v01_M_hh.dta.")
})

test_that("ten files are named, then 'and N more'; the hint may name an eleventh (#245)", {
  root <- nto_library()
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  e <- nto_error(datalib("XAA", 2018, "XHS", vm = 1, module = "zz", root = root))
  ten <- paste(sprintf("XAA_2018_XHS_v01_M_m%02d.dta", 1:10), collapse = ", ")
  expect_identical(e$lines[-1], c(
    sprintf("It holds 12 .dta files: %s, and 2 more.", ten),
    "To open a file not named XAA_2018_XHS_v01_M_<module>.dta, give its name: filename = \"zz_other.dta\""))
})

test_that("a Data/Stata with no .dta at all says so (#245)", {
  root <- nto_library()
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  e <- nto_error(datalib("XAA", 2019, "XHS", vm = 1, root = root))
  expect_identical(e$rc, 601L)
  expect_identical(e$lines[-1], "It holds no .dta files.")
})

test_that("an IPUMS adaptation: the registry's line or the file's, then the listing (#245)", {
  root <- nto_library()
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  stem <- "XAA_2017_XHS_v01_M_v01_A_IPUMS"
  tail <- c("It holds 1 .dta file: producer.dta.",
            sprintf("To open a file not named %s_<module>.dta, give its name: filename = \"producer.dta\"", stem))
  e <- nto_error(datalib("XAA", 2017, "XHS", collection = "IPUMS", vm = 1, va = 1, root = root))
  expect_identical(e$rc, 601L)
  expect_true(startsWith(e$lines[1], "No module the IPUMS registry loads by default (hh hl) is in this vintage"))
  expect_identical(e$lines[-1], tail)
  e <- nto_error(datalib("XAA", 2017, "XHS", collection = "IPUMS", vm = 1, va = 1, module = "hl", root = root))
  expect_identical(e$rc, 601L)
  expect_true(startsWith(e$lines[1], sprintf("File %s_hl.dta not found under ", stem)))
  expect_identical(e$lines[-1], tail)
})

test_that("a vintage holding only <stem>.dta still loads, with no listing (#201)", {
  root <- nto_library()
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  df <- suppressMessages(datalib("XAA", 2020, "XHS", vm = 1, root = root))
  expect_identical(nrow(df), 3L)
  expect_identical(attr(df, "datalib")$filename1, "XAA_2020_XHS_v01_M.dta")
})
