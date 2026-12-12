# utils-collections.R -- collection registry loader and the registry merge
# (internal)
#
# Provenance: ported verbatim from unicef-drp/datalib-unicef-dev @ v0.9.33
# (a66b6b6) r/R/utils-collections.R (the loader) and r/R/datalib_load.R
# (dl_merge_outer). The bundled registry, inst/collections.yml, carries
# upstream's r/inst/collections.yml (git blob 27c70a4) verbatim below a header
# of this repository's own.
#
# Upstream keeps the authority in config/collections.yml and syncs package
# copies to it. This repository has no such file: each leg ships its own copy
# (stata/src/registry/, R/inst/, python/datalib/), the three byte-identical and
# held so by python/tests/test_collections_sync.py. It is consulted only for an
# adaptation of a
# registered collection (HLT, IPUMS) whose vintage declares nothing about its
# modules: a datalib.yaml module_schema: block or datalib_* characteristics
# on the files take precedence (load_engine.R), as in the Python leg.

# Path to the bundled registry. The option `datalib.collections.path` is a
# development/test hook for running from a source tree without installation.
datalib_registry_path <- function() {
  opt <- getOption("datalib.collections.path", "")
  if (nz_arg(opt) && file.exists(opt)) return(opt)
  p <- system.file("collections.yml", package = "datalib")
  if (nzchar(p) && file.exists(p)) return(p)
  dl_stop("datalib_error_config_missing", paste0(
    "collections.yml not found: install the datalib package or set ",
    "options(datalib.collections.path = ...)."
  ), stata_rc = 601L)
}

# The registry contract this implementation reads. Contract 2 (2026-12-10)
# adds the birth level (keys_birth), default_modules and record_counters, with
# the IPUMS keys verified on real deposits. Any other version stops the read,
# as in _dtlb_modspec.ado and python/datalib/registry.py.
datalib_contract_version <- 2L

# Parsed registry (full YAML document).
datalib_registry <- function() {
  path <- datalib_registry_path()
  reg <- yaml::read_yaml(path)
  cv <- reg$contract_version
  if (is.null(cv) || !identical(as.character(cv), as.character(datalib_contract_version))) {
    err_input(sprintf(
      "The collection registry %s declares contract_version %s; this datalib implements contract version %d.",
      path, if (is.null(cv)) "(none)" else as.character(cv), datalib_contract_version),
      stata_rc = 198L)
  }
  reg
}

# Registry block for one collection (NULL when the collection is unknown),
# with default_modules filled in (every module when the registry names none)
# and checked, so the loader reads one shape.
registry_collection <- function(collection) {
  reg <- datalib_registry()
  name <- toupper(trimws(collection))
  rc <- reg$collections[[name]]
  if (is.null(rc)) return(NULL)
  mods <- names(rc$modules)
  lvls <- vapply(mods, function(m) as.character(rc$modules[[m]]$level), "")
  bad <- mods[!lvls %in% c("hh", "person", "birth")]
  if (length(bad)) {
    err_input(sprintf(
      "The collection registry gives module %s of %s the level \"%s\"; expected hh, person or birth.",
      bad[1], name, lvls[[bad[1]]]), stata_rc = 198L)
  }
  if (any(lvls == "birth") && !length(rc$keys_birth)) {
    err_input(sprintf(
      "The collection registry gives %s birth-level modules but no keys_birth.", name),
      stata_rc = 198L)
  }
  dflt <- if (length(rc$default_modules)) tolower(as.character(unlist(rc$default_modules))) else mods
  if (length(setdiff(dflt, mods))) {
    err_input(sprintf(
      "The collection registry lists %s in default_modules of %s, which ships %s.",
      paste(setdiff(dflt, mods), collapse = " "), name, paste(mods, collapse = " ")),
      stata_rc = 198L)
  }
  rc$default_modules <- dflt
  rc$record_counters <- as.character(unlist(rc$record_counters))
  rc
}

# Outer merge on explicit keys, Stata-style handling of columns present in
# both sides: matched rows keep the accumulated (master) value even when it is
# NA -- exactly like Stata's merge and pandas' right_only fill; only rows that
# exist solely in the incoming (using) side take the incoming value. No value
# in either input is ever altered.
dl_merge_outer <- function(x, y, keys) {
  common <- setdiff(intersect(names(x), names(y)), keys)
  x[[".__inx"]] <- TRUE
  m <- merge(x, y, by = keys, all = TRUE, sort = TRUE,
             suffixes = c(".__x", ".__y"))
  right_only <- is.na(m[[".__inx"]])
  for (col in common) {
    cx <- m[[paste0(col, ".__x")]]
    cy <- m[[paste0(col, ".__y")]]
    cx[right_only] <- cy[right_only]
    m[[col]] <- cx
    m[[paste0(col, ".__x")]] <- NULL
    m[[paste0(col, ".__y")]] <- NULL
  }
  m[[".__inx"]] <- NULL
  m
}
