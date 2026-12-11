# utils-dta.R -- read a .dta file's characteristics (internal)
#
# Not a port: upstream's R leg never reads characteristics, because upstream's
# merge keys come from a registry. This repository's merge engine reads a
# module's declared structure from three places (see utils-modspec.R), and the
# second of them is the dataset's own characteristics -- _dta[datalib_level],
# _dta[datalib_keys], _dta[datalib_parent], _dta[datalib_parentkeys], which
# datalib_makelib writes on every adaptation it builds. haven does not expose
# characteristics, so without this the R leg would silently fall through to
# the legacy families for exactly the vintages the Stata leg reads correctly.
#
# Format: Stata 117/118/119 (Stata 13 onwards). The header's <map> gives the
# byte offset of <characteristics>; each <ch> is a 4-byte length followed by
# the variable name, the characteristic name (33 bytes in 117, 129 in 118/119,
# NUL-padded) and NUL-terminated contents. Older formats return an empty list,
# which degrades to the next declaration source rather than failing a load.

# Unsigned little/big-endian integer from raw bytes, as a double (offsets in a
# 118 map are 8 bytes; R integers are 4).
.dl_uint <- function(bytes, lsf = TRUE) {
  b <- as.numeric(as.integer(bytes))
  if (!lsf) b <- rev(b)
  sum(b * 256^(seq_along(b) - 1))
}

# Characteristics of a .dta as a named list: one element per owner ("_dta" or a
# variable name), each a named character vector of characteristic -> contents.
dl_dta_chars <- function(path) {
  con <- file(path, "rb")
  on.exit(close(con), add = TRUE)
  head <- readBin(con, "raw", n = 2048L)
  if (length(head) < 64L || !identical(rawToChar(head[1:11]), "<stata_dta>")) {
    return(list())
  }
  rel_at <- grepRaw("<release>", head, fixed = TRUE)
  if (!length(rel_at)) return(list())
  release <- suppressWarnings(as.integer(rawToChar(head[(rel_at + 9):(rel_at + 11)])))
  if (is.na(release) || !release %in% c(117L, 118L, 119L)) return(list())
  lsf <- length(grepRaw("<byteorder>LSF", head, fixed = TRUE)) > 0L
  nlen <- if (release == 117L) 33L else 129L

  map_at <- grepRaw("<map>", head, fixed = TRUE)
  if (!length(map_at)) return(list())
  offs <- vapply(0:13, function(i) {
    s <- map_at + 5L + 8L * i
    .dl_uint(head[s:(s + 7L)], lsf)
  }, numeric(1))
  # map order: stata_data, map, variable_types, varnames, sortlist, formats,
  # value_label_names, variable_labels, characteristics, data, ...
  ch_from <- offs[9]
  ch_to <- offs[10]
  if (!(ch_to > ch_from)) return(list())
  seek(con, ch_from)
  blk <- readBin(con, "raw", n = as.integer(ch_to - ch_from))

  out <- list()
  cstr <- function(r) {
    z <- which(r == as.raw(0))
    if (length(z)) r <- r[seq_len(z[1] - 1L)]
    if (!length(r)) return("")
    s <- rawToChar(r)
    Encoding(s) <- "UTF-8"
    s
  }
  pos <- 1L
  repeat {
    at <- grepRaw("<ch>", blk, offset = pos, fixed = TRUE)
    if (!length(at)) break
    lp <- at + 4L
    len <- as.integer(.dl_uint(blk[lp:(lp + 3L)], lsf))
    body <- blk[(lp + 4L):(lp + 3L + len)]
    owner <- cstr(body[seq_len(nlen)])
    name <- cstr(body[nlen + seq_len(nlen)])
    value <- cstr(body[(2L * nlen + 1L):length(body)])
    out[[owner]] <- c(out[[owner]], stats::setNames(value, name))
    pos <- lp + 4L + len
  }
  out
}
