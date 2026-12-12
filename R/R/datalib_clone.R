# datalib_clone -- copy selected library files into a local root, each checked
#
# The R leg of `datalib clone` (Stata) and `datalib.clone()` (Python): same
# option names, same values, same per-file report. Python's
# python/datalib/clone.py carries the full rationale; in short:
#
#   * the reference checksum is the library's MANIFEST row (datalib-manifest,
#     one <library>.tsv per library root, kept by dl_integrity.py), not the
#     <file>.provenance.json sidecar beside the file: the manifest is the copy
#     kept outside the files' failure domain;
#   * a file with no row is refused unless `unrecorded = TRUE`; a `damaged`
#     row is always refused, and a local copy of it is left in place;
#   * a manifest row whose path is not a plain path inside the library is
#     ignored; two rows for one path are an input error; a path that matches a
#     row only when case is ignored is refused, even with `unrecorded`;
#   * `to` may not be the library root, inside it, or contain it;
#   * a local copy that matches is kept; otherwise the library copy goes to
#     <local>.<pid>.part, is hashed, and only a match is renamed into place. A
#     fresh copy is always hashed. A .part never survives, and a local copy
#     that did not match and could not be refreshed is moved to
#     <local>.mismatch (or the report says it could not be).
#
# Replaces the project-side stopgap p2_datalib_file() (learning-mobility,
# paper 2), whose behaviour it generalises.

.DL_CLONE_COLUMNS <- c("path", "status", "check", "reason", "local", "bytes")

# Hash a file. tools::sha256sum() is base R from 4.5.0; digest is the fallback
# for older R (declared in Suggests).
.dl_sha256 <- function(path) {
  f <- get0("sha256sum", envir = asNamespace("tools"), inherits = FALSE)
  if (is.function(f)) return(tolower(unname(f(path))))
  if (requireNamespace("digest", quietly = TRUE)) {
    return(tolower(digest::digest(file = path, algo = "sha256")))
  }
  err_input("datalib_clone needs R >= 4.5 (tools::sha256sum) or the digest package to hash files.")
}

.dl_sha256_available <- function() {
  is.function(get0("sha256sum", envir = asNamespace("tools"), inherits = FALSE)) ||
    requireNamespace("digest", quietly = TRUE)
}

# Names the library's own integrity tooling never fingerprints
# (dl_integrity.py's skip_file / skip_dir): machinery, not library files.
.dl_clone_skip_file <- function(x) {
  grepl("\\.provenance\\.json$|\\.part$", x) |
    x %in% c(".DS_Store", "Thumbs.db", "desktop.ini") |
    startsWith(x, "._") | startsWith(x, "~$")
}

# TRUE where x is a plain path inside a root: not absolute, no drive letter,
# and no ".", ".." or empty part (either slash separates). Python's _plain_rel.
.dl_clone_plain <- function(x) {
  bad <- !nzchar(x) | grepl("^[/\\\\]|^[A-Za-z]:|[/\\\\]$", x)
  parts <- strsplit(x, "[/\\\\]")
  !(bad | vapply(parts, function(p) any(p %in% c("", ".", "..")), logical(1)))
}

# Absolute and normalised without touching the file system (a library root on
# an unreachable share must not stall it), case-folded on Windows.
.dl_clone_lexical <- function(p) {
  x <- sub("/+$", "", as.character(fs::path_abs(path.expand(p))))
  if (!nzchar(x)) x <- "/"
  if (.Platform$OS.type == "windows") tolower(x) else x
}

# TRUE when folders a and b are the same, or one is inside the other.
.dl_clone_overlap <- function(a, b) {
  x <- .dl_clone_lexical(a)
  y <- .dl_clone_lexical(b)
  identical(x, y) || startsWith(x, paste0(sub("/$", "", y), "/")) ||
    startsWith(y, paste0(sub("/$", "", x), "/"))
}

.dl_clone_walk <- function(top) {
  out <- character(0)
  walk <- function(dir, rel) {
    ents <- sort(list.files(dir, all.files = TRUE, no.. = TRUE), method = "radix")
    isdir <- dir.exists(file.path(dir, ents))
    for (f in ents[!isdir]) {
      if (!.dl_clone_skip_file(f)) out <<- c(out, paste0(rel, f))
    }
    for (d in ents[isdir]) {
      if (!grepl("^[@#.]", d)) walk(file.path(dir, d), paste0(rel, d, "/"))
    }
  }
  walk(top, "")
  out
}

# A library-relative path, forward-slashed, with the survey/vintage shorthand
# expanded (WLD_2023_TIMSS_v01_M/... -> WLD/WLD_2023_TIMSS/WLD_2023_TIMSS_v01_M/...).
.dl_clone_norm <- function(p) {
  s <- gsub("\\\\", "/", trimws(as.character(p)))
  if (!nzchar(s)) err_input("paths: an empty path was given.")
  if (startsWith(s, "/") || grepl("^[A-Za-z]:", s)) {
    err_input(sprintf("paths: '%s' is absolute; give paths relative to the library root.", p))
  }
  parts <- strsplit(s, "/", fixed = TRUE)[[1]]
  parts <- parts[nzchar(parts) & parts != "."]
  if (any(parts == "..")) err_input(sprintf("paths: '%s' leaves the library root ('..').", p))
  if (!length(parts)) err_input(sprintf("paths: '%s' names the library root itself.", p))
  # a survey or collection token is anything but "_" (PISA-D, SEA-PLM), as in
  # the grammar, which splits a folder name on "_"
  vre <- "^(([A-Za-z]{3})_[0-9]{4}_[^_/]+)_[vV]([0-9]+|[wW][rR][kK])_[mM](_[vV]([0-9]+|[wW][rR][kK])_[aA]_[^_/]+)?$"
  m <- regmatches(parts[1], regexec(vre, parts[1]))[[1]]
  if (length(m)) {
    parts <- c(m[3], m[2], parts)
  } else if (grepl("^[A-Za-z]{3}_[0-9]{4}_[^_/]+$", parts[1])) {
    parts <- c(substr(parts[1], 1, 3), parts)
  }
  paste(parts, collapse = "/")
}

.dl_clone_manifest_file <- function(manifest, library) {
  if (is.null(manifest) || !nzchar(manifest)) manifest <- Sys.getenv("DATALIB_MANIFEST", "")
  if (!nzchar(manifest)) return(NULL)
  f <- if (grepl("\\.tsv$", manifest, ignore.case = TRUE)) manifest else
    file.path(manifest, paste0(library, ".tsv"))
  if (!file.exists(f)) {
    err_input(sprintf(paste0(
      "manifest: no %s at %s -- the manifest holds one <library>.tsv per ",
      "library root, named after the root's folder."), basename(f), dirname(f)))
  }
  f
}

.dl_clone_read_manifest <- function(f, library) {
  m <- utils::read.delim(f, quote = "", comment.char = "", colClasses = "character",
                         na.strings = character(0), encoding = "UTF-8",
                         check.names = FALSE)
  need <- c("path", "size_bytes", "sha256", "status")
  if (!all(need %in% names(m))) {
    err_input(sprintf("manifest: %s lacks the columns %s.", f, paste(need, collapse = ", ")))
  }
  pre <- paste0(library, "/")
  m <- m[startsWith(m$path, pre), need, drop = FALSE]
  m$path <- substring(m$path, nchar(pre) + 1L)
  ok <- .dl_clone_plain(m$path)
  if (any(!ok)) {
    n <- sum(!ok)
    message(sprintf(paste0(
      "  note: %d manifest %s ignored: the path is not a plain path inside the ",
      "library (absolute, a drive, or a '.', '..' or empty part)"),
      n, if (n == 1L) "row" else "rows"))
    m <- m[ok, , drop = FALSE]
  }
  dup <- m$path[duplicated(m$path)]
  if (length(dup)) err_input(sprintf("manifest: %s lists %s twice.", f, dup[1]))
  rownames(m) <- m$path
  m
}

.dl_clone_expand <- function(paths, root, rows) {
  out <- character(0)
  for (p in paths) {
    rel <- .dl_clone_norm(p)
    if (rel %in% rows$path) { out <- c(out, rel); next }
    pre <- paste0(rel, "/")
    under <- rows$path[startsWith(rows$path, pre)]
    src <- file.path(root, rel)
    if (dir.exists(src) || length(under)) {
      found <- sort(unique(c(under, if (dir.exists(src)) paste0(pre, .dl_clone_walk(src)))),
                    method = "radix")
      if (!length(found)) {
        err_input(sprintf("paths: the folder '%s' holds no files, at the source or in the manifest.", rel))
      }
      out <- c(out, found)
    } else {
      out <- c(out, rel)
    }
  }
  unique(out)
}

# A sha256 of a file, or NULL when it cannot be read.
.dl_clone_try_sha <- function(path) {
  h <- tryCatch(.dl_sha256(path), error = function(e) NA_character_)
  if (length(h) != 1L || is.na(h) || !nzchar(h)) NULL else h
}

# The recorded size as a number, or NULL when the manifest records none.
.dl_clone_size <- function(row) {
  s <- if (is.null(row)) "" else trimws(row$size_bytes)
  if (grepl("^[0-9]+$", s)) as.numeric(s) else NULL
}

# One file: list(status, check, reason); the copy, if any, is in place.
.dl_clone_one <- function(rel, root, to, row, verify, unrecorded, tag, recorded_as = NULL) {
  local <- file.path(to, rel)
  src <- file.path(root, rel)
  res <- function(status, check, reason = "") list(status = status, check = check, reason = reason)
  if (is.null(row) && !is.null(recorded_as)) {
    return(res("failed", "none", sprintf(paste0(
      "the manifest records this path as %s; the case differs, so it is refused ",
      "-- give the path as the manifest records it"), recorded_as)))
  }
  sha <- if (is.null(row)) "" else tolower(trimws(row$sha256))
  is_file <- function(p) file.exists(p) && !dir.exists(p)
  if (!is.null(row) && (identical(row$status, "damaged") || !nzchar(sha))) {
    st <- if (nzchar(row$status)) row$status else "unhashed"
    why <- sprintf("the manifest records this file as %s; no good copy exists to clone", st)
    if (is_file(local)) why <- paste0(why, "; the local copy was left in place, unverified")
    return(res("failed", "none", why))
  }
  if (is.null(row) && !unrecorded) {
    return(res("failed", "none",
               "no recorded checksum in the manifest; pass unrecorded to clone it unverified"))
  }
  chk <- if (is.null(row)) "none" else "sha256"

  bad_local <- ""
  if (is_file(local)) {
    if (is.null(row)) return(res("kept", "none"))
    size <- .dl_clone_size(row)
    if (verify == "size" && !is.null(size)) {
      got_size <- file.size(local)
      if (is.na(got_size)) {
        return(res("failed", chk, paste0("the local copy could not be checked: ", local)))
      }
      if (identical(as.numeric(got_size), size)) return(res("kept", "size"))
      bad_local <- "size"
    } else {
      h <- .dl_clone_try_sha(local)
      if (is.null(h)) {
        return(res("failed", chk, paste0("the local copy could not be checked: ", local)))
      }
      if (identical(h, sha)) return(res("kept", "sha256"))
      bad_local <- "sha256"
    }
  }

  fail <- function(reason) {
    if (nzchar(bad_local)) {
      aside <- paste0(local, ".mismatch")
      moved <- isTRUE(suppressWarnings(file.rename(local, aside)))
      reason <- sprintf("%s; the local copy did not match its record (%s) and %s %s.mismatch",
                        reason, bad_local,
                        if (moved) "was moved to" else "could not be moved aside to",
                        basename(local))
    }
    res("failed", chk, reason)
  }

  if (!is_file(src)) return(fail(paste0("not found at the source: ", src)))
  part <- paste0(local, ".", tag, ".part")
  dir.create(dirname(local), recursive = TRUE, showWarnings = FALSE)
  ok <- tryCatch(file.copy(src, part, overwrite = TRUE, copy.mode = FALSE),
                 error = function(e) FALSE, warning = function(w) FALSE)
  if (!isTRUE(ok)) {
    unlink(part)
    return(fail(paste0("copy failed: ", src)))
  }
  if (!is.null(row)) {
    got <- .dl_clone_try_sha(part)
    if (is.null(got)) {
      unlink(part)
      return(fail(paste0("the copy could not be hashed: ", part)))
    }
    if (!identical(got, sha)) {
      unlink(part)
      return(fail(sprintf(paste0(
        "the copy does not match the recorded sha256 (copy %s..., recorded %s...); ",
        "nothing was put in place"), substr(got, 1, 12), substr(sha, 1, 12))))
    }
  }
  # file.rename replaces an existing file, so a mismatching local copy is never
  # deleted before its replacement is in place
  if (!isTRUE(suppressWarnings(file.rename(part, local)))) {
    unlink(part)
    return(fail(paste0("could not move the verified copy into place: ", local)))
  }
  res("copied", chk, if (nzchar(bad_local))
    sprintf("the local copy did not match its record (%s); replaced", bad_local) else "")
}

#' Copy library files into a local root, each checked against the manifest
#'
#' A project keeps a local copy of the library files it reads. For each file:
#' a local copy that matches its record is kept; otherwise the library copy is
#' copied to `<local>.part`, hashed, and renamed into place only if it matches
#' the sha256 the library's manifest records. Every file is attempted and
#' reported; then, if any failed, the call stops with a
#' `datalib_error_integrity` condition whose `result` field is the report.
#'
#' @param paths Paths relative to the library root: files, or folders, which
#'   select every file beneath them (at the source and in the manifest). A
#'   path may start at a survey or vintage folder
#'   (`"WLD_2023_TIMSS_v01_M/Data/Original"`); the country and survey folders
#'   are then filled in from the name.
#' @param to The local root: `<root>/<path>` is cloned to `<to>/<path>`. It
#'   must lie outside the library root (neither the root, inside it, nor
#'   containing it).
#' @param root The library root to copy from; default the configured datalib
#'   root ([datalib_root()]). Its folder name names its manifest file.
#' @param manifest The manifest folder holding `<library>.tsv`, or that .tsv;
#'   default the `DATALIB_MANIFEST` environment variable.
#' @param verify How an existing local copy is checked: `"sha256"` (default,
#'   the full hash) or `"size"` (the recorded size only: cheap, and blind to a
#'   same-size corruption; a row with no recorded size is hashed). A fresh copy
#'   is always hashed. Case is ignored.
#' @param unrecorded Clone files the manifest has no row for, unverified
#'   (check `"none"`). Default `FALSE`: such a file is refused. A `damaged`
#'   row is refused either way.
#' @return Invisibly, a data.frame with one row per file: `path`, `status`
#'   (`kept`, `copied`, `failed`), `check` (`sha256`, `size`, `none`),
#'   `reason`, `local`, `bytes` (the recorded size).
#' @export
datalib_clone <- function(paths, to, root = NULL, manifest = NULL,
                          verify = c("sha256", "size"), unrecorded = FALSE) {
  verify <- tolower(trimws(as.character(verify[1])))
  if (!verify %in% c("sha256", "size")) {
    err_input(sprintf("verify must be sha256 or size (got '%s').", verify))
  }
  if (missing(to) || !nz_arg(to)) err_input("to: the local root is required.")
  if (missing(paths) || !length(paths)) err_input("paths: give at least one library path.")
  root <- dl_root(root)
  library <- basename(root)
  if (!nzchar(library) || grepl(":$", library)) {
    err_input(sprintf(paste0(
      "root: %s has no folder name, so its manifest cannot be named; give the ",
      "library root itself (e.g. L:/datalib-edu)."), root))
  }
  to <- sub("/+$", "", gsub("\\\\", "/", to))
  if (.dl_clone_overlap(to, root)) {
    err_input(sprintf(paste0(
      "to: %s and the library root %s are the same folder, or one is inside the ",
      "other; clone into a folder outside the library."), to, root))
  }
  mfile <- .dl_clone_manifest_file(manifest, library)
  if (is.null(mfile) && !isTRUE(unrecorded)) {
    err_input(sprintf(paste0(
      "no manifest to check against: pass manifest= (the folder holding %s.tsv) ",
      "or set DATALIB_MANIFEST; unrecorded = TRUE clones unverified."), library))
  }
  rows <- if (is.null(mfile)) {
    data.frame(path = character(0), size_bytes = character(0), sha256 = character(0),
               status = character(0), stringsAsFactors = FALSE)
  } else .dl_clone_read_manifest(mfile, library)
  if (!is.null(mfile) && !.dl_sha256_available()) {
    err_input("datalib_clone needs R >= 4.5 (tools::sha256sum) or the digest package to hash files.")
  }
  sel <- .dl_clone_expand(paths, root, rows)
  folded <- tolower(rows$path)
  tag <- as.character(Sys.getpid())

  recs <- lapply(sel, function(rel) {
    row <- if (rel %in% rows$path) as.list(rows[rel, ]) else NULL
    recorded_as <- NULL
    if (is.null(row)) {
      k <- match(tolower(rel), folded)
      if (!is.na(k)) recorded_as <- rows$path[k]
    }
    r <- .dl_clone_one(rel, root, to, row, verify, isTRUE(unrecorded), tag, recorded_as)
    message(sprintf("  %-7s %s", r$status, rel))
    if (nzchar(r$reason)) message("          ", r$reason)
    data.frame(path = rel, status = r$status, check = r$check, reason = r$reason,
               local = file.path(to, rel),
               bytes = if (is.null(.dl_clone_size(row))) NA_real_ else .dl_clone_size(row),
               stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, recs)
  rownames(out) <- NULL
  n <- vapply(c("kept", "copied", "failed"), function(s) sum(out$status == s), numeric(1))
  message(sprintf("  %d %s: %d kept, %d copied, %d failed  (to %s)", nrow(out),
                  if (nrow(out) == 1L) "file" else "files", n[["kept"]], n[["copied"]],
                  n[["failed"]], to))
  if (n[["failed"]] > 0) {
    bad <- out[out$status == "failed", ]
    cond <- structure(
      class = c("datalib_error_integrity", "datalib_error", "error", "condition"),
      list(message = sprintf(
        "datalib_clone: %d of %d files could not be shown to match their record: %s",
        n[["failed"]], nrow(out), paste0(bad$path, ": ", bad$reason, collapse = "; ")),
        call = sys.call(), stata_rc = 459L, result = out))
    stop(cond)
  }
  invisible(out)
}

#' @rdname datalib_clone
#' @export
dl_clone <- function(paths, to, root = NULL, manifest = NULL,
                     verify = c("sha256", "size"), unrecorded = FALSE) {
  datalib_clone(paths = paths, to = to, root = root, manifest = manifest,
                verify = verify, unrecorded = unrecorded)
}
