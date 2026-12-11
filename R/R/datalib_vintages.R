# datalib_vintages -- enumerate vintage folders of one survey
#
# Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/R/datalib_vintages.R. Aligned with this repository's
# stata/src/d/datalib_vintages.ado: the root must exist (not_found, Stata
# 601), and the call says what it found ("XAA_2015_XHS: 2 masters (latest
# v02), 1 adaptation").

#' Enumerate vintage folders of one survey
#'
#' `is_latest` is the NUMERIC maximum (`v10` > `v09`): among masters for
#' master rows, and per `(master_version, collection)` for adaptation rows.
#' A working vintage (`..._vWRK_M`) is listed with `master_version` `NA`.
#'
#' @param country,year,survey The survey; trimmed, uppercased, exact.
#' @param root Library root; when `NULL`, resolved by [datalib_root()].
#' @return A data.frame: `folder`, `kind`, `master_version`,
#'   `adaptation_version`, `collection`, `is_latest`.
#' @export
datalib_vintages <- function(country, year, survey, root = NULL) {
  root <- datalib_root(root)
  if (!nz_arg(country) || !nz_arg(year) || !nz_arg(survey)) {
    err_input("country, year, and survey must be specified.")
  }
  country <- toupper(trimws(as.character(country)))
  survey <- toupper(trimws(as.character(survey)))
  yi <- suppressWarnings(as.integer(trimws(as.character(year))))
  if (is.na(yi)) err_input("year must be an integer year such as 2019.")
  dl_require_root(root)

  cdirs <- dl_list_dirs(root)
  chit <- cdirs[toupper(cdirs) == country]
  if (!length(chit)) {
    err_not_found(sprintf("Country %s not found in datalib (%s).", country, root))
  }
  svyfld <- paste(country, yi, survey, sep = "_")
  sdirs <- dl_list_dirs(fs::path(root, chit[1]))
  shit <- sdirs[toupper(sdirs) == svyfld]
  if (!length(shit)) {
    err_not_found(sprintf("Survey folder %s not found.", svyfld))
  }
  vdirs <- dl_list_dirs(fs::path(root, chit[1], shit[1]))
  vdirs <- vdirs[startsWith(toupper(vdirs), paste0(svyfld, "_"))]

  rows <- lapply(vdirs, function(v) {
    p <- parse_vintage_folder(v)
    if (is.null(p)) return(NULL)
    data.frame(folder = v, kind = p$kind, master_version = p$master_version,
               adaptation_version = p$adaptation_version, collection = p$collection,
               is_latest = FALSE, stringsAsFactors = FALSE)
  })
  rows <- rows[!vapply(rows, is.null, logical(1))]
  out <- if (length(rows)) do.call(rbind, rows) else data.frame(
    folder = character(0), kind = character(0), master_version = integer(0),
    adaptation_version = integer(0), collection = character(0),
    is_latest = logical(0), stringsAsFactors = FALSE)
  if (nrow(out)) {
    m <- out$kind == "master" & !is.na(out$master_version)
    if (any(m)) {
      out$is_latest[m] <- out$master_version[m] == max(out$master_version[m])
    }
    a <- which(out$kind == "adaptation")
    for (i in a) {
      grp <- a[out$collection[a] == out$collection[i] &
                 out$master_version[a] %in% out$master_version[i]]
      out$is_latest[i] <- !is.na(out$adaptation_version[i]) &&
        out$adaptation_version[i] == max(out$adaptation_version[grp], na.rm = TRUE)
    }
  }
  rownames(out) <- NULL

  # The receipt, worded as stata/src/d/datalib_vintages.ado prints it.
  nm <- sum(out$kind == "master")
  na <- sum(out$kind == "adaptation")
  if (nm + na == 0L) {
    message(paste(sprintf("  %s holds no vintage folders.", svyfld),
                  "    Expected CCC_YYYY_SURVEY_vNN_M folders.", sep = "\n"))
  } else {
    pub <- out$master_version[out$kind == "master" & !is.na(out$master_version)]
    lm <- if (length(pub)) sprintf(" (latest v%02d)", max(pub)) else ""
    message(sprintf("  %s: %d %s%s, %d %s", svyfld, nm,
                    if (nm == 1L) "master" else "masters", lm, na,
                    if (na == 1L) "adaptation" else "adaptations"))
  }
  out
}
