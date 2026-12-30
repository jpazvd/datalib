# datalib (R) - access the IHSN-organized survey archive.
# Mirrors the Python reference package and the Stata `datalib` command.
# See docs/taxonomy.md. Requires `haven` for read/write of Stata .dta.
#
# Prototype: functions are sourceable now; a proper R package (DESCRIPTION,
# NAMESPACE, roxygen man/) is the next step.

# The vintage folder plan, plan "default". CANONICAL definition lives in
# config/folderplan.yml and is shared with the Stata and Python legs;
# python/tests/test_folderplan.py asserts this copy equals it. Do not edit
# one leg without the YAML -- six copies of this list had already drifted.
DATALIB_SKELETON <- c(
  "Data", "Data/Original", "Data/Stata", "Data/SPSS", "Data/R", "Data/Other",
  "Doc", "Doc/Questionnaires", "Doc/Reports", "Doc/Technical", "Programs"
)

#' Library root, in this package's original return shape
#'
#' A thin wrapper over [datalib_root()], kept so existing callers are
#' unaffected: it still returns a forward-slashed character scalar with no
#' trailing separator, and still stops when nothing resolves. What it gains is
#' the rest of the resolution order -- the configuration files -- which it
#' previously could not see.
dl_root <- function(root = NULL) {
  resolved <- datalib_root(root)
  sub("/+$", "", gsub("\\\\", "/", resolved))
}

dl_survey_id <- function(country, year, survey)
  sprintf("%s_%04d_%s", toupper(country), as.integer(year), toupper(survey))

dl_version_name <- function(country, year, survey, vm = 1, collection = NULL, va = 1) {
  base <- sprintf("%s_v%02d_M", dl_survey_id(country, year, survey), as.integer(vm))
  if (!is.null(collection) && nzchar(collection))
    sprintf("%s_v%02d_A_%s", base, as.integer(va), toupper(collection))
  else base
}

dl_parse_id <- function(name) {
  re <- "^([A-Za-z]{3})_([0-9]{4})_([A-Za-z0-9]+)_v([0-9]+)_M(?:_v([0-9]+)_A_([A-Za-z0-9]+))?$"
  m <- regmatches(name, regexec(re, name, perl = TRUE))[[1]]
  if (length(m) == 0) return(NULL)
  harmonized <- nzchar(m[7])
  list(ctry = m[2], year = m[3], svy = m[4], vm = m[5], va = m[6], clct = m[7],
       harmonized = harmonized, kind = if (harmonized) "harmonized" else "master")
}

dl_version_dir <- function(root, country, year, survey, vm = 1, collection = NULL, va = 1)
  file.path(root, toupper(country), dl_survey_id(country, year, survey),
            dl_version_name(country, year, survey, vm, collection, va))

dl_data_file <- function(root, country, year, survey, module = NULL,
                         vm = 1, collection = NULL, va = 1) {
  vdir <- dl_version_dir(root, country, year, survey, vm, collection, va)
  ver <- basename(vdir)
  suffix <- if (!is.null(module) && nzchar(module)) paste0("_", module) else ""
  file.path(vdir, "Data", "Stata", paste0(ver, suffix, ".dta"))
}

dl_find_latest <- function(root, country, year, survey, collection = NULL) {
  sdir <- file.path(root, toupper(country), dl_survey_id(country, year, survey))
  if (!dir.exists(sdir)) return(NULL)
  best_key <- c(-1, -1); best_dir <- NULL
  for (nm in list.dirs(sdir, recursive = FALSE, full.names = FALSE)) {
    info <- dl_parse_id(nm); if (is.null(info)) next
    if (!is.null(collection) && nzchar(collection)) {
      if (!info$harmonized || toupper(info$clct) != toupper(collection)) next
      key <- c(as.integer(info$vm), as.integer(info$va))
    } else {
      if (info$harmonized) next
      key <- c(as.integer(info$vm), 0)
    }
    if (key[1] > best_key[1] || (key[1] == best_key[1] && key[2] > best_key[2])) {
      best_key <- key; best_dir <- file.path(sdir, nm)
    }
  }
  best_dir
}

#' Load a survey: the datalib front door
#'
#' The R spelling of Stata's `datalib, country() year() survey() ...` load:
#' the same option names and values, the same defaults, the same
#' announcements. Provenance: the load branch of this repository's
#' stata/src/d/datalib.ado, delegating to the engine ported from
#' stata/src/_/_dtlb_load.ado (load_engine.R).
#'
#' * master first: with neither `master`, `adaptation` nor `collection`, the
#'   latest master vintage loads; if the survey holds no master and exactly
#'   one adaptation collection, that adaptation loads and the call says so;
#' * `vm`/`va` default to the latest vintage (numeric maximum), and the
#'   choice is announced ("Loading the latest master vintage: v02. Name one
#'   with vm = NN to pin it.") so a log records which delivery produced the
#'   numbers; `wrk = TRUE` asks for the working vintage `vWRK`;
#' * modules are joined on their declared structure (datalib.yaml
#'   `module_schema:`, the file's `datalib_*` characteristics), ancestors
#'   onto the finest module; an HLT/IPUMS adaptation that declares nothing
#'   joins on the collection registry's keys (outer); anything else falls
#'   back to the legacy families. `nomerge = TRUE` loads one module alone;
#' * a load option without a complete `country`/`year`/`survey` is an error
#'   naming what is missing, never silently dropped.
#'
#' Messages are the Stata console output; silence them with
#' `suppressMessages()`, the R spelling of `quietly`.
#'
#' @param country,year,survey The survey to load; all three are required.
#' @param module Module suffix(es), a character vector or one
#'   space-separated string.
#' @param collection Adaptation collection (implies `adaptation`; `"HLT"`
#'   when `adaptation = TRUE` and none is named).
#' @param vm,va Master / adaptation vintage: `1`, `"01"`, `"v01"`, `"V01"`,
#'   or `"WRK"`. `NULL` = latest, announced.
#' @param latest Axis selector, as in Stata: with `year` given it changes
#'   nothing (vintages already default to the latest).
#' @param root Library root (Stata's `library()`); `NULL` resolves through
#'   [datalib_root()].
#' @param master,adaptation Ask for the master or a harmonized adaptation.
#' @param wrk Load the working vintage (`..._vWRK_M`).
#' @param filename Exact file under `Data/Stata`, read as-is: the way to open
#'   a file no `module` opens, such as one filed under its producer's name.
#'   A load that finds nothing to open lists the `.dta` files there and names
#'   this argument (#245).
#' @param nomerge Load the finest module alone instead of joining.
#' @param nowarning Suppress the joining table.
#' @return A data.frame stamped as [datalib_load()] documents.
#' @export
datalib <- function(country = NULL, year = NULL, survey = NULL, module = NULL,
                    collection = NULL, vm = NULL, va = NULL, latest = FALSE,
                    root = NULL, master = FALSE, adaptation = FALSE, wrk = FALSE,
                    filename = NULL, nomerge = FALSE, nowarning = FALSE) {
  full <- nz_arg(country) && nz_arg(year) && nz_arg(survey)
  if (!full) {
    # THE CONSUMED-OPTIONS INVARIANT (subcommand_redesign_plan.md 3.12): a
    # load option without a complete specification is a load request missing
    # something, and answering it with anything else discards what was asked.
    loadonly <- c(
      if (nz_arg(vm)) "vm", if (nz_arg(va)) "va",
      if (!is.null(module) && length(module) && any(nzchar(module))) "module",
      if (nz_arg(filename)) "filename",
      if (isTRUE(wrk)) "wrk", if (isTRUE(nomerge)) "nomerge")
    missing <- c(if (!nz_arg(country)) "country", if (!nz_arg(year)) "year",
                 if (!nz_arg(survey)) "survey")
    isare <- if (length(missing) == 1L) "is" else "are"
    if (length(loadonly)) {
      err_input(dl_lines(
        sprintf("%s only applies to a load, and this is not a complete specification.",
                paste(loadonly, collapse = ", ")),
        sprintf("Did you mean to load? %s %s missing.", paste(missing, collapse = ", "), isare),
        sprintf("Or drop %s to see what is available.", paste(loadonly, collapse = ", "))))
    }
    # A partial specification is a question (Stata answers it with a search
    # table, divergence_register.md row 2); the catalog search is not in the R
    # leg yet, so point at the enumerators that answer it.
    hint <- if (!nz_arg(country)) "datalib_countries()" else
      if (!nz_arg(year) || !nz_arg(survey)) sprintf("datalib_surveys(\"%s\")", toupper(trimws(country)))
    err_input(dl_lines(
      sprintf("datalib() loads a survey and needs country, year and survey: %s %s missing.",
              paste(missing, collapse = ", "), isare),
      sprintf("To see what is available: %s.", hint)))
  }
  dl_load_engine(
    country = country, year = year, survey = survey, module = module,
    collection = collection, vm = vm, va = va, latest = latest,
    master = master, adaptation = adaptation, wrk = wrk, filename = filename,
    nomerge = nomerge, nowarning = nowarning, root = root, call = sys.call()
  )
}

#' Load a dataset, in this package's original call shape
#'
#' A thin wrapper over [datalib()], kept so existing callers are unaffected:
#' `vm`/`va` still default to 1 (pinned, so nothing is announced), `latest =
#' TRUE` still means "the latest vintage", and `module = NULL` still reads the
#' unsuffixed `<vintage>.dta` when the vintage has one. What it gains is the
#' front door's resolution, declared-structure merge and provenance stamps.
#' It returns a data.frame (haven-labelled columns preserved).
dl_get <- function(country, year, survey, module = NULL, collection = NULL,
                   vm = 1, va = 1, latest = FALSE, root = NULL) {
  has_clct <- !is.null(collection) && nzchar(collection)
  filename <- NULL
  if (is.null(module) || !nzchar(module)) {
    r <- dl_root(root)
    vdir <- if (latest) dl_find_latest(r, country, year, survey, collection)
            else dl_version_dir(r, country, year, survey, vm, collection, va)
    if (!is.null(vdir)) {
      f <- file.path(vdir, "Data", "Stata", paste0(basename(vdir), ".dta"))
      if (file.exists(f)) filename <- basename(f)
    }
  }
  datalib(country, year, survey, module = module,
          collection = if (has_clct) collection else NULL,
          vm = if (latest) NULL else vm,
          va = if (latest || !has_clct) NULL else va,
          root = root, filename = filename)
}

dl_put <- function(data, country, year, survey, module = NULL, collection = NULL,
                   vm = 1, va = 1, root = NULL, overwrite = FALSE, strict = TRUE) {
  root <- dl_root(root)
  vdir <- dl_version_dir(root, country, year, survey, vm, collection, va)
  ver <- basename(vdir)
  # The three refusals carry the taxonomy's classes (config/error_taxonomy.csv):
  # datalib_error_unreadable (693, 603), datalib_error_exists (602) and
  # datalib_error_conformance (459). Until 2.4.0 they were plain errors.
  for (sub in DATALIB_SKELETON) {
    d <- file.path(vdir, sub)
    dir.create(d, recursive = TRUE, showWarnings = FALSE)
    if (!dir.exists(d))
      dl_stop("datalib_error_unreadable",
              sprintf("cannot create the vintage folder %s", d), stata_rc = 693L)
  }
  suffix <- if (!is.null(module) && nzchar(module)) paste0("_", module) else ""
  target <- file.path(vdir, "Data", "Stata", paste0(ver, suffix, ".dta"))
  if (file.exists(target) && !overwrite) {
    kind <- if (!is.null(collection) && nzchar(collection)) "HARMONIZED" else "MASTER"
    dl_stop("datalib_error_exists",
            sprintf("%s file already archived: %s\n  %s data is immutable - bump vm/va or overwrite=TRUE.",
                    kind, target, kind), stata_rc = 602L)
  }
  tryCatch(haven::write_dta(data, target), error = function(e)
    dl_stop("datalib_error_unreadable",
            sprintf("cannot write %s: %s", target, conditionMessage(e)),
            call = NULL, stata_rc = 603L))
  if (strict) {
    v <- dl_check(root = root, country = country,
                  survey = dl_survey_id(country, year, survey))
    if (length(v))
      dl_stop("datalib_error_conformance",
              paste0("IHSN conformance failed after put:\n  ", paste(v, collapse = "\n  ")),
              stata_rc = 459L)
  }
  target
}

dl_check <- function(root = NULL, country = NULL, survey = NULL) {
  root <- dl_root(root)
  viol <- character(0)
  countries <- if (!is.null(country)) toupper(country)
               else list.dirs(root, recursive = FALSE, full.names = FALSE)
  for (c in countries) {
    cdir <- file.path(root, c)
    surveys <- if (!is.null(survey)) survey
               else list.dirs(cdir, recursive = FALSE, full.names = FALSE)
    for (s in surveys) {
      sdir <- file.path(cdir, s)
      if (!dir.exists(sdir)) next
      if (!grepl("^[A-Z]{3}_[0-9]{4}_[A-Z0-9]+$", toupper(s)))
        viol <- c(viol, sprintf("%s: survey name not CCC_YYYY_SSSS", s))
      has_master <- FALSE
      for (v in list.dirs(sdir, recursive = FALSE, full.names = FALSE)) {
        vdir <- file.path(sdir, v); info <- dl_parse_id(v)
        if (is.null(info)) {
          viol <- c(viol, sprintf("%s/%s: version name not IHSN-conformant", s, v)); next
        }
        if (!info$harmonized) has_master <- TRUE
        for (sub in DATALIB_SKELETON)
          if (!dir.exists(file.path(vdir, sub)))
            viol <- c(viol, sprintf("%s/%s: missing /%s", s, v, sub))
        sdta <- file.path(vdir, "Data", "Stata")
        if (dir.exists(sdta))
          for (f in list.files(sdta, pattern = "\\.dta$", ignore.case = TRUE)) {
            has_a <- grepl("_a_", tolower(f))
            if (!info$harmonized && has_a)
              viol <- c(viol, sprintf("%s/%s: HARMONIZED (_A_) file in MASTER folder -> %s", s, v, f))
            if (info$harmonized && !has_a)
              viol <- c(viol, sprintf("%s/%s: non-harmonized file in HARMONIZED folder -> %s", s, v, f))
          }
      }
      if (!has_master) viol <- c(viol, sprintf("%s: no MASTER (_M) version", s))
    }
  }
  viol
}

# ---------------------------------------------------------------------------
# The three verbs (2.1.0): get, put, check
#
# Stata spells them `datalib get`, `datalib put`, `datalib check`; Python
# `datalib.get()`, `datalib.put()`, `datalib.check()`. R cannot put a space
# between two names, so these are the full names, beside the short dl_* ones.
# Each IS the function it names -- the same object, not a wrapper -- so the two
# spellings cannot drift apart (R/tests/testthat/test-verbs.R).

#' Load a survey: the front door, under its verb name
#'
#' `datalib_get()` is [datalib()] -- the same function, so every argument,
#' default, message and error is the same. It is not `dl_get()`, which keeps
#' its original shape (`vm`/`va` pinned to 1). Stata: `datalib get`; Python:
#' `datalib.get()`.
#' @inheritParams datalib
#' @return As [datalib()].
#' @export
datalib_get <- datalib

#' Deposit a data.frame into a vintage
#'
#' `datalib_put()` is `dl_put()` under its verb name. Stata: `datalib put`
#' (`_dtlb_put`); Python: `datalib.put()`.
#' @export
datalib_put <- dl_put

#' Check a library against the naming grammar
#'
#' `datalib_check()` is `dl_check()` under its verb name; it returns the
#' violations, empty when there are none. Stata: `datalib check`
#' (`_dtlb_check`); Python: `datalib.check()`.
#' @export
datalib_check <- dl_check
