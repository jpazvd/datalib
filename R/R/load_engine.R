# load_engine.R -- the load engine behind datalib() and datalib_load()
# (internal)
#
# Provenance: ported from THIS repository's stata/src/_/_dtlb_load.ado
# (v1.12.5), the engine both Stata entry points delegate to (datalib.ado's
# load branch and datalib_load.ado). Upstream's R leg
# (unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6) r/R/datalib_load.R)
# routes through datalib_resolve and a collection registry instead; this
# repository's Stata engine is the reference, so its vintage choice, its
# announcements and its merge are what is ported here.
#
# Ported: country/year/survey defaulting, master-first with the adaptation
# fallback, vm()/va() latest with the announcement that names the vintage
# chosen, the working vintage (wrk / vWRK), module() and the DTZ default
# module list, filename(), nomerge, the declared-structure merge
# (_dtlb_mergeplan, see utils-modspec.R), and the provenance stamps.
#
# HOW MODULES ARE JOINED -- one declaration per module, first source wins:
#   1. datalib.yaml module_schema: beside the vintage    (_dtlb_modspec)
#   2. datalib_* _dta characteristics on the file         (_dtlb_modspec)
#   3. the collection registry, for an HLT/IPUMS adaptation that declares
#      nothing (R/inst/collections.yml, upstream's contract merge: person
#      modules chain 1:1, household modules attach m:1, both outer, on keys
#      that include cluster_id; hh_line_number renamed to line_number;
#      registry contract 2: the default modules (IPUMS: hh hl), a birth level
#      (IPUMS bh) joined only with households, record counters announced)
#   4. the legacy household/person families               (_dtlb_modspec)
# Sources 1, 2 and 4 drive _dtlb_mergeplan's join. Source 3 is consulted
# before the legacy table by the owner's decision of 2026-11-21: the legacy
# keys omit cluster_id and do not identify households in contract-shaped data
# (tests/fixtures/library). This is where the R leg departs from the Stata
# leg, which still uses the legacy table for those modules.
#
# Deliberately NOT ported, each recorded in the R leg's report:
#   * the legacy row-order merge of undeclared modules (`merge using` with no
#     key) -- refused instead, as contract v1 requires;
#   * `recode windex5 8=.` -- loaders never mutate values;
#   * survey matching by substring (`dirs "*survey*"`) -- exact suffix;
#   * an adaptation vintage chosen from every adaptation folder regardless of
#     master and collection -- chosen among the folders that can exist;
#   * cross(), data/doc/programs (viewer actions) -- out of scope this phase.

dl_pkg_version <- function() {
  tryCatch(as.character(utils::packageVersion("datalib")), error = function(e) "unknown")
}

dl_norm_vintage <- function(x, what) {
  x <- trimws(as.character(x))
  if (tolower(sub("^[vV]", "", x)) == "wrk") return("vWRK")
  format_version(x, what)
}

# Stamp what Stata writes into _dta characteristics, as attributes. lib holds
# the library in terms another machine can use (2.4.0): its root, the vintage
# folder relative to it, and the id in its marker ("" when it has none).
dl_stamp <- function(df, idno, source, info, lib) {
  attr(df, "datalib_idno") <- idno
  attr(df, "datalib_source") <- source
  attr(df, "datalib_root") <- lib$root
  attr(df, "datalib_relpath") <- lib$relpath
  attr(df, "datalib_library_id") <- lib$library_id
  attr(df, "datalib_loaded") <- format(Sys.time(), "%d %b %Y %H:%M:%S")
  attr(df, "datalib_pkgversion") <- dl_pkg_version()
  attr(df, "datalib") <- info
  df
}

# ctrycode / year are the only schema additions contract v1 permits: added
# when absent, never overwritten, placed first.
dl_add_provenance <- function(df, country, year) {
  added <- character(0)
  if (!"ctrycode" %in% names(df)) { df$ctrycode <- country; added <- c(added, "ctrycode") }
  if (!"year" %in% names(df)) { df$year <- as.integer(year); added <- c(added, "year") }
  if (length(added)) df <- df[, c(added, setdiff(names(df), added)), drop = FALSE]
  df
}

dl_load_engine <- function(country, year = NULL, survey = NULL, module = NULL,
                           collection = NULL, vm = NULL, va = NULL,
                           latest = FALSE, master = FALSE, adaptation = FALSE,
                           wrk = FALSE, filename = NULL, nomerge = FALSE,
                           nowarning = FALSE, root = NULL, as_list = FALSE,
                           verbose = FALSE, call = sys.call(-1)) {
  say <- function(...) message(paste0(...))
  clct <- if (nz_arg(collection)) toupper(trimws(as.character(collection))) else ""

  if (isTRUE(master) && (isTRUE(adaptation) || nzchar(clct))) {
    err_input("master asks for the master vintage and adaptation/collection asks for a harmonized one. Name one.",
              call = call)
  }
  if (!nz_arg(country)) err_input("Country needs to be specified.", call = call)
  root <- datalib_root(root)
  dl_require_root(root, call = call)
  ctry <- toupper(trimws(as.character(country)))
  svy <- if (nz_arg(survey)) toupper(trimws(as.character(survey))) else ""
  year <- if (nz_arg(year)) trimws(as.character(year)) else ""
  if (!nzchar(year)) {
    say("Year not specified. Latest available survey will be used.")
    latest <- TRUE
  } else if (is.na(suppressWarnings(as.integer(year)))) {
    err_input("year must be an integer year such as 2019.", call = call)
  }

  if (nzchar(clct)) adaptation <- TRUE
  if (isTRUE(adaptation) && !nzchar(clct)) clct <- "HLT"

  modules <- if (!is.null(module)) {
    m <- trimws(unlist(strsplit(as.character(module), "\\s+")))
    m[nzchar(m)]
  } else character(0)
  module_given <- length(modules) > 0L
  # The engine's own default module list for DTZ (PNAD, PNADC). HLT's default
  # comes from the collection registry once the vintage is known (below).
  if (!module_given && clct == "DTZ" && svy %in% c("PNAD", "PNADC")) {
    modules <- c("household", "hhmembers", "adult", "children")
  }
  # Stata's leaves check runs only when module() is still empty here -- a
  # default list counts as named, the adaptation fallback below does not.
  module_named <- length(modules) > 0L

  # ---- country, survey, year ----
  chit <- dl_match_name(ctry, dl_list_dirs(root))
  if (is.na(chit)) {
    err_not_found(sprintf("No data for %s available. Please check your selection and resubmit.", ctry),
                  call = call)
  }
  cpath <- file.path(root, chit)
  sdirs <- dl_list_dirs(cpath)
  three <- function(f) length(strsplit(f, "_", fixed = TRUE)[[1]]) == 3L
  sdirs <- sdirs[vapply(sdirs, three, logical(1))]
  if (nzchar(svy)) {
    flist <- sdirs[endsWith(toupper(sdirs), paste0("_", svy))]
    if (!length(flist)) {
      err_input(sprintf("%s for %s not available. Please select an eligible survey.", svy, ctry),
                call = call)
    }
  } else {
    flist <- sdirs
  }
  fy <- vapply(flist, function(f) suppressWarnings(as.integer(strsplit(f, "_", fixed = TRUE)[[1]][2])),
               integer(1))
  if (!nzchar(svy)) {
    if (!length(flist) || all(is.na(fy))) {
      err_not_found(sprintf("No data for %s available. Please check your selection and resubmit.", ctry),
                    call = call)
    }
    o <- order(ifelse(is.na(fy), -1L, fy), toupper(flist))
    svy <- toupper(strsplit(flist[o[length(o)]], "_", fixed = TRUE)[[1]][3])
    fy <- fy[toupper(vapply(flist, function(f) strsplit(f, "_", fixed = TRUE)[[1]][3], "")) == svy]
  }
  if (!nzchar(year)) year <- as.character(max(fy, na.rm = TRUE))
  year <- as.character(as.integer(year))

  svyfld <- paste(ctry, year, svy, sep = "_")
  shit <- dl_match_name(svyfld, sdirs)
  svydir <- file.path(cpath, if (is.na(shit)) svyfld else shit)
  vdirs <- dl_list_dirs(svydir)
  vdirs <- vdirs[startsWith(toupper(vdirs), paste0(svyfld, "_"))]
  parsed <- lapply(vdirs, parse_vintage_folder)
  keep <- !vapply(parsed, is.null, logical(1))
  vdirs <- vdirs[keep]; parsed <- parsed[keep]
  is_m <- vapply(parsed, function(p) p$kind == "master", logical(1))
  is_a <- !is_m

  # ---- the working vintage ----
  wrkname <- paste0(svyfld, "_vWRK_M")
  haswrk <- !is.na(dl_match_name(wrkname, vdirs))
  vmsrc <- ""
  if (isTRUE(wrk)) {
    if (!haswrk) {
      err_not_found(dl_lines(
        sprintf("No working vintage at: %s", file.path(svydir, wrkname)),
        "wrk asks for vWRK specifically. Drop it to load a published vintage, or deposit a working copy first."),
        call = call, stata_rc = 601L)
    }
    if (nz_arg(vm)) say(sprintf("Note: wrk overrides vm(%s).", vm))
    vm <- "vWRK"
    vmsrc <- "wrk-forced"
  }

  pub <- sort(unique(unlist(lapply(parsed[is_m], `[[`, "master_version"))))
  pub <- pub[!is.na(pub)]
  mvlist <- c(sprintf("v%02d", pub), if (haswrk) "vWRK")

  vmauto <- FALSE
  if (nz_arg(vm) && !nzchar(vmsrc)) vmsrc <- "explicit"
  if (!nz_arg(vm)) {
    if (haswrk) {
      vm <- "vWRK"; vmauto <- TRUE; vmsrc <- "wrk-default"
    } else if (length(pub)) {
      vm <- sprintf("v%02d", max(pub)); vmauto <- TRUE; vmsrc <- "latest"
    }
  }

  # ---- no master at all: fall back to the one adaptation there is ----
  if (!nz_arg(vm)) {
    acl <- sort(unique(vapply(parsed[is_a], `[[`, "", "collection")))
    if (nzchar(clct)) acl <- intersect(acl, clct)
    if (length(acl) > 0L && isTRUE(master)) {
      err_not_found(dl_lines(
        sprintf("No master vintage for %s %s %s, and master was asked for explicitly.", ctry, year, svy),
        sprintf("The survey folder holds only adaptations (%s). Drop master to load one, or name it with collection = \"NAME\".",
                paste(acl, collapse = " "))),
        call = call, stata_rc = 601L)
    }
    if (length(acl) > 1L) {
      err_input(dl_lines(
        sprintf("No master vintage for %s %s %s, and more than one adaptation is available: %s.",
                ctry, year, svy, paste(acl, collapse = " ")),
        "These are different harmonizations, not versions of one thing, so there is no latest among them. Name the one you want with collection = \"NAME\"."),
        call = call)
    }
    if (length(acl) == 1L) {
      clct <- acl; adaptation <- TRUE
      mvs <- unlist(lapply(parsed[is_a], function(p) if (p$collection == clct) p$master_version))
      mvs <- mvs[!is.na(mvs)]
      if (length(mvs)) {
        vm <- sprintf("v%02d", max(mvs)); vmauto <- TRUE; vmsrc <- "adaptation-fallback"
        say(sprintf("No master vintage for %s %s %s; loading the %s adaptation instead. This is a different object from a master -- see attr(, \"datalib\")$kind.",
                    ctry, year, svy, clct))
      }
    }
  }
  if (!nz_arg(vm)) {
    err_not_found(dl_lines(
      sprintf("No vintage found for %s %s %s.", ctry, year, svy),
      sprintf("Looked in: %s/", svydir),
      "The survey folder holds no master vintage (no ..._vNN_M and no ..._vWRK_M) and no adaptation. Check the library root with datalib_root(), or name a vintage with vm = NN."),
      call = call, stata_rc = 601L)
  }
  vm <- dl_norm_vintage(vm, "vm")

  if (vmsrc %in% c("wrk-default", "wrk-forced")) {
    say("NOTE: loading the WORKING vintage (vWRK) -- a pre-release delivery, not a published one. Results from it are provisional and the folder may change under you. Name a published vintage with vm = NN.")
  } else if (vmauto && vmsrc == "adaptation-fallback") {
    say(sprintf("Built from master %s (no master vintage is present).", vm))
  } else if (vmauto) {
    say(sprintf("Loading the latest master vintage: %s. Name one with vm = NN to pin it.", vm))
  }

  # ---- adaptation vintage ----
  vaauto <- FALSE
  vasrc <- ""
  avlist <- character(0)
  if (isTRUE(adaptation)) {
    if (vm == "vWRK" && vmsrc == "wrk-default") {
      err_not_found(dl_lines(
        sprintf("%s %s %s has a working vintage (vWRK), which wins the master default -- but adaptations are built off published masters, so ..._vWRK_M_vNN_A_%s does not exist.",
                ctry, year, svy, clct),
        sprintf("Name the published master you want, for example vm = NN. Published masters here: %s.",
                paste(sprintf("v%02d", pub), collapse = " "))),
        call = call, stata_rc = 601L)
    }
    vmi <- suppressWarnings(as.integer(sub("^v", "", vm)))
    avs <- unlist(lapply(parsed[is_a], function(p) {
      if (identical(p$collection, clct) && identical(p$master_version, vmi)) p$adaptation_version
    }))
    avs <- sort(unique(avs[!is.na(avs)]))
    avlist <- sprintf("v%02d", avs)
    if (nz_arg(va)) {
      vasrc <- "explicit"
      va <- dl_norm_vintage(va, "va")
    } else if (length(avs)) {
      va <- sprintf("v%02d", max(avs)); vaauto <- TRUE; vasrc <- "latest"
    } else {
      err_not_found(dl_lines(
        sprintf("No adaptation vintage found for %s %s %s.", ctry, year, svy),
        sprintf("Looked in: %s/", svydir),
        sprintf("The survey folder holds no %s adaptation of master %s (no ..._%s_M_vNN_A_%s). Load the master instead by dropping adaptation/collection, or name a vintage with va = NN.",
                clct, vm, vm, clct)),
        call = call, stata_rc = 601L)
    }
    if (vaauto) say(sprintf("Loading the latest adaptation vintage: %s. Name one with va = NN to pin it.", va))
  } else {
    va <- ""
  }

  if (vmauto && length(mvlist) > 1L) {
    say(sprintf("Master vintages available for %s %s %s: %s -- loaded %s.",
                ctry, year, svy, paste(mvlist, collapse = " "), vm))
  }
  if (vaauto && length(avlist) > 1L) {
    say(sprintf("Adaptation vintages available: %s -- loaded %s.", paste(avlist, collapse = " "), va))
  } else if (!isTRUE(adaptation) && sum(is_a) > 0L) {
    # Each adaptation named with its collection and master, in folder order
    # (master, adaptation, collection): the same words in Stata and Python.
    pa <- parsed[is_a]
    ord <- order(vapply(pa, function(p) p$master_version, 0L),
                 vapply(pa, function(p) p$adaptation_version, 0L),
                 vapply(pa, function(p) p$collection, ""))
    have <- vapply(pa[ord], function(p)
      sprintf("%s v%02d (master v%02d)", p$collection, p$adaptation_version, p$master_version), "")
    if (length(have) > 1L) say(sprintf("Adaptation vintages available: %s.", paste(have, collapse = ", ")))
    # The return carries the distinct vintage numbers, sorted, as Python's
    # and Stata's do on a master load.
    avlist <- sprintf("v%02d", sort(unique(vapply(pa, function(p) p$adaptation_version, 0L))))
  }

  kind <- if (isTRUE(adaptation)) "adaptation" else "master"
  file <- if (isTRUE(adaptation)) paste0(svyfld, "_", vm, "_M_", va, "_A_", clct) else paste0(svyfld, "_", vm, "_M")
  vhit <- dl_match_name(file, vdirs)
  if (is.na(vhit)) {
    err_not_found(sprintf("Vintage folder %s not found under %s.", file, svydir),
                  call = call, stata_rc = 601L)
  }
  vdir <- file.path(svydir, vhit)
  lib <- list(root = root, relpath = paste(chit, basename(svydir), vhit, sep = "/"),
              library_id = .dls_libdir(root)$id)

  info <- list(kind = kind, collection = if (isTRUE(adaptation)) clct else "",
               vintage = vm, vintage_source = vmsrc,
               adaptationvintage = va, avintage_source = vasrc,
               mastervintages = paste(mvlist, collapse = " "),
               adaptationvintages = paste(avlist, collapse = " "),
               harmonization = file, country = ctry, year = as.integer(year),
               survey = svy)

  # ---- filename(): one named file, read as-is ----
  if (nz_arg(filename)) {
    sdir <- file.path(vdir, "Data", "Stata")
    hit <- dl_match_name(filename, dl_list_files(sdir))
    if (is.na(hit)) {
      err_not_found(sprintf("File %s not found under %s.", filename, sdir), call = call, stata_rc = 601L)
    }
    out <- dl_read_dta(file.path(sdir, hit), verbose)
    info$modules <- ""
    info$filename1 <- hit
    out <- dl_stamp(out, file, vdir, info, lib)
    attr(out, "datalib_files") <- hit
    return(if (isTRUE(as_list)) stats::setNames(list(out), hit) else out)
  }

  # ---- the collection registry (upstream), for undeclared HLT / IPUMS ----
  reg <- if (isTRUE(adaptation)) registry_collection(clct) else NULL
  # A module_schema: block, not the mere presence of datalib.yaml: a vintage
  # whose datalib.yaml carries only metadata declares nothing about its
  # modules, so the registry's list applies -- as in _dtlb_load.ado and
  # load.py (divergence register K1, closed 2026-11-22).
  has_schema <- dl_yaml_has_schema(file.path(vdir, "datalib.yaml"))

  # the modules on disk, lowercased (file names matched case-insensitively)
  dtas <- dl_list_files(file.path(vdir, "Data", "Stata"))
  pre <- tolower(paste0(file, "_"))
  dtas <- dtas[startsWith(tolower(dtas), pre) & grepl("[.]dta$", dtas, ignore.case = TRUE)]
  on_disk <- sub("[.]dta$", "", substring(tolower(dtas), nchar(pre) + 1L))
  on_disk <- on_disk[nzchar(on_disk)]

  # A vintage deposited without a module -- datalib_put(module = NULL) writes
  # <stem>.dta -- has one file and no module token to resolve. With no module
  # asked for and no <stem>_<module>.dta beside it, that file IS the vintage's
  # data, as in load.py and _dtlb_load.ado. This leg used to report "holds no
  # module files" for exactly what its own put had just written (#201).
  if (!module_given && !length(on_disk)) {
    single <- dl_match_name(paste0(file, ".dta"), dl_list_files(file.path(vdir, "Data", "Stata")))
    if (!is.na(single)) {
      out <- dl_add_provenance(dl_read_dta(file.path(vdir, "Data", "Stata", single), verbose), ctry, year)
      out <- dl_stamp(out, file, vdir, lib = lib, info = utils::modifyList(info, list(
        modules = "", mergeplan = "", filename1 = single)))
      attr(out, "datalib_files") <- single
      return(if (isTRUE(as_list)) stats::setNames(list(out), single) else out)
    }
  }

  # module omitted on an undeclared adaptation of a registered collection: the
  # registry's DEFAULT modules this vintage has, in registry order, with the
  # absent ones named in one note and the vintage's other registry modules in
  # a second (the same words as _dtlb_load.ado and load.py). None present is
  # an error naming what was expected. Upstream asks for all of them and
  # errors on the first missing file (divergence register row 7). Registry
  # contract 2: IPUMS defaults to hh and hl, because its person modules side
  # by side share variables (serial, psu, interview dates) and a join keeps
  # the first module's values.
  if (!length(modules) && !is.null(reg) && !has_schema) {
    regmods <- reg$default_modules
    have <- regmods[regmods %in% on_disk]
    miss <- setdiff(regmods, have)
    if (!length(have)) {
      err_not_found(dl_lines(
        sprintf("No module the %s registry loads by default (%s) is in this vintage: no %s_<module>.dta for any of them in %s.",
                clct, paste(regmods, collapse = " "), file, file.path(vdir, "Data", "Stata")),
        dl_dta_listing(file.path(vdir, "Data", "Stata"), file)), call = call, stata_rc = 601L)
    }
    if (length(miss)) {
      say(dl_registry_note(clct, regmods, have, miss))
    }
    extra <- setdiff(names(reg$modules), regmods)
    extra <- extra[extra %in% on_disk]
    if (length(extra)) {
      say(dl_registry_extra_note(clct, regmods, extra))
    }
    modules <- have
  }

  # ---- which modules ----
  if (!length(modules)) modules <- on_disk
  # Nothing to open (#201, #245): what was looked for, then what the folder
  # does hold -- the words of _dtlb_load.ado and load.py.
  if (!length(modules)) {
    sdir <- file.path(vdir, "Data", "Stata")
    err_not_found(dl_lines(
      sprintf("No data for %s available: %s holds neither %s.dta nor any %s_<module>.dta.",
              file, sdir, file, file),
      dl_dta_listing(sdir, file)), call = call, stata_rc = 601L)
  }
  modules <- tolower(modules)
  specs <- lapply(modules, function(m) dl_modspec(vdir, m, file))
  names(specs) <- modules
  srcs <- vapply(specs, `[[`, "", "source")
  alldecl <- all(vapply(specs, function(s) nzchar(s$level), logical(1)))

  stamp <- function(df, files, extra = list()) {
    df <- dl_stamp(df, file, vdir, utils::modifyList(info, extra), lib)
    attr(df, "datalib_files") <- files
    df
  }
  fname <- function(m) basename(dl_module_file(vdir, file, m))
  files <- unname(vapply(modules, fname, ""))
  read_mod <- function(m) {
    f <- dl_module_file(vdir, file, m)
    if (!file.exists(f)) {
      err_not_found(dl_lines(sprintf("File %s not found under %s.", basename(f), dirname(f)),
                             dl_dta_listing(dirname(f), file)),
                    call = call, stata_rc = 601L)
    }
    dl_read_dta(f, verbose)
  }

  # A vintage that declares its own structure is read by that declaration; the
  # registry speaks only for a registered collection that declares nothing.
  if (!is.null(reg) && !any(srcs %in% c("yaml", "char"))) {
    return(dl_registry_load(modules, reg, clct, read_mod, fname, stamp, ctry, year,
                            as_list = as_list, nomerge = nomerge,
                            nowarning = nowarning, call = call))
  }

  # several finest levels with no module() named: refuse to multiply
  if (alldecl && !module_named && length(modules) > 1L) {
    leaves <- modules[!vapply(modules, function(m)
      any(vapply(specs, function(s) identical(s$parent, m), logical(1))), logical(1))]
    if (length(leaves) > 1L) {
      l1 <- leaves[1]; l2 <- leaves[2]
      err_input(dl_lines(
        sprintf("%s are each the finest level of their own branch: no one of them is an ancestor of another, so none of them is \"the\" unit this survey describes.",
                paste(leaves, collapse = " ")),
        sprintf("Merging them is not an extension of the data but a multiplication of it. They meet only at a shared parent, so every row of %s would be repeated once for each row of %s under the same parent, and every statistic computed on either would be inflated by that factor. That is why the default merge refuses rather than guessing.",
                l1, l2),
        "Choose one of two:",
        sprintf("  module = \"%s\"  load one branch. Everything above it is joined automatically, which is the usual answer.", l1),
        sprintf("  nomerge = TRUE with module = \"%s\"  load it without its ancestors.", l1)),
        call = call, stata_rc = 459L)
    }
  }

  if (alldecl) {
    src1 <- if (length(unique(srcs)) == 1L) srcs[[1]] else "mixed"
    # merge = FALSE: every requested module, as read (upstream's contract shape)
    if (isTRUE(as_list)) {
      ex <- list(mergeplan = "", mergespec_source = src1,
                 modules = paste(modules, collapse = " "), filename1 = files[1])
      frames <- lapply(modules, function(m) stamp(dl_add_provenance(read_mod(m), ctry, year), fname(m), ex))
      names(frames) <- modules
      return(stamp(frames, files, ex))
    }
    # A declaration is a claim, so a declared (yaml / char) base's keys are
    # checked even when nothing is joined; the legacy table's are not, because
    # it is a guess about data that never declared itself.
    if (isTRUE(nomerge) || length(modules) == 1L) {
      plan <- dl_plan_modules(vdir, file, modules)
      base <- plan$base
      bdf <- read_mod(base)
      if (plan$specs[[base]]$source %in% c("yaml", "char")) {
        dl_check_base_keys(bdf, base, plan$specs[[base]]$keys, dl_module_file(vdir, file, base))
      }
      ex <- list(mergeplan = if (length(modules) == 1L) base else "",
                 mergespec_source = plan$source,
                 modules = paste(modules, collapse = " "), filename1 = fname(base))
      others <- setdiff(modules, base)
      if (length(others)) {
        say(sprintf("note: nomerge -- loaded %s alone. Not joined: %s. Load one of those instead with module, or drop nomerge to have them joined onto %s.",
                    base, paste(others, collapse = " "), base))
      }
      return(stamp(dl_add_provenance(bdf, ctry, year), fname(base), ex))
    }
    out <- dl_mergeplan(vdir, file, modules, nowarning = nowarning, verbose = verbose)
    mp <- attr(out, "datalib_mergeplan")
    attr(out, "datalib_mergeplan") <- NULL
    ex <- list(mergeplan = mp$plan, mergespec_source = mp$spec_source,
               modules = paste(modules, collapse = " "),
               filename1 = fname(mp$base), base = mp$base,
               unmatched = mp$unmatched, rows = mp$rows)
    return(stamp(dl_add_provenance(out, ctry, year), files, ex))
  }

  # ---- undeclared modules: the legacy path ----
  undecl <- modules[!vapply(specs, function(s) nzchar(s$level), logical(1))]
  ex <- list(mergeplan = "", mergespec_source = "none",
             modules = paste(modules, collapse = " "), filename1 = fname(modules[1]))
  if (isTRUE(as_list)) {
    frames <- lapply(modules, function(m) stamp(dl_add_provenance(read_mod(m), ctry, year), fname(m), ex))
    names(frames) <- modules
    return(stamp(frames, unname(vapply(modules, fname, "")), ex))
  }
  if (length(modules) == 1L) {
    return(stamp(dl_add_provenance(read_mod(modules), ctry, year), fname(modules), ex))
  }
  err_input(dl_lines(
    sprintf("Cannot merge: module(s) %s declare no structure: no module_schema: entry in datalib.yaml, no datalib_* characteristics on the file, and not one of the legacy families.",
            paste(undecl, collapse = " ")),
    "Without declared keys the only join available is by row order, which this package does not do. Load one module with module = \"NAME\", or declare the structure in the vintage's datalib.yaml."),
    call = call)
}

# What a vintage's Data/Stata holds, said after a load that found nothing to
# open (#245): the lines after the one naming what was looked for. One wording
# in all three legs (_dl_dtalist.ado, load.py _dta_listing); only the call in
# the hint is R's own. Every file ending in .dta in any case (AFHR70FL.DTA is
# one), none whose name starts with "."; byte order, as Stata's -: list sort-
# and Python's sorted(); ten named at most. The hint names the first file that
# no module opens: neither <stem>.dta nor <stem>_<anything>.dta.
dl_dta_listing <- function(sdir, stem) {
  f <- if (dir.exists(sdir)) list.files(sdir) else character()
  f <- f[file_test("-f", file.path(sdir, f))]
  f <- sort(f[grepl("[.]dta$", f, ignore.case = TRUE)], method = "radix")
  n <- length(f)
  listing <- if (!n) "It holds no .dta files." else
    sprintf("It holds %d .dta %s: %s%s.", n, if (n == 1L) "file" else "files",
            paste(utils::head(f, 10L), collapse = ", "),
            if (n > 10L) sprintf(", and %d more", n - 10L) else "")
  lf <- tolower(f)
  lstem <- tolower(stem)
  odd <- f[lf != paste0(lstem, ".dta") & !startsWith(lf, paste0(lstem, "_"))]
  c(listing, if (length(odd))
    sprintf("To open a file not named %s_<module>.dta, give its name: filename = \"%s\"", stem, odd[1]))
}

# The note printed when module is omitted and the vintage lacks some of the
# registry's default modules. One wording in all three legs (_dtlb_load.ado,
# load.py).
dl_registry_note <- function(clct, regmods, have, miss) {
  sprintf("note: the %s registry loads %d modules by default; this vintage has %d (%s). Not found: %s.",
          clct, length(regmods), length(have), paste(have, collapse = " "),
          paste(miss, collapse = " "))
}

# The registry modules the default leaves out that the vintage has.
dl_registry_extra_note <- function(clct, default, extra) {
  sprintf("note: the %s default is %s; this vintage also has %s, loaded only when you name them.",
          clct, paste(default, collapse = " "), paste(extra, collapse = " "))
}

# A record counter the registry names (IPUMS serial = _n-1 in each file) is
# announced whenever it is loaded; its values are left as they are.
dl_counter_note <- function(clct, var, keys_hh) {
  sprintf("note: %s is a record counter (each %s file numbers its own rows), not an identifier: never join on it. %s households are identified by %s.",
          var, clct, clct, paste(keys_hh, collapse = " "))
}

# The registry join -- upstream's contract merge (unicef-drp/datalib-unicef-dev
# @ v0.9.33 (a66b6b6) r/R/datalib_load.R), for an adaptation of a registered
# collection whose vintage declares nothing about its modules:
#   * every module must be one the collection ships;
#   * a person module whose registry linevar is not line_number has it renamed
#     to line_number (the single documented normalization);
#   * keys are validated per module (present, never missing, unique) before
#     anything is joined;
#   * person modules chain 1:1 on keys_person, then household modules attach
#     m:1 on keys_hh, both OUTER: unmatched rows on either side are kept;
#   * registry contract 2: a birth module (IPUMS bh, several rows per woman)
#     is the base of its own join, households attached m:1; asked for with a
#     person module it is refused before anything is read (_dtlb_mergeplan
#     rc 198, load.py InvalidArgumentError), and a record counter the registry
#     names (IPUMS serial) is announced whenever it is loaded.
dl_registry_load <- function(modules, reg, clct, read_mod, fname, stamp, ctry, year,
                             as_list = FALSE, nomerge = FALSE, nowarning = FALSE,
                             call = sys.call(-1)) {
  unknown <- setdiff(modules, names(reg$modules))
  if (length(unknown)) {
    err_input(sprintf("module %s is not part of collection %s (expected one of: %s).",
                      paste(unknown, collapse = ", "), clct,
                      paste(names(reg$modules), collapse = ", ")), call = call)
  }
  keys_person <- as.character(unlist(reg$keys_person))
  keys_hh <- as.character(unlist(reg$keys_hh))
  keys_birth <- as.character(unlist(reg$keys_birth))
  lvl <- vapply(modules, function(m) as.character(reg$modules[[m]]$level), "")
  keys_of <- function(m) switch(lvl[[m]], person = keys_person, birth = keys_birth, keys_hh)

  births <- modules[lvl == "birth"]
  persons <- modules[lvl == "person"]
  if (length(births) && (length(persons) || length(births) > 1L)) {
    b1 <- births[1]
    others <- c(persons, births[-1])
    o <- paste(others, collapse = " ")
    hh_mods <- names(reg$modules)[vapply(names(reg$modules), function(m)
      identical(as.character(reg$modules[[m]]$level), "hh"), logical(1))]
    err_input(dl_lines(
      sprintf("%s is one row per birth -- several per woman -- and %s %s not, so joining them would repeat each row of %s once per birth. The %s registry does not join them.",
              b1, o, if (length(others) == 1L) "is" else "are", o, clct),
      sprintf("Load %s alone, or with %s to attach the household. For the mother's variables, load her person module on its own and join it many-to-one on %s: in %s, line_number is the mother's line (%s).",
              b1, paste(hh_mods, collapse = " "), paste(keys_person, collapse = " "),
              b1, as.character(reg$modules[[b1]]$linevar %||% "line_number"))),
      call = call, stata_rc = 198L)
  }

  frames <- lapply(modules, function(m) {
    d <- read_mod(m)
    lv <- reg$modules[[m]]$linevar
    if (lvl[[m]] %in% c("person", "birth") && !is.null(lv) && !identical(lv, "line_number") &&
        lv %in% names(d) && !("line_number" %in% names(d))) {
      names(d)[names(d) == lv] <- "line_number"
    }
    dl_add_provenance(d, ctry, year)
  })
  names(frames) <- modules
  files <- unname(vapply(modules, fname, ""))
  ordered <- c(modules[lvl == "person"], modules[lvl == "birth"], modules[lvl == "hh"])
  # _dtlb_load.ado: a record counter is announced, never altered.
  for (v in reg$record_counters) {
    if (any(vapply(frames, function(d) v %in% names(d), logical(1)))) {
      message(dl_counter_note(clct, v, keys_hh))
    }
  }
  ex <- list(mergeplan = "", mergespec_source = "registry",
             modules = paste(modules, collapse = " "), filename1 = fname(ordered[1]))

  if (isTRUE(as_list)) {
    out <- lapply(modules, function(m) stamp(frames[[m]], fname(m), ex))
    names(out) <- modules
    return(stamp(out, files, ex))
  }
  if (isTRUE(nomerge) || length(frames) == 1L) {
    base <- ordered[1]
    others <- setdiff(modules, base)
    if (length(others)) {
      message(sprintf("note: nomerge -- loaded %s alone. Not joined: %s. Load one of those instead with module, or drop nomerge to have them joined onto %s.",
                      base, paste(others, collapse = " "), base))
    }
    return(stamp(frames[[base]], fname(base),
                 utils::modifyList(ex, list(mergeplan = if (length(frames) == 1L) base else ""))))
  }

  for (m in ordered) {
    keys <- keys_of(m)
    df <- frames[[m]]
    miss <- setdiff(keys, names(df))
    if (length(miss)) {
      err_mergekey(sprintf(
        "Cannot merge: key variable(s) %s missing in module %s. Drop that module from module or use merge = FALSE.",
        paste(miss, collapse = ", "), m), call = call, stata_rc = 111L)
    }
    if (!dl_keys_unique(df, keys)) {
      err_mergekey(sprintf(
        "Cannot merge: keys (%s) do not uniquely identify rows of module %s (missing or duplicated identifiers in the data). Drop that module from module or use merge = FALSE.",
        paste(keys, collapse = " "), m), call = call, stata_rc = 459L)
    }
  }
  persons <- ordered[lvl[ordered] == "person"]
  hhs <- ordered[lvl[ordered] == "hh"]
  out <- frames[[ordered[1]]]
  for (m in persons[-1]) out <- dl_merge_outer(out, frames[[m]], keys_person)
  for (m in setdiff(hhs, ordered[1])) out <- dl_merge_outer(out, frames[[m]], keys_hh)
  kfin <- if (length(births)) keys_birth else keys_person
  front <- intersect(c("ctrycode", "year", "source", kfin, keys_hh), names(out))
  out <- out[, c(front, setdiff(names(out), front)), drop = FALSE]
  rownames(out) <- NULL

  plan <- paste(ordered, collapse = " <- ")
  if (!isTRUE(nowarning)) {
    message(sprintf("  joined %s on the %s registry keys (outer): %d rows", plan, clct, nrow(out)))
  }
  stamp(out, files, utils::modifyList(ex, list(mergeplan = plan)))
}
