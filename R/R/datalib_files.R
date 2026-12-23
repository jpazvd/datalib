# datalib_files -- list the files of one vintage section
#
# Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/R/datalib_files.R. Aligned with this repository's
# stata/src/d/datalib_files.ado: `pattern` (a file glob, default "*") is
# carried, a missing section is an empty listing rather than an error, and
# the call says what it found (the console receipt; suppress with
# suppressMessages(), the R spelling of -quietly-).

#' List the files of one vintage section
#'
#' Lists the files of one section (`Data/Stata`, `Data/Original`, `Data/R`,
#' `Data/Other`, `Data/dat`, `Doc` or `Programs`) of a vintage resolved with
#' [datalib_resolve()]. `Data/dat` holds original data a producer supplied as
#' fixed-width `.dat` files (IPUMS MICS extracts).
#'
#' `Doc` and `Programs` are listed with their sub-folders: the folder
#' convention files documents in `Doc/Questionnaires`, `Doc/Reports` and
#' `Doc/Technical`, which the default folder plan creates. Their files come back as
#' paths relative to the section, such as `Reports/report.pdf`: the folder's
#' own files first, then each sub-folder in turn. The data sections are flat
#' and list their top level.
#'
#' @inheritParams datalib_resolve
#' @param section `"data"` (default, `Data/Stata`), `"data-original"`,
#'   `"data-r"`, `"data-other"`, `"data-dat"`, `"doc"` or `"programs"`.
#' @param pattern File glob (default `"*"`), as Stata's `pattern()`, matched on
#'   each file's own name, so `"*.pdf"` finds the PDFs in `Doc`'s sub-folders
#'   too.
#' @return A data.frame with one row per file: `file` (its name; in `doc` and
#'   `programs`, its path relative to the section), `module` (the module
#'   suffix of a grammar-conforming `.dta` in the data section, else `NA`),
#'   `path`, `section`. Attributes `dir` and `dir_exists` say which folder was
#'   listed and whether it exists -- the only thing distinguishing "no R files
#'   here" from "there is no R folder here".
#' @export
datalib_files <- function(country, year = NULL, survey = NULL,
                          section = c("data", "data-original", "data-r",
                                      "data-other", "data-dat", "doc", "programs"),
                          kind = NULL, collection = NULL,
                          master_version = NULL, adaptation_version = NULL,
                          root = NULL, pattern = NULL) {
  sections <- c("data", "data-original", "data-r", "data-other", "data-dat",
                "doc", "programs")
  section <- tolower(section[1])
  if (!section %in% sections) {
    err_input("section must be data, data-original, data-r, data-other, data-dat, doc, or programs.")
  }
  res <- datalib_resolve(
    country = country, year = year, survey = survey, kind = kind,
    collection = collection, master_version = master_version,
    adaptation_version = adaptation_version, root = root
  )
  dir <- switch(section,
    "data"          = res$data_stata,
    "data-original" = res$data_original,
    "data-r"        = res$data_r,
    "data-other"    = res$data_other,
    "data-dat"      = res$data_dat,
    "doc"           = res$doc,
    "programs"      = res$programs
  )
  exists <- fs::dir_exists(dir)
  # Doc and Programs with their sub-folders (#242), as Stata's
  # datalib_files.ado (_dl_lstree) and Python's catalog.files list them.
  files <- if (section %in% c("doc", "programs")) {
    dl_list_tree(dir, glob = pattern)
  } else {
    dl_list_files(dir, glob = pattern)
  }
  # Provenance sidecars (<file>.provenance.json) are machinery, not files of
  # the section: never listed, whatever `pattern` says (as Stata's
  # datalib_files.ado and Python's catalog.files).
  files <- files[!grepl("\\.provenance\\.json$", files, ignore.case = TRUE)]
  mods <- rep(NA_character_, length(files))
  if (section == "data" && length(files)) {
    prefix <- paste0(res$file_stem, "_")
    is_mod <- startsWith(toupper(files), toupper(prefix)) &
      grepl("\\.dta$", files, ignore.case = TRUE)
    mods[is_mod] <- sub("\\.dta$", "",
                        substring(files[is_mod], nchar(prefix) + 1L),
                        ignore.case = TRUE)
  }

  n <- length(files)
  if (!exists) {
    message(sprintf("  No %s folder under this vintage.", section))
  } else if (n == 0L) {
    message(sprintf("  %s exists but holds no files.", section))
  } else {
    message(sprintf("  %d %s in %s", n, if (n == 1L) "file" else "files", section))
  }

  out <- data.frame(
    file = files,
    module = mods,
    path = if (n) as.character(fs::path(dir, files)) else character(0),
    section = rep(section, n),
    stringsAsFactors = FALSE
  )
  attr(out, "dir") <- dir
  attr(out, "dir_exists") <- exists
  out
}
