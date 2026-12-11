# datalib_adaptations -- enumerate adaptations of one survey
#
# Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/R/datalib_adaptations.R, with this repository's Stata receipt
# (stata/src/d/datalib_adaptations.ado): "2 adaptation collections: HLT IPUMS".

#' Enumerate adaptations of one survey
#'
#' The rows of [datalib_vintages()] with `kind == "adaptation"`.
#'
#' @inheritParams datalib_vintages
#' @return A data.frame: `collection`, `master_version`,
#'   `adaptation_version`, `folder`. Zero rows when the survey has none.
#' @export
datalib_adaptations <- function(country, year, survey, root = NULL) {
  # Stata's datalib_adaptations runs datalib_vintages, and both receipts
  # appear; so do they here, the vintages line first.
  v <- datalib_vintages(country, year, survey, root = root)
  out <- v[v$kind == "adaptation",
           c("collection", "master_version", "adaptation_version", "folder"),
           drop = FALSE]
  rownames(out) <- NULL
  # The receipt, worded as stata/src/d/datalib_adaptations.ado prints it.
  cl <- sort(unique(out$collection))
  if (!length(cl)) {
    message("  No adaptation collections for this vintage.")
  } else {
    message(sprintf("  %d adaptation %s: %s", length(cl),
                    if (length(cl) == 1L) "collection" else "collections",
                    paste(cl, collapse = " ")))
  }
  out
}
