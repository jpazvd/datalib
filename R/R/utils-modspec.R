# utils-modspec.R -- declared module structure and the merge it implies
# (internal)
#
# Provenance: ported from THIS repository's Stata leg, not from upstream --
# stata/src/_/_dtlb_modspec.ado (v1.12.x) and stata/src/_/_dtlb_mergeplan.ado.
# Upstream's R leg (unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/R/datalib_load.R) merges on a collection registry (collections.yml) with an
# outer join. This repository's Stata leg has no registry: a module declares
# its own structure, and the merge is planned from those declarations. The R
# leg plans and joins declared modules exactly the way _dtlb_mergeplan does;
# an HLT/IPUMS adaptation that declares nothing goes to upstream's registry
# merge instead (utils-collections.R, load_engine.R), by the owner's decision
# of 2026-11-21. For everything else:
#
#   * structure is read from, in order: the vintage's datalib.yaml
#     `module_schema:` block; the file's _dta[datalib_*] characteristics; the
#     four legacy families (household; hhmembers/adult/children);
#   * the finest (deepest) module is the base, and every other module is an
#     ancestor joined onto it -- 1:1 when it has the base's level and keys,
#     m:1 otherwise -- keeping the base's rows (Stata keep(master match));
#   * two modules at different levels where neither contains the other are a
#     many-to-many join and are refused, never multiplied silently;
#   * the base's declared keys must exist and identify its rows.

# Locate <dir>/Data/Stata/<stem>_<module>.dta without regard to case.
dl_module_file <- function(dir, stem, module) {
  sdir <- file.path(dir, "Data", "Stata")
  want <- paste0(stem, "_", module, ".dta")
  hit <- dl_match_name(want, dl_list_files(sdir))
  file.path(sdir, if (is.na(hit)) want else hit)
}

# Read one .dta as a plain data.frame (haven labels preserved on the columns).
dl_read_dta <- function(path, verbose = FALSE) {
  if (isTRUE(verbose)) message("Loading ", path)
  as.data.frame(haven::read_dta(path))
}

# The module_schema: block of a datalib.yaml, read the way _dtlb_modspec reads
# it: line by line, a top-level `module_schema:` opening the block, two-space
# `name:` lines opening a module, and level/keys/parent/parentkeys under it.
# Hand-parsed on purpose, as the Stata leg is, so both legs agree on any file
# a YAML library would read differently (an empty `parent:`, a bare token list).
dl_yaml_modspec <- function(path, module) {
  out <- list(level = "", keys = "", parent = "", parentkeys = "")
  if (!file.exists(path)) return(out)
  lines <- readLines(path, warn = FALSE, encoding = "UTF-8")
  inblock <- FALSE
  inmod <- FALSE
  for (raw in lines) {
    trimmed <- trimws(raw)
    if (!startsWith(raw, " ") && nzchar(trimmed)) {
      inblock <- identical(trimmed, "module_schema:")
      inmod <- FALSE
    } else if (inblock) {
      m <- regmatches(raw, regexec("^  ([A-Za-z0-9_]+):[ ]*$", raw))[[1]]
      if (length(m)) {
        inmod <- identical(tolower(m[2]), module)
      } else if (inmod) {
        for (k in c("level", "keys", "parent", "parentkeys")) {
          mm <- regmatches(trimmed, regexec(paste0("^", k, ":[ ]*(.*)$"), trimmed))[[1]]
          if (length(mm)) out[[k]] <- trimws(mm[2])
        }
      }
    }
  }
  out
}

# Does this datalib.yaml carry a top-level module_schema: block? The test
# _dtlb_load.ado applies before defaulting to the collection registry's module
# list. FALSE when the file is absent.
dl_yaml_has_schema <- function(path) {
  if (!file.exists(path)) return(FALSE)
  lines <- readLines(path, warn = FALSE, encoding = "UTF-8")
  any(trimws(lines) == "module_schema:" & !startsWith(lines, " "))
}

# Declared structure of one module: list(level, keys, parent, parentkeys,
# source) with keys/parentkeys as character vectors and source one of
# "yaml", "char", "legacy", "none". A port of _dtlb_modspec.
dl_modspec <- function(dir, module, stem = NULL) {
  m <- tolower(module)
  spec <- list(level = "", keys = "", parent = "", parentkeys = "")
  src <- "none"

  y <- file.path(dir, "datalib.yaml")
  if (file.exists(y)) {
    spec <- dl_yaml_modspec(y, m)
    # a block that names a level but no keys (or the reverse) is not a
    # declaration; it must not shadow the characteristics below
    if (nzchar(spec$level) && nzchar(spec$keys)) {
      src <- "yaml"
    } else {
      spec$level <- ""
      spec$keys <- ""
    }
  }

  if (!nzchar(spec$level) && !is.null(stem)) {
    f <- dl_module_file(dir, stem, m)
    if (file.exists(f)) {
      ch <- tryCatch(dl_dta_chars(f)[["_dta"]], error = function(e) NULL)
      get <- function(k) if (!is.null(ch) && !is.na(ch[k])) unname(ch[k]) else ""
      spec <- list(level = get("datalib_level"), keys = get("datalib_keys"),
                   parent = get("datalib_parent"),
                   parentkeys = get("datalib_parentkeys"))
      if (nzchar(spec$level) && nzchar(spec$keys)) {
        src <- "char"
      } else {
        spec$level <- ""
        spec$keys <- ""
      }
    }
  }

  if (!nzchar(spec$level)) {
    if (m == "household") {
      spec <- list(level = "household", keys = "svy_id household_id",
                   parent = "", parentkeys = "")
      src <- "legacy"
    } else if (m %in% c("hhmembers", "adult", "children")) {
      spec <- list(level = "person", keys = "svy_id household_id line_number",
                   parent = "household", parentkeys = "svy_id household_id")
      src <- "legacy"
    }
  }

  words <- function(s) { s <- trimws(s); if (nzchar(s)) strsplit(s, "\\s+")[[1]] else character(0) }
  list(level = spec$level, keys = words(spec$keys), parent = trimws(spec$parent),
       parentkeys = words(spec$parentkeys), source = src)
}

# Key tuples as one string per row, for matching and uniqueness checks.
dl_key_strings <- function(df, keys) {
  cols <- lapply(df[keys], function(v) {
    v <- if (is.numeric(v)) as.numeric(v) else as.character(v)
    ifelse(is.na(v), "\001NA", as.character(v))
  })
  do.call(paste, c(cols, sep = "\002"))
}

dl_keys_unique <- function(df, keys) {
  if (!length(keys)) return(FALSE)
  anyna <- any(vapply(df[keys], function(v) any(is.na(v)), logical(1)))
  !anyna && !anyDuplicated(dl_key_strings(df, keys))
}

# The plan, without loading anything: depth of each module, the pairwise
# refusals, and the join order (deepest first). Errors exactly where
# _dtlb_mergeplan errors before its first -use-.
dl_plan_modules <- function(dir, stem, modules) {
  mods <- tolower(modules)
  specs <- lapply(mods, function(m) dl_modspec(dir, m, stem))
  names(specs) <- mods
  for (m in mods) {
    if (!nzchar(specs[[m]]$level)) {
      err_input(dl_lines(
        sprintf("Module %s declares no structure: no module_schema: entry in datalib.yaml, no datalib_* characteristics on the file, and it is not one of the legacy families.", m),
        "Load it on its own, or add a module_schema: block naming its level, keys and parent."))
    }
  }
  srcs <- vapply(specs, `[[`, "", "source")
  src <- if (length(unique(srcs)) == 1L) srcs[[1]] else "mixed"

  depth <- integer(length(mods)); names(depth) <- mods
  for (a in mods) {
    d <- 0L; cur <- specs[[a]]$parent; guard <- 0L
    while (nzchar(cur) && guard < 20L) {
      d <- d + 1L; guard <- guard + 1L
      nxt <- if (cur %in% mods) specs[[cur]]$parent else ""
      if (identical(nxt, cur)) nxt <- ""
      cur <- nxt
    }
    if (guard >= 20L) {
      err_input(sprintf("The declared parent chain for %s does not terminate -- it is cyclic.", a))
    }
    depth[a] <- d
  }

  n <- length(mods)
  if (n > 1L) for (i in seq_len(n - 1L)) for (j in (i + 1L):n) {
    a <- mods[i]; b <- mods[j]; sa <- specs[[a]]; sb <- specs[[b]]
    same <- identical(sa$level, sb$level) && identical(sa$keys, sb$keys)
    anc <- identical(sa$parent, b) || identical(sb$parent, a)
    if (depth[a] != depth[b]) {
      deep <- if (depth[a] > depth[b]) sa else sb
      shal <- if (depth[a] > depth[b]) sb else sa
      if (all(shal$keys %in% deep$keys)) anc <- TRUE
    }
    if (!same && !anc) {
      msg <- sprintf("Modules %s and %s are different levels of the same hierarchy -- %s and %s -- and neither contains the other.",
                     a, b, sa$level, sb$level)
      if (identical(sa$parent, sb$parent) && nzchar(sa$parent)) {
        msg <- c(msg,
          sprintf("Both hang off %s, so joining them is many-to-many: every row of one would repeat once per row of the other under the same parent. The default merge will not do that silently, because the result looks like a larger dataset rather than like an error.", sa$parent))
      }
      msg <- c(msg, sprintf("Otherwise load one branch -- module = \"%s\" -- or ask for a chain, for example module = c(\"%s\", \"%s\").",
                            a, sa$parent, a))
      err_input(dl_lines(msg), stata_rc = 459L)
    }
  }

  order <- character(0)
  for (pass in seq_len(n)) {
    left <- setdiff(mods, order)
    order <- c(order, left[which.max(depth[left])])
  }
  list(order = order, base = order[1], specs = specs, source = src, depth = depth)
}

# Check the base module's declared keys against its data.
dl_check_base_keys <- function(df, module, keys, file) {
  for (k in keys) {
    if (!k %in% names(df)) {
      err_mergekey(dl_lines(
        sprintf("Module %s declares key %s, which does not exist in %s.", module, k, file),
        "The declaration is wrong, or the file is not what the declaration describes."),
        stata_rc = 111L)
    }
  }
  if (!dl_keys_unique(df, keys)) {
    err_mergekey(dl_lines(
      sprintf("Module %s declares keys %s, but they do not identify rows uniquely in %s.",
              module, paste(keys, collapse = " "), file),
      "Merging on them would multiply rows silently."), stata_rc = 459L)
  }
  invisible(TRUE)
}

# Join planned modules onto the base: a port of _dtlb_mergeplan. Returns the
# joined data.frame with attribute "datalib_mergeplan" (plan, spec_source,
# base, n_modules, unmatched, rows). Prints the joining table unless
# `nowarning`, as the Stata leg does.
dl_mergeplan <- function(dir, stem, modules, strict = FALSE, nowarning = FALSE,
                         verbose = FALSE) {
  if (!length(modules)) err_input("modules() is empty")
  plan <- dl_plan_modules(dir, stem, modules)
  specs <- plan$specs
  base <- plan$base
  f <- dl_module_file(dir, stem, base)
  if (!file.exists(f)) {
    err_not_found(sprintf("Module %s declares a structure but its file is missing: %s", base, f),
                  stata_rc = 601L)
  }
  out <- dl_read_dta(f, verbose)
  dl_check_base_keys(out, base, specs[[base]]$keys, f)

  rows <- list()
  rows[[base]] <- nrow(out)
  unmatched <- 0L
  tab <- c("", "  joining modules", paste0("  ", strrep("-", 54)),
           sprintf("  %-12s%10s%12s  join key", "module", "rows", "distinct"),
           paste0("  ", strrep("-", 54)),
           sprintf("  %-12s%10d%12s  (finest level)", base, nrow(out), "-"))
  notes <- character(0)
  steps <- base

  for (mm in plan$order[-1]) {
    mf <- dl_module_file(dir, stem, mm)
    if (!file.exists(mf)) {
      err_not_found(sprintf("Module %s declares a structure but its file is missing: %s", mm, mf),
                    stata_rc = 601L)
    }
    jk <- specs[[mm]]$keys
    for (k in jk) {
      if (!k %in% names(out)) {
        err_mergekey(sprintf("Cannot join %s: the data in memory has no variable %s, which %s declares as a key.",
                             mm, k, mm), stata_rc = 111L)
      }
    }
    y <- dl_read_dta(mf, verbose)
    for (k in jk) {
      if (!k %in% names(y)) {
        err_mergekey(sprintf("Cannot join %s: variable %s not found in %s.", mm, k, mf),
                     stata_rc = 111L)
      }
    }
    same <- identical(specs[[mm]]$level, specs[[base]]$level) &&
      identical(jk, specs[[base]]$keys)
    # Stata's merge 1:1 / m:1 both require the using side to be unique on the
    # join keys; 1:1 also the master side.
    if (anyDuplicated(dl_key_strings(y, jk))) {
      err_mergekey(sprintf("Cannot join %s: variables %s do not uniquely identify observations in %s.",
                           mm, paste(jk, collapse = " "), mf), stata_rc = 459L)
    }
    if (same && anyDuplicated(dl_key_strings(out, jk))) {
      err_mergekey(sprintf("Cannot join %s 1:1: variables %s do not uniquely identify observations in the data in memory.",
                           mm, paste(jk, collapse = " ")), stata_rc = 459L)
    }
    # keep(master match): every row of the accumulated data survives, using
    # columns already present are NOT overwritten (Stata merge without update).
    idx <- match(dl_key_strings(out, jk), dl_key_strings(y, jk))
    add <- setdiff(names(y), names(out))
    for (col in add) out[[col]] <- y[[col]][idx]
    miss <- sum(is.na(idx))
    ndist <- length(unique(dl_key_strings(out, jk)))
    rows[[mm]] <- nrow(y)
    tab <- c(tab, sprintf("  %-12s%10d%12d  %s", mm, nrow(y), ndist, paste(jk, collapse = " ")))
    if (miss > 0L) {
      unmatched <- unmatched + miss
      notes <- c(notes, sprintf("note: %d row(s) in %s have no match in %s.", miss, base, mm))
      if (isTRUE(strict)) err_input("strict: unmatched rows are an error", stata_rc = 459L)
    }
    steps <- c(steps, mm)
  }

  # Stata's merge leaves the result sorted by the join keys of the last merge;
  # sorting on the base's keys gives a deterministic, documented order instead.
  if (length(plan$order) > 1L) {
    ok <- lapply(out[specs[[base]]$keys], function(v) if (is.numeric(v)) as.numeric(v) else as.character(v))
    out <- out[do.call(order, unname(ok)), , drop = FALSE]
    rownames(out) <- NULL
  }

  if (!isTRUE(nowarning)) {
    tab <- c(tab, paste0("  ", strrep("-", 54)),
             sprintf("  %-12s%10d     one row per %s", "joined", nrow(out), specs[[base]]$level), "")
    message(paste(tab, collapse = "\n"))
  }
  for (nt in notes) message(nt)

  attr(out, "datalib_mergeplan") <- list(
    plan = paste(steps, collapse = " <- "),
    spec_source = plan$source,
    base = base,
    n_modules = length(plan$order),
    unmatched = unmatched,
    rows = unlist(rows)
  )
  out
}
