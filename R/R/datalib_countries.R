# datalib_countries -- enumerate countries in the library
#
# Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/R/datalib_countries.R. Aligned with this repository's
# stata/src/d/datalib_countries.ado: the root must exist (not_found, Stata
# 601), dot-directories are machinery and are skipped, the list is sorted,
# and the call says what it found. Where the Stata leg then draws the
# `datalib list` country table, this leg prints the count only: the catalog
# table is out of scope for this phase.

#' Enumerate countries in the library
#'
#' @param root Library root; when `NULL`, resolved by [datalib_root()].
#' @return A data.frame with one column, `country`: unique uppercased country
#'   folder names, sorted. Zero rows when the root has no country folders.
#' @export
datalib_countries <- function(root = NULL) {
  root <- datalib_root(root)
  dl_require_root(root)
  dirs <- dl_list_dirs(root)
  dirs <- dirs[!startsWith(dirs, ".")]
  out <- data.frame(country = sort(unique(toupper(dirs))), stringsAsFactors = FALSE)
  n <- nrow(out)
  # The receipt, worded as stata/src/d/datalib_countries.ado prints it. A
  # pointer is written as a call in this leg's language, and dropped when
  # the leg has no such command -- here datalib makelib, so the empty case
  # ends at "Expected CCC folders." Where Stata then draws the `datalib list`
  # table, this leg prints Stata's own fallback line (the count).
  if (n == 0L) {
    message(paste(sprintf("  No country folders in %s.", root),
                  "    Expected CCC folders.", sep = "\n"))
  } else {
    message(sprintf("  %d countries in %s", n, root))
  }
  out
}
