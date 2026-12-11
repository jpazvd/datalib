# datalib_resolve -- contract v1 path resolution (pure; touches no data)
#
# Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/R/datalib_resolve.R. Aligned with this repository's
# stata/src/d/datalib_resolve.ado where the two differ:
#   * a missing library root is its own not_found error naming the path
#     (Stata exit 601), not a "country not found";
#   * a failure that followed a default the caller did not type says so, and
#     offers kind = "master" as the way out (_dtlb_resolve_assumed;
#     internal/console_feedback_plan.md section 1).
# The defaults themselves are contract v1 and are unchanged
# (internal/divergence_register.md row 6).

#' Resolve a survey vintage to folder names and paths
#'
#' Contract-v1 path resolution (pure; touches no data), mirroring
#' `datalib resolve` in Stata:
#'
#' * inputs are trimmed and uppercased ONCE at the boundary (`kind` is
#'   lowercased);
#' * country folders match exactly; survey folders match on the exact
#'   suffix `_<SURVEY>` -- never substring;
#' * "latest" defaults for year, master vintage and adaptation vintage are
#'   the NUMERIC maximum (`v10` > `v09`), never alphabetical order;
#' * the resolved vintage folder is verified to exist before returning.
#'
#' @param country Country code (e.g. `"MWI"`).
#' @param year Survey year. When `NULL`, the numerically latest year.
#' @param survey Survey acronym. When `NULL`, taken from the numerically
#'   latest survey-year folder.
#' @param kind `"master"` or `"adaptation"`. Defaults to `"adaptation"`.
#' @param collection Adaptation collection code (`"HLT"` by default when
#'   `kind = "adaptation"`); an error with `kind = "master"`.
#' @param master_version,adaptation_version Vintages, accepted as `1`,
#'   `"01"`, `"v01"` or `"V01"`. When `NULL`, the numerically latest on disk.
#' @param root Library root; when `NULL`, resolved by [datalib_root()].
#' @return A named list: `root`, `country`, `year`, `survey`, `kind`,
#'   `collection`, `master_version`, `adaptation_version`, `survey_folder`,
#'   `vintage_folder`, `file_stem`, `path`, `data_stata`, `data_original`,
#'   `data_r`, `data_other`, `data_dat`, `doc`, `programs`.
#'
#' Errors carry class `datalib_error_input` (Stata 198); a missing country,
#' survey folder or vintage folder also carries `datalib_error_not_found`.
#' @export
datalib_resolve <- function(country, year = NULL, survey = NULL, kind = NULL,
                            collection = NULL, master_version = NULL,
                            adaptation_version = NULL, root = NULL) {
  root <- datalib_root(root)

  # ---- normalize inputs once at the boundary ----
  if (!nz_arg(country)) err_input("country must be specified.")
  country <- toupper(trimws(as.character(country)))
  survey <- if (nz_arg(survey)) toupper(trimws(as.character(survey))) else ""
  collection <- if (nz_arg(collection)) toupper(trimws(as.character(collection))) else ""

  # Which coordinates did the caller actually supply? Recorded before the
  # defaults overwrite them, because the error paths need it.
  kind_given <- nz_arg(kind)
  clct_given <- nzchar(collection)

  kind <- if (kind_given) tolower(trimws(as.character(kind))) else "adaptation"
  if (!kind %in% c("master", "adaptation")) {
    err_input("kind must be master or adaptation.")
  }
  if (kind == "adaptation" && collection == "") collection <- "HLT"
  if (kind == "master" && collection != "") {
    err_input("collection applies only to kind = adaptation.")
  }
  mv <- if (nz_arg(master_version)) format_version(master_version, "master_version") else ""
  av <- if (nz_arg(adaptation_version)) format_version(adaptation_version, "adaptation_version") else ""
  if (nz_arg(year)) {
    yi <- suppressWarnings(as.integer(trimws(as.character(year))))
    if (is.na(yi)) err_input("year must be an integer year such as 2019.")
    year <- as.character(yi)
  } else {
    year <- ""
  }

  dl_require_root(root)

  # Say what was supplied on the caller's behalf (_dtlb_resolve_assumed):
  # nothing when the caller typed it all.
  assumed <- function() {
    applied <- character(0)
    if (!kind_given) applied <- c(applied, sprintf("kind = \"%s\"", kind))
    if (!clct_given && kind == "adaptation") {
      applied <- c(applied, sprintf("collection = \"%s\"", collection))
    }
    if (!length(applied)) return(character(0))
    plural <- length(applied) > 1L
    out <- sprintf("%s %s not given, and %s applied as %s.",
                   paste(applied, collapse = " and "),
                   if (plural) "were" else "was", if (plural) "were" else "was",
                   if (plural) "defaults" else "the default")
    if (kind == "adaptation") {
      retry <- sprintf("datalib_resolve(\"%s\"", country)
      if (nzchar(year) && year != "0") retry <- paste0(retry, ", year = ", year)
      if (nzchar(survey)) retry <- paste0(retry, sprintf(", survey = \"%s\"", survey))
      retry <- paste0(retry, ", kind = \"master\")")
      out <- c(out, paste0("For the master vintage instead:  ", retry))
    }
    out
  }

  # ---- country: exact folder match ----
  cdirs <- dl_list_dirs(root)
  chit <- cdirs[toupper(cdirs) == country]
  if (!length(chit)) {
    err_not_found(sprintf("Country %s not found in datalib (%s).", country, root))
  }
  cpath <- fs::path(root, chit[1])

  # ---- survey folders (exact suffix), latest-year default ----
  all_svy <- dl_list_dirs(cpath)
  flist <- if (survey != "") all_svy[endsWith(toupper(all_svy), paste0("_", survey))] else all_svy
  if (!length(flist)) {
    err_input(sprintf("%s for %s not available.", survey, country))
  }
  folder_year <- function(f) {
    suppressWarnings(as.integer(strsplit(toupper(f), "_", fixed = TRUE)[[1]][2]))
  }
  if (survey == "") {
    yrs <- vapply(flist, folder_year, integer(1))
    if (all(is.na(yrs))) {
      err_input(sprintf("Could not determine the survey year for %s.", country))
    }
    pick <- which.max(ifelse(is.na(yrs), -1L, yrs))
    survey <- strsplit(toupper(flist[pick]), "_", fixed = TRUE)[[1]][3]
    if (year == "") year <- as.character(yrs[pick])
  }
  if (year == "") {
    yrs <- vapply(flist, folder_year, integer(1))
    if (all(is.na(yrs))) {
      err_input(sprintf("Could not determine the survey year for %s.", country))
    }
    year <- as.character(max(yrs, na.rm = TRUE))
  }

  svyfld <- paste(country, year, survey, sep = "_")
  shit <- all_svy[toupper(all_svy) == svyfld]
  if (!length(shit)) {
    err_not_found(sprintf("Survey folder %s not found.", svyfld))
  }
  spath <- fs::path(cpath, shit[1])

  # ---- vintage defaults: numeric latest on disk ----
  vdirs <- dl_list_dirs(spath)
  vdirs <- vdirs[startsWith(toupper(vdirs), paste0(svyfld, "_"))]
  parsed <- lapply(vdirs, parse_vintage_folder)
  if (mv == "") {
    best <- -1L
    for (p in parsed) {
      if (!is.null(p) && p$kind == "master" && !is.na(p$master_version) &&
          p$master_version > best) {
        best <- p$master_version
      }
    }
    if (best < 0L) {
      err_input(sprintf("No master vintage found under %s.", svyfld))
    }
    mv <- sprintf("v%02d", best)
  }
  mv_int <- as.integer(sub("^v", "", mv))
  if (kind == "adaptation" && av == "") {
    best <- -1L
    for (p in parsed) {
      if (!is.null(p) && p$kind == "adaptation" && !is.na(p$adaptation_version) &&
          identical(p$master_version, mv_int) && identical(p$collection, collection) &&
          p$adaptation_version > best) {
        best <- p$adaptation_version
      }
    }
    if (best < 0L) {
      err_input(dl_lines(
        sprintf("No %s adaptation found under %s for master %s.", collection, svyfld, mv),
        assumed()))
    }
    av <- sprintf("v%02d", best)
  }

  # ---- vintage folder + existence check ----
  vfolder <- if (kind == "adaptation") {
    paste0(svyfld, "_", mv, "_M_", av, "_A_", collection)
  } else {
    paste0(svyfld, "_", mv, "_M")
  }
  vhit <- vdirs[toupper(vdirs) == toupper(vfolder)]
  if (!length(vhit)) {
    err_not_found(dl_lines(
      sprintf("Vintage folder %s not found under %s.", vfolder, svyfld),
      assumed()))
  }
  base <- fs::path(spath, vhit[1])

  list(
    root = as.character(root),
    country = country,
    year = as.integer(year),
    survey = survey,
    kind = kind,
    collection = if (kind == "adaptation") collection else NA_character_,
    master_version = mv_int,
    adaptation_version = if (av == "") NA_integer_ else as.integer(sub("^v", "", av)),
    survey_folder = svyfld,
    vintage_folder = vfolder,
    file_stem = vfolder,
    path = as.character(base),
    data_stata = as.character(fs::path(base, "Data", "Stata")),
    data_original = as.character(fs::path(base, "Data", "Original")),
    data_r = as.character(fs::path(base, "Data", "R")),
    data_other = as.character(fs::path(base, "Data", "Other")),
    data_dat = as.character(fs::path(base, "Data", "dat")),
    doc = as.character(fs::path(base, "Doc")),
    programs = as.character(fs::path(base, "Programs"))
  )
}
