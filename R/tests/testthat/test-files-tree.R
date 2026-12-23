# Doc and Programs are listed with their sub-folders (#242).
#
# The folder convention files documents in Doc/Questionnaires, Doc/Reports and
# Doc/Technical, which the default folder plan creates, and allows
# sub-folders in Programs. datalib_files() read the top level only, so a
# vintage laid out the standard way listed no documents at all. Stata's
# _dl_lstree and Python's catalog._tree_names walk the same way;
# tests/cases_files.csv f06-f09 pin the shared cases, and these pin what a
# tiny fixture cannot: the order, the dot-folder, a link to a folder, the
# depth limit, and the data sections staying flat. Python's
# test_files_tree.py asserts the same.

stem <- "XAA_2015_XHS_v01_M"

tree_vintage <- function(env = parent.frame()) {
  root <- file.path(withr::local_tempdir(.local_envir = env), "lib")
  v <- file.path(root, "XAA", "XAA_2015_XHS", stem)
  for (d in c("Data/Stata", "Doc", "Programs")) {
    dir.create(file.path(v, d), recursive = TRUE, showWarnings = FALSE)
  }
  list(root = root, v = v)
}

touch <- function(p) {
  dir.create(dirname(p), recursive = TRUE, showWarnings = FALSE)
  writeBin(charToRaw("x\n"), p)
}

files_of <- function(lib, section, pattern = NULL) {
  suppressMessages(datalib_files("XAA", 2015, "XHS", section = section,
                                 kind = "master", pattern = pattern,
                                 root = lib$root))
}

test_that("doc lists its sub-folders in tree order (#242)", {
  lib <- tree_vintage()
  for (f in c("Doc/top.pdf", "Doc/Reports/b.pdf", "Doc/Reports/a.txt",
              "Doc/Reports/a.txt.provenance.json", "Doc/Reports/old/x.csv",
              "Doc/Technical/codes.xlsx", "Doc/.hidden/secret.txt")) {
    touch(file.path(lib$v, f))
  }
  got <- files_of(lib, "doc")
  # the folder's own files first, then each sub-folder in turn; the sidecar
  # and the dot-folder are not listed
  expect_identical(got$file, c("top.pdf", "Reports/a.txt", "Reports/b.pdf",
                               "Reports/old/x.csv", "Technical/codes.xlsx"))
  expect_true(all(file.exists(got$path)))
})

test_that("pattern is matched on the file's own name (#242)", {
  lib <- tree_vintage()
  for (f in c("Doc/top.pdf", "Doc/Reports/b.PDF", "Doc/Reports/a.txt")) {
    touch(file.path(lib$v, f))
  }
  expect_identical(files_of(lib, "doc", "*.pdf")$file,
                   c("top.pdf", "Reports/b.PDF"))
  # a folder's name is not the file's: nothing matches
  expect_identical(nrow(files_of(lib, "doc", "Reports*")), 0L)
})

test_that("programs lists its sub-folders (#242)", {
  lib <- tree_vintage()
  touch(file.path(lib$v, "Programs", "clean", "make.do"))
  expect_identical(files_of(lib, "programs")$file, "clean/make.do")
})

test_that("the data sections stay flat (#242)", {
  lib <- tree_vintage()
  touch(file.path(lib$v, "Data", "Stata", paste0(stem, "_hh.dta")))
  touch(file.path(lib$v, "Data", "Stata", "old", paste0(stem, "_hh.dta")))
  expect_identical(files_of(lib, "data")$file, paste0(stem, "_hh.dta"))
})

test_that("the walk stops twenty levels down (#242)", {
  lib <- tree_vintage()
  d <- file.path(lib$v, "Doc")
  for (level in 0:22) {            # a file at levels 0..22
    touch(file.path(d, sprintf("f%02d.txt", level)))
    d <- file.path(d, sprintf("l%02d", level + 1L))
  }
  got <- files_of(lib, "doc")
  # levels 0..20 are walked; 21 and 22 are below the limit
  expect_identical(sort(basename(got$file)), sprintf("f%02d.txt", 0:20))
})

test_that("a link to a folder is walked like the folder (#242)", {
  # Stata's `: dir ... dirs' lists a link as a folder and cannot tell the two
  # apart, so all three languages follow it; fs types a link "symlink", which
  # R alone used to skip (measured on a junction, 17 Dec 2026).
  lib <- tree_vintage()
  shared <- file.path(dirname(lib$root), "shared")
  touch(file.path(shared, "sub", "a.txt"))
  touch(file.path(lib$v, "Doc", "t.txt"))
  link <- file.path(lib$v, "Doc", "jn")
  ok <- tryCatch(
    if (.Platform$OS.type == "windows") Sys.junction(shared, link)
    else file.symlink(shared, link),
    error = function(e) FALSE, warning = function(w) FALSE)
  if (!isTRUE(ok)) skip("this machine cannot make a link to a folder")
  expect_identical(files_of(lib, "doc")$file, c("t.txt", "jn/sub/a.txt"))
})

test_that("a missing or empty doc is an empty listing (#242)", {
  lib <- tree_vintage()
  dir.create(file.path(lib$v, "Doc", "Reports"))
  expect_identical(nrow(files_of(lib, "doc")), 0L)
  unlink(file.path(lib$v, "Programs"), recursive = TRUE)
  expect_identical(nrow(files_of(lib, "programs")), 0L)
})
