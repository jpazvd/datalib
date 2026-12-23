# utils-paths.R -- folder-grammar parsing and path helpers (internal)
#
# Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
# r/R/utils-paths.R. Additions for this repository: the working vintage
# (vWRK, which _dtlb_load knows and upstream does not), case-insensitive
# lookup of an on-disk name, and the library-root existence check the Stata
# wrappers here perform before listing anything.
#
# The single place the "_"-split vintage-folder grammar lives: 5 tokens =
# master vintage, 8 tokens = adaptation.

# Parse a vintage folder name. Returns a list(kind, country, year, survey,
# master_version, adaptation_version, collection, wrk) or NULL when the name
# does not follow the grammar. Matching is done on the uppercased name
# (uppercase-once contract; tolerant of case on disk). A working vintage
# (CCC_YYYY_SSSS_vWRK_M) parses as a master with master_version NA and
# wrk = TRUE.
parse_vintage_folder <- function(name) {
  toks <- strsplit(toupper(name), "_", fixed = TRUE)[[1]]
  n <- length(toks)
  ver <- function(tok) {
    if (grepl("^V[0-9]+$", tok)) as.integer(sub("^V", "", tok)) else NA_integer_
  }
  if (n == 5L && toks[5] == "M") {
    return(list(
      kind = "master",
      country = toks[1],
      year = suppressWarnings(as.integer(toks[2])),
      survey = toks[3],
      master_version = ver(toks[4]),
      adaptation_version = NA_integer_,
      collection = NA_character_,
      wrk = identical(toks[4], "VWRK")
    ))
  }
  if (n == 8L && toks[5] == "M" && toks[7] == "A") {
    return(list(
      kind = "adaptation",
      country = toks[1],
      year = suppressWarnings(as.integer(toks[2])),
      survey = toks[3],
      master_version = ver(toks[4]),
      adaptation_version = ver(toks[6]),
      collection = toks[8],
      wrk = FALSE
    ))
  }
  NULL
}

# Normalize a vintage spelling (1 / 01 / v01 / V01 / integer) to "v%02d".
format_version <- function(x, what = "vintage") {
  if (is.numeric(x)) {
    if (length(x) != 1L || is.na(x) || x != trunc(x)) {
      err_input(sprintf("%s must be a vintage number such as 01 or v01.", what))
    }
    n <- as.integer(x)
  } else {
    raw <- tolower(trimws(as.character(x)[1]))
    if (grepl("^v", raw)) raw <- sub("^v", "", raw)
    if (!grepl("^[0-9]+$", raw)) {
      err_input(sprintf("%s must be a vintage number such as 01 or v01.", what))
    }
    n <- as.integer(raw)
  }
  sprintf("v%02d", n)
}

# Basenames of the immediate subdirectories of `path` (empty when none/missing).
# Dot-directories are machinery (the library's .datalib/ cache), never data:
# fs::dir_ls() leaves them out by default.
dl_list_dirs <- function(path) {
  if (!fs::dir_exists(path)) return(character(0))
  sort(basename(as.character(fs::dir_ls(path, type = "directory"))))
}

# Basenames of the immediate files of `path` (empty when none/missing).
dl_list_files <- function(path, glob = NULL) {
  if (!fs::dir_exists(path)) return(character(0))
  out <- basename(as.character(fs::dir_ls(path, type = "file")))
  if (!is.null(glob) && nz_arg(glob) && glob != "*") {
    out <- out[grepl(utils::glob2rx(glob), out, ignore.case = TRUE)]
  }
  sort(out)
}

# The files of `path` AND of its sub-folders, as paths relative to `path`
# ("/" between parts): the folder's own files first, as dl_list_files() lists
# them, then each sub-folder in turn, walked the same way (#242). For Doc and
# Programs, which the folder convention files in sub-folders (the default
# folder plan makes Doc/Questionnaires, Doc/Reports and Doc/Technical); the Data sections
# are flat by rule and use dl_list_files(). `glob` is matched on each file's
# own name, so "*.pdf" finds the PDFs at any depth. Folders whose name starts
# with "." are machinery and are not walked (fs::dir_ls() leaves them out),
# and the walk stops 20 levels down -- as Stata's _dl_lstree and Python's
# catalog._tree_names do.
#
# A LINK TO A FOLDER IS WALKED LIKE THE FOLDER. Stata's `: dir ... dirs' lists
# a symbolic link or a Windows junction as a folder, and Python's
# DirEntry.is_dir() follows it, but fs types both "symlink", so dl_list_dirs()
# (type = "directory") left them out and R alone listed nothing behind one
# (measured on a junction, 17 Dec 2026). Stata cannot tell a link from a
# folder, so following is the rule all three can keep; the depth limit stops
# a link that points back up its own branch.
dl_list_tree <- function(path, glob = NULL, depth = 0L) {
  if (!fs::dir_exists(path)) return(character(0))
  out <- dl_list_files(path, glob = glob)
  if (depth >= 20L) return(out)
  subs <- as.character(fs::dir_ls(path, type = c("directory", "symlink")))
  subs <- sort(basename(subs[fs::dir_exists(subs)]))
  for (d in subs) {
    sub <- dl_list_tree(file.path(path, d), glob = glob, depth = depth + 1L)
    if (length(sub)) out <- c(out, paste0(d, "/", sub))
  }
  out
}

# The on-disk spelling of `name` among `candidates`, matched without regard to
# case (Windows and the Stata leg are case-insensitive; Linux is not, and the
# grammar is uppercase-once). NA when absent.
dl_match_name <- function(name, candidates) {
  hit <- candidates[toupper(candidates) == toupper(name)]
  if (length(hit)) hit[1] else NA_character_
}

# The library root must exist before it is listed. The Stata wrappers here
# check this first (exit 601, "datalib library root not found"), so a missing
# share names the path that was looked for rather than reporting an empty
# library or a missing country.
dl_require_root <- function(root, call = sys.call(-1)) {
  # Ask the file server behind the root first (#230, R/R/reach.R): one that
  # does not answer stops here in seconds, instead of fs::dir_exists() waiting
  # out the operating system's timeout. Same sentence as the Stata and Python
  # legs; still error 601.
  r <- dl_reach(root)
  if (identical(r$state, "unreachable")) {
    err_not_found(dl_reach_message(root, r), call = call, stata_rc = 601L)
  }
  if (!fs::dir_exists(root)) {
    err_not_found(sprintf("datalib library root not found: %s.", root),
                  call = call, stata_rc = 601L)
  }
  invisible(root)
}
