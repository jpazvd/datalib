# The front door's load behaviour, held to this repository's Stata leg.
#
# LD-* cases are ports of qa/test_loaddefaults.do, run against copies of the
# committed demo library (qa/fixtures/library, built by datalib_makelib), so
# a case may delete masters or add vintages without touching the fixture.
# Exit codes are compared through the condition's `stata_rc`.

demo <- function(env = parent.frame()) {
  datalib_test_copy_library(file.path(datalib_test_repo_root(), "qa", "fixtures", "library"), env)
}
rc_of <- function(expr) {
  e <- tryCatch({ suppressMessages(expr); NULL }, error = function(e) e)
  if (is.null(e)) 0L else e$stata_rc
}
drop_masters <- function(root) {
  for (v in c("v01", "v02")) {
    unlink(file.path(root, "XAA", "XAA_2015_XHS", paste0("XAA_2015_XHS_", v, "_M")), recursive = TRUE)
  }
}

test_that("LD-1 master-first is the default, and the stamp says what arrived", {
  root <- demo()
  df <- suppressMessages(datalib("XAA", 2015, "XHS", root = root))
  i <- attr(df, "datalib")
  expect_identical(i$kind, "master")
  expect_identical(i$collection, "")
  expect_identical(i$vintage, "v02")
  expect_identical(i$vintage_source, "latest")
})

test_that("the latest vintage chosen is announced, so a log names the delivery", {
  root <- demo()
  expect_message(datalib("XAA", 2015, "XHS", root = root),
                 "Loading the latest master vintage: v02. Name one with vm = NN to pin it.",
                 fixed = TRUE)
  expect_message(datalib("XAA", 2015, "XHS", root = root),
                 "Master vintages available for XAA 2015 XHS: v01 v02 -- loaded v02.",
                 fixed = TRUE)
  # a pinned vintage announces nothing about latest
  msgs <- testthat::capture_messages(datalib("XAA", 2015, "XHS", vm = "01", root = root))
  expect_false(any(grepl("latest master", msgs)))
})

test_that("LD-2 no master, one adaptation: load it and say so", {
  root <- demo(); drop_masters(root)
  expect_message(datalib("XAA", 2015, "XHS", root = root), "loading the HCL adaptation instead")
  df <- suppressMessages(datalib("XAA", 2015, "XHS", root = root))
  expect_identical(attr(df, "datalib")$kind, "adaptation")
  expect_identical(attr(df, "datalib")$collection, "HCL")
})

test_that("LD-3 master asked for explicitly is an error, not a switch (601)", {
  root <- demo(); drop_masters(root)
  expect_identical(rc_of(datalib("XAA", 2015, "XHS", master = TRUE, root = root)), 601L)
})

test_that("LD-4 several adaptations: refuse to guess (198); collection resolves it", {
  root <- demo(); drop_masters(root)
  src <- file.path(root, "XAA", "XAA_2015_XHS", "XAA_2015_XHS_v01_M_v01_A_HCL")
  dst <- sub("HCL$", "HLT", src)
  dir.create(file.path(dst, "Data", "Stata"), recursive = TRUE)
  for (f in list.files(file.path(src, "Data", "Stata"), pattern = "\\.dta$")) {
    file.copy(file.path(src, "Data", "Stata", f), file.path(dst, "Data", "Stata", sub("HCL", "HLT", f)))
  }
  expect_identical(rc_of(datalib("XAA", 2015, "XHS", root = root)), 198L)
  df <- suppressMessages(datalib("XAA", 2015, "XHS", collection = "HCL", root = root))
  expect_identical(attr(df, "datalib")$collection, "HCL")
})

test_that("LD-5 master and collection contradict each other (198)", {
  root <- demo()
  expect_identical(rc_of(datalib("XAA", 2015, "XHS", master = TRUE, collection = "HCL", root = root)), 198L)
})

test_that("LD-6 the stamp survives suppressMessages()", {
  root <- demo(); drop_masters(root)
  df <- suppressMessages(datalib("XAA", 2015, "XHS", collection = "HCL", root = root))
  expect_identical(attr(df, "datalib")$kind, "adaptation")
})

test_that("modules join on their declared structure (yaml), ancestors onto the finest", {
  root <- demo()
  df <- suppressMessages(datalib("XAA", 2015, "XHS", vm = 1, root = root))
  i <- attr(df, "datalib")
  expect_identical(i$mergeplan, "roster <- household")
  expect_identical(i$mergespec_source, "yaml")
  roster <- haven::read_dta(file.path(root, "XAA", "XAA_2015_XHS", "XAA_2015_XHS_v01_M",
                                      "Data", "Stata", "XAA_2015_XHS_v01_M_roster.dta"))
  expect_identical(nrow(df), nrow(roster))
  expect_true(all(c("ctrycode", "year", "hhid", "pid") %in% names(df)))
  expect_message(datalib("XAA", 2015, "XHS", vm = 1, root = root), "joining modules")
  msgs <- testthat::capture_messages(datalib("XAA", 2015, "XHS", vm = 1, nowarning = TRUE, root = root))
  expect_false(any(grepl("joining modules", msgs)))
})

test_that("structure is read from the file's characteristics when there is no datalib.yaml", {
  root <- demo()
  f <- file.path(root, "XAA", "XAA_2015_XHS", "XAA_2015_XHS_v01_M_v01_A_HCL",
                 "Data", "Stata", "XAA_2015_XHS_v01_M_v01_A_HCL_roster.dta")
  ch <- dl_dta_chars(f)[["_dta"]]
  expect_identical(unname(ch[c("datalib_level", "datalib_keys", "datalib_parent")]),
                   c("person", "hhid pid", "household"))
  df <- suppressMessages(datalib("XAA", 2015, "XHS", collection = "HCL", vm = 1, root = root))
  expect_identical(attr(df, "datalib")$mergespec_source, "char")
  # with no vm the latest master (v02) is chosen, and HCL was built off v01:
  # Stata fails there too (601), so this leg says why instead of guessing
  expect_identical(rc_of(datalib("XAA", 2015, "XHS", collection = "HCL", root = root)), 601L)
})

test_that("several finest levels are refused rather than multiplied (459)", {
  root <- demo()
  e <- tryCatch(suppressMessages(datalib("XAA", 2021, "XSA", root = root)), error = function(e) e)
  expect_s3_class(e, "datalib_error_input")
  expect_identical(e$stata_rc, 459L)
  expect_match(conditionMessage(e), "finest level of their own branch")
  df <- suppressMessages(datalib("XAA", 2021, "XSA", module = "student", root = root))
  expect_identical(attr(df, "datalib")$mergeplan, "student")
  df2 <- suppressMessages(datalib("XAA", 2021, "XSA", module = c("student", "classroom", "school"),
                                  root = root))
  expect_identical(attr(df2, "datalib")$mergeplan, "student <- classroom <- school")
})

test_that("nomerge loads the finest module alone and names what it did not join", {
  root <- demo()
  expect_message(df <- datalib("XAA", 2015, "XHS", vm = 1, nomerge = TRUE, root = root),
                 "nomerge -- loaded roster alone. Not joined: household")
  roster <- haven::read_dta(
    file.path(root, "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M/Data/Stata/XAA_2015_XHS_v01_M_roster.dta"))
  expect_identical(setdiff(names(df), c("ctrycode", "year")), setdiff(names(roster), c("ctrycode", "year")))
  lst <- suppressMessages(datalib_load("XAA", 2015, "XHS", master_version = 1, merge = FALSE, root = root))
  expect_identical(sort(names(lst)), c("household", "roster"))
})

test_that("the working vintage: default when present, announced, and wrk insists on it", {
  root <- demo()
  expect_identical(rc_of(datalib("XAA", 2015, "XHS", wrk = TRUE, root = root)), 601L)
  v1 <- file.path(root, "XAA", "XAA_2015_XHS", "XAA_2015_XHS_v01_M")
  wk <- file.path(root, "XAA", "XAA_2015_XHS", "XAA_2015_XHS_vWRK_M")
  dir.create(file.path(wk, "Data", "Stata"), recursive = TRUE)
  file.copy(file.path(v1, "datalib.yaml"), wk)
  for (f in list.files(file.path(v1, "Data", "Stata"))) {
    file.copy(file.path(v1, "Data", "Stata", f), file.path(wk, "Data", "Stata", sub("_v01_M", "_vWRK_M", f)))
  }
  expect_message(df <- datalib("XAA", 2015, "XHS", root = root), "loading the WORKING vintage")
  expect_identical(attr(df, "datalib")$vintage, "vWRK")
  expect_identical(attr(df, "datalib")$vintage_source, "wrk-default")
  df <- suppressMessages(datalib("XAA", 2015, "XHS", vm = 2, root = root))
  expect_identical(attr(df, "datalib")$vintage, "v02")
  df <- suppressMessages(datalib("XAA", 2015, "XHS", vm = 2, wrk = TRUE, root = root))
  expect_identical(attr(df, "datalib")$vintage_source, "wrk-forced")
  # an adaptation cannot be built off vWRK
  expect_identical(rc_of(datalib("XAA", 2015, "XHS", collection = "HCL", root = root)), 601L)
})

test_that("provenance is stamped as Stata stamps _dta characteristics", {
  root <- demo()
  df <- suppressMessages(datalib("XAA", 2015, "XHS", vm = "v01", root = root))
  expect_identical(attr(df, "datalib_idno"), "XAA_2015_XHS_v01_M")
  expect_match(attr(df, "datalib_source"), "XAA_2015_XHS_v01_M$")
  expect_true(nzchar(attr(df, "datalib_loaded")))
  expect_true(nzchar(attr(df, "datalib_pkgversion")))
  expect_identical(sort(attr(df, "datalib_files")),
                   c("XAA_2015_XHS_v01_M_household.dta", "XAA_2015_XHS_v01_M_roster.dta"))
})

test_that("the data names its library: root, relpath and the marker's id (2.4.0)", {
  root <- demo()
  df <- suppressMessages(datalib("XAA", 2015, "XHS", vm = "v01", root = root))
  expect_identical(attr(df, "datalib_relpath"), "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M")
  expect_identical(attr(df, "datalib_source"),
                   file.path(attr(df, "datalib_root"), attr(df, "datalib_relpath")))
  expect_identical(normalizePath(attr(df, "datalib_root"), "/"), normalizePath(root, "/"))
  # the committed marker carries no id, so none is stamped
  expect_identical(attr(df, "datalib_library_id"), "")
  marker <- file.path(root, ".datalib", "marker")
  cat('id: "4c1d2e3f-0000-4000-8000-00000000f240"\n', file = marker, append = TRUE)
  parts <- datalib_load("XAA", 2015, "XHS", master_version = 1, merge = FALSE,
                        root = root, verbose = FALSE)
  for (df in parts) {
    expect_identical(attr(df, "datalib_library_id"), "4c1d2e3f-0000-4000-8000-00000000f240")
    expect_identical(attr(df, "datalib_relpath"), "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M")
  }
})

test_that("a load option without a full specification names what is missing", {
  root <- demo()
  e <- tryCatch(datalib(country = "XAA", vm = 1, root = root), error = function(e) e)
  expect_s3_class(e, "datalib_error_input")
  expect_match(conditionMessage(e), "vm only applies to a load")
  expect_match(conditionMessage(e), "year, survey are missing")
  expect_error(datalib(country = "XAA", root = root), class = "datalib_error_input")
})

test_that("filename reads one file as-is", {
  root <- demo()
  df <- suppressMessages(datalib("XAA", 2015, "XHS", vm = 1,
                                 filename = "XAA_2015_XHS_v01_M_household.dta", root = root))
  raw <- haven::read_dta(file.path(root, "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M/Data/Stata/XAA_2015_XHS_v01_M_household.dta"))
  expect_identical(names(df), names(raw))
  expect_identical(attr(df, "datalib_files"), "XAA_2015_XHS_v01_M_household.dta")
})

test_that("dl_get keeps its call shape: vm = 1 pinned by default", {
  root <- demo()
  msgs <- testthat::capture_messages(df <- dl_get("XAA", 2015, "XHS", module = "household", root = root))
  expect_identical(attr(df, "datalib")$vintage, "v01")
  expect_false(any(grepl("latest master", msgs)))
  df <- suppressMessages(dl_get("XAA", 2015, "XHS", module = "household", latest = TRUE, root = root))
  expect_identical(attr(df, "datalib")$vintage, "v02")
})

test_that("the registry speaks only for an HLT/IPUMS vintage that declares nothing", {
  root <- datalib_test_copy_library(datalib_test_fixture_root())
  df <- suppressMessages(datalib("ZWE", 2019, "MICS", collection = "HLT", root = root))
  expect_identical(attr(df, "datalib")$mergespec_source, "registry")
  expect_identical(nrow(df), 6L)
  # front-door nomerge on the registry path: the first person module alone
  expect_message(one <- datalib("ZWE", 2019, "MICS", collection = "HLT", nomerge = TRUE, root = root),
                 "nomerge -- loaded hhmembers alone")
  expect_identical(attr(one, "datalib_files"), "ZWE_2019_MICS_v02_M_v01_A_HLT_hhmembers.dta")
  vdir <- file.path(root, "ZWE", "ZWE_2019_MICS", "ZWE_2019_MICS_v02_M_v01_A_HLT")
  # a datalib.yaml WITHOUT module_schema: declares nothing about the modules,
  # so the default module list is still the registry's (register K1)
  writeLines(c("country: ZWE", "year: 2019", "survey: MICS", "kind: adaptation"),
             file.path(vdir, "datalib.yaml"))
  df <- suppressMessages(datalib("ZWE", 2019, "MICS", collection = "HLT", root = root))
  expect_identical(attr(df, "datalib")$mergespec_source, "registry")
  expect_identical(attr(df, "datalib")$modules, "household hhmembers adult children")
  expect_identical(nrow(df), 6L)
  # a datalib.yaml module_schema: block takes precedence over the registry
  writeLines(c("module_schema:",
               "  household:",
               "    level: household",
               "    keys: svy_id cluster_id household_id",
               "    parent: ",
               "    parentkeys: ",
               "  adult:",
               "    level: person",
               "    keys: svy_id cluster_id household_id line_number",
               "    parent: household",
               "    parentkeys: svy_id cluster_id household_id"),
             file.path(vdir, "datalib.yaml"))
  df <- suppressMessages(datalib("ZWE", 2019, "MICS", collection = "HLT",
                                 module = c("household", "adult"), root = root))
  expect_identical(attr(df, "datalib")$mergespec_source, "yaml")
  expect_identical(attr(df, "datalib")$mergeplan, "adult <- household")
  expect_identical(nrow(df), 3L)   # the declared join keeps the finest module's rows
})

test_that("LD-10 a vintage deposited without a module loads its one file (#201)", {
  root <- file.path(tempfile("dl_nomod_"))
  dir.create(root)
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  df0 <- data.frame(hhid = 1:4, poor = c(0, 1, 1, 0))
  datalib_put(df0, country = "XAA", year = 2020, survey = "XNM", root = root)
  # put wrote <stem>.dta, no module token: this used to be "holds no module files"
  df <- suppressMessages(datalib_get(country = "XAA", year = 2020, survey = "XNM", root = root))
  expect_identical(nrow(df), 4L)
  expect_true(all(c("hhid", "poor", "ctrycode", "year") %in% names(df)))
  i <- attr(df, "datalib")
  expect_identical(i$modules, "")
  expect_identical(i$filename1, "XAA_2020_XNM_v01_M.dta")
  expect_identical(attr(df, "datalib_files"), "XAA_2020_XNM_v01_M.dta")
  df1 <- suppressMessages(datalib_get(country = "XAA", year = 2020, survey = "XNM", vm = 1, root = root))
  expect_identical(nrow(df1), 4L)
})

test_that("LD-11 a vintage with no data file at all is an error (601)", {
  root <- file.path(tempfile("dl_nomod_"))
  dir.create(root)
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  f <- datalib_put(data.frame(hhid = 1:2), country = "XAA", year = 2020, survey = "XNM", root = root)
  unlink(f)
  expect_identical(rc_of(datalib_get(country = "XAA", year = 2020, survey = "XNM", root = root)), 601L)
})
