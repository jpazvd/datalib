# datalib_surveys -- enumerate survey folders for a country
#
# Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/R/datalib_surveys.R. Aligned with this repository's
# stata/src/d/datalib_surveys.ado: the root must exist (not_found, Stata
# 601), folders are listed uppercased and sorted, and the call says what it
# found ("XAA: 2 surveys (latest XSA 2021)"). Arguments are Stata's options,
# in the order the R and Python legs share (owner's rule, 2026-11-21):
# country, survey, root. Upstream R's extra `year` filter is dropped, since
# Stata has no year() here and the two legs must match.

#' Enumerate survey folders for a country
#'
#' @param country Country code; trimmed, uppercased, matched exactly.
#' @param survey Optional survey acronym filter (exact suffix `_<SURVEY>`).
#' @param root Library root; when `NULL`, resolved by [datalib_root()].
#' @return A data.frame with one row per `<CCC>_<YYYY>_<SSSS>` folder:
#'   `country`, `year`, `survey`, `folder`. Attributes `latest_year` and
#'   `latest_survey` give the numerically latest year and its survey.
#' @export
datalib_surveys <- function(country, survey = NULL, root = NULL) {
  root <- datalib_root(root)
  if (!nz_arg(country)) err_input("country must be specified.")
  country <- toupper(trimws(as.character(country)))
  dl_require_root(root)
  cdirs <- dl_list_dirs(root)
  chit <- cdirs[toupper(cdirs) == country]
  if (!length(chit)) {
    err_not_found(sprintf("Country %s not found in datalib (%s).", country, root))
  }
  flist <- dl_list_dirs(fs::path(root, chit[1]))

  rows <- lapply(flist, function(f) {
    toks <- strsplit(toupper(f), "_", fixed = TRUE)[[1]]
    if (length(toks) != 3L) return(NULL)
    data.frame(country = country, year = suppressWarnings(as.integer(toks[2])),
               survey = toks[3], folder = toupper(f), stringsAsFactors = FALSE)
  })
  rows <- rows[!vapply(rows, is.null, logical(1))]
  out <- if (length(rows)) do.call(rbind, rows) else data.frame(
    country = character(0), year = integer(0), survey = character(0),
    folder = character(0), stringsAsFactors = FALSE)
  if (nz_arg(survey)) {
    out <- out[out$survey == toupper(trimws(as.character(survey))), , drop = FALSE]
  }
  out <- out[order(out$folder), , drop = FALSE]
  rownames(out) <- NULL
  n <- nrow(out)
  if (n && any(!is.na(out$year))) {
    ly <- max(out$year, na.rm = TRUE)
    attr(out, "latest_year") <- ly
    attr(out, "latest_survey") <- out$survey[which(out$year == ly)[1]]
  }
  # The receipt, worded as stata/src/d/datalib_surveys.ado prints it: the
  # count, then the pointer, written as an R call (Stata's clickable
  # command). Stata points at datalib browse, which this leg does not have,
  # so the pointer is the next step that it does: the latest survey's
  # vintages.
  if (n == 0L) {
    message(paste(sprintf("  %s holds no survey folders in %s", country, root),
                  "    Expected CCC_YYYY_SURVEY folders.",
                  "    datalib_countries()", sep = "\n"))
  } else {
    lat <- if (!is.null(attr(out, "latest_year"))) {
      sprintf(" (latest %s %d)", attr(out, "latest_survey"), attr(out, "latest_year"))
    } else ""
    line <- sprintf("  %s: %d %s%s", country, n, if (n == 1L) "survey" else "surveys", lat)
    if (!is.null(attr(out, "latest_year"))) {
      line <- paste(line, sprintf("    datalib_vintages(\"%s\", %d, \"%s\")", country,
                                  attr(out, "latest_year"), attr(out, "latest_survey")),
                    sep = "\n")
    }
    message(line)
  }
  out
}
