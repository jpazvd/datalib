# datalib_clone: local copies of library files, each checked against the
# manifest. The same cases, under the same ids, as python/tests/test_clone.py
# and qa/test_clone.do (CLN-*); CLN-12, the r() results, is Stata's alone.
# Never touches a real library: every case builds a source library, a manifest
# and a destination in a temporary directory.

CLN_LIB <- "datalib-tst"
CLN_V <- "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
# a real survey acronym carries a hyphen (WLD_2017_PISA-D, EAP_2019_SEA-PLM)
CLN_W <- "WLD/WLD_2017_PISA-D/WLD_2017_PISA-D_v01_M"
CLN_FILES <- list(
  "Data/Original/a.zip" = "alpha payload\n",
  "Data/Original/b.csv" = "id,x\n1,2\n",
  "Doc/Reports/r.pdf" = "%PDF report\n",
  "Doc/Reports/unrec.txt" = "not in the manifest\n",
  "Programs/bad.do" = "the NAS copy is not what was recorded\n",
  "Programs/dmg.do" = "damaged in the library\n",
  "Doc/Sizes/nosize.txt" = "no size recorded\n"
)
CLN_ROW_END <- "\tfingerprint\ttest\t2026-11-25T00:00:00Z"

cln_write <- function(path, text) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  writeBin(charToRaw(text), path)
}

cln_sha <- function(text) {
  f <- tempfile(); on.exit(unlink(f))
  writeBin(charToRaw(text), f)
  .dl_sha256(f)
}

# list(root, manifest, to) for a small library with a manifest
cln_fixture <- function(env = parent.frame()) {
  base <- withr::local_tempdir(.local_envir = env)
  root <- file.path(base, "nas", CLN_LIB)
  for (f in names(CLN_FILES)) cln_write(file.path(root, CLN_V, f), CLN_FILES[[f]])
  cln_write(file.path(root, CLN_V, "Data/Original/a.zip.provenance.json"), "{}")
  man <- file.path(base, "manifest")
  dir.create(man)
  rows <- "path\tsize_bytes\tsha256\tstatus\taction\torigin\trecorded_utc"
  for (f in setdiff(names(CLN_FILES), "Doc/Reports/unrec.txt")) {
    txt <- CLN_FILES[[f]]
    h <- cln_sha(txt); st <- "baseline"
    if (f == "Programs/bad.do") h <- cln_sha("what the file was when it was recorded\n")
    if (f == "Programs/dmg.do") { h <- ""; st <- "damaged" }
    size <- if (f == "Doc/Sizes/nosize.txt") "" else nchar(txt, type = "bytes")
    rows <- c(rows, sprintf("%s/%s/%s\t%s\t%s\t%s%s",
                            CLN_LIB, CLN_V, f, size, h, st, CLN_ROW_END))
  }
  cln_write(file.path(root, CLN_W, "Data/x.csv"), "pisa-d\n")
  rows <- c(rows, sprintf("%s/%s/Data/x.csv\t7\t%s\tbaseline%s",
                          CLN_LIB, CLN_W, cln_sha("pisa-d\n"), CLN_ROW_END))
  cln_write(file.path(man, paste0(CLN_LIB, ".tsv")), paste0(paste(rows, collapse = "\n"), "\n"))
  list(root = root, manifest = man, to = file.path(base, "local"))
}

cln_run <- function(fx, paths, ...) {
  suppressMessages(datalib_clone(paths, fx$to, root = fx$root, manifest = fx$manifest, ...))
}

cln_err <- function(expr) {
  tryCatch({ suppressMessages(expr); NULL }, datalib_error_integrity = function(e) e)
}

# any temporary copy left in a folder (<file>.<pid>.part)
cln_parts <- function(dir) list.files(dir, pattern = "\\.part$")

# a copy of the fixture manifest with `extra` rows appended
cln_manifest_plus <- function(fx, extra) {
  man2 <- file.path(dirname(fx$manifest), "manifest2")
  dir.create(man2)
  txt <- readChar(file.path(fx$manifest, paste0(CLN_LIB, ".tsv")), 1e6, useBytes = TRUE)
  cln_write(file.path(man2, paste0(CLN_LIB, ".tsv")), paste0(txt, extra))
  man2
}

test_that("CLN-1 a recorded file is copied and checked", {
  fx <- cln_fixture()
  out <- cln_run(fx, file.path(CLN_V, "Data/Original/a.zip"))
  expect_identical(names(out), c("path", "status", "check", "reason", "local", "bytes"))
  expect_identical(out$status, "copied")
  expect_identical(out$check, "sha256")
  local <- file.path(fx$to, CLN_V, "Data/Original/a.zip")
  expect_identical(readChar(local, 1000, useBytes = TRUE), CLN_FILES[["Data/Original/a.zip"]])
  expect_length(cln_parts(dirname(local)), 0)
  expect_equal(out$bytes, nchar(CLN_FILES[["Data/Original/a.zip"]], type = "bytes"))
})

test_that("CLN-2 a matching local copy is kept", {
  fx <- cln_fixture()
  cln_run(fx, file.path(CLN_V, "Data/Original/a.zip"))
  expect_identical(cln_run(fx, file.path(CLN_V, "Data/Original/a.zip"))$status, "kept")
  out <- cln_run(fx, file.path(CLN_V, "Data/Original/a.zip"), verify = "size")
  expect_identical(out$status, "kept")
  expect_identical(out$check, "size")
})

test_that("CLN-3 a corrupt local copy is replaced under sha256", {
  fx <- cln_fixture()
  rel <- file.path(CLN_V, "Data/Original/a.zip")
  cln_run(fx, rel)
  local <- file.path(fx$to, rel)
  good <- readBin(local, "raw", 1000)
  writeBin(as.raw(rep(0, length(good))), local)    # same size, different bytes
  # the size check cannot see it: that is its documented limit
  expect_identical(cln_run(fx, rel, verify = "size")$status, "kept")
  out <- cln_run(fx, rel)
  expect_identical(out$status, "copied")
  expect_match(out$reason, "did not match")
  expect_identical(readBin(local, "raw", 1000), good)
})

test_that("CLN-4 a source that differs from its record is refused", {
  fx <- cln_fixture()
  rel <- file.path(CLN_V, "Programs/bad.do")
  e <- cln_err(cln_run(fx, rel))
  expect_s3_class(e, "datalib_error_integrity")
  expect_identical(e$result$status, "failed")
  expect_match(e$result$reason, "does not match the recorded sha256")
  expect_identical(e$stata_rc, 459L)
  local <- file.path(fx$to, rel)
  expect_false(file.exists(local))
  expect_length(cln_parts(dirname(local)), 0)
})

test_that("CLN-4b a mismatching local copy is moved aside when it cannot be refreshed", {
  fx <- cln_fixture()
  rel <- file.path(CLN_V, "Programs/bad.do")
  local <- file.path(fx$to, rel)
  cln_write(local, "stale")
  e <- cln_err(cln_run(fx, rel))
  expect_match(e$result$reason, "moved to bad.do.mismatch", fixed = TRUE)
  expect_false(file.exists(local))
  expect_identical(readChar(paste0(local, ".mismatch"), 100), "stale")
})

test_that("CLN-5 an unrecorded file is refused unless asked", {
  fx <- cln_fixture()
  rel <- file.path(CLN_V, "Doc/Reports/unrec.txt")
  e <- cln_err(cln_run(fx, rel))
  expect_match(e$result$reason, "no recorded checksum")
  expect_false(file.exists(file.path(fx$to, rel)))
  out <- cln_run(fx, rel, unrecorded = TRUE)
  expect_identical(out$status, "copied")
  expect_identical(out$check, "none")
  expect_identical(cln_run(fx, rel, unrecorded = TRUE)$status, "kept")
})

test_that("CLN-6 a damaged row is refused even with unrecorded", {
  fx <- cln_fixture()
  e <- cln_err(cln_run(fx, file.path(CLN_V, "Programs/dmg.do"), unrecorded = TRUE))
  expect_match(e$result$reason, "damaged")
})

test_that("CLN-7 a folder selects its files and the shorthand expands", {
  fx <- cln_fixture()
  out <- cln_run(fx, "XAA_2015_XHS_v01_M/Data/Original")
  expect_identical(out$path, file.path(CLN_V, c("Data/Original/a.zip", "Data/Original/b.csv")))
  expect_identical(out$status, c("copied", "copied"))
  expect_false(file.exists(file.path(fx$to, CLN_V, "Data/Original/a.zip.provenance.json")))
  out <- cln_run(fx, c("XAA_2015_XHS/XAA_2015_XHS_v01_M/Data/Original/a.zip",
                       file.path(CLN_V, "Data/Original/b.csv")))
  expect_identical(out$status, c("kept", "kept"))
})

test_that("CLN-7b a folder mixing good and bad files reports every one", {
  fx <- cln_fixture()
  e <- cln_err(cln_run(fx, file.path(CLN_V, "Programs")))
  expect_identical(e$result$path, file.path(CLN_V, c("Programs/bad.do", "Programs/dmg.do")))
  expect_identical(e$result$status, c("failed", "failed"))
})

test_that("CLN-8 a file missing at the source fails", {
  fx <- cln_fixture()
  rel <- file.path(CLN_V, "Data/Original/a.zip")
  unlink(file.path(fx$root, rel))
  e <- cln_err(cln_run(fx, rel))
  expect_match(e$result$reason, "not found at the source")
})

test_that("CLN-8b a local copy is kept while the source is unreachable", {
  fx <- cln_fixture()
  rel <- file.path(CLN_V, "Data/Original/a.zip")
  cln_run(fx, rel)
  out <- suppressMessages(datalib_clone(rel, fx$to, root = file.path(dirname(fx$root), "offline", CLN_LIB),
                                        manifest = fx$manifest))
  expect_identical(out$status, "kept")
})

test_that("CLN-9 the manifest is required and must name the library", {
  fx <- cln_fixture()
  rel <- file.path(CLN_V, "Data/Original/a.zip")
  withr::with_envvar(c(DATALIB_MANIFEST = NA), {
    expect_error(datalib_clone(rel, fx$to, root = fx$root), "no manifest",
                 class = "datalib_error_input")
    expect_error(datalib_clone(rel, fx$to, root = fx$root, manifest = dirname(fx$manifest)),
                 "datalib-tst.tsv", class = "datalib_error_input")
  })
  withr::with_envvar(c(DATALIB_MANIFEST = file.path(fx$manifest, paste0(CLN_LIB, ".tsv"))), {
    out <- suppressMessages(datalib_clone(rel, fx$to, root = fx$root))
    expect_identical(out$status, "copied")
  })
})

test_that("CLN-10 paths must stay inside the library", {
  fx <- cln_fixture()
  for (bad in c("C:/x/a.zip", "/abs/a.zip", file.path(CLN_V, "../../etc"), "")) {
    expect_error(cln_run(fx, bad), class = "datalib_error_input")
  }
})

test_that("CLN-11 verify takes two values; dl_clone is the same verb", {
  fx <- cln_fixture()
  expect_error(cln_run(fx, file.path(CLN_V, "Data/Original/a.zip"), verify = "md5"),
               "verify", class = "datalib_error_input")
  out <- suppressMessages(dl_clone(file.path(CLN_V, "Data/Original/a.zip"), fx$to,
                                   root = fx$root, manifest = fx$manifest))
  expect_identical(out$status, "copied")
})

test_that("CLN-13 a failed final rename is reported and leaves no .part", {
  fx <- cln_fixture()
  a <- file.path(CLN_V, "Data/Original/a.zip")
  b <- file.path(CLN_V, "Data/Original/b.csv")
  blocker <- file.path(fx$to, a)                      # a folder where the file should land
  cln_write(file.path(blocker, "keep.txt"), "x")
  e <- cln_err(cln_run(fx, c(a, b)))
  expect_identical(e$result$status, c("failed", "copied"))   # the next file still runs
  expect_match(e$result$reason[1], "could not move the verified copy into place", fixed = TRUE)
  expect_length(cln_parts(dirname(blocker)), 0)
})

test_that("CLN-14 a manifest row that leaves the library is ignored", {
  fx <- cln_fixture()
  cln_write(file.path(dirname(fx$root), "outside.txt"), "outside\n")
  man2 <- cln_manifest_plus(fx, sprintf("%s/%s/Data/../../../../../outside.txt\t8\t%s\tbaseline%s\n",
                                        CLN_LIB, CLN_V, cln_sha("outside\n"), CLN_ROW_END))
  out <- suppressMessages(datalib_clone(file.path(CLN_V, "Data"), fx$to, root = fx$root,
                                        manifest = man2))
  expect_identical(out$path, file.path(CLN_V, c("Data/Original/a.zip", "Data/Original/b.csv")))
  expect_identical(out$status, c("copied", "copied"))
  base <- dirname(dirname(fx$root))
  expect_false(file.exists(file.path(base, "outside.txt")))   # where the row pointed
  expect_length(list.files(base, pattern = "^outside\\.txt$", recursive = TRUE), 1)
})

test_that("CLN-15 to must lie outside the library root", {
  fx <- cln_fixture()
  a <- file.path(CLN_V, "Data/Original/a.zip")
  bad <- c(fx$root, paste0(fx$root, "/"), file.path(fx$root, "XAA"), dirname(fx$root))
  if (.Platform$OS.type == "windows") bad <- c(bad, toupper(fx$root))   # one folder, any case
  for (t in bad) {
    expect_error(suppressMessages(datalib_clone(a, t, root = fx$root, manifest = fx$manifest)),
                 "outside the library", class = "datalib_error_input")
  }
  # a sibling whose name merely starts with the root's is outside it
  out <- suppressMessages(datalib_clone(a, paste0(fx$root, "-local"), root = fx$root,
                                        manifest = fx$manifest))
  expect_identical(out$status, "copied")
})

test_that("CLN-16 the shorthand takes hyphenated survey names", {
  fx <- cln_fixture()
  out <- cln_run(fx, "WLD_2017_PISA-D_v01_M/Data")
  expect_identical(out$path, file.path(CLN_W, "Data/x.csv"))
  expect_identical(out$status, "copied")
  out <- cln_run(fx, "WLD_2017_PISA-D/WLD_2017_PISA-D_v01_M/Data/x.csv")
  expect_identical(out$path, file.path(CLN_W, "Data/x.csv"))
  expect_identical(out$status, "kept")
})

test_that("CLN-17 a path matching a row only when case is ignored is refused", {
  fx <- cln_fixture()
  a <- file.path(CLN_V, "Data/Original/a.zip")
  for (p in c(tolower(a), sub("Original", "ORIGINAL", a, fixed = TRUE))) {
    e <- cln_err(cln_run(fx, p, unrecorded = TRUE))          # not even unverified
    expect_identical(e$result$status, "failed")
    expect_match(e$result$reason, "the case differs", fixed = TRUE)
    expect_match(e$result$reason, a, fixed = TRUE)
  }
  expect_false(file.exists(file.path(fx$to, a)))
})

test_that("CLN-18 a mismatching local copy that cannot be moved aside says so", {
  fx <- cln_fixture()
  rel <- file.path(CLN_V, "Programs/bad.do")
  local <- file.path(fx$to, rel)
  cln_write(local, "stale")
  cln_write(file.path(paste0(local, ".mismatch"), "keep.txt"), "x")   # a folder in the way
  e <- cln_err(cln_run(fx, rel))
  expect_match(e$result$reason, "could not be moved aside", fixed = TRUE)
  expect_false(grepl("was moved", e$result$reason, fixed = TRUE))
  expect_identical(readChar(local, 100), "stale")
})

test_that("CLN-19 a damaged row leaves a local copy in place", {
  fx <- cln_fixture()
  rel <- file.path(CLN_V, "Programs/dmg.do")
  local <- file.path(fx$to, rel)
  cln_write(local, "my earlier copy")
  e <- cln_err(cln_run(fx, rel))
  expect_match(e$result$reason, "damaged", fixed = TRUE)
  expect_match(e$result$reason, "left in place", fixed = TRUE)
  expect_identical(readChar(local, 100), "my earlier copy")
  expect_false(file.exists(paste0(local, ".mismatch")))
})

test_that("CLN-20 verify ignores case and a missing size is hashed", {
  fx <- cln_fixture()
  expect_identical(cln_run(fx, file.path(CLN_V, "Data/Original/a.zip"), verify = "SHA256")$status,
                   "copied")
  n <- file.path(CLN_V, "Doc/Sizes/nosize.txt")
  expect_identical(cln_run(fx, n)$status, "copied")
  out <- cln_run(fx, n, verify = "size")
  expect_identical(out$status, "kept")
  expect_identical(out$check, "sha256")
  expect_true(is.na(out$bytes))
})

test_that("CLN-21 a manifest that lists a path twice is refused", {
  fx <- cln_fixture()
  man2 <- cln_manifest_plus(fx, sprintf("%s/%s/Data/Original/a.zip\t13\t%s\tbaseline%s\n",
                                        CLN_LIB, CLN_V, strrep("0", 64), CLN_ROW_END))
  expect_error(suppressMessages(datalib_clone(file.path(CLN_V, "Data/Original/a.zip"), fx$to,
                                              root = fx$root, manifest = man2)),
               "twice", class = "datalib_error_input")
})

test_that("CLN-22 a folder is reported in byte order", {
  fx <- cln_fixture()
  for (f in c("a.txt", "_c.txt", "Z.txt", "B.txt")) cln_write(file.path(fx$root, CLN_V, "Order", f), f)
  out <- cln_run(fx, file.path(CLN_V, "Order"), unrecorded = TRUE)
  expect_identical(basename(out$path), c("B.txt", "Z.txt", "_c.txt", "a.txt"))
})
