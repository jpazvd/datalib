# datalib_load -- contract v1 loader, a thin wrapper over the load engine
#
# Provenance: upstream's function, unicef-drp/datalib-unicef-dev @ v0.9.33
# (a66b6b6) r/R/datalib_load.R, with the argument list the R and Python legs
# share (owner's rule, 2026-11-21: Stata's spelling `modules`, then
# collection before kind, verbose = TRUE); behaviour from THIS repository's
# stata/src/d/datalib_load.ado, which maps the contract names onto the
# _dtlb_load engine (load_engine.R here):
#   master_version -> vm, adaptation_version -> va, merge = FALSE -> nomerge.
#
# kind: with none given, collection decides -- naming a collection asks for an
# adaptation, naming none asks for the master (the Stata leg fixed upstream's
# `cond(..., "adaptation", "adaptation")` before release; recorded there).
# kind = "master" passes NOTHING to the engine, because master is what the
# engine does when told nothing; that includes its adaptation fallback when a
# survey holds no master at all, exactly as the Stata wrapper does.

#' Load (and merge) survey modules
#'
#' Resolves a vintage the way `datalib` does in Stata -- master first, the
#' latest vintage by default and announced, so a log records which delivery
#' produced the numbers -- and loads its modules from `Data/Stata`, joined on
#' their declared structure.
#'
#' @inheritParams datalib_resolve
#' @param modules Module suffixes (e.g. `c("household", "roster")`), Stata's
#'   `modules()`. When `NULL`, every module file of the vintage, or, for an
#'   undeclared HLT/IPUMS adaptation, the collection registry's modules that
#'   the vintage has (in registry order), the absent ones named in a note; none
#'   present is an error. Modules named here are never trimmed: a missing one
#'   is an error.
#' @param collection Adaptation collection (`"HLT"` when `kind =
#'   "adaptation"` and none is named).
#' @param kind `"master"` or `"adaptation"`. When `NULL`: adaptation if a
#'   collection is named, else master.
#' @param filename Exact file name under `Data/Stata`, read as-is.
#' @param merge `TRUE` (default): one data.frame, ancestors joined onto the
#'   finest module. `FALSE`: a named list of the requested modules, validated
#'   as the merge would validate them.
#' @param verbose `TRUE` (default) prints what Stata prints -- the vintage
#'   announcements, the joining table, the notes; `FALSE` silences them.
#'   Errors are never silenced.
#' @return A data.frame (or, with `merge = FALSE`, a named list) carrying the
#'   provenance Stata stamps in `_dta` characteristics as attributes:
#'   `datalib_idno`, `datalib_source`, `datalib_loaded`, `datalib_pkgversion`;
#'   `datalib_root`, `datalib_relpath` (the vintage folder relative to the
#'   root) and `datalib_library_id` (the id in the library's marker, or `""`),
#'   which find the same vintage on another machine;
#'   plus `datalib_files` (files read) and `datalib` (the Stata `r()`:
#'   `kind`, `collection`, `vintage`, `vintage_source`, `adaptationvintage`,
#'   `avintage_source`, `mastervintages`, `mergeplan`, ...).
#' @export
datalib_load <- function(country, year = NULL, survey = NULL, modules = NULL,
                         collection = NULL, kind = NULL,
                         master_version = NULL, adaptation_version = NULL,
                         filename = NULL, merge = TRUE, root = NULL,
                         verbose = TRUE) {
  if (!nz_arg(kind)) kind <- if (nz_arg(collection)) "adaptation" else "master"
  kind <- tolower(trimws(as.character(kind)))
  if (!kind %in% c("master", "adaptation")) err_input("kind must be master or adaptation.")
  if (kind == "master" && nz_arg(collection)) {
    err_input("collection applies only to kind = adaptation.")
  }
  if (kind == "adaptation" && !nz_arg(collection)) collection <- "HLT"
  cl <- sys.call()
  run <- function() dl_load_engine(
    country = country, year = year, survey = survey, module = modules,
    collection = if (kind == "adaptation") collection else NULL,
    vm = master_version, va = adaptation_version,
    adaptation = kind == "adaptation", filename = filename,
    as_list = !isTRUE(merge), root = root, call = cl
  )
  if (isTRUE(verbose)) run() else suppressMessages(run())
}
