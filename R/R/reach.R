# Is the file server behind a library root answering? (#230)
#
# The R form of python/datalib/_reach.py, which is also the file the Stata
# package runs (stata/src/_/__dtlb_reach.py): the same rules and the same
# sentence. Before a library root is read, find the server behind it and try
# to open a TCP connection to its file-sharing port, limited to the timeout:
#
#   path                          the server, from                 port
#   X:/...   a Windows drive      `net use`: its \\server\share     445
#   //server/share/... or \\...   the path itself                  445
#   anything else, macOS          `mount`: the longest mount point  445 smbfs, 2049 nfs
#   anything else, Linux          /proc/mounts, the same           445 cifs, smb3, 2049 nfs, nfs4
#
# "reachable": a connection opened. "unreachable": refused, timed out, or the
# name did not resolve; dl_require_root() stops with the sentence below rather
# than wait out the operating system's timeout. "unknown": no server to ask (a
# local disk, C:, a letter Windows has not mapped, a mount that is neither SMB
# nor NFS) or the check is off; the root is read as before. The server decides,
# not the table of mappings: on 17 Dec 2026 Windows listed L: as OK while the
# NAS behind it answered nothing, and Z: as Disconnected while Azure Files
# answered in 0.16 s.
#
# socketConnection() limits the connection to `timeout` (measured: 2.3 s for
# the silent NAS, 0.22 s for Azure Files); unlike the Python leg, R cannot
# limit the name lookup, which is local for a drive letter's server. An answer,
# and the `net use` output, are reused for 10 seconds.
#
# Settings: option datalib.probe_timeout, else the environment variable
# DATALIB_PROBE_TIMEOUT, else 2; whole seconds, a fraction rounded up; 0 turns
# the check off. Test seams,
# environment variables as in the Python leg: DTLB_NETUSE (canned `net use`
# output), DTLB_MOUNTS (canned mount lines), DTLB_PROBE_PORT (the port to
# connect to instead). The commands run are fixed (`net use`, `mount`).

.dl_reach_cache <- new.env(parent = emptyenv())

dl_probe_timeout <- function() {
  raw <- getOption("datalib.probe_timeout", Sys.getenv("DATALIB_PROBE_TIMEOUT", ""))
  raw <- trimws(as.character(raw)[1])
  t <- if (is.na(raw) || !nzchar(raw)) 2 else suppressWarnings(as.numeric(raw))
  if (is.na(t)) t <- 2
  # Whole seconds, a fraction rounded up: socketConnection() truncates its
  # timeout to an integer, and 0 there means no limit (measured: 0.5 waited
  # 21 s on a silent server). The Python and Stata legs round the same way.
  if (t > 0) ceiling(t) else 0
}

dl_reach_lines <- function(canned, cmd = NULL, file = NULL) {
  if (nzchar(canned)) {
    return(if (file.exists(canned)) readLines(canned, warn = FALSE, encoding = "UTF-8") else character())
  }
  if (!is.null(file)) return(if (file.exists(file)) readLines(file, warn = FALSE) else character())
  if (is.null(cmd)) return(character())
  tryCatch(suppressWarnings(system2(cmd[1], cmd[-1], stdout = TRUE, stderr = FALSE, timeout = 5)),
           error = function(e) character())
}

# The \\server\share Windows maps `letter` to, from `net use` output, or NA.
# The letter is matched as a whole token ("Z:"); the status word is not read.
dl_letter_remote <- function(lines, letter) {
  tag <- paste0(toupper(letter), ":")
  for (l in lines) {
    toks <- strsplit(trimws(l), "[[:space:]]+")[[1]]
    if (any(toupper(toks) == tag)) {
      unc <- toks[startsWith(toks, "\\\\")]
      return(if (length(unc)) unc[1] else NA_character_)
    }
  }
  NA_character_
}

dl_mount_unescape <- function(s) {
  m <- gregexpr("\\\\[0-7]{3}", s)
  regmatches(s, m) <- lapply(regmatches(s, m), function(x)
    vapply(x, function(e) intToUtf8(strtoi(substring(e, 2), 8L)), ""))
  s
}

# (mount point, source, file system) for each line of macOS `mount` output
# or of /proc/mounts.
dl_mount_entries <- function(lines) {
  out <- list()
  for (l in lines) {
    if (grepl(" on ", l, fixed = TRUE) && grepl(" (", l, fixed = TRUE)) {
      src <- sub(" on .*$", "", l)
      rest <- sub("^.*? on ", "", l, perl = TRUE)
      cut <- max(gregexpr(" (", rest, fixed = TRUE)[[1]])
      mp <- substr(rest, 1L, cut - 1L)
      fs <- sub("^[[:space:]]*([^,)]*).*$", "\\1", substr(rest, cut + 2L, nchar(rest)))
    } else {
      f <- strsplit(trimws(l), "[[:space:]]+")[[1]]
      if (length(f) < 3L) next
      src <- dl_mount_unescape(f[1]); mp <- dl_mount_unescape(f[2]); fs <- f[3]
    }
    out[[length(out) + 1L]] <- list(mp = mp, src = trimws(src), fs = tolower(trimws(fs)))
  }
  out
}

dl_host_of <- function(src, fs) {
  if (fs %in% c("smbfs", "cifs", "smb3", "smb")) {
    host <- sub("^.*@", "", strsplit(sub("^/+", "", src), "/", fixed = TRUE)[[1]][1])
    return(if (!is.na(host) && nzchar(host)) list(server = host, port = 445L) else NULL)
  }
  if (fs %in% c("nfs", "nfs4") && grepl(":", src, fixed = TRUE)) {
    host <- sub(":.*$", "", src)
    return(if (nzchar(host)) list(server = host, port = 2049L) else NULL)
  }
  NULL
}

# list(server, port) behind `path`, or NULL when there is none to ask.
dl_server_for <- function(path) {
  p <- gsub("\\", "/", as.character(path), fixed = TRUE)
  if (grepl("^[A-Za-z]:", p)) {
    letter <- toupper(substr(p, 1L, 1L))
    if (letter == "C") return(NULL)
    canned <- Sys.getenv("DTLB_NETUSE", "")
    hit <- .dl_reach_cache[["net use"]]
    if (!nzchar(canned) && !is.null(hit) && as.numeric(Sys.time() - hit$at, units = "secs") < 10) {
      lines <- hit$lines
    } else {
      lines <- dl_reach_lines(canned, cmd = if (.Platform$OS.type == "windows") c("net", "use") else NULL)
      if (!nzchar(canned)) assign("net use", list(lines = lines, at = Sys.time()), envir = .dl_reach_cache)
    }
    remote <- dl_letter_remote(lines, letter)
    if (is.na(remote)) return(NULL)
    host <- strsplit(sub("^\\\\+", "", remote), "\\", fixed = TRUE)[[1]][1]
    return(if (!is.na(host) && nzchar(host)) list(server = host, port = 445L) else NULL)
  }
  if (startsWith(p, "//")) {
    host <- strsplit(substring(p, 3L), "/", fixed = TRUE)[[1]][1]
    return(if (!is.na(host) && nzchar(host)) list(server = host, port = 445L) else NULL)
  }
  if (!startsWith(p, "/")) return(NULL)
  sys <- Sys.info()[["sysname"]]
  lines <- dl_reach_lines(Sys.getenv("DTLB_MOUNTS", ""),
                          cmd = if (identical(sys, "Darwin")) "mount" else NULL,
                          file = if (identical(sys, "Linux")) "/proc/mounts" else NULL)
  best <- NULL
  for (e in dl_mount_entries(lines)) {
    mp <- sub("/+$", "", e$mp)
    if (!nzchar(mp)) mp <- "/"
    under <- p == mp || startsWith(p, paste0(mp, "/")) || mp == "/"
    if (under && (is.null(best) || nchar(mp) > nchar(best$mp))) best <- utils::modifyList(e, list(mp = mp))
  }
  if (is.null(best)) NULL else dl_host_of(best$src, best$fs)
}

dl_probe <- function(server, port, timeout) {
  t0 <- Sys.time()
  ok <- tryCatch({
    con <- suppressWarnings(socketConnection(server, port, blocking = TRUE, open = "r+b",
                                             timeout = timeout))
    close(con)
    TRUE
  }, error = function(e) FALSE)
  list(state = if (ok) "reachable" else "unreachable",
       seconds = as.numeric(Sys.time() - t0, units = "secs"))
}

# state ("reachable", "unreachable" or "unknown"), server, port, seconds and
# timeout for the root `path`.
dl_reach <- function(path) {
  t <- dl_probe_timeout()
  res <- list(state = "unknown", server = "", port = 0L, seconds = 0, timeout = t)
  if (t <= 0) return(res)
  sp <- dl_server_for(path)
  if (is.null(sp)) return(res)
  over <- trimws(Sys.getenv("DTLB_PROBE_PORT", ""))
  if (nzchar(over) && !is.na(suppressWarnings(as.integer(over)))) sp$port <- as.integer(over)
  res$server <- sp$server
  res$port <- sp$port
  key <- paste(tolower(sp$server), sp$port)
  hit <- .dl_reach_cache[[key]]
  if (!is.null(hit) && as.numeric(Sys.time() - hit$at, units = "secs") < 10) {
    res$state <- hit$state
    return(res)
  }
  pr <- dl_probe(sp$server, sp$port, t)
  assign(key, list(state = pr$state, at = Sys.time()), envir = .dl_reach_cache)
  res$state <- pr$state
  res$seconds <- round(pr$seconds, 3)
  res
}

# Drop every reused answer.
dl_reach_forget <- function() {
  rm(list = ls(.dl_reach_cache, all.names = TRUE), envir = .dl_reach_cache)
  invisible(NULL)
}

# The sentence all three legs use for a root that was skipped.
dl_reach_message <- function(path, r) {
  sprintf("%s was not read: its server %s did not answer on port %d within %s s.",
          path, r$server, as.integer(r$port), format(r$timeout))
}
