# #230: ask the file server behind a library root, not the client's table.
# The same cases as Python's test_reach.py and Stata's V11-V17
# (qa/test_config_seam.do). Nothing here touches a real share: Windows' table
# and the mount table are canned (DTLB_NETUSE, DTLB_MOUNTS), and a silent
# server is a port on 127.0.0.1 nothing listens on (DTLB_PROBE_PORT).
#
# No listener is opened: R's serverSocket() listens on every interface, which
# on Windows can raise a firewall prompt. An answering server is therefore
# Windows' own file-sharing service on 127.0.0.1:445, and those cases skip
# where it is not there. Reuse is tested by placing an answer in the cache.

reach_fixture <- function(netuse = NULL) {
  dir <- tempfile("dl_reach_")
  dir.create(dir)
  nu <- file.path(dir, "netuse.txt")
  writeLines(if (is.null(netuse)) c(
    "New connections will be remembered.",
    "",
    "Status       Local     Remote                    Network",
    "-------------------------------------------------------------------------------",
    "OK           Q:        \\\\127.0.0.1\\datalib     Microsoft Windows Network",
    "Disconnected R:        \\\\files.test\\share",
    "                                                Microsoft Windows Network",
    "Unavailable  T:        \\\\gone.test\\x           Microsoft Windows Network",
    "The command completed successfully.") else netuse, nu)
  mt <- file.path(dir, "mounts.txt")
  writeLines(c(
    "/dev/disk3s1s1 on / (apfs, sealed, local, read-only, journaled)",
    "//jp@nas.test/datalib on /Volumes/datalib (smbfs, nodev, nosuid, mounted by jp)",
    "nfs.test:/export/lib on /Volumes/nfs lib (nfs, nodev, nosuid)",
    "//files.test/home /mnt/my\\040home cifs rw,relatime 0 0",
    "nfs4.test:/srv /mnt/nfs4 nfs4 rw 0 0",
    "/dev/sda1 /mnt/local ext4 rw 0 0"), mt)
  list(dir = dir, netuse = nu, mounts = mt)
}

# A port on 127.0.0.1 that nothing listens on: high, and checked closed.
closed_port <- function() {
  for (i in 1:20) {
    p <- sample(40000:60000, 1)
    con <- tryCatch(suppressWarnings(socketConnection("127.0.0.1", p, open = "r+b", timeout = 0.3)),
                    error = function(e) NULL)
    if (is.null(con)) return(p)
    close(con)
  }
  NA_integer_
}

with_reach <- function(fx, code, port = "", timeout = "1") {
  withr::local_envvar(c(DTLB_NETUSE = fx$netuse, DTLB_MOUNTS = fx$mounts,
                        DTLB_PROBE_PORT = port, DATALIB_PROBE_TIMEOUT = timeout))
  withr::local_options(list(datalib.probe_timeout = NULL))
  dl_reach_forget()
  on.exit(dl_reach_forget(), add = TRUE)
  force(code)
}

loopback_smb <- function() {
  .Platform$OS.type == "windows" && identical(dl_probe("127.0.0.1", 445L, 1)$state, "reachable")
}

test_that("the server behind a path (#230)", {
  fx <- reach_fixture()
  on.exit(unlink(fx$dir, recursive = TRUE), add = TRUE)
  cases <- list(
    list("Q:/datalib", list(server = "127.0.0.1", port = 445L)),
    list("q:\\datalib\\XAA", list(server = "127.0.0.1", port = 445L)),
    list("R:/lib", list(server = "files.test", port = 445L)),
    list("T:/x", list(server = "gone.test", port = 445L)),
    list("P:/x", NULL),
    list("C:/GitHub", NULL),
    list("//srv.test/share/lib", list(server = "srv.test", port = 445L)),
    list("\\\\srv.test\\share", list(server = "srv.test", port = 445L)),
    list("/Volumes/datalib/XAA", list(server = "nas.test", port = 445L)),
    list("/Volumes/nfs lib/x", list(server = "nfs.test", port = 2049L)),
    list("/mnt/my home/lib", list(server = "files.test", port = 445L)),
    list("/mnt/nfs4", list(server = "nfs4.test", port = 2049L)),
    list("/mnt/local/lib", NULL),
    list("/Volumes/datalibX", NULL),
    list("relative/lib", NULL))
  with_reach(fx, for (c in cases) expect_identical(dl_server_for(c[[1]]), c[[2]], info = c[[1]]))
})

test_that("a silent server is unreachable, within the limit (#230)", {
  fx <- reach_fixture()
  on.exit(unlink(fx$dir, recursive = TRUE), add = TRUE)
  p <- closed_port()
  skip_if(is.na(p), "no closed port found")
  with_reach(fx, {
    t0 <- Sys.time()
    r <- dl_reach("Q:/datalib")
    expect_identical(r$state, "unreachable")
    expect_identical(r$server, "127.0.0.1")
    expect_identical(r$port, as.integer(p))
    expect_lt(as.numeric(Sys.time() - t0, units = "secs"), 2)
  }, port = as.character(p))
})

test_that("an answering server is reachable (#230)", {
  skip_if_not(loopback_smb(), "no file-sharing service on 127.0.0.1:445")
  fx <- reach_fixture()
  on.exit(unlink(fx$dir, recursive = TRUE), add = TRUE)
  with_reach(fx, expect_identical(dl_reach("Q:/datalib")$state, "reachable"))
})

test_that("a name that does not resolve is unreachable (#230)", {
  expect_identical(dl_probe("nosuch.invalid", 445L, 1)$state, "unreachable")
})

test_that("the limit is whole seconds, a fraction rounded up (#230)", {
  for (c in list(c("2", 2), c("0.5", 1), c("1.2", 2), c("0", 0), c("-3", 0), c("soon", 2), c("", 2))) {
    withr::local_envvar(c(DATALIB_PROBE_TIMEOUT = c[1]))
    withr::local_options(list(datalib.probe_timeout = NULL))
    expect_identical(dl_probe_timeout(), as.numeric(c[2]), info = c[1])
  }
})

test_that("a limit of zero turns the check off (#230)", {
  fx <- reach_fixture()
  on.exit(unlink(fx$dir, recursive = TRUE), add = TRUE)
  with_reach(fx, expect_identical(dl_reach("Q:/datalib")$state, "unknown"), port = "1", timeout = "0")
})

test_that("an answer is reused until forgotten (#230)", {
  fx <- reach_fixture()
  on.exit(unlink(fx$dir, recursive = TRUE), add = TRUE)
  p <- closed_port()
  skip_if(is.na(p), "no closed port found")
  with_reach(fx, {
    assign(paste("127.0.0.1", p), list(state = "reachable", at = Sys.time()), envir = .dl_reach_cache)
    expect_identical(dl_reach("Q:/datalib")$state, "reachable")      # reused, not asked
    dl_reach_forget()
    expect_identical(dl_reach("Q:/datalib")$state, "unreachable")
  }, port = as.character(p))
})

test_that("the root gate stops on a silent server with the shared sentence (#230)", {
  fx <- reach_fixture()
  on.exit(unlink(fx$dir, recursive = TRUE), add = TRUE)
  p <- closed_port()
  skip_if(is.na(p), "no closed port found")
  with_reach(fx, {
    e <- tryCatch(dl_require_root("Q:/datalib"), error = function(e) e)
    expect_s3_class(e, "datalib_error_not_found")
    expect_identical(e$stata_rc, 601L)
    expect_identical(conditionMessage(e), sprintf(
      "Q:/datalib was not read: its server 127.0.0.1 did not answer on port %d within 1 s.", p))
  }, port = as.character(p))
})

test_that("the server decides over a Disconnected listing (#230)", {
  skip_if_not(loopback_smb(), "no file-sharing service on 127.0.0.1:445")
  fx <- reach_fixture(netuse = "Disconnected Q:        \\\\127.0.0.1\\share")
  on.exit(unlink(fx$dir, recursive = TRUE), add = TRUE)
  with_reach(fx, {
    e <- tryCatch(dl_require_root("Q:/no_such_library"), error = function(e) e)
    expect_match(conditionMessage(e), "datalib library root not found", fixed = TRUE)
  })
})
