# datalib_saved -- the saved catalogue and index, read back (2.4.0, plan phase E3)
#
#   df <- datalib_catalog()                             # the saved catalogue
#   df <- datalib_catalog("XAA", root = "L:/datalib")   # one country of it
#   df <- datalib_catalog(using = "host-a/catalog.csv", root = "D:/lib")
#   ix <- datalib_index(use = TRUE, root = "L:/datalib")          # the saved index
#   ix <- datalib_index("XAA", use = TRUE, root = "L:/datalib")   # of a subtree
#
# The R leg of Stata's `datalib catalog` and `datalib, index use`, ported
# routine by routine from python/datalib/saved.py, which is itself a port of
# stata/src/_/_dtlb_catalog.ado (_dtlb_catalog_read, _dtlb_catalog_indexread
# and the helpers they call). Each helper below names the Python function it
# ports, in the same order and with the same rules, so the three legs find the
# same copy, refuse the same damaged one and place a copy made on another
# machine under the same root (internal/index_catalogue_portability_plan.md,
# sections 4 and 6.2).
#
# READ ONLY, FOR NOW. Scanning a library (refresh = TRUE) and walking a tree
# (datalib_index() without use) are the Stata leg's until a writer lands in R;
# both are input errors naming the Stata command. Nothing here writes a file.
#
# What is read:
#   * the copy saved beside the library (<root>/.datalib/catalog.csv, or
#     .datalib/index/index.csv), which proves it describes the library by
#     where it is;
#   * else this user's own copy (~/.datalib/catalog_cache/...), which must
#     prove it by what its log or sidecar records: this root, this library's
#     network address, or its id;
#   * or a file named by `using`, checked against its sidecar and then given
#     this machine's root by the rules of .dls_reroot().
#
# The rows come back with `abspath`, this machine's folder for each row, and
# attr(df, "datalib") records where they came from (the _dta chars and r() of
# the Stata leg, df.attrs["datalib"] of the Python leg).
#
# Strings are folded the way Stata folds them, because cache file names are
# made from them and must agree across legs: lower/upper case touch ASCII
# letters only (chartr, never tolower), lengths are counted in UTF-8 bytes,
# the name hash is Stata's hash1(), and strings are compared and sorted by
# code point (method = "radix"), never by the locale's collation.
#
# Differences from the Python leg (internal/divergence_register.md, R8):
#   * a drive letter's network address comes from the zDrive/zDriveUNC pair
#     of the configuration, else `net use` (reach.R's reader, with its
#     DTLB_NETUSE seam), where Python asks WNetGetConnectionW; C: is never
#     looked up;
#   * the configured root of re-root rule 2 is datalib_root()'s, which also
#     reads option datalib.root;
#   * a sidecar that records a SHA-256 needs R >= 4.5 or the digest package to
#     check it: without either, the read is an input error, never a silent
#     skip of the check.

# ------------------------------------------------------------------ strings

.dls_s <- function(x) {
  if (is.null(x) || length(x) == 0L) return("")
  x <- as.character(x[[1L]])
  if (is.na(x)) "" else x
}

# Stata's lower()/upper(): ASCII letters only (_alower, _aupper).
.dls_alower <- function(s) chartr("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz", s)
.dls_aupper <- function(s) chartr("abcdefghijklmnopqrstuvwxyz", "ABCDEFGHIJKLMNOPQRSTUVWXYZ", s)

.dls_fwd <- function(s) gsub("\\", "/", s, fixed = TRUE)

# Python's str.strip(" "): spaces only, not tabs.
.dls_trim_sp <- function(s) sub(" +$", "", sub("^ +", "", s))

.dls_chop <- function(s, n = 1L) substr(s, 1L, nchar(s) - n)

# Trailing slashes off while the text is longer than `keep`.
.dls_strip_slashes <- function(s, keep = 1L) {
  while (endsWith(s, "/") && nchar(s) > keep) s <- .dls_chop(s)
  s
}

# _dtlb_catalog_rnorm: lower case, forward slashes, no trailing slash.
.dls_rnorm <- function(v) .dls_strip_slashes(.dls_alower(.dls_fwd(.dls_s(v))))

# The loader's own spelling: as .dls_rnorm, but one trailing slash off.
.dls_rn1 <- function(v) {
  v <- .dls_alower(.dls_fwd(.dls_s(v)))
  if (endsWith(v, "/")) .dls_chop(v) else v
}

# A root as the walker spells it: forward slashes, no trailing slash unless
# the root is a drive (C:/).
.dls_rootspell <- function(v) {
  v <- .dls_fwd(.dls_s(v))
  while (endsWith(v, "/") && nchar(v) > 1L &&
         substr(v, nchar(v) - 1L, nchar(v) - 1L) != ":") v <- .dls_chop(v)
  v
}

# Unsigned 32-bit xor, on doubles: bitwXor() takes signed 32-bit integers
# only, so the two 16-bit halves are done apart.
.dls_xor32 <- function(a, b) {
  bitwXor(a %/% 65536, b %/% 65536) * 65536 + bitwXor(a %% 65536, b %% 65536)
}

# Stata's hash1(): Jenkins one-at-a-time over the UTF-8 bytes, plus 1. Every
# intermediate stays below 2^48, so doubles hold it exactly.
.dls_hash1 <- function(s) {
  M <- 4294967296
  h <- 0
  for (b in as.integer(charToRaw(enc2utf8(s)))) {
    h <- (h + b) %% M
    h <- (h + h * 1024) %% M
    h <- .dls_xor32(h, h %/% 64)
  }
  h <- (h + h * 8) %% M
  h <- .dls_xor32(h, h %/% 2048)
  h <- (h + h * 32768) %% M
  h + 1
}

# Lower-case hex with no leading zeros, as Python's f"{h:x}" (sprintf("%x")
# takes integers only, and hash1 runs to 2^32).
.dls_hex <- function(x) {
  if (x == 0) return("0")
  dig <- c(0:9, letters[1:6])
  out <- character()
  while (x > 0) {
    out <- c(dig[x %% 16 + 1], out)
    x <- x %/% 16
  }
  paste(out, collapse = "")
}

# This computer's name, as c(hostname) gives it to the Stata leg.
.dls_hostname <- function() Sys.info()[["nodename"]]

.dls_now <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%S")

# Is `a` after `b` by code point (Python's a > b)? `>` on strings uses the
# locale's collation.
.dls_after <- function(a, b) {
  if (identical(a, b)) return(FALSE)
  order(c(a, b), method = "radix")[1L] == 2L
}

# Stata's date(substr(stamp, 1, 10), "YMD"), or NA.
.dls_day <- function(stamp) {
  t <- substr(.dls_s(stamp), 1L, 10L)
  m <- regmatches(t, regexec(
    "^\\s*([0-9]{4})[-/. ]?([0-9]{1,2})[-/. ]?([0-9]{1,2})\\s*$", t, perl = TRUE))[[1L]]
  if (!length(m)) return(as.Date(NA))
  suppressWarnings(as.Date(sprintf("%s-%s-%s", m[2L], m[3L], m[4L]), format = "%Y-%m-%d"))
}

# _dtlb_catalog_days: days from a stamp's date to today, or NA.
.dls_days <- function(stamp) {
  d <- .dls_day(stamp)
  if (is.na(d)) NA_integer_ else as.integer(Sys.Date() - d)
}

# Stata's real(): a number, or NA for missing.
.dls_real <- function(v) {
  x <- suppressWarnings(as.numeric(.dls_s(v)))
  if (length(x) != 1L || is.na(x)) NA_real_ else x
}

# A number as Stata prints it in a message: 507, or "." when missing.
.dls_numtext <- function(x) {
  if (is.na(x)) return(".")
  if (x == round(x)) sprintf("%.0f", x) else as.character(x)
}

# A text file's lines without their line ends, or NULL if unreadable. Every
# carriage return is dropped, as the Stata leg drops char(13).
.dls_lines <- function(path) {
  if (!.dls_isfile(path)) return(NULL)
  txt <- tryCatch({
    raw <- readBin(path, "raw", n = file.size(path))
    rawToChar(raw[raw != as.raw(13L)])
  }, error = function(e) NULL)
  if (is.null(txt)) return(NULL)
  Encoding(txt) <- "UTF-8"
  if (!nzchar(txt)) return(character())
  strsplit(txt, "\n", fixed = TRUE)[[1L]]
}

.dls_isfile <- function(p) {
  p <- .dls_s(p)
  nzchar(p) && isTRUE(utils::file_test("-f", p))
}

.dls_isdir <- function(p) {
  p <- .dls_s(p)
  nzchar(p) && isTRUE(dir.exists(.dls_rootspell(p)))
}

# ------------------------------------------------- the library and its key

# __dtlb_libdir, read-only (_libdir): layout ("dir": .datalib/ is a folder;
# "file": an older marker file named .datalib; "none"), marker file, id.
.dls_libdir <- function(root) {
  r <- .dls_rootspell(root)
  d <- paste0(r, "/.datalib")
  if (.dls_isdir(d)) {
    layout <- "dir"
    marker <- if (.dls_isfile(paste0(d, "/marker"))) paste0(d, "/marker") else ""
  } else if (.dls_isfile(d)) {
    layout <- "file"
    marker <- d
  } else {
    layout <- "none"
    marker <- ""
  }
  list(layout = layout, marker = marker,
       id = if (nzchar(marker)) .dls_readid(marker) else "")
}

# __dtlb_libdir_readid: the first non-empty `id:` line, unquoted.
.dls_readid <- function(file) {
  for (line in .dls_lines(file) %||% character()) {
    t <- .dls_trim_sp(line)
    if (.dls_alower(substr(t, 1L, 3L)) == "id:") {
      v <- gsub("[\"']", "", .dls_trim_sp(substring(t, 4L)))
      if (nzchar(v)) return(v)
    }
  }
  ""
}

# _dl_islib, without its record of offline drives (_islib): the folder is
# there, and is named datalib, or holds a marker, or holds CCC folders with
# CCC_* folders inside.
.dls_islib <- function(p) {
  p <- .dls_rootspell(p)
  if (!.dls_isdir(p)) return(FALSE)
  # The last word, as Stata's word(subinstr(p, "/", " "), -1) takes it: a
  # space splits too, so "C:/Data/My datalib" is named datalib in all legs.
  w <- strsplit(trimws(gsub("/", " ", p, fixed = TRUE)), "\\s+")[[1L]]
  if (length(w) && .dls_alower(w[length(w)]) == "datalib") return(TRUE)
  if (.dls_libdir(p)$layout != "none") return(TRUE)
  ccs <- tryCatch(list.dirs(p, full.names = FALSE, recursive = FALSE),
                  error = function(e) character())
  for (cc in ccs[nchar(ccs) == 3L]) {
    pre <- paste0(.dls_alower(cc), "_")
    subs <- tryCatch(list.dirs(file.path(p, cc), full.names = FALSE, recursive = FALSE),
                     error = function(e) character())
    if (any(startsWith(.dls_alower(subs), pre))) return(TRUE)
  }
  FALSE
}

.dls_unc_memo <- new.env(parent = emptyenv())

# _dtlb_catalog_unc (_unc): the network address of a root, where one is known.
# A network path is its own address. A drive letter (Windows) is looked up
# once per drive per session: the zDrive/zDriveUNC pair of this user's
# configuration if it names the drive, else `net use` (Python asks
# WNetGetConnectionW). Neither: "", and everything that uses it works
# without it.
.dls_unc <- function(root) {
  r <- .dls_strip_slashes(.dls_fwd(.dls_s(root)), keep = 2L)
  if (startsWith(r, "//")) return(r)
  m <- regmatches(r, regexec("^([A-Za-z]):(.*)$", r))[[1L]]
  if (!length(m) || .Platform$OS.type != "windows") return("")
  drv <- toupper(m[2L])
  rest <- m[3L]
  u <- .dls_unc_memo[[drv]]
  if (is.null(u)) {
    u <- ""
    cfg <- tryCatch(datalib_config(), error = function(e) NULL)
    if (!is.null(cfg)) {
      zd <- trimws(.dls_s(cfg$zDrive))
      if (toupper(substr(zd, 1L, 1L)) == drv && substr(zd, 2L, 2L) == ":" &&
          nzchar(.dls_s(cfg$zDriveUNC))) u <- .dls_s(cfg$zDriveUNC)
    }
    if (!nzchar(u) && drv != "C") {
      w <- dl_letter_remote(dl_reach_lines(Sys.getenv("DTLB_NETUSE", ""),
                                           cmd = c("net", "use")), drv)
      if (!is.na(w)) u <- w
    }
    if (!nzchar(u)) u <- "-"
    assign(drv, u, envir = .dls_unc_memo)
  }
  if (identical(u, "-")) return("")
  paste0(sub("/+$", "", .dls_fwd(u)), rest)
}

# _dtlb_catalog_libkey (_libkey): id, network address, and the key:
# "id:<id>" from the marker, else "unc:<address>", else "".
.dls_libkey <- function(root) {
  lid <- .dls_libdir(root)$id
  unc <- .dls_unc(root)
  key <- if (nzchar(lid)) paste0("id:", lid)
         else if (nzchar(unc)) paste0("unc:", .dls_alower(unc)) else ""
  list(id = lid, unc = unc, key = key)
}

# ------------------------------------------------------ the configuration

.dls_home <- function() {
  h <- Sys.getenv("USERPROFILE", "")
  if (!nzchar(h)) h <- Sys.getenv("HOME", "")
  .dls_fwd(h)
}

.dls_cfgdir <- function() {
  d <- Sys.getenv("DATALIB_CONFIG_DIR", "")
  if (!nzchar(d)) d <- paste0(.dls_home(), "/.config")
  .dls_fwd(d)
}

# _dtlb_catalog_cfgfile: DATALIB_CONFIG_DIR, else ~/.config, then
# datalib_config.yml. The library list and catalog_cache live there only:
# user_config.yml is shared with other tools.
.dls_cfgfile <- function() paste0(.dls_cfgdir(), "/datalib_config.yml")

# _dtlb_catalog_cfgval: a value without its quotes or trailing comment.
.dls_cfgval <- function(v) {
  q <- substr(v, 1L, 1L)
  if (q %in% c("\"", "'")) {
    v <- substring(v, 2L)
    qp <- regexpr(q, v, fixed = TRUE)
    if (qp > 0L) v <- substr(v, 1L, qp - 1L)
  } else if (grepl(" #", v, fixed = TRUE)) {
    v <- .dls_trim_sp(substr(v, 1L, regexpr(" #", v, fixed = TRUE) - 1L))
  }
  v
}

# _dtlb_catalog_cfgcache (_cfgcache): catalog_cache and the libraries: block,
# as list(cache, libs), libs a list of c(alias, path). Read by hand, line by
# line, as the Stata leg reads it: catalog_cache is a key of the user's block
# at the block's own indentation, so a library alias of that name one level
# down is not taken for it. The user is USERNAME, else USER, as c(username).
.dls_cfgcache <- function(file, user = NULL) {
  if (is.null(user) || !nzchar(user)) {
    user <- Sys.getenv("USERNAME", "")
    if (!nzchar(user)) user <- Sys.getenv("USER", "")
  }
  lines <- .dls_lines(file)
  if (is.null(lines)) return(list(cache = "", libs = list()))
  in_user <- FALSE
  ulead <- 0L
  in_libs <- FALSE
  found <- ""
  libs <- list()
  for (line in lines) {
    raw <- gsub("\ufeff", "", line, fixed = TRUE)
    trm <- .dls_trim_sp(raw)
    if (!nzchar(trm) || startsWith(trm, "#")) next
    lead <- nchar(raw) - nchar(sub("^ +", "", raw))
    cpos <- regexpr(":", trm, fixed = TRUE)
    if (cpos < 0L) next
    k <- .dls_trim_sp(substr(trm, 1L, cpos - 1L))
    v <- .dls_trim_sp(substring(trm, cpos + 1L))
    if (lead == 0L) {
      in_user <- identical(k, user)
      ulead <- 0L
      in_libs <- FALSE
    } else if (in_user) {
      if (ulead == 0L) ulead <- lead
      if (lead == ulead) {
        in_libs <- k == "libraries" && v == ""
        if (k == "catalog_cache") found <- .dls_cfgval(v)
      } else if (lead > ulead && in_libs) {
        v <- .dls_cfgval(v)
        if (nzchar(v)) libs[[length(libs) + 1L]] <- c(k, v)
      }
    }
  }
  list(cache = found, libs = libs)
}

# _dtlb_catalog_cachehome (_cachehome): the folder of the per-user copies,
# and the 2.1 folder (<config dir>/datalib_cache), so a copy left there is
# still read; "" when it is the same folder. catalog_cache in this user's
# block of datalib_config.yml, else ~/.datalib/catalog_cache. (Stata's
# session-only ${datalib_catalog_cache} has no R counterpart: set
# catalog_cache instead.)
.dls_cachehome <- function() {
  home <- .dls_home()
  cdir <- .dls_cfgdir()
  olddir <- paste0(cdir, "/datalib_cache")
  d <- .dls_cfgcache(paste0(cdir, "/datalib_config.yml"))$cache
  if (!nzchar(d)) d <- paste0(home, "/.datalib/catalog_cache")
  d <- .dls_fwd(d)
  if (startsWith(d, "~/") || d == "~") d <- paste0(home, substring(d, 2L))
  d <- .dls_strip_slashes(d, keep = 3L)
  list(dir = d, old = if (.dls_alower(olddir) == .dls_alower(d)) "" else olddir)
}

# A cache file name made from a root or a key (_safe): lowercased, every
# character not a letter or digit folded to "_", the last 60 kept, and the
# length in bytes appended.
.dls_safe <- function(s) {
  s <- enc2utf8(s)
  t <- gsub("[^a-z0-9]", "_", .dls_alower(s))
  if (nchar(t) > 60L) t <- substr(t, nchar(t) - 59L, nchar(t))
  paste0(t, "_", nchar(s, type = "bytes"))
}

# _dtlb_catalog_cachedirs (_cachedirs): where the copies of a library's
# catalogue are, beside it and per user. Touches no disk.
.dls_cachedirs <- function(root, key = "") {
  ch <- .dls_cachehome()
  d <- ch$dir
  odir <- ch$old
  root <- .dls_fwd(.dls_s(root))
  # A leading slash is absolute (review of #206): /srv/lib and /Volumes/lib.
  if (!grepl("^([A-Za-z]:|/)", root)) root <- paste0(.dls_fwd(getwd()), "/", root)
  leg <- .dls_safe(root)
  safe <- if (nzchar(key)) .dls_safe(key) else leg
  out <- list(root = root,
              libdir = paste0(root, "/.datalib"),
              libcsv = paste0(root, "/.datalib/catalog.csv"),
              libinfo = paste0(root, "/.datalib/scans.csv"),
              locdir = d,
              loccsv = sprintf("%s/%s.csv", d, safe),
              locinfo = sprintf("%s/%s.scans.csv", d, safe),
              legcsv = sprintf("%s/%s.csv", d, leg),
              leginfo = sprintf("%s/%s.scans.csv", d, leg),
              olddir = odir)
  if (nzchar(odir)) {
    out$oldcsv <- sprintf("%s/%s.csv", odir, safe)
    out$oldinfo <- sprintf("%s/%s.scans.csv", odir, safe)
    out$oldlegcsv <- sprintf("%s/%s.csv", odir, leg)
    out$oldleginfo <- sprintf("%s/%s.scans.csv", odir, leg)
  }
  out
}

# _dtlb_catalog_indexdirs (_indexdirs): beside the library in .datalib/index,
# per user in <cache>/index/<key>, the key being the catalogue's own.
.dls_indexdirs <- function(root) {
  lk <- .dls_libkey(root)
  d <- .dls_cachedirs(root, lk$key)
  lockey <- sub("\\.csv$", "", basename(d$loccsv))
  c(d, list(id = lk$id, unc = lk$unc, key = lk$key, lockey = lockey,
            idxlib = paste0(d$libdir, "/index"),
            idxloc = sprintf("%s/index/%s", d$locdir, lockey)))
}

# _dtlb_catalog_indexslug (_indexslug): index__<slug>.csv names the walk of a
# path. The path made safe and cut to 60 characters, plus a hash of all of it.
.dls_indexslug <- function(path) {
  p <- enc2utf8(.dls_alower(.dls_fwd(.dls_s(path))))
  s <- gsub("[^a-z0-9_-]+", "_", p)
  if (nchar(s) > 60L) s <- substr(s, 1L, 60L)
  paste0(s, "_", .dls_hex(.dls_hash1(p)))
}

# ---------------------------------------------------- logs and sidecars

# _dtlb_catalog_readstamp (_readstamp): the first data row of a scan log.
# stamp is its first field when that starts with a date; root, root_unc,
# library_id and replaces (the library stamp the scan replaced) are found by
# their column names in the log's header. Two lines are read and no more.
.dls_readstamp <- function(file) {
  out <- list(stamp = "", root = "", root_unc = "", library_id = "",
              replaces = "", day = as.Date(NA))
  if (!.dls_isfile(file)) return(out)
  two <- tryCatch(readLines(file, n = 2L, warn = FALSE, encoding = "UTF-8"),
                  error = function(e) character())
  if (length(two) < 2L) return(out)
  two <- gsub("\r", "", two, fixed = TRUE)
  cols <- strsplit(two[1L], ",", fixed = TRUE)[[1L]]
  vals <- strsplit(two[2L], ",", fixed = TRUE)[[1L]]
  for (cn in c("root", "root_unc", "library_id", "replaces")) {
    j <- which(cols == cn)
    if (length(j)) {
      j <- j[length(j)]
      if (length(vals) >= j) out[[cn]] <- vals[j]
    }
  }
  first <- .dls_trim_sp(sub(",.*$", "", two[2L]))
  if (!nzchar(first)) return(out)
  day <- .dls_day(first)
  if (is.na(day)) return(out)
  out$stamp <- first
  out$day <- day
  out
}

# _dtlb_catalog_sidecar (_sidecar): a sidecar's fields, by path with "_"
# between levels (walk_id, library_id, file_rows, walk_complete, ...); NULL
# when it cannot be read. Two levels of "key: value", read by hand.
.dls_sidecar <- function(file) {
  lines <- .dls_lines(file)
  if (is.null(lines)) return(NULL)
  out <- list()
  sect <- ""
  for (line in lines) {
    t <- .dls_trim_sp(line)
    cp <- regexpr(":", t, fixed = TRUE)
    if (cp > 1L && !startsWith(t, "#")) {
      ind <- startsWith(line, " ")
      k <- substr(t, 1L, cp - 1L)
      v <- .dls_trim_sp(substring(t, cp + 1L))
      if (!ind && v == "") {
        sect <- paste0(k, "_")
        next
      }
      if (!ind) sect <- ""
      if (startsWith(v, "\"") && endsWith(v, "\"")) {
        v <- substr(v, 2L, nchar(v) - 1L)
        v <- gsub("\\\"", "\"", v, fixed = TRUE)
        v <- gsub("\\\\", "\\", v, fixed = TRUE)
      }
      out[[paste0(sect, k)]] <- v
    }
  }
  out
}

# A field of a sidecar or a list, "" when absent.
.dls_get <- function(x, k) .dls_s(x[[k]])

# _dtlb_catalog_mirrorok (_mirrorok): list(ok, by, copyof) for a per-user
# copy. Proof is the copy recording this root, this library's network
# address, or its id. The id proves it only where the root the copy records
# is not itself a library still: copying a library folder copies its marker,
# so two folders can carry one id and describe different holdings.
.dls_mirrorok <- function(rn, libid, unc, lroot, lunc, lid) {
  lr <- .dls_alower(.dls_fwd(.dls_s(lroot)))
  if (endsWith(lr, "/")) lr <- .dls_chop(lr)
  lu <- .dls_alower(.dls_fwd(.dls_s(lunc)))
  if (nzchar(lr) && lr == rn) return(list(ok = TRUE, by = "root", copyof = ""))
  if (nzchar(unc) && lu == .dls_alower(.dls_fwd(unc)))
    return(list(ok = TRUE, by = "unc", copyof = ""))
  if (nzchar(libid) && .dls_s(lid) == libid) {
    if (nzchar(.dls_s(lroot)) && .dls_islib(lroot))
      return(list(ok = FALSE, by = "", copyof = .dls_s(lroot)))
    return(list(ok = TRUE, by = "id", copyof = ""))
  }
  list(ok = FALSE, by = "", copyof = "")
}

# _dtlb_catalog_findmirror (_findmirror): c(log, csv) of the per-user copy
# whose log names this root or this network address, or c("", "").
.dls_findmirror <- function(d, root, unc = "") {
  rn <- .dls_alower(.dls_fwd(.dls_s(root)))
  if (endsWith(rn, "/")) rn <- .dls_chop(rn)
  un <- .dls_alower(.dls_fwd(.dls_s(unc)))
  fs0 <- tryCatch(list.files(d, all.files = TRUE, no.. = TRUE),
                  error = function(e) character())
  logs <- fs0[endsWith(.dls_alower(fs0), ".scans.csv")]
  logs <- logs[vapply(logs, function(f) .dls_isfile(paste0(d, "/", f)), logical(1))]
  logs <- logs[order(.dls_alower(logs), method = "radix")]
  for (f in logs) {
    st <- .dls_readstamp(paste0(d, "/", f))
    if (!nzchar(st$stamp)) next
    lr <- .dls_alower(.dls_fwd(st$root))
    if (endsWith(lr, "/")) lr <- .dls_chop(lr)
    lu <- .dls_alower(.dls_fwd(st$root_unc))
    if ((nzchar(lr) && lr == rn) || (nzchar(un) && lu == un)) {
      return(c(paste0(d, "/", f),
               sprintf("%s/%s.csv", d, substr(f, 1L, nchar(f) - nchar(".scans.csv")))))
    }
  }
  c("", "")
}

# ------------------------------------------------------- reading a pair

# Every column as text, empty fields as "", as Stata's import delimited with
# stringcols(_all) reads them.
.dls_read_csv <- function(path) {
  utils::read.csv(path, colClasses = "character", na.strings = character(),
                  check.names = FALSE, stringsAsFactors = FALSE,
                  encoding = "UTF-8", strip.white = FALSE)
}

# Stata's destring: numbers where every value is one (empty is missing),
# whole numbers as integers; the column unchanged where any value is not a
# number.
.dls_destring <- function(x) {
  t <- trimws(x)
  num <- suppressWarnings(as.numeric(ifelse(t == "", NA, t)))
  if (any(is.na(num) & t != "")) return(x)
  ok <- num[!is.na(num)]
  if (all(ok == round(ok)) && all(abs(ok) <= .Machine$integer.max)) as.integer(num) else num
}

.DLS_SHA_WHY <- paste("the CSV's SHA-256 is not the one the sidecar records: it was",
                      "changed after it was saved")

# _dtlb_catalog_sha256: a file's SHA-256, "" when it cannot be read.
.dls_sha256 <- function(path) {
  h <- tryCatch(.dl_sha256(path), error = function(e) "")
  if (length(h) != 1L || is.na(h)) "" else h
}

# The sidecar records a SHA-256 and the CSV's is another (review of #200).
# An edit that keeps the length passed the bytes check before.
.dls_shamismatch <- function(csv, sc) {
  want <- .dls_alower(.dls_get(sc, "file_sha256"))
  if (!nzchar(want)) return(FALSE)
  if (!.dl_sha256_available()) {
    err_input(paste0(
      "Checking the SHA-256 that ", sub("\\.csv$", ".yml", csv), " records needs ",
      "R >= 4.5 (tools::sha256sum) or the digest package."), call = NULL)
  }
  got <- .dls_sha256(csv)
  nzchar(got) && got != want
}

.dls_yml_of <- function(csv) paste0(substr(csv, 1L, nchar(csv) - 4L), ".yml")

# _dtlb_catalog_readpair (_readpair): list(df or NULL, yml, why).
#
# THE PAIRING RULE: the sidecar's walk_id in every row, and its rows, bytes
# and SHA-256 (when it records one) matching the CSV. A mismatch is a refusal
# (why says which); a CSV with no sidecar is one from 2.1.2 or earlier, read
# as before. An older file with absolute paths is converted to relpath when
# every row lies under rn. Any other failure is list(NULL, "", "").
.dls_readpair <- function(csv, rn = "") {
  none <- list(df = NULL, yml = "", why = "")
  if (!.dls_isfile(csv)) return(none)
  yml <- .dls_yml_of(csv)
  sc <- NULL
  if (.dls_isfile(yml)) {
    sc <- .dls_sidecar(yml)
    why <- ""
    if (is.null(sc)) {
      why <- "the sidecar could not be read"
    } else if (.dls_get(sc, "format") != "1") {
      why <- sprintf("the sidecar is format %s, and this reader knows format 1",
                     .dls_get(sc, "format"))
    } else if (.dls_get(sc, "kind") != "catalog") {
      why <- sprintf("the sidecar describes a %s, not a catalogue", .dls_get(sc, "kind"))
    }
    if (nzchar(why)) return(list(df = NULL, yml = yml, why = why))
    sc_bytes <- .dls_real(.dls_get(sc, "file_bytes"))
    size <- file.size(csv)
    if (is.na(size)) return(none)
    if (is.na(sc_bytes) || size != sc_bytes) {
      return(list(df = NULL, yml = yml, why = sprintf(
        "the CSV is %.0f bytes, the sidecar says %s", size, .dls_numtext(sc_bytes))))
    }
    if (.dls_shamismatch(csv, sc)) return(list(df = NULL, yml = yml, why = .DLS_SHA_WHY))
  }
  # unreadable as a CSV: not a catalogue, no refusal
  df <- tryCatch(.dls_read_csv(csv), error = function(e) NULL)
  if (is.null(df)) return(none)
  for (cn in c("year", "has_yaml")) if (cn %in% names(df)) df[[cn]] <- .dls_destring(df[[cn]])
  if (!"relpath" %in% names(df)) {
    if (!"path" %in% names(df)) return(none)
    rel <- .dls_fwd(df$path)
    if (sum(!startsWith(.dls_alower(rel), paste0(rn, "/"))) != 0L) return(none)
    df$relpath <- substring(rel, nchar(rn) + 2L)
  }
  if (!"walk_id" %in% names(df)) df$walk_id <- rep("", nrow(df))
  if (!is.null(sc)) {
    rows <- .dls_real(.dls_get(sc, "file_rows"))
    why <- ""
    if (is.na(rows) || nrow(df) != rows) {
      why <- sprintf("the CSV has %d rows, the sidecar says %s", nrow(df), .dls_numtext(rows))
    } else {
      sw <- .dls_get(sc, "walk_id")
      nb <- sum(df$walk_id != sw)
      if (nb > 0L) why <- sprintf("%d rows carry another walk_id than the sidecar's %s", nb, sw)
    }
    if (nzchar(why)) return(list(df = NULL, yml = yml, why = why))
  }
  list(df = df, yml = "", why = "")
}

.DLS_CAT_COLS <- c("country", "year", "survey", "version", "kind", "adaptation",
                   "aversion", "relpath", "has_yaml", "producer", "license",
                   "modules", "library", "walk_id")

# _dtlb_catalog_load (_load): the saved catalogue of root, newest authority
# first -- the copy beside the library, else this user's, which must prove it
# describes this library. Returns loaded, rows (with path), source, stamp,
# age_days, csv, and the refused_* of a copy its sidecar refused.
.dls_load <- function(root) {
  out <- list(loaded = FALSE, rows = NULL, source = "", stamp = "",
              age_days = NA_integer_, csv = "", refused_csv = "",
              refused_yml = "", refused_why = "")
  lk <- .dls_libkey(root)
  d <- .dls_cachedirs(root, lk$key)
  libcsv <- d$libcsv
  libinfo <- d$libinfo
  loccsv <- d$loccsv
  locinfo <- d$locinfo
  if (!.dls_isfile(locinfo)) {
    loccsv <- d$legcsv
    locinfo <- d$leginfo
  }
  if (nzchar(d$olddir)) {
    if (!.dls_isfile(locinfo) && .dls_isfile(d$oldinfo)) {
      loccsv <- d$oldcsv
      locinfo <- d$oldinfo
    }
    if (!.dls_isfile(locinfo) && .dls_isfile(d$oldleginfo)) {
      loccsv <- d$oldlegcsv
      locinfo <- d$oldleginfo
    }
  }
  # Neither name: look for it by what its log says (a library whose marker
  # cannot be read right now, so its key is unknown).
  if (!.dls_isfile(locinfo)) {
    ic <- .dls_findmirror(d$locdir, root, lk$unc)
    if (nzchar(ic[1L])) {
      locinfo <- ic[1L]
      loccsv <- ic[2L]
    }
  }
  if (!.dls_isfile(locinfo) && nzchar(d$olddir)) {
    ic <- .dls_findmirror(d$olddir, root, lk$unc)
    if (nzchar(ic[1L])) {
      locinfo <- ic[1L]
      loccsv <- ic[2L]
    }
  }

  lib <- .dls_readstamp(libinfo)
  loc <- .dls_readstamp(locinfo)
  want <- frm <- stamp <- ""
  day <- as.Date(NA)
  lmir <- c("local mirror", "local mirror (newer than the library copy)")
  if (nzchar(lib$stamp) && nzchar(loc$stamp) && loc$stamp == lib$stamp) {
    want <- loccsv; frm <- "local mirror"; stamp <- loc$stamp; day <- loc$day
  } else if (nzchar(lib$stamp) && nzchar(loc$stamp) && loc$replaces == lib$stamp) {
    # This user's scan replaced the library's copy and could not write beside
    # it (a read-only share): its own copy is the newer one.
    want <- loccsv; frm <- lmir[2L]; stamp <- loc$stamp; day <- loc$day
  } else if (nzchar(lib$stamp)) {
    want <- libcsv; frm <- "library"; stamp <- lib$stamp; day <- lib$day
  } else if (nzchar(loc$stamp)) {
    # A mirror and no library log: the library may be out of reach, or
    # reachable and holding no catalogue -- opposite things to a reader.
    want <- loccsv
    frm <- if (.dls_isdir(root)) "local mirror (library holds no catalogue)"
           else "local mirror (library not reachable)"
    stamp <- loc$stamp; day <- loc$day
  }
  if (!nzchar(want)) return(out)
  if (!.dls_isfile(want) && frm %in% lmir) {
    # This user's copy was chosen and its CSV is gone: the library's.
    want <- libcsv; frm <- "library"; stamp <- lib$stamp; day <- lib$day
  }
  if (!.dls_isfile(want)) return(out)

  rn <- .dls_rn1(root)
  rp <- .dls_readpair(want, rn)
  if (is.null(rp$df) && nzchar(rp$why)) {
    rf <- rp
    rf$csv <- want
    alt <- ""
    if (frm == "library" && nzchar(loc$stamp)) {
      alt <- loccsv; afrm <- "local mirror (library copy refused)"
      ast <- loc$stamp; aday <- loc$day
    } else if (frm %in% lmir && nzchar(lib$stamp)) {
      alt <- libcsv; afrm <- "library (local mirror refused)"
      ast <- lib$stamp; aday <- lib$day
    }
    if (nzchar(alt) && .dls_isfile(alt)) {
      want <- alt; frm <- afrm; stamp <- ast; day <- aday
      rp <- .dls_readpair(want, rn)
      if (is.null(rp$df) && nzchar(rp$why)) {
        rf <- rp
        rf$csv <- want
      }
    }
    if (is.null(rp$df)) {
      out$refused_csv <- rf$csv
      out$refused_yml <- rf$yml
      out$refused_why <- rf$why
      return(out)
    }
  }
  if (is.null(rp$df)) return(out)
  df <- rp$df

  # THE CATALOGUE IS A KNOWN RECTANGLE: its own columns and nothing else.
  if (!all(.DLS_CAT_COLS %in% names(df))) return(out)
  df <- df[, names(df)[names(df) %in% .DLS_CAT_COLS], drop = FALSE]

  # The per-user copy must still prove it describes this library.
  if (startsWith(frm, "local mirror")) {
    mo <- .dls_mirrorok(rn, lk$id, lk$unc, loc$root, loc$root_unc, loc$library_id)
    if (!mo$ok) return(out)
    if (mo$by != "root" && nzchar(loc$root)) {
      frm <- if (frm == "local mirror") sprintf("local mirror (scanned as %s)", loc$root)
             else sprintf("%s (scanned as %s)", frm, loc$root)
    }
  }

  df$path <- paste0(.dls_fwd(.dls_s(root)), "/", df$relpath)
  out$loaded <- TRUE
  out$rows <- df
  out$source <- frm
  out$stamp <- stamp
  out$csv <- want
  out$age_days <- if (is.na(day)) NA_integer_ else as.integer(Sys.Date() - day)
  out
}

# _dtlb_catalog_reroot (_reroot): list(root, by) -- this machine's root for a
# copy made elsewhere, or list("", ""). Never a guess -- in order:
#
#   0. id / unc / given: the root the caller named holds the same library --
#      the same id or, when the copy records no id, the same network address
#      -- or the copy records neither;
#   1. host: made on this computer, and the root it records is still there
#      and still this library;
#   2. id / unc: the configured root holds the same library, as in 0;
#   3. name / libid: an entry of this user's libraries: block names it, or
#      holds a marker with its id;
#   4. address: the network address it records can be reached, and is still
#      this library.
#
# Rules 1, 3 and 4 take a folder only when the copy records no id or the
# folder's marker holds the same one (.dls_sameid, review of #200). The
# configured root of rule 2 is datalib_root()'s: DATALIB_ROOT, option
# datalib.root, then the datalib: key of the configuration.
.dls_reroot <- function(host, lroot, unc, lid, name, given) {
  un <- .dls_rnorm(unc)
  # 0. the root the caller named
  if (nzchar(given)) {
    by <- .dls_rerootat(given, lid, un, named = TRUE)
    if (nzchar(by)) return(list(root = given, by = by))
  }
  # 1. this computer, and its own root, still this library
  if (nzchar(lroot) && .dls_alower(host) == .dls_alower(.dls_hostname()) &&
      .dls_isdir(lroot) && .dls_sameid(lroot, lid)) {
    return(list(root = lroot, by = "host"))
  }
  # 2. the root this session is pointed at
  g <- tryCatch(.dls_fwd(datalib_root()), datalib_error = function(e) "")
  if (nzchar(g)) {
    by <- .dls_rerootat(g, lid, un)
    if (nzchar(by)) return(list(root = g, by = by))
  }
  # 3. this user's libraries: block, by name, then by the id in a marker
  libs <- .dls_cfgcache(.dls_cfgfile())$libs
  if (nzchar(name)) {
    for (lb in libs) {
      # A name is the user's word for a library; an id in the folder that
      # says otherwise outranks it, and a folder with no id cannot confirm
      # one the copy has.
      if (lb[1L] == name && .dls_isdir(lb[2L]) && .dls_sameid(lb[2L], lid))
        return(list(root = lb[2L], by = "name"))
    }
  }
  if (nzchar(lid)) {
    for (lb in libs) {
      if (.dls_isdir(lb[2L]) && .dls_libdir(lb[2L])$id == lid)
        return(list(root = lb[2L], by = "libid"))
    }
  }
  # 4. the network address the copy records, still this library
  if (nzchar(unc) && .dls_isdir(unc) && .dls_sameid(unc, lid))
    return(list(root = unc, by = "address"))
  list(root = "", by = "")
}

# _dtlb_catalog_rerootat (_rerootat): does this root hold the library a copy
# records? "id", "unc" or (named) "given"; "" when the root is not there or
# holds another library.
.dls_rerootat <- function(root, lid, un, named = FALSE) {
  if (!nzchar(root) || !.dls_isdir(root)) return("")
  gk <- .dls_libkey(root)
  gu <- .dls_rnorm(gk$unc)
  if (nzchar(lid)) return(if (gk$id == lid) "id" else "")
  if (nzchar(un) && nzchar(gu)) return(if (gu == un) "unc" else "")
  if (named) "given" else ""
}

# _dtlb_catalog_sameid (_sameid): may a folder that is there be the library a
# copy names? Yes when the copy records no id, or the folder's marker holds
# it; no when the marker holds another id, or none.
.dls_sameid <- function(root, lid) {
  if (!nzchar(lid)) return(TRUE)
  .dls_libdir(root)$id == lid
}

# _dtlb_catalog_spot (_spot): list(checked, misses) -- the first, middle and
# last relpath looked for under root, in the rows' own order. A miss is
# reported, not fatal.
.dls_spot <- function(df, root, isdir = NULL) {
  n <- nrow(df)
  if (n == 0L) return(list(nchk = 0L, misses = character()))
  rs <- .dls_strip_slashes(.dls_fwd(root))
  rows <- unique(c(1L, as.integer(ceiling(n / 2)), n))
  misses <- character()
  for (i in rows) {
    rp <- as.character(df$relpath[i])
    p <- paste0(rs, "/", rp)
    d <- 1L
    if (!is.null(isdir)) {
      v <- df[[isdir]][i]
      d <- if (!is.na(v) && as.integer(v) == 1L) 1L else 0L
    }
    if (!(if (d == 1L) .dls_isdir(p) else .dls_isfile(p))) misses <- c(misses, rp)
  }
  list(nchk = length(rows), misses = misses)
}

.DLS_SK <- c("walk_id", "created", "host", "user", "datalib", "library_id",
             "library_name", "library_root", "library_root_unc")

.dls_sk <- function(sc, keys = .DLS_SK) {
  out <- lapply(keys, function(k) .dls_get(sc, k))
  names(out) <- keys
  out
}

# real(substr(v, 2, .)): "v01" is 1, "" is missing.
.dls_vnum <- function(v) {
  suppressWarnings(as.integer(as.numeric(substring(as.character(v), 2L))))
}

# _dtlb_catalog_read (_read): the saved catalogue as rows, or why not.
#
# Default: the copy .dls_load serves for root. using: a catalogue file,
# checked against its sidecar and re-rooted. Then three rows are looked for
# under the root, and the rows get the columns datalib catalog has always
# had, plus relpath and abspath.
.dls_read <- function(root = "", using = "", country = "") {
  res <- list(found = FALSE, noroot = FALSE, refused_csv = "",
              refused_yml = "", refused_why = "")
  s <- .dls_sk(list())
  src <- csv <- yml <- by <- ""
  age <- NA_integer_
  used <- .dls_s(root)

  if (nzchar(using)) {
    csv <- .dls_fwd(using)
    if (!.dls_isfile(csv)) return(res)
    src <- "file"
    rp <- .dls_readpair(csv, .dls_rnorm(root))
    if (is.null(rp$df)) {
      res$refused_csv <- csv
      res$refused_yml <- rp$yml
      res$refused_why <- if (nzchar(rp$why)) rp$why else "it could not be read as a catalogue"
      return(res)
    }
    df <- rp$df
    if (!all(.DLS_CAT_COLS %in% names(df))) {
      res$refused_csv <- csv
      res$refused_why <- "a column of the catalogue is missing"
      return(res)
    }
    df <- df[, names(df)[names(df) %in% .DLS_CAT_COLS], drop = FALSE]
    yml <- .dls_yml_of(csv)
    if (.dls_isfile(yml)) s <- .dls_sk(.dls_sidecar(yml) %||% list()) else yml <- ""
    rr <- .dls_reroot(s$host, s$library_root, s$library_root_unc, s$library_id,
                      s$library_name, .dls_s(root))
    used <- rr$root
    by <- rr$by
    if (!nzchar(used)) {
      res$noroot <- TRUE
      res$host <- s$host
      res$recorded_root <- s$library_root
      res$root_unc <- s$library_root_unc
      res$csv <- csv
      return(res)
    }
    age <- .dls_days(s$created)
    df$path <- paste0(.dls_fwd(used), "/", df$relpath)
  } else {
    ld <- .dls_load(root)
    src <- ld$source
    csv <- ld$csv
    age <- ld$age_days
    if (!ld$loaded) {
      res$refused_csv <- ld$refused_csv
      res$refused_yml <- ld$refused_yml
      res$refused_why <- ld$refused_why
      return(res)
    }
    df <- ld$rows
    by <- if (startsWith(src, "library")) "library" else "mirror"
    yml <- .dls_yml_of(csv)
    if (.dls_isfile(yml)) s <- .dls_sk(.dls_sidecar(yml) %||% list()) else yml <- ""
  }

  # ---- three rows, looked for under this machine's root
  reach <- .dls_isdir(used)
  sp <- if (reach) .dls_spot(df, used) else list(nchk = 0L, misses = character())

  # ---- the columns datalib catalog has always had, then the rest
  cu <- .dls_aupper(trimws(.dls_s(country)))
  if (nzchar(cu)) df <- df[df$country == cu, , drop = FALSE]
  rel <- as.character(df$relpath)
  pos <- regexpr("/", rel, fixed = TRUE)
  after <- ifelse(pos > 0L, substring(rel, pos + 1L), rel)
  apos <- regexpr("/", after, fixed = TRUE)
  out <- data.frame(
    country = df$country,
    year = df$year,
    survey = df$survey,
    kind = df$kind,
    master_version = .dls_vnum(df$version),
    adaptation_version = .dls_vnum(df$aversion),
    collection = df$adaptation,
    survey_folder = as.character(ifelse(apos > 0L, .dls_aupper(substr(after, 1L, apos - 1L)), "")),
    vintage_folder = .dls_aupper(as.character(ifelse(apos > 0L, substring(after, apos + 1L), after))),
    relpath = df$relpath,
    abspath = df$path,
    has_yaml = df$has_yaml,
    producer = df$producer,
    license = df$license,
    modules = df$modules,
    stringsAsFactors = FALSE)
  o <- order(out$country, out$year, out$survey, out$kind, out$collection,
             out$master_version, out$adaptation_version,
             method = "radix", na.last = TRUE)
  out <- out[o, , drop = FALSE]
  rownames(out) <- NULL
  res$found <- TRUE
  c(res,
    list(rows = out, n = nrow(out), age_days = age,
         reachable = reach, nchk = sp$nchk, nmiss = length(sp$misses),
         misses = sp$misses, source = src, by = by, csv = csv, yml = yml,
         root = used, walk_id = s$walk_id, created = s$created, host = s$host,
         user = s$user, library_id = s$library_id,
         library_name = s$library_name, recorded_root = s$library_root,
         root_unc = s$library_root_unc))
}

# ----------------------------------------------------------- the index

.DLS_IDX_COLS <- c("walk_id", "relpath", "parent", "name", "ext", "depth",
                   "is_dir", "bytes", "looks_grammar")
.DLS_IDX_SK <- c(.DLS_SK, "walk_path", "walk_complete", "walk_stopped_by",
                 "walk_nodes", "walk_maxnodes", "walk_maxdepth", "walk_pattern")

# _dtlb_catalog_readidx (_readidx): list(df or NULL, yml, why). The
# catalogue's pairing rule; every index is 2.2.0 or later, so no sidecar is a
# refusal. The numbers come back as a walk gives them.
.dls_readidx <- function(csv) {
  yml <- .dls_yml_of(csv)
  refuse <- function(why) list(df = NULL, yml = yml, why = why)
  if (!.dls_isfile(csv)) return(refuse("the CSV is not there"))
  if (!.dls_isfile(yml)) return(refuse("it has no sidecar beside it"))
  sc <- .dls_sidecar(yml)
  if (is.null(sc)) return(refuse("the sidecar could not be read"))
  if (.dls_get(sc, "format") != "1")
    return(refuse(sprintf("the sidecar is format %s, and this reader knows format 1",
                          .dls_get(sc, "format"))))
  if (.dls_get(sc, "kind") != "index")
    return(refuse(sprintf("the sidecar describes a %s, not an index", .dls_get(sc, "kind"))))
  sw <- .dls_get(sc, "walk_id")
  sr <- .dls_real(.dls_get(sc, "file_rows"))
  sb <- .dls_real(.dls_get(sc, "file_bytes"))
  size <- file.size(csv)
  if (is.na(size)) return(refuse("the CSV could not be read"))
  if (is.na(sb) || size != sb)
    return(refuse(sprintf("the CSV is %.0f bytes, the sidecar says %s", size, .dls_numtext(sb))))
  if (.dls_shamismatch(csv, sc)) return(refuse(.DLS_SHA_WHY))
  df <- tryCatch(.dls_read_csv(csv), error = function(e) NULL)
  if (is.null(df)) return(refuse("the CSV could not be read"))
  if (!all(.DLS_IDX_COLS %in% names(df))) return(refuse("a column of the index is missing"))
  if (is.na(sr) || nrow(df) != sr)
    return(refuse(sprintf("the CSV has %d rows, the sidecar says %s", nrow(df), .dls_numtext(sr))))
  nb <- sum(df$walk_id != sw)
  if (nb > 0L) return(refuse(sprintf("%d rows carry another walk_id than the sidecar's %s", nb, sw)))
  df <- df[, .DLS_IDX_COLS, drop = FALSE]
  for (cn in c("depth", "is_dir", "looks_grammar", "bytes")) {
    t <- trimws(df[[cn]])
    num <- suppressWarnings(as.numeric(ifelse(t == "", NA, t)))
    bad <- any(is.na(num) & t != "") ||
      (cn != "bytes" && any(num != round(num), na.rm = TRUE))
    if (bad) return(refuse("a column of the index that holds numbers does not"))
    df[[cn]] <- if (cn == "bytes") num else as.integer(num)
  }
  list(df = df, yml = yml, why = "")
}

# _dtlb_catalog_indexread (_indexread): the saved index of a tree, or why not.
#
# Every copy -- index.csv, or index__<slug>.csv for a path, each also as
# .partial -- beside the library and in this user's folder; the newest
# complete one is served, a partial only when no complete one reads, and this
# user's copy must still describe this tree. A copy its sidecar refuses is
# passed over for the next and listed in refused (complete_refused counts the
# complete walks among them); a copy of this user's that describes another
# folder is listed in dropped. using reads one named file and re-roots it.
.dls_indexread <- function(root = "", path = "", using = "") {
  res <- list(found = FALSE, noroot = FALSE, nrefused = 0L, refused = list(),
              complete_refused = 0L, ndropped = 0L, dropped = list())
  # (csv, where, probe): a probe is a copy looked for under another key
  cands <- list()
  libid <- libunc <- ""
  if (nzchar(using)) {
    u <- .dls_fwd(using)
    if (!.dls_isfile(u)) return(res)
    cands[[1L]] <- list(csv = u, w = "file", probe = FALSE)
  } else {
    dd <- .dls_indexdirs(root)
    libid <- dd$id
    libunc <- dd$unc
    base <- if (nzchar(path)) paste0("index__", .dls_indexslug(path)) else "index"
    for (f in c(base, paste0(base, ".partial"))) {
      cands[[length(cands) + 1L]] <- list(csv = sprintf("%s/%s.csv", dd$idxloc, f), w = "loc", probe = FALSE)
      cands[[length(cands) + 1L]] <- list(csv = sprintf("%s/%s.csv", dd$idxlib, f), w = "lib", probe = FALSE)
    }
    # This user's copy under another key: a library out of reach has no
    # readable id, so its copy is looked for in the other folders.
    if (!any(vapply(c(base, paste0(base, ".partial")), function(f)
      .dls_isfile(sprintf("%s/%s.yml", dd$idxloc, f)), logical(1)))) {
      subs <- tryCatch(list.dirs(paste0(dd$locdir, "/index"), full.names = FALSE,
                                 recursive = FALSE), error = function(e) character())
      subs <- subs[order(.dls_alower(subs), method = "radix")]
      for (sd in subs) {
        for (f in c(base, paste0(base, ".partial"))) {
          cf <- sprintf("%s/index/%s/%s.csv", dd$locdir, sd, f)
          if (cf != sprintf("%s/%s.csv", dd$idxloc, f) && .dls_isfile(cf)) {
            # a probe: most of these are other libraries'
            cands[[length(cands) + 1L]] <- list(csv = cf, w = "loc", probe = TRUE)
          }
        }
      }
    }
  }

  # ---- newest complete first; on a tie, this user's copy
  keyed <- list()
  for (cd in cands) {
    if (!.dls_isfile(cd$csv)) next
    y <- .dls_yml_of(cd$csv)
    if (.dls_isfile(y)) {
      sc <- .dls_sidecar(y) %||% list()
      cm <- if (.dls_get(sc, "walk_complete") == "true") "1" else "0"
      cd$order <- paste0(cm, .dls_get(sc, "created"), as.integer(cd$w != "lib"))
    } else {
      cd$order <- "0"  # offered, so it is reported refused
    }
    keyed[[length(keyed) + 1L]] <- cd
  }
  if (length(keyed)) {
    k <- vapply(keyed, `[[`, "", "order")
    rk <- match(k, sort(unique(k), method = "radix"))
    keyed <- keyed[order(-rk, seq_along(k))]  # descending, ties in place
  }

  # REFUSED AND PASSED OVER ARE COUNTED, AND NAMED (review of #200). A copy
  # its sidecar refuses is in refused, whether or not another is served, and
  # complete_refused counts those that were complete walks, so a partial
  # served after them is not said to be all there is. A copy of this user's,
  # kept under this library's key, that describes another folder (a copy of
  # the library, say) is in dropped. The probes, copies looked for under
  # other keys, are passed over without a word.
  rn <- .dls_rnorm(root)
  got <- NULL
  s <- .dls_sk(list(), .DLS_IDX_SK)
  refused <- list()
  dropped <- list()
  ncref <- 0L
  for (cd in keyed) {
    ri <- .dls_readidx(cd$csv)
    if (is.null(ri$df)) {
      refused[[length(refused) + 1L]] <- list(csv = cd$csv, yml = ri$yml, why = ri$why)
      if (startsWith(cd$order, "1")) ncref <- ncref + 1L
      next
    }
    s <- .dls_sk(.dls_sidecar(ri$yml) %||% list(), .DLS_IDX_SK)
    if (cd$w == "loc") {
      mo <- .dls_mirrorok(rn, libid, libunc, s$library_root, s$library_root_unc, s$library_id)
      if (!mo$ok) {
        if (!cd$probe) {
          dw <- if (nzchar(mo$copyof))
            sprintf("it was walked under %s, which carries this library's id: one of the two is a copy of the other", mo$copyof)
          else sprintf("it describes another folder, walked under %s", s$library_root)
          dropped[[length(dropped) + 1L]] <- list(csv = cd$csv, why = dw, copyof = mo$copyof)
        }
        next
      }
    }
    got <- list(csv = cd$csv, w = cd$w, df = ri$df)
    break
  }
  res$nrefused <- length(refused)
  res$refused <- refused
  res$complete_refused <- ncref
  res$ndropped <- length(dropped)
  res$dropped <- dropped
  if (is.null(got)) return(res)

  csv <- got$csv
  df <- got$df
  yml <- .dls_yml_of(csv)
  used <- .dls_s(root)
  by <- if (got$w == "lib") "library" else "mirror"
  if (got$w == "file") {
    rr <- .dls_reroot(s$host, s$library_root, s$library_root_unc, s$library_id,
                      s$library_name, .dls_s(root))
    used <- rr$root
    by <- rr$by
    if (!nzchar(used)) {
      res$noroot <- TRUE
      res$host <- s$host
      res$recorded_root <- s$library_root
      res$root_unc <- s$library_root_unc
      res$csv <- csv
      return(res)
    }
  }
  age <- .dls_days(s$created)

  reach <- .dls_isdir(used)
  sp <- if (reach) .dls_spot(df, used, isdir = "is_dir") else list(nchk = 0L, misses = character())

  # ---- has the catalogue been scanned since the walk?
  catst <- ""
  catnew <- FALSE
  if (nzchar(used)) {
    d <- .dls_cachedirs(used, .dls_libkey(used)$key)
    for (f in c(d$libinfo, d$locinfo)) {
      st <- .dls_readstamp(f)$stamp
      if (.dls_after(st, catst)) catst <- st
    }
    catnew <- nzchar(catst) && nzchar(s$created) && .dls_after(catst, s$created)
  }

  us <- .dls_strip_slashes(.dls_fwd(used))
  df <- df[, setdiff(names(df), "walk_id"), drop = FALSE]
  rownames(df) <- NULL
  df$abspath <- paste0(us, "/", df$relpath)
  res$found <- TRUE
  c(res, list(rows = df, n = nrow(df), partial = s$walk_complete != "true",
              age_days = age, reachable = reach, nchk = sp$nchk,
              nmiss = length(sp$misses), misses = sp$misses,
              catalog_newer = catnew, catalog_stamp = catst, source = got$w,
              by = by, csv = csv, yml = yml, root = used, walk_id = s$walk_id,
              created = s$created, host = s$host, user = s$user,
              library_id = s$library_id, library_name = s$library_name,
              recorded_root = s$library_root, root_unc = s$library_root_unc,
              walk_path = s$walk_path, complete = s$walk_complete,
              stopped_by = s$walk_stopped_by, nodes = s$walk_nodes))
}

# -------------------------------------------------------- the two verbs

# The scan to name when there is no saved catalogue. R does not scan yet: the
# Stata command, spelled as the caller gave the root.
.dls_scan_hint <- function(given) {
  if (nzchar(given)) sprintf("datalib catalog, clear refresh root(%s)", given)
  else "datalib catalog, clear refresh"
}

# The walk to name when there is no saved index (in Stata, for now).
# datalib, index takes the root as library(), not root() (review of #200).
.dls_walk_hint <- function(given, rel) {
  w <- "datalib, index"
  if (nzchar(given)) w <- sprintf("%s library(%s)", w, given)
  if (nzchar(rel)) w <- sprintf("%s path(%s)", w, rel)
  paste0(w, " clear")
}

.dls_ago <- function(age, created) {
  ag <- if (is.na(age)) "date not recorded"
        else if (age == 0L) "today"
        else if (age == 1L) "yesterday"
        else sprintf("%d days ago", age)
  made <- substr(.dls_s(created), 1L, 10L)
  if (nzchar(made)) sprintf("%s, %s", made, ag) else ag
}

.dls_provenance <- function(res, kind) {
  keys <- c("walk_id", "created", "host", "user", "library_id", "library_name",
            "recorded_root", "root_unc")
  prov <- c(list(kind = kind), lapply(stats::setNames(keys, keys), function(k) .dls_s(res[[k]])))
  c(prov, list(root_used = res$root, read_from = res$csv, read_at = .dls_now(),
               source = res$source, by = res$by, yml = res$yml,
               age_days = res$age_days, reachable = res$reachable,
               nchk = res$nchk, nmiss = res$nmiss, misses = res$misses))
}

.dls_say <- function(...) message(paste0(...))

#' The library's saved catalogue, one row per survey-vintage
#'
#' R leg of Stata's `datalib catalog` and Python's `datalib.catalog()`. Reads
#' the catalogue saved beside the library, or this user's own copy of it;
#' `using` reads a catalogue file instead and finds this machine's root for
#' it. Nothing is scanned: with no saved copy it stops with
#' `datalib_error_not_found`, naming the Stata command that scans.
#'
#' @param country Keep one country's rows (case does not matter).
#' @param root The library. Default: [datalib_root()]. With `using`, the root
#'   to try first for the file's library.
#' @param refresh Scan the library again. Not available in R yet: an input
#'   error naming the Stata command.
#' @param using A catalogue file (`.csv`, with its `.yml` sidecar beside it).
#' @return A data.frame: country year survey kind master_version
#'   adaptation_version collection survey_folder vintage_folder, then relpath,
#'   abspath (this machine's folder), has_yaml, producer, license, modules.
#'   `attr(df, "datalib")` says where the rows came from.
#'   Errors: `datalib_error_not_found` (no saved catalogue, `using` not there,
#'   or no folder here shown to be the library a file describes; Stata 601),
#'   `datalib_error_integrity` (the saved copy does not match its sidecar;
#'   459), `datalib_error_input` (`refresh`; 198), `datalib_error_root_unset`.
#' @export
datalib_catalog <- function(country = NULL, root = NULL, refresh = FALSE, using = NULL) {
  using <- .dls_s(using)
  if (isTRUE(refresh) && nzchar(using)) {
    err_input("refresh scans the library and using reads a file: choose one.", call = NULL)
  }
  given <- .dls_s(root)
  if (isTRUE(refresh)) {
    err_input(paste0("R cannot scan a library yet; in Stata: ", .dls_scan_hint(given),
                     ". Then datalib_catalog() reads what it saved."), call = NULL)
  }
  root <- if (!nzchar(given) && !nzchar(using)) datalib_root() else given
  rfx <- .dls_scan_hint(given)
  res <- if (nzchar(using)) .dls_read(root = given, using = using, country = .dls_s(country))
         else .dls_read(root = root, country = .dls_s(country))

  if (!res$found) {
    if (res$noroot) {
      u <- if (nzchar(res$root_unc)) res$root_unc else "no network address recorded"
      err_not_found(paste0(
        "This catalogue was made on ", res$host, " from ", res$recorded_root, " (", u,
        "), and no folder on this machine could be shown to be that library. Point at ",
        "the library with root=, or add it to the libraries: block of your configuration."),
        call = NULL, stata_rc = 601L)
    }
    if (nzchar(res$refused_csv)) {
      msg <- if (nzchar(res$refused_yml))
        sprintf("The saved catalogue %s does not match its sidecar %s: %s.",
                res$refused_csv, res$refused_yml, res$refused_why)
      else sprintf("%s could not be read as a catalogue: %s.", res$refused_csv, res$refused_why)
      if (!nzchar(using)) msg <- sprintf("%s Scan the library again (in Stata: %s).", msg, rfx)
      dl_stop("datalib_error_integrity", msg, call = NULL, stata_rc = 459L)
    }
    if (nzchar(using)) {
      err_not_found(paste0("Catalogue file not found: ", using), call = NULL, stata_rc = 601L)
    }
    err_not_found(paste0(
      "No saved catalogue of ", root, ", beside the library or on this machine. Scan it ",
      "(in Stata: ", rfx, "): that reads its folders and saves the catalogue for next time."),
      call = NULL, stata_rc = 601L)
  }

  df <- res$rows
  attr(df, "datalib") <- .dls_provenance(res, "catalog")
  n <- res$n
  used <- res$root
  .dls_say("  ", n, if (n == 1L) " vintage" else " vintages", " from ", used)
  wh <- switch(res$by, library = "the catalogue saved beside the library",
               mirror = "your own saved copy", res$csv)
  .dls_say("  read from ", wh, " (scanned ", .dls_ago(res$age_days, res$created), ")")
  if (grepl("not reachable", res$source, fixed = TRUE)) {
    .dls_say("  The library cannot be reached from here: this is the copy saved when it last could.")
  }
  host <- res$host
  rroot <- res$recorded_root
  if (nzchar(host) && (.dls_alower(host) != .dls_alower(.dls_hostname()) ||
                       .dls_rnorm(rroot) != .dls_rnorm(used))) {
    .dls_say("  scanned on ", host, " from ", rroot, "; read here under ", used)
  }
  if (!res$reachable) {
    .dls_say("  Note: ", used, " cannot be reached from here; abspath shows where its folders would be.")
  }
  for (m in res$misses) .dls_say("  Note: ", m, " is in the catalogue but not under ", used, ".")
  if (length(res$misses)) {
    .dls_say("  If the library has changed, scan it again (in Stata: ", rfx, ").")
  }
  df
}

#' A saved index of a tree: one row per file (and folder, if the walk kept them)
#'
#' R leg of Stata's `datalib, index use` and Python's `datalib.index()`. Reads
#' the newest complete index saved beside the library or in this user's
#' folder -- a partial one only when no complete one reads, and then said to
#' be one; `using` reads an index file and finds this machine's root for it.
#' Walking a tree (`use = FALSE`) is the Stata leg's for now.
#'
#' @param path The subtree the index was walked from, relative to the root.
#' @param root The tree. Default: [datalib_root()].
#' @param use Read the saved index. Required until R can walk a tree.
#' @param using An index file (`.csv`, with its `.yml` sidecar beside it).
#' @return A data.frame: relpath parent name ext depth is_dir bytes
#'   looks_grammar, then abspath (this machine's path). `attr(df, "datalib")`
#'   says where the rows came from, and whether the walk was complete.
#'   Errors: `datalib_error_not_found` (no saved index, `using` not there, or
#'   no folder here shown to be the tree a file describes; Stata 601),
#'   `datalib_error_integrity` (every copy found refused by its sidecar; 459),
#'   `datalib_error_input` (no `use` or `using`, or `using` with `path`; 198).
#' @export
datalib_index <- function(path = NULL, root = NULL, use = FALSE, using = NULL) {
  using <- .dls_s(using)
  rel <- .dls_fwd(.dls_s(path))
  if (nzchar(using) && nzchar(rel)) {
    # using names the file, so there is no subtree to find (review of #200).
    err_input(paste0("using names the saved index to read; path names a subtree whose ",
                     "saved index is looked for. Give one of them."), call = NULL)
  }
  given <- .dls_s(root)
  rel <- sub("/+$", "", sub("^/+", "", rel))
  wfx <- .dls_walk_hint(given, rel)
  if (!isTRUE(use) && !nzchar(using)) {
    err_input(paste0("R cannot walk a tree yet; in Stata: ", wfx, ". Then ",
                     "datalib_index(use = TRUE) reads what it saved."), call = NULL)
  }
  r <- if (nzchar(given)) given else if (nzchar(using)) "" else datalib_root()
  r <- if (nzchar(r)) .dls_rootspell(r) else ""
  start <- if (nzchar(rel)) paste0(r, "/", rel) else r

  res <- if (nzchar(using)) .dls_indexread(root = given, using = using)
         else .dls_indexread(root = r, path = rel)

  if (!res$found) {
    if (res$noroot) {
      u <- if (nzchar(res$root_unc)) res$root_unc else "no network address recorded"
      err_not_found(paste0(
        "This index was walked on ", res$host, " from ", res$recorded_root, " (", u,
        "), and no folder on this machine could be shown to be that tree. Point at it ",
        "with root=, or add the library to the libraries: block of your configuration."),
        call = NULL, stata_rc = 601L)
    }
    if (res$nrefused > 0L) {
      msg <- paste(vapply(res$refused, function(x)
        sprintf("The saved index %s does not match its sidecar %s: %s.", x$csv, x$yml, x$why),
        ""), collapse = " ")
      if (!nzchar(using)) msg <- sprintf("%s Walk the tree again (in Stata: %s).", msg, wfx)
      dl_stop("datalib_error_integrity", msg, call = NULL, stata_rc = 459L)
    }
    if (nzchar(using)) {
      err_not_found(paste0("Index file not found: ", using), call = NULL, stata_rc = 601L)
    }
    dropped <- paste(vapply(res$dropped, function(x)
      sprintf(" Passed over your saved copy %s: %s.", x$csv, x$why), ""), collapse = "")
    err_not_found(paste0(
      "No saved index of ", start, ", beside the library or on this machine.", dropped,
      " Walk it (in Stata: ", wfx, "): that saves the index for next time."),
      call = NULL, stata_rc = 601L)
  }

  df <- res$rows
  prov <- c(.dls_provenance(res, "index"),
            list(walk_path = res$walk_path, complete = res$complete,
                 partial = res$partial, stopped_by = res$stopped_by,
                 nodes = res$nodes, catalog_newer = res$catalog_newer,
                 catalog_stamp = res$catalog_stamp, nrefused = res$nrefused,
                 refused = res$refused, complete_refused = res$complete_refused,
                 ndropped = res$ndropped, dropped = res$dropped))
  attr(df, "datalib") <- prov

  used <- res$root
  n <- res$n
  at <- if (nzchar(res$walk_path) && res$walk_path != ".") paste0(used, "/", res$walk_path) else used
  .dls_say("  ", formatC(n, format = "d", big.mark = ","), if (n == 1L) " row" else " rows",
           ", the saved index of ", at)
  wh <- switch(res$by, library = "the copy saved beside the library",
               mirror = "your own saved copy", res$csv)
  cp <- if (res$partial) "partial" else "complete"
  .dls_say("  read from ", wh, " (walked ", .dls_ago(res$age_days, res$created), ", ", cp, ")")
  host <- res$host
  rroot <- res$recorded_root
  if (nzchar(host) && (.dls_alower(host) != .dls_alower(.dls_hostname()) ||
                       .dls_rnorm(rroot) != .dls_rnorm(used))) {
    .dls_say("  walked on ", host, " from ", rroot, "; read here under ", used)
  }
  # Copies passed over for the one served are named too (review of #200),
  # not only when nothing could be read.
  for (x in res$refused) {
    .dls_say("  Note: passed over ", x$csv, ", which does not match its sidecar ",
             x$yml, ": ", x$why, ".")
  }
  if (res$partial) {
    why <- switch(res$stopped_by, maxnodes = "stopped at its maxnodes() cap",
                  "break" = "stopped with Break", "narrowed by pattern() or maxdepth()")
    .dls_say("  This index is PARTIAL: the walk was ", why,
             ". It is a prefix of the tree, not all of it.")
    # A complete walk refused above is still a complete walk saved.
    if (res$complete_refused > 0L) {
      .dls_say("  A complete walk is saved but could not be read (above); in Stata, ",
               wfx, " walks again.")
    } else {
      .dls_say("  No complete walk is saved; in Stata, ", wfx, " makes one.")
    }
  }
  if (res$catalog_newer) {
    .dls_say("  Note: the library's catalogue was scanned on ", substr(res$catalog_stamp, 1L, 10L),
             ", after this walk; folders added since are not in it. In Stata, ", wfx,
             " walks again.")
  }
  if (!res$reachable) {
    .dls_say("  Note: ", used, " cannot be reached from here; abspath shows where its files would be.")
  }
  for (m in res$misses) .dls_say("  Note: ", m, " is in the index but not under ", used, ".")
  df
}
