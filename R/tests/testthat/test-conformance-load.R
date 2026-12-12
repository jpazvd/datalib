# Conformance: the SHARED golden load cases (tests/cases_load.csv at repo
# level) must pass unmodified. expect_n pins the merged (or per-module) row
# count; expect_windex8 pins the count of windex5 == 8 surviving the load
# (the no-mutation contract). nomerge means merge = FALSE (named list).
#
# Provenance: ported verbatim from unicef-drp/datalib-unicef-dev @ v0.9.33
# (a66b6b6) r/tests/testthat/test-conformance-load.R. Changes: the argument
# is `modules` (the name both legs share, Stata's), and suppressMessages()
# wraps the loads, which announce their vintage here.
#
# The HLT cases join on the collection registry (R/inst/collections.yml),
# whose keys include cluster_id -- the owner's decision of 2026-11-21. This
# repository's Stata leg still joins those modules on the legacy families in
# _dtlb_modspec.ado (no cluster_id, no hh_line_number rename) and fails
# l01, l03-l06 on this corpus; aligning it is a separate change.

test_that("shared load conformance cases pass unmodified", {
  cases <- read.csv(file.path(datalib_test_repo_tests(), "cases_load.csv"),
                    colClasses = "character")
  expect_gt(nrow(cases), 0)
  root <- datalib_test_fixture_root()
  expect_true(dir.exists(root))

  nz <- function(x) !is.na(x) && nzchar(x)
  count_windex8 <- function(df) {
    if (!"windex5" %in% names(df)) return(0L)
    w <- as.numeric(df$windex5)
    as.integer(sum(!is.na(w) & w == 8))
  }

  for (i in seq_len(nrow(cases))) {
    cs <- cases[i, ]
    args <- list(country = cs$country, kind = cs$kind, root = root,
                 merge = !nz(cs$nomerge))
    if (nz(cs$year)) args$year <- cs$year
    if (nz(cs$survey)) args$survey <- cs$survey
    if (nz(cs$collection)) args$collection <- cs$collection
    if (nz(cs$master_version)) args$master_version <- cs$master_version
    if (nz(cs$modules)) {
      args$modules <- strsplit(trimws(cs$modules), "\\s+")[[1]]
    }

    if (nz(cs$expect_error)) {
      expect_error(suppressMessages(do.call(datalib_load, args)),
                   class = paste0("datalib_error_", cs$expect_error),
                   info = paste("case", cs$case_id))
      next
    }

    res <- suppressMessages(do.call(datalib_load, args))
    if (is.data.frame(res)) {
      n <- nrow(res)
      w8 <- count_windex8(res)
    } else {
      expect_true(is.list(res), info = paste("case", cs$case_id))
      n <- sum(vapply(res, nrow, integer(1)))
      w8 <- sum(vapply(res, count_windex8, integer(1)))
    }
    expect_identical(as.integer(n), as.integer(cs$expect_n),
                     info = paste("case", cs$case_id, "row count"))
    if (nz(cs$expect_windex8)) {
      expect_identical(as.integer(w8), as.integer(cs$expect_windex8),
                       info = paste("case", cs$case_id, "windex5==8 count"))
    }
    if (nz(cs$expect_provenance) && cs$expect_provenance == "1") {
      frames <- if (is.data.frame(res)) list(res) else res
      for (f in frames) {
        expect_true(all(c("ctrycode", "year") %in% names(f)),
                    info = paste("case", cs$case_id, "provenance columns"))
      }
    }
  }
})

test_that("an undeclared HLT adaptation joins on the registry, outer, line_number normalised", {
  df <- suppressMessages(datalib_load("ZWE", 2019, "MICS", collection = "HLT",
                                      root = datalib_test_fixture_root()))
  i <- attr(df, "datalib")
  expect_identical(i$mergespec_source, "registry")
  expect_identical(i$mergeplan, "hhmembers <- adult <- children <- household")
  expect_true("line_number" %in% names(df))
  expect_false("hh_line_number" %in% names(df))
  expect_identical(names(df)[1:6],
                   c("ctrycode", "year", "source", "svy_id", "cluster_id", "household_id"))
})

test_that("a module the registry does not list is an input error", {
  expect_error(suppressMessages(datalib_load(
    "ZWE", 2019, "MICS", collection = "HLT", modules = "nosuch",
    root = datalib_test_fixture_root())), class = "datalib_error_input")
})

test_that("matched-row NA in the master survives the outer merge (upstream pin)", {
  x <- data.frame(k = c(1L, 2L), v = c(NA_real_, 10))
  y <- data.frame(k = c(1L, 3L), v = c(99, 42))
  m <- dl_merge_outer(x, y, keys = "k")
  m <- m[order(m$k), ]
  expect_true(is.na(m$v[m$k == 1L]))
  expect_identical(m$v[m$k == 2L], 10)
  expect_identical(m$v[m$k == 3L], 42)
})

test_that("loaders never mutate values: windex5 == 8 survives a filename load", {
  res <- suppressMessages(datalib_load(
    "ZWE", 2019, "MICS", kind = "adaptation", collection = "HLT",
    filename = "ZWE_2019_MICS_v02_M_v01_A_HLT_household.dta",
    root = datalib_test_fixture_root()))
  expect_identical(sum(as.numeric(res$windex5) == 8, na.rm = TRUE), 1L)
})

test_that("verbose = FALSE silences the announcements, never the errors", {
  root <- datalib_test_fixture_root()
  expect_message(datalib_load("ZWE", 2019, "MICS", collection = "HLT", root = root),
                 "Loading the latest master vintage: v02")
  expect_silent(datalib_load("ZWE", 2019, "MICS", collection = "HLT", root = root,
                             verbose = FALSE))
  expect_error(datalib_load("ZWE", 2019, "MICS", collection = "HLT", modules = "nosuch",
                            root = root, verbose = FALSE), class = "datalib_error_input")
})

# v1.14.1, registry contract 2: module omitted on an undeclared adaptation of a
# registered collection loads the registry's DEFAULT modules the vintage has
# (IPUMS: hh hl), naming the absent ones in one note and the vintage's other
# registry modules in a second -- the same words as _dtlb_load.ado
# (qa/test_conformance.do CONF-D) and load.py (python/tests/test_conformance_load.py).
ipums_stem <- "ZWE_2019_MICS_v02_M_v01_A_IPUMS"
extra_note_ipums <- "note: the IPUMS default is hh hl; this vintage also has ch wm bh, loaded only when you name them."
serial_note_ipums <- "note: serial is a record counter (each IPUMS file numbers its own rows), not an identifier: never join on it. IPUMS households are identified by sample cluster hhno."
registry_note_ipums <- "note: the IPUMS registry loads 2 modules by default; this vintage has 1 (hh). Not found: hl."

ipums_load <- function(root = datalib_test_fixture_root(), ...) {
  datalib_load("ZWE", 2019, "MICS", collection = "IPUMS", root = root, ...)
}
# rows where two module refs are both present and differ: a wrong pairing
bad_refs <- function(df, a, b) {
  x <- as.numeric(df[[a]]); y <- as.numeric(df[[b]])
  both <- !is.na(x) & !is.na(y)
  sum(x[both] != y[both])
}
# a copy of the fixture library whose IPUMS vintage holds only `keep`
ipums_lib_with <- function(keep, env = parent.frame()) {
  root <- datalib_test_copy_library(datalib_test_fixture_root(), env = env)
  sdir <- file.path(root, "ZWE", "ZWE_2019_MICS", ipums_stem, "Data", "Stata")
  for (m in c("hh", "hl", "ch", "wm", "bh")) {
    if (!m %in% keep) file.remove(file.path(sdir, sprintf("%s_%s.dta", ipums_stem, m)))
  }
  root
}

test_that("registry default: the IPUMS fixture loads hh and hl, naming the rest", {
  msgs <- testthat::capture_messages(df <- ipums_load())
  expect_true(extra_note_ipums %in% trimws(msgs))
  expect_true(serial_note_ipums %in% trimws(msgs))
  expect_identical(nrow(df), 7L)
  i <- attr(df, "datalib")
  expect_identical(i$modules, "hh hl")
  expect_identical(i$mergeplan, "hl <- hh")
  expect_identical(i$mergespec_source, "registry")
  expect_true("line_number" %in% names(df))
  expect_false("lineno" %in% names(df))
  expect_identical(bad_refs(df, "hl_ref", "hh_ref"), 0L)
})

test_that("registry default: a full HLT vintage prints no note", {
  msgs <- testthat::capture_messages(
    df <- datalib_load("ZWE", 2019, "MICS", collection = "HLT",
                       root = datalib_test_fixture_root()))
  expect_false(any(grepl("registry loads|default is|record counter", msgs)))
  expect_identical(nrow(df), 6L)
})

test_that("registry default: an explicit module the vintage lacks still errors", {
  expect_error(suppressMessages(ipums_load(modules = c("hh", "fs"))),
               class = "datalib_error_not_found")
})

test_that("registry default: an absent default module is named", {
  msgs <- testthat::capture_messages(df <- ipums_load(root = ipums_lib_with("hh")))
  expect_true(registry_note_ipums %in% trimws(msgs))
  expect_identical(nrow(df), 3L)
})

test_that("registry default: no default module present is not found, naming them", {
  e <- expect_error(suppressMessages(ipums_load(root = ipums_lib_with("wm"))),
                    class = "datalib_error_not_found")
  expect_match(conditionMessage(e), "No module the IPUMS registry loads by default (hh hl)",
               fixed = TRUE)
})

test_that("registry default: verbose = FALSE silences the notes", {
  expect_silent(df <- ipums_load(verbose = FALSE))
  expect_identical(nrow(df), 7L)
})

# Registry contract 2, the IPUMS join (qa/test_conformance.do CONF-I): the keys
# verified on the real deposits, the serial trap, and the birth level.
test_that("the IPUMS registry entry is the verified one", {
  reg <- registry_collection("IPUMS")
  expect_identical(as.character(unlist(reg$keys_hh)), c("sample", "cluster", "hhno"))
  expect_identical(as.character(unlist(reg$keys_person)), c("sample", "cluster", "hhno", "line_number"))
  expect_identical(as.character(unlist(reg$keys_birth)),
                   c("sample", "cluster", "hhno", "line_number", "linenobh"))
  expect_identical(reg$default_modules, c("hh", "hl"))
  expect_identical(reg$record_counters, "serial")
  expect_identical(reg$modules$bh$level, "birth")
  expect_identical(reg$modules$hl$linevar, "lineno")
})

test_that("the fixture's serial is a trap: joined on it, ch lands on other households", {
  sdir <- file.path(datalib_test_fixture_root(), "ZWE", "ZWE_2019_MICS", ipums_stem, "Data", "Stata")
  ch <- as.data.frame(haven::read_dta(file.path(sdir, sprintf("%s_ch.dta", ipums_stem))))
  hh <- as.data.frame(haven::read_dta(file.path(sdir, sprintf("%s_hh.dta", ipums_stem))))
  wrong <- merge(ch, hh, by = c("sample", "serial"))
  expect_gt(nrow(wrong), 0L)
  expect_identical(bad_refs(wrong, "ch_ref", "hh_ref"), nrow(wrong))
})

test_that("IPUMS children join their own household", {
  df <- ipums_load(modules = c("hh", "ch"), verbose = FALSE)
  expect_identical(nrow(df), 3L)
  expect_identical(bad_refs(df, "ch_ref", "hh_ref"), 0L)
  expect_true("linemc" %in% names(df))
  expect_false("linech" %in% names(df))
})

test_that("IPUMS person modules chain on the person keys", {
  df <- ipums_load(modules = c("hh", "hl", "ch", "wm"), verbose = FALSE)
  expect_identical(nrow(df), 7L)
  for (r in c("ch_ref", "wm_ref", "hh_ref")) expect_identical(bad_refs(df, "hl_ref", r), 0L)
})

test_that("IPUMS births: alone, and with the household attached m:1", {
  b <- ipums_load(modules = "bh", verbose = FALSE)
  expect_identical(nrow(b), 4L)
  expect_true(all(c("line_number", "linenobh") %in% names(b)))
  expect_false("linewm" %in% names(b))
  df <- ipums_load(modules = c("hh", "bh"), verbose = FALSE)
  expect_identical(nrow(df), 5L)
  expect_identical(attr(df, "datalib")$mergeplan, "bh <- hh")
  expect_identical(bad_refs(df, "bh_ref", "hh_ref"), 0L)
})

test_that("IPUMS births with a person module are refused", {
  e <- expect_error(ipums_load(modules = c("wm", "bh"), verbose = FALSE),
                    class = "datalib_error_input")
  expect_match(conditionMessage(e), "bh is one row per birth", fixed = TRUE)
  expect_identical(e$stata_rc, 198L)
})

test_that("a master load names each adaptation with its collection and master", {
  # ZWE 2019 MICS holds an HLT v01 and an IPUMS v01 on master v02; Stata used
  # to print that menu as "v01 v01". Same words in all three legs (2.0.1).
  msgs <- testthat::capture_messages(
    datalib_load("ZWE", 2019, "MICS", kind = "master",
                 root = datalib_test_fixture_root()))
  expect_true(any(grepl(
    "Adaptation vintages available: HLT v01 (master v02), IPUMS v01 (master v02).",
    msgs, fixed = TRUE)))
})
