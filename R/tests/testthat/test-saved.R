# The saved catalogue and index, read back: datalib_catalog() and
# datalib_index(use = TRUE) (2.4.0, plan phase E3).
#
# The R leg of python/tests/test_saved.py, case by case and in the same order,
# which is itself the Python leg of qa/test_catalog.do TEST 18. R reads and
# does not yet scan or walk, so the saved copies a scan or a walk would write
# are put in place here from the cross-language fixture (qa/fixtures/portable:
# a library, and its catalogue and index as a computer called HOST-A saved
# them under X:/lib). Every library is a copy in a temporary folder, so the
# committed fixture is only ever read, and the home folder, the configuration
# folder and DATALIB_ROOT are all pointed into it.
#
# The names the per-user copies are kept under are pinned to the values the
# Stata leg gives for the same roots and keys (_dtlb_catalog_cachedirs,
# _dtlb_catalog_indexslug), because an R reader must find the copy a Stata or
# Python writer left, and the other way round.

FX <- file.path(datalib_test_repo_root(), "qa", "fixtures", "portable")
FXA <- file.path(FX, "host-a")
FXID <- "5e1f7a2c-0b3d-4c6e-9f81-a2b4c6d8e0f1"
CAT_STAMP <- "2026-12-01T09:00:00"
CAT_WALK <- "20261201T090000_HOST-A"
SCANS_HEADER <- paste0("scanned_at,user,host,os,platform,datalib,format,root,",
                       "n_vintages,seconds,root_unc,walk_id,library_id")
CAT_ORDER <- c(  # the rows in the order datalib catalog sorts them
  "XAA/XAA_2015_XHS/XAA_2015_XHS_v02_M_v01_A_EDU",
  "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M",
  "XAA/XAA_2015_XHS/XAA_2015_XHS_v02_M",
  "XAB/XAB_2018_XLF/XAB_2018_XLF_v01_M")
OTHER_ID <- "33333333-3333-4333-8333-333333333333"

fwd <- function(p) gsub("\\", "/", as.character(p), fixed = TRUE)

# ------------------------------------------------------------------ setup

# A home, a configuration folder and a working folder of the test's own, no
# root configured anywhere, and no `net use` to ask.
saved_env <- function(env = parent.frame()) {
  tmp <- normalizePath(withr::local_tempdir(.local_envir = env), winslash = "/")
  home <- file.path(tmp, "home")
  cfg <- file.path(tmp, "cfg")
  dir.create(home)
  dir.create(cfg)
  withr::local_envvar(c(DATALIB_ROOT = NA, DATALIB_CONFIG = NA, USERPROFILE = home,
                        HOME = home, DATALIB_CONFIG_DIR = cfg, USERNAME = "qa",
                        USER = "qa", DTLB_NETUSE = file.path(tmp, "no-net-use.txt")),
                      .local_envir = env)
  withr::local_options(datalib.root = NULL, .local_envir = env)
  withr::local_dir(tmp, .local_envir = env)
  rm(list = ls(.dls_unc_memo), envir = .dls_unc_memo)
  list(tmp = tmp, home = home, cfg = cfg, cache = paste0(home, "/.datalib/catalog_cache"))
}

copy_tree <- function(src, dst) {
  dir.create(dst, recursive = TRUE)
  ok <- file.copy(list.files(src, full.names = TRUE, all.files = TRUE, no.. = TRUE),
                  dst, recursive = TRUE)
  stopifnot(all(ok))
  dst
}

# A copy of the portable fixture library: four vintages, and a marker carrying
# the id HOST-A's copies record.
saved_lib <- function(e) copy_tree(file.path(FX, "lib"), file.path(e$tmp, "lib"))

read_text <- function(path) rawToChar(readBin(path, "raw", file.size(path)))

write_text <- function(path, text) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  writeBin(charToRaw(enc2utf8(text)), path)
}

append_text <- function(path, text) {
  con <- file(path, "ab")
  on.exit(close(con))
  writeBin(charToRaw(text), con)
}

config <- function(e, text) write_text(file.path(e$cfg, "datalib_config.yml"), text)

# Copy a saved CSV and its sidecar (src/dst without extension), replacing
# top-level fields, or fields of the library: or walk: section (values written
# as given, so quote strings). The CSV is copied as it is, so the pair still
# pairs.
pair <- function(src, dst, top = list(), library = list(), walk = list()) {
  dst <- fwd(dst)
  dir.create(dirname(dst), recursive = TRUE, showWarnings = FALSE)
  stopifnot(file.copy(paste0(src, ".csv"), paste0(dst, ".csv"), overwrite = TRUE))
  txt <- read_text(paste0(src, ".yml"))
  lines <- strsplit(txt, "\n", fixed = TRUE)[[1]]
  if (endsWith(txt, "\n")) lines <- c(lines, "")
  sect <- ""
  for (i in seq_along(lines)) {
    line <- lines[i]
    if (!startsWith(line, " ")) sect <- if (endsWith(line, ":")) substr(line, 1, nchar(line) - 1) else ""
    k <- sub(":.*$", "", trimws(line))
    if (!startsWith(line, " ") && k %in% names(top)) {
      lines[i] <- paste0(k, ": ", top[[k]])
    } else if (sect == "library" && k %in% names(library)) {
      lines[i] <- paste0("  ", k, ": ", library[[k]])
    } else if (sect == "walk" && k %in% names(walk)) {
      lines[i] <- paste0("  ", k, ": ", walk[[k]])
    }
  }
  write_text(paste0(dst, ".yml"), paste(lines, collapse = "\n"))
  dst
}

# A scan log of one row; replaces adds the column a scan since the review of
# #197 writes: the library stamp it replaced.
scans <- function(path, stamp = CAT_STAMP, root = "X:/lib", unc = "", lid = FXID,
                  replaces = NULL) {
  hdr <- SCANS_HEADER
  row <- c(stamp, "qa", "HOST-A", "Windows", "Stata 17", "2.2.0", "2", root, "4",
           "0.4", unc, CAT_WALK, lid)
  if (!is.null(replaces)) {
    hdr <- paste0(hdr, ",replaces")
    row <- c(row, replaces)
  }
  write_text(path, paste0(hdr, "\n", paste(row, collapse = ","), "\n"))
}

# Replace text in a file without changing its length: the bytes and rows its
# sidecar records still match, and only the SHA-256 does not.
edit_same <- function(path, frm, to) {
  stopifnot(nchar(frm, "bytes") == nchar(to, "bytes"))
  txt <- read_text(path)
  stopifnot(grepl(frm, txt, fixed = TRUE))
  writeBin(charToRaw(gsub(frm, to, txt, fixed = TRUE)), path)
}

# A copy of the library whose marker holds another id (lid), or none (lid
# NULL): a folder that is there but is not this library.
other_lib <- function(e, lib, name, lid) {
  dst <- copy_tree(lib, file.path(e$tmp, name))
  m <- file.path(dst, ".datalib", "marker")
  txt <- sub(paste0("id: ", FXID), if (is.null(lid)) "" else paste0("id: ", lid),
             read_text(m), fixed = TRUE)
  writeBin(charToRaw(txt), m)
  dst
}

# The catalogue as a scan leaves it beside the library.
save_lib_catalog <- function(lib, stamp = CAT_STAMP) {
  pair(file.path(FXA, "catalog"), file.path(lib, ".datalib", "catalog"))
  scans(file.path(lib, ".datalib", "scans.csv"), stamp = stamp, root = "X:/lib")
}

# This user's own copy, under the key the library's id gives it.
save_mirror <- function(e, root, stamp = CAT_STAMP, lid = FXID,
                        name = paste0("id_", gsub("-", "_", FXID), "_39")) {
  stem <- paste0(e$cache, "/", name)
  pair(file.path(FXA, "catalog"), stem)
  scans(paste0(stem, ".scans.csv"), stamp = stamp, root = fwd(root), lid = lid)
  stem
}

save_lib_index <- function(lib, ...) {
  pair(file.path(FXA, "index"), file.path(lib, ".datalib", "index", "index"), ...)
}

# The value of expr and every message it printed, as one string.
with_msgs <- function(expr) {
  msgs <- character()
  value <- withCallingHandlers(expr, message = function(m) {
    msgs <<- c(msgs, conditionMessage(m))
    invokeRestart("muffleMessage")
  })
  list(value = value, err = paste(msgs, collapse = ""))
}

# The condition expr stops with: its class, and text in its message.
expect_cond <- function(expr, class, pattern = NULL) {
  e <- tryCatch({
    suppressMessages(expr)
    NULL
  }, error = function(e) e)
  expect_s3_class(e, class)
  if (!is.null(pattern) && !is.null(e)) expect_match(conditionMessage(e), pattern, fixed = TRUE)
  invisible(e)
}

prov <- function(df) attr(df, "datalib")
quiet <- function(expr) suppressMessages(expr)

# ----------------------------------------- names shared with the Stata leg

STATA_ROOTS <- list(  # _dtlb_catalog_cachedirs with ${datalib_catalog_cache} "D:/cc"
  c("C:/Users/qa/Lib", "D:/cc/c__users_qa_lib_15.csv"),
  c("C:\\Users\\qa\\Lib\\", "D:/cc/c__users_qa_lib__16.csv"),
  c("//host-a.invalid/share/lib", "D:/cc/__host_a_invalid_share_lib_26.csv"),
  c("C:/dados/a\u00e7\u00e3o/biblioteca", "D:/cc/c__dados_a__o_biblioteca_26.csv"),
  c("D:/a/very/long/path/that/goes/on/and/on/beyond/sixty/characters/for/sure/lib",
    "D:/cc/ath_that_goes_on_and_on_beyond_sixty_characters_for_sure_lib_76.csv"),
  # A POSIX root is absolute (review of #206): no working directory in front.
  c("/srv/lib", "D:/cc/_srv_lib_8.csv"))
STATA_KEYS <- list(  # the same name whichever spelling of the root it is asked for
  c(paste0("id:", FXID), "D:/cc/id_5e1f7a2c_0b3d_4c6e_9f81_a2b4c6d8e0f1_39.csv"),
  c("unc://host-a.invalid/share/lib", "D:/cc/unc___host_a_invalid_share_lib_30.csv"))
STATA_SLUG <- list(  # _dtlb_catalog_indexslug
  c("XAA/XAA_2015_XHS", "xaa_xaa_2015_xhs_d7fbfc13"),
  c("Spain\\1975 Vital Statistics", "spain_1975_vital_statistics_e5d02831"),
  c("Brasil/S\u00e3o Paulo/Munic\u00edpio", "brasil_s_o_paulo_munic_pio_caf189c3"),
  c("a/very/long/path/that/goes/on/and/on/beyond/sixty/characters/for/sure/x",
    "a_very_long_path_that_goes_on_and_on_beyond_sixty_characters_111c14bc"),
  c(".", "__48fc91ed"))

test_that("the per-user copies are named as the Stata leg names them", {
  e <- saved_env()
  config(e, 'qa:\n  catalog_cache: "D:/cc"\n')
  for (r in STATA_ROOTS) {
    expect_identical(.dls_cachedirs(r[1])$loccsv, r[2], info = r[1])
    for (k in STATA_KEYS) expect_identical(.dls_cachedirs(r[1], k[1])$loccsv, k[2], info = r[1])
  }
})

test_that("a POSIX root is absolute", {
  e <- saved_env()
  d <- .dls_cachedirs("/srv/lib")
  expect_identical(d$root, "/srv/lib")
  expect_identical(d$libcsv, "/srv/lib/.datalib/catalog.csv")
  expect_identical(d$libinfo, "/srv/lib/.datalib/scans.csv")
  # a relative root is still given the working directory
  expect_identical(.dls_cachedirs("lib")$root, paste0(fwd(getwd()), "/lib"))
})

test_that("a folder whose last word is datalib is a library", {
  # Stata takes the last word of the path, so a space splits too.
  e <- saved_env()
  dir.create(file.path(e$tmp, "My datalib"))
  dir.create(file.path(e$tmp, "notalib"))
  expect_true(.dls_islib(file.path(e$tmp, "My datalib")))
  expect_false(.dls_islib(file.path(e$tmp, "notalib")))
})

test_that("index slugs are the Stata leg's", {
  for (s in STATA_SLUG) expect_identical(.dls_indexslug(s[1]), s[2], info = s[1])
})

test_that("hash1 is Stata's", {
  expect_identical(.dls_hex(.dls_hash1("xaa")), "a194fc74")
  expect_identical(.dls_hex(.dls_hash1("a")), "ca2e9443")
  expect_identical(.dls_hex(.dls_hash1("a\u00e7\u00e3o/brasil")), "285bf204")
})

test_that("catalog_cache is a key of the user's block only", {
  e <- saved_env()
  config(e, paste0('qa:\n  libraries:\n    catalog_cache: "E:/not/this"\n',
                   "    portable: 'F:/lib'  # a comment\n",
                   'other:\n  catalog_cache: "G:/nor/this"\n'))
  cc <- .dls_cfgcache(.dls_cfgfile())
  expect_identical(cc$cache, "")
  expect_identical(cc$libs, list(c("catalog_cache", "E:/not/this"), c("portable", "F:/lib")))
  expect_identical(.dls_cachehome()$dir, e$cache)
  config(e, 'qa:\n  catalog_cache: "~/cc/"\n')
  expect_identical(.dls_cachehome()$dir, paste0(e$home, "/cc"))
})

test_that("the sidecar reader undoes the writer's quoting", {
  e <- saved_env()
  write_text(file.path(e$tmp, "s.yml"), paste0('format: 1\nkind: "index"\nlibrary:\n',
                                              '  root: "C:\\\\a \\"b\\""\nwalk:\n  complete: true\n'))
  sc <- .dls_sidecar(file.path(e$tmp, "s.yml"))
  expect_identical(sc$kind, "index")
  expect_identical(sc$library_root, 'C:\\a "b"')
  expect_identical(sc$walk_complete, "true")
})

# ------------------------------------------------------------ the catalogue

test_that("with no saved catalogue the scan is named and none is run", {
  e <- saved_env()
  lib <- saved_lib(e)
  err <- expect_cond(datalib_catalog(root = lib), "datalib_error_not_found", "No saved catalogue of")
  expect_match(conditionMessage(err), "datalib catalog, clear refresh root(", fixed = TRUE)
  expect_identical(err$stata_rc, 601L)
  expect_false(file.exists(file.path(lib, ".datalib", "catalog.csv")))
  expect_false(file.exists(file.path(lib, ".datalib", "scans.csv")))
})

test_that("C: the copy beside the library is read back", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_catalog(lib)
  r <- with_msgs(datalib_catalog(root = lib))
  df <- r$value
  expect_identical(names(df), c(
    "country", "year", "survey", "kind", "master_version", "adaptation_version",
    "collection", "survey_folder", "vintage_folder", "relpath", "abspath", "has_yaml",
    "producer", "license", "modules"))
  expect_identical(df$relpath, CAT_ORDER)
  expect_identical(df$abspath, paste0(fwd(lib), "/", CAT_ORDER))
  ad <- df[df$kind == "adaptation", ]
  expect_identical(nrow(ad), 1L)
  expect_identical(ad$collection, "EDU")
  expect_identical(ad$adaptation_version, 1L)
  expect_true(all(is.na(df$adaptation_version[df$kind == "master"])))
  expect_identical(df$master_version, c(2L, 1L, 2L, 1L))
  expect_true(is.integer(df$year))
  expect_identical(df$vintage_folder, toupper(basename(df$relpath)))
  expect_identical(df$survey_folder, c(rep("XAA_2015_XHS", 3), "XAB_2018_XLF"))
  p <- prov(df)
  expect_identical(p$kind, "catalog")
  expect_identical(p$by, "library")
  expect_identical(p$walk_id, CAT_WALK)
  expect_identical(p$host, "HOST-A")
  expect_identical(p$recorded_root, "X:/lib")
  expect_identical(p$library_id, FXID)
  expect_identical(p$nchk, 3L)
  expect_identical(p$nmiss, 0L)
  expect_true(p$reachable)
  expect_true(endsWith(p$read_from, "/.datalib/catalog.csv"))
  expect_match(r$err, "4 vintages from", fixed = TRUE)
  expect_match(r$err, "read from the catalogue saved beside the library", fixed = TRUE)
  expect_match(r$err, "scanned on HOST-A from X:/lib; read here under", fixed = TRUE)
})

test_that("C: country filters the rows", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_catalog(lib)
  expect_identical(quiet(datalib_catalog("xab", root = lib))$country, "XAB")
  expect_identical(nrow(quiet(datalib_catalog(country = "XAA", root = lib))), 3L)
})

test_that("C: the root comes from the configuration", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_catalog(lib)
  withr::local_envvar(DATALIB_ROOT = lib)
  expect_identical(nrow(quiet(datalib_catalog())), 4L)
})

test_that("D: a copy from HOST-A is re-rooted by the library's id", {
  e <- saved_env()
  lib <- saved_lib(e)
  r <- with_msgs(datalib_catalog(using = file.path(FXA, "catalog.csv"), root = lib))
  p <- prov(r$value)
  expect_identical(p$by, "id")
  expect_identical(p$host, "HOST-A")
  expect_identical(p$recorded_root, "X:/lib")
  expect_identical(p$library_name, "portable")
  expect_identical(c(p$nchk, p$nmiss), c(3L, 0L))
  expect_identical(r$value$relpath, CAT_ORDER)
  expect_identical(r$value$abspath, paste0(fwd(lib), "/", CAT_ORDER))
  expect_match(r$err, "scanned on HOST-A from X:/lib; read here under", fixed = TRUE)
})

test_that("E, rule 1: a copy made here is read under its own root", {
  e <- saved_env()
  lib <- saved_lib(e)
  c1 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_host"),
             top = list(host = sprintf('"%s"', .dls_hostname())),
             library = list(root = sprintf('"%s"', fwd(lib))))
  p <- prov(quiet(datalib_catalog(using = paste0(c1, ".csv"))))
  expect_identical(p$by, "host")
  expect_identical(fwd(p$root_used), fwd(lib))
})

test_that("E: a named root comes before this computer's own", {
  # Rule 0 (review of #200): root is tried first, so a copy made here is read
  # under the root the caller named when that holds the library.
  e <- saved_env()
  lib <- saved_lib(e)
  cp <- copy_tree(lib, file.path(e$tmp, "lib_copy"))
  c1 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_host"),
             top = list(host = sprintf('"%s"', .dls_hostname())),
             library = list(root = sprintf('"%s"', fwd(lib))))
  p <- prov(quiet(datalib_catalog(using = paste0(c1, ".csv"), root = cp)))
  expect_identical(p$by, "id")
  expect_identical(fwd(p$root_used), fwd(cp))
})

test_that("E, rule 1: a root that now holds another library is passed over", {
  e <- saved_env()
  lib <- saved_lib(e)
  other <- other_lib(e, lib, "lib_other", OTHER_ID)
  c1 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_host2"),
             top = list(host = sprintf('"%s"', .dls_hostname())),
             library = list(root = sprintf('"%s"', fwd(other)), root_unc = '""', name = '""'))
  expect_cond(datalib_catalog(using = paste0(c1, ".csv")), "datalib_error_not_found",
              "no folder on this machine")
})

test_that("E: a named root that is another library falls to the configured one", {
  e <- saved_env()
  lib <- saved_lib(e)
  other <- other_lib(e, lib, "lib_other", OTHER_ID)
  withr::local_envvar(DATALIB_ROOT = lib)
  p <- prov(quiet(datalib_catalog(using = file.path(FXA, "catalog.csv"), root = other)))
  expect_identical(p$by, "id")
  expect_identical(fwd(p$root_used), fwd(lib))
})

test_that("F, rule 2: a named root for a copy that names no library", {
  e <- saved_env()
  lib <- saved_lib(e)
  c1 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_anon"),
             library = list(id = '""', root_unc = '""', name = '""'))
  expect_identical(prov(quiet(datalib_catalog(using = paste0(c1, ".csv"), root = lib)))$by, "given")
  # ...but not for one that names another library: the id outranks the caller
  c2 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_other"),
             library = list(id = '"00000000-0000-4000-8000-000000000000"', name = '""'))
  expect_cond(datalib_catalog(using = paste0(c2, ".csv"), root = lib),
              "datalib_error_not_found", "no folder on this machine")
})

test_that("G, rule 3: the libraries: block by name, then by id", {
  e <- saved_env()
  lib <- saved_lib(e)
  config(e, sprintf('qa:\n  libraries:\n    portable: "%s"\n', fwd(lib)))
  p <- prov(quiet(datalib_catalog(using = file.path(FXA, "catalog.csv"))))
  expect_identical(p$by, "name")
  expect_identical(fwd(p$root_used), fwd(lib))
  config(e, sprintf('qa:\n  libraries:\n    elsewhere: "%s"\n', fwd(lib)))
  expect_identical(prov(quiet(datalib_catalog(using = file.path(FXA, "catalog.csv"))))$by, "libid")
})

test_that("G, rule 3: a name for a folder that is not the library", {
  # The copy records an id: a named folder whose marker holds another id, or
  # none, cannot be the library (review of #200).
  e <- saved_env()
  lib <- saved_lib(e)
  other <- other_lib(e, lib, "lib_other", OTHER_ID)
  config(e, sprintf('qa:\n  libraries:\n    portable: "%s"\n', fwd(other)))
  expect_cond(datalib_catalog(using = file.path(FXA, "catalog.csv")),
              "datalib_error_not_found", "no folder on this machine")
  noid <- other_lib(e, lib, "lib_noid", NULL)
  config(e, sprintf('qa:\n  libraries:\n    portable: "%s"\n', fwd(noid)))
  expect_cond(datalib_catalog(using = file.path(FXA, "catalog.csv")),
              "datalib_error_not_found", "no folder on this machine")
})

test_that("H, rule 4: a recorded address that can be reached", {
  e <- saved_env()
  lib <- saved_lib(e)
  c1 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_addr"),
             library = list(id = '""', name = '""', root_unc = sprintf('"%s"', fwd(lib))))
  expect_identical(prov(quiet(datalib_catalog(using = paste0(c1, ".csv"))))$by, "address")
  # with the id kept, the address is still this library
  c2 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_addr2"),
             library = list(name = '""', root_unc = sprintf('"%s"', fwd(lib))))
  expect_identical(prov(quiet(datalib_catalog(using = paste0(c2, ".csv"))))$by, "address")
})

test_that("H, rule 4: an address that now holds another library", {
  e <- saved_env()
  lib <- saved_lib(e)
  other <- other_lib(e, lib, "lib_other", OTHER_ID)
  c1 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_addr3"),
             library = list(name = '""', root_unc = sprintf('"%s"', fwd(other))))
  expect_cond(datalib_catalog(using = paste0(c1, ".csv")), "datalib_error_not_found",
              "no folder on this machine")
})

test_that("I, rule 5: nothing places it, and the stop names what was recorded", {
  e <- saved_env()
  lib <- saved_lib(e)
  err <- expect_cond(datalib_catalog(using = file.path(FXA, "catalog.csv")),
                     "datalib_error_not_found")
  for (s in c("HOST-A", "X:/lib", "//host-a.invalid/share/lib",
              "Point at the library with root=")) {
    expect_match(conditionMessage(err), s, fixed = TRUE)
  }
  expect_identical(err$stata_rc, 601L)
})

test_that("J: a copy its sidecar does not describe is refused", {
  e <- saved_env()
  lib <- saved_lib(e)
  c1 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_bad"))
  append_text(paste0(c1, ".csv"), paste0(
    "XAC,2020,XHS,v01,master,,,XAC/XAC_2020_XHS/XAC_2020_XHS_v01_M,",
    "0,,,,lib,20261201T090000_HOST-A\n"))
  err <- expect_cond(datalib_catalog(using = paste0(c1, ".csv"), root = lib),
                     "datalib_error_integrity")
  for (s in c("c_bad.csv", "c_bad.yml", "bytes")) expect_match(conditionMessage(err), s, fixed = TRUE)
  expect_identical(err$stata_rc, 459L)
})

test_that("J: an edit that keeps the length is caught by the SHA-256", {
  # Bytes, rows and walk_id all still match; only the hash does not.
  e <- saved_env()
  lib <- saved_lib(e)
  c1 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_sha"))
  edit_same(paste0(c1, ".csv"), "_v01_M", "_v02_M")
  expect_cond(datalib_catalog(using = paste0(c1, ".csv"), root = lib),
              "datalib_error_integrity", "changed after it was saved")
  # a sidecar that records no hash: the edit is not seen, as before
  c2 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_nosha"))
  edit_same(paste0(c2, ".csv"), "_v01_M", "_v02_M")
  y <- paste0(c2, ".yml")
  lines <- strsplit(read_text(y), "\n", fixed = TRUE)[[1]]
  write_text(y, paste(lines[!startsWith(trimws(lines), "sha256:")], collapse = "\n"))
  expect_identical(nrow(quiet(datalib_catalog(using = paste0(c2, ".csv"), root = lib))), 4L)
})

test_that("J: a hash written in upper case still matches", {
  # Stata writes the hash in lower case; a sidecar written by another tool may
  # not, and the compare ignores case, as Stata's does (review of #206).
  e <- saved_env()
  lib <- saved_lib(e)
  c1 <- pair(file.path(FXA, "catalog"), file.path(e$tmp, "c_shaup"))
  y <- paste0(c1, ".yml")
  lines <- strsplit(read_text(y), "\n", fixed = TRUE)[[1]]
  i <- which(startsWith(trimws(lines), "sha256:"))
  up <- sub("SHA256:", "sha256:", toupper(lines[i]), fixed = TRUE)
  expect_false(identical(lines[i], up))
  lines[i] <- up
  write_text(y, paste0(paste(lines, collapse = "\n"), "\n"))
  expect_identical(nrow(quiet(datalib_catalog(using = paste0(c1, ".csv"), root = lib))), 4L)
})

test_that("a year that is not a number keeps the column as text", {
  # A catalogue with no sidecar (2.1.2 and earlier) is read as it is; Stata
  # keeps year as a string when any value is not a number (review of #206).
  e <- saved_env()
  lib <- saved_lib(e)
  c1 <- file.path(e$tmp, "c_year.csv")
  file.copy(file.path(FXA, "catalog.csv"), c1)
  edit_same(c1, "XAB,2018,", "XAB,20x8,")
  df <- quiet(datalib_catalog(using = c1, root = lib))
  expect_true(is.character(df$year))
  expect_identical(sort(df$year, method = "radix"), c("2015", "2015", "2015", "20x8"))
})

test_that("J: a refused copy falls back to the other", {
  e <- saved_env()
  lib <- saved_lib(e)
  mirror <- save_mirror(e, lib)
  # The library's scan is newer, so its copy is chosen; refused, this user's
  # copy is read instead and says why.
  save_lib_catalog(lib, stamp = "2026-12-02T08:00:00")
  append_text(file.path(lib, ".datalib", "catalog.csv"), "x\n")
  p <- prov(quiet(datalib_catalog(root = lib)))
  expect_identical(p$source, "local mirror (library copy refused)")
  expect_identical(p$by, "mirror")
  # One scan, so this user's copy is chosen; refused, the library's is read.
  save_lib_catalog(lib)
  append_text(paste0(mirror, ".csv"), "x\n")
  p <- prov(quiet(datalib_catalog(root = lib)))
  expect_identical(p$source, "library (local mirror refused)")
  expect_identical(p$by, "library")
  # Both refused: nothing is served, and the refusal is named.
  append_text(file.path(lib, ".datalib", "catalog.csv"), "x\n")
  expect_cond(datalib_catalog(root = lib), "datalib_error_integrity",
              "does not match its sidecar")
})

test_that("K: a vintage the library lacks is a warning", {
  e <- saved_env()
  lib <- saved_lib(e)
  unlink(file.path(lib, "XAB"), recursive = TRUE)
  r <- with_msgs(datalib_catalog(using = file.path(FXA, "catalog.csv"), root = lib))
  expect_identical(nrow(r$value), 4L)
  expect_identical(prov(r$value)$misses, "XAB/XAB_2018_XLF/XAB_2018_XLF_v01_M")
  expect_match(r$err, "is in the catalogue but not under", fixed = TRUE)
})

test_that("L: the library out of reach reads this user's copy", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_catalog(lib)
  save_mirror(e, lib)
  stopifnot(file.rename(lib, file.path(e$tmp, "lib_away")))
  r <- with_msgs(datalib_catalog(root = lib))
  p <- prov(r$value)
  expect_identical(nrow(r$value), 4L)
  expect_identical(p$by, "mirror")
  expect_false(p$reachable)
  expect_identical(p$source, "local mirror (library not reachable)")
  expect_match(r$err, "cannot be reached from here", fixed = TRUE)
})

test_that("the mirror and the library on one scan serve the mirror", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_catalog(lib)
  save_mirror(e, lib)
  expect_identical(prov(quiet(datalib_catalog(root = lib)))$source, "local mirror")
})

test_that("a reachable library with no catalogue says so", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_mirror(e, lib)
  expect_identical(prov(quiet(datalib_catalog(root = lib)))$source,
                   "local mirror (library holds no catalogue)")
})

test_that("a mirror proved by id says what it was scanned as", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_mirror(e, lib, name = "moved")  # found by its log, not its name
  scans(paste0(e$cache, "/moved.scans.csv"), root = "D:/gone/lib", lid = FXID)
  # the log no longer names this root: nothing finds it under another name
  expect_cond(datalib_catalog(root = lib), "datalib_error_not_found")
  stem <- save_mirror(e, lib)
  scans(paste0(stem, ".scans.csv"), root = "D:/gone/lib", lid = FXID)
  expect_identical(prov(quiet(datalib_catalog(root = lib)))$source,
                   "local mirror (library holds no catalogue) (scanned as D:/gone/lib)")
})

test_that("a mirror of a copy of the library is refused", {
  # Copying a library copies its id: a log naming the id under another folder
  # that is still a library describes that folder, not this one.
  e <- saved_env()
  lib <- saved_lib(e)
  other <- copy_tree(lib, file.path(e$tmp, "lib_copy"))
  stem <- save_mirror(e, lib)
  scans(paste0(stem, ".scans.csv"), root = fwd(other), lid = FXID)
  expect_cond(datalib_catalog(root = lib), "datalib_error_not_found", "No saved catalogue of")
  # Not because it was never found (review of #206): it is where the loader
  # looks, and its log proves it describes the copy, not this library.
  lk <- .dls_libkey(lib)
  d <- .dls_cachedirs(lib, lk$key)
  expect_identical(d$loccsv, paste0(stem, ".csv"))
  expect_true(file.exists(d$locinfo))
  st <- .dls_readstamp(d$locinfo)
  expect_identical(.dls_mirrorok(.dls_rnorm(lib), lk$id, lk$unc, st$root, st$root_unc,
                                 st$library_id),
                   list(ok = FALSE, by = "", copyof = fwd(other)))
})

test_that("a newer copy of this user's is served over the one it replaced", {
  # A scan that could not write beside the library (a read-only share) records
  # the library stamp it replaced (review of #197).
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_catalog(lib)
  stem <- save_mirror(e, lib, stamp = "2026-12-03T10:00:00")
  scans(paste0(stem, ".scans.csv"), stamp = "2026-12-03T10:00:00", root = fwd(lib),
        replaces = CAT_STAMP)
  p <- prov(quiet(datalib_catalog(root = lib)))
  expect_identical(p$source, "local mirror (newer than the library copy)")
  expect_identical(p$by, "mirror")
  # ...and replacing another scan, it is not: the library's copy is newer
  scans(paste0(stem, ".scans.csv"), stamp = "2026-12-03T10:00:00", root = fwd(lib),
        replaces = "2026-11-30T10:00:00")
  expect_identical(prov(quiet(datalib_catalog(root = lib)))$source, "library")
  # Its CSV gone, the library's copy is read
  scans(paste0(stem, ".scans.csv"), stamp = "2026-12-03T10:00:00", root = fwd(lib),
        replaces = CAT_STAMP)
  file.remove(paste0(stem, ".csv"))
  expect_identical(prov(quiet(datalib_catalog(root = lib)))$source, "library")
})

test_that("a newer copy of this user's, refused, falls back to the library", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_catalog(lib)
  stem <- save_mirror(e, lib, stamp = "2026-12-03T10:00:00")
  scans(paste0(stem, ".scans.csv"), stamp = "2026-12-03T10:00:00", root = fwd(lib),
        replaces = CAT_STAMP)
  append_text(paste0(stem, ".csv"), "x\n")
  expect_identical(prov(quiet(datalib_catalog(root = lib)))$source,
                   "library (local mirror refused)")
})

test_that("an older catalogue with absolute paths is converted", {
  e <- saved_env()
  lib <- saved_lib(e)
  rows <- paste0("country,year,survey,version,kind,adaptation,aversion,path,",
                 "has_yaml,producer,license,modules,library")
  for (r in CAT_ORDER[-1]) {
    p <- strsplit(r, "/", fixed = TRUE)[[1]]
    sv <- p[2]
    rows <- c(rows, sprintf("%s,%s,%s,%s,master,,,%s/%s,0,,,,lib", p[1], substr(sv, 5, 8),
                            substring(sv, 10), substr(p[3], nchar(sv) + 2, nchar(sv) + 4),
                            fwd(lib), r))
  }
  write_text(file.path(lib, ".datalib", "catalog.csv"), paste0(paste(rows, collapse = "\n"), "\n"))
  scans(file.path(lib, ".datalib", "scans.csv"), root = fwd(lib))
  df <- quiet(datalib_catalog(root = lib))
  expect_identical(sort(df$relpath, method = "radix"), sort(CAT_ORDER[-1], method = "radix"))
})

test_that("refresh and using conflict, and refresh points to Stata", {
  e <- saved_env()
  lib <- saved_lib(e)
  err <- expect_cond(datalib_catalog(root = lib, refresh = TRUE, using = file.path(FXA, "catalog.csv")),
                     "datalib_error_input", "choose one")
  expect_identical(err$stata_rc, 198L)
  expect_cond(datalib_catalog(root = lib, refresh = TRUE), "datalib_error_input",
              "datalib catalog, clear refresh")
})

test_that("a missing using file is not found", {
  e <- saved_env()
  lib <- saved_lib(e)
  expect_cond(datalib_catalog(using = file.path(e$tmp, "nope.csv"), root = lib),
              "datalib_error_not_found", "Catalogue file not found")
})

# ---------------------------------------------------------------- the index

test_that("N: with no saved index the walk is named", {
  e <- saved_env()
  lib <- saved_lib(e)
  err <- expect_cond(datalib_index(use = TRUE, root = lib), "datalib_error_not_found",
                     "No saved index of")
  # datalib, index takes the root as library(); root() is r(198) there
  msg <- conditionMessage(err)
  expect_match(msg, "datalib, index library(", fixed = TRUE)
  expect_false(grepl("root(", msg, fixed = TRUE))
  expect_false(grepl("Passed over your saved copy", msg, fixed = TRUE))
  expect_identical(err$stata_rc, 601L)
})

test_that("N: the index beside the library is read back", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_index(lib)
  r <- with_msgs(datalib_index(use = TRUE, root = lib))
  df <- r$value
  want <- utils::read.csv(file.path(FXA, "index.csv"), colClasses = "character")
  expect_identical(names(df), c("relpath", "parent", "name", "ext", "depth", "is_dir",
                                "bytes", "looks_grammar", "abspath"))
  expect_identical(df$relpath, want$relpath)
  expect_identical(df$abspath, paste0(fwd(lib), "/", want$relpath))
  expect_true(is.integer(df$depth))
  expect_true(all(is.na(df$bytes)))
  expect_identical(df$is_dir, rep(0L, 5))
  p <- prov(df)
  expect_identical(p$kind, "index")
  expect_identical(p$by, "library")
  expect_false(p$partial)
  expect_identical(p$complete, "true")
  expect_identical(c(p$nchk, p$nmiss), c(3L, 0L))
  expect_match(r$err, "5 rows, the saved index of", fixed = TRUE)
  expect_match(r$err, "walked on HOST-A from X:/lib; read here under", fixed = TRUE)
})

test_that("N: an index file named by using is re-rooted by the id", {
  e <- saved_env()
  lib <- saved_lib(e)
  df <- quiet(datalib_index(using = file.path(FXA, "index.csv"), root = lib))
  expect_identical(prov(df)$by, "id")
  expect_identical(df$abspath[1], paste0(fwd(lib), "/.datalib/marker"))
})

test_that("O: newest complete wins, a refused copy is passed over, a partial comes last", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_index(lib)
  idxloc <- .dls_indexdirs(lib)$idxloc
  pair(file.path(FXA, "index"), paste0(idxloc, "/index.partial"),
       top = list(created = '"2026-12-05T10:00:00"'),
       walk = list(complete = "false", stopped_by = '"maxnodes"'))
  p <- prov(quiet(datalib_index(use = TRUE, root = lib)))
  expect_false(p$partial)
  expect_identical(p$by, "library")
  # the complete copy damaged: passed over, and the partial is served
  append_text(file.path(lib, ".datalib", "index", "index.csv"), "x\n")
  r <- with_msgs(datalib_index(use = TRUE, root = lib))
  p <- prov(r$value)
  expect_true(p$partial)
  expect_identical(p$nrefused, 1L)
  expect_identical(p$by, "mirror")
  expect_identical(p$complete_refused, 1L)
  expect_match(r$err, "This index is PARTIAL", fixed = TRUE)
  expect_match(r$err, "maxnodes() cap", fixed = TRUE)
  # the copy passed over is named, and is said to be a complete walk saved
  expect_match(r$err, "Note: passed over", fixed = TRUE)
  expect_match(r$err, "index.csv, which does not match", fixed = TRUE)
  expect_match(r$err, "A complete walk is saved but could not be read", fixed = TRUE)
  expect_false(grepl("No complete walk is saved", r$err, fixed = TRUE))
})

test_that("O: a partial with no complete walk says none is saved", {
  e <- saved_env()
  lib <- saved_lib(e)
  idxloc <- .dls_indexdirs(lib)$idxloc
  pair(file.path(FXA, "index"), paste0(idxloc, "/index.partial"),
       walk = list(complete = "false", stopped_by = '"maxnodes"'))
  r <- with_msgs(datalib_index(use = TRUE, root = lib))
  p <- prov(r$value)
  expect_true(p$partial)
  expect_identical(c(p$nrefused, p$complete_refused), c(0L, 0L))
  expect_match(r$err, "No complete walk is saved; in Stata, datalib, index library(", fixed = TRUE)
  expect_false(grepl("Note: passed over", r$err, fixed = TRUE))
})

test_that("O: an edited partial is refused and not counted complete", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_index(lib)
  edit_same(file.path(lib, ".datalib", "index", "index.csv"), "XAB_2018", "XAB_2019")
  idxloc <- .dls_indexdirs(lib)$idxloc
  pp <- pair(file.path(FXA, "index"), paste0(idxloc, "/index.partial"),
             walk = list(complete = "false", stopped_by = '"maxnodes"'))
  r <- with_msgs(datalib_index(use = TRUE, root = lib))
  p <- prov(r$value)
  expect_identical(c(p$nrefused, p$complete_refused), c(1L, 1L))
  expect_match(p$refused[[1]]$why, "SHA-256", fixed = TRUE)
  expect_match(r$err, "A complete walk is saved but could not be read", fixed = TRUE)
  # the partial edited too: both refused, nothing served
  edit_same(paste0(pp, ".csv"), "XAB_2018", "XAB_2019")
  expect_cond(datalib_index(use = TRUE, root = lib), "datalib_error_integrity", "SHA-256")
})

test_that("Q: an index edited after it was saved is refused", {
  e <- saved_env()
  lib <- saved_lib(e)
  i <- pair(file.path(FXA, "index"), file.path(e$tmp, "i_sha"))
  edit_same(paste0(i, ".csv"), "XAB_2018", "XAB_2019")
  err <- expect_cond(datalib_index(using = paste0(i, ".csv"), root = lib),
                     "datalib_error_integrity", "SHA-256")
  expect_identical(err$stata_rc, 459L)
})

test_that("R: this user's copy walked under a copy of the library is named", {
  # Copying a library copies its id, so the copy shares its key here: an index
  # walked under the other folder is passed over, and said to be.
  e <- saved_env()
  lib <- saved_lib(e)
  cp <- copy_tree(lib, file.path(e$tmp, "lib_copy"))
  idxloc <- .dls_indexdirs(cp)$idxloc
  expect_identical(idxloc, .dls_indexdirs(lib)$idxloc)
  pair(file.path(FXA, "index"), paste0(idxloc, "/index"),
       library = list(root = sprintf('"%s"', fwd(lib)), root_unc = '""'))
  res <- .dls_indexread(root = fwd(cp))
  expect_false(res$found)
  expect_identical(c(res$ndropped, res$nrefused), c(1L, 0L))
  expect_identical(res$dropped[[1]]$copyof, fwd(lib))
  expect_match(res$dropped[[1]]$why, "a copy of the other", fixed = TRUE)
  err <- expect_cond(datalib_index(use = TRUE, root = cp), "datalib_error_not_found")
  for (s in c("No saved index of", "Passed over your saved copy",
              "one of the two is a copy of the other")) {
    expect_match(conditionMessage(err), s, fixed = TRUE)
  }
  # under its own root it is served
  expect_identical(prov(quiet(datalib_index(use = TRUE, root = lib)))$by, "mirror")
})

test_that("R: another library's copy is passed over without a word", {
  # This library has no copy under its own key, so the other keys are probed:
  # nearly all of them hold other libraries' copies.
  e <- saved_env()
  lib <- saved_lib(e)
  locdir <- .dls_indexdirs(lib)$locdir
  pair(file.path(FXA, "index"), paste0(locdir, "/index/id_someone_else/index"),
       library = list(id = '"44444444-4444-4444-8444-444444444444"',
                      root = '"D:/elsewhere"', root_unc = '""'))
  res <- .dls_indexread(root = fwd(lib))
  expect_false(res$found)
  expect_identical(res$ndropped, 0L)
  err <- expect_cond(datalib_index(use = TRUE, root = lib), "datalib_error_not_found")
  expect_false(grepl("Passed over", conditionMessage(err), fixed = TRUE))
})

test_that("using and path together are refused", {
  e <- saved_env()
  lib <- saved_lib(e)
  expect_cond(datalib_index("XAA", using = file.path(FXA, "index.csv"), root = lib),
              "datalib_error_input", "Give one of them")
})

test_that("O: every copy refused is named", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_index(lib)
  append_text(file.path(lib, ".datalib", "index", "index.csv"), "x\n")
  expect_cond(datalib_index(use = TRUE, root = lib), "datalib_error_integrity",
              "index.csv does not match its sidecar")
})

test_that("P: a catalogue scanned after the walk is said", {
  e <- saved_env()
  lib <- saved_lib(e)
  save_lib_index(lib)
  save_lib_catalog(lib, stamp = "2026-12-02T08:00:00")
  r <- with_msgs(datalib_index(use = TRUE, root = lib))
  expect_true(prov(r$value)$catalog_newer)
  expect_match(r$err, "after this walk", fixed = TRUE)
})

test_that("a subtree index is found by its slug", {
  e <- saved_env()
  lib <- saved_lib(e)
  pair(file.path(FXA, "index"),
       file.path(lib, ".datalib", "index", paste0("index__", .dls_indexslug("XAA"))))
  expect_identical(nrow(quiet(datalib_index("XAA", use = TRUE, root = lib))), 5L)
  expect_cond(datalib_index("XAB", use = TRUE, root = lib), "datalib_error_not_found",
              "path(XAB)")
})

test_that("a walk points to Stata for now", {
  e <- saved_env()
  lib <- saved_lib(e)
  err <- expect_cond(datalib_index(root = lib), "datalib_error_input",
                     "datalib, index library(")
  expect_identical(err$stata_rc, 198L)
})
