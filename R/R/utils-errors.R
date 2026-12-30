# utils-errors.R -- classed condition constructors (internal)
#
# Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/R/utils-errors.R, extended with the merge-key class this repository's
# taxonomy declares (config/error_taxonomy.csv, row merge_key_invalid).
#
# The machine-readable mapping is config/error_taxonomy.csv:
#
#   contract name        -> R class vector (most specific first)   Stata rc
#   input_invalid        -> datalib_error_input                     198
#   not_found            -> datalib_error_not_found + _input        198 / 601
#   config_file_missing  -> datalib_error_config_missing            601
#   user_block_missing   -> datalib_error_user_missing              459
#   root_unset           -> datalib_error_root_unset + _input       198
#   merge_key_invalid    -> datalib_error_mergekey + _input         111 (and 459)
#   integrity_failed     -> datalib_error_integrity                 459
#   conformance_failed   -> datalib_error_conformance               459
#   target_exists        -> datalib_error_exists                    602
#   file_unreadable      -> datalib_error_unreadable                603 / 693
#
# The last three are raised by dl_put() alone (2.4.0), with dl_stop() at the
# site. data_would_be_lost (Stata 4) has no R class: it guards data held in
# Stata's memory, and R returns a data.frame (stata_only in the taxonomy).
# transport_failed (677) is planned: only Stata has a remote catalogue client.
#
# datalib_error_integrity is raised by datalib_clone(), after it has reported
# every file, carrying that report as `result` (built there, because no other
# caller needs the extra field), and by datalib_catalog() and datalib_index()
# when a saved copy does not match its sidecar (2.4.0), with dl_stop() at the
# site.
#
# All classes inherit from "datalib_error". A specific class always keeps the
# general one after it, so a handler written against datalib_error_input keeps
# firing for not_found, root_unset and mergekey -- adding a subclass is never a
# breaking change in R.
#
# MERGE-KEY FAILURES. The Stata merge engine (_dtlb_mergeplan) exits 111 when a
# declared key is absent and 459 when declared keys do not identify rows
# uniquely. Both are "the declared join key is not a valid key for this data",
# so both raise datalib_error_mergekey here; the Stata rc is carried on the
# condition as `stata_rc` so a caller porting a do-file can still branch on it.

dl_stop <- function(class, message, call = sys.call(-1), stata_rc = NA_integer_) {
  cond <- structure(
    class = c(class, "datalib_error", "error", "condition"),
    list(message = message, call = call, stata_rc = as.integer(stata_rc))
  )
  stop(cond)
}

err_input <- function(message, call = sys.call(-1), stata_rc = 198L) {
  dl_stop("datalib_error_input", message, call, stata_rc)
}

# The requested country / survey / vintage / file is absent.
err_not_found <- function(message, call = sys.call(-1), stata_rc = 198L) {
  dl_stop(c("datalib_error_not_found", "datalib_error_input"), message, call,
          stata_rc)
}

# A declared merge key is absent from the data, or does not identify its rows.
err_mergekey <- function(message, call = sys.call(-1), stata_rc = 111L) {
  dl_stop(c("datalib_error_mergekey", "datalib_error_input"), message, call,
          stata_rc)
}

`%||%` <- function(x, y) if (is.null(x)) y else x

# TRUE when x is a single non-empty, non-NA string-able value
nz_arg <- function(x) {
  !is.null(x) && length(x) == 1L && !is.na(x) && nzchar(trimws(as.character(x)))
}

# Join message lines the way the Stata leg prints them: one {p} paragraph per
# line. Kept in one place so every multi-line error reads the same.
dl_lines <- function(...) paste(c(...), collapse = "\n  ")
