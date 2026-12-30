# datalib (R)

Access the IHSN-organized survey microdata archive. This is the R member of the
`datalib` cross-language family (Stata / Python / R). A library is a folder
tree: one folder per country or territory, one per survey, one per vintage.
Master vintages hold the data as received and are never changed. Adaptation
(harmonized) vintages sit in folders of their own beside them. The R functions
read, deposit and validate them with the same argument names and values as the
Stata and Python legs. See
[`../00_documentation/taxonomy.md`](../00_documentation/taxonomy.md) for the
shared specification.

## Install

The package is not on CRAN. Source it from a clone:

```r
# R (from a clone; packaging in progress)
for (f in list.files("R/R", pattern = "[.]R$", full.names = TRUE)) source(f)   # run from the repo root
```

Requires `haven`, `yaml` and `fs` (the `Imports` in
[`DESCRIPTION`](DESCRIPTION)). `datalib_clone()` also needs R 4.5 or newer
(for `tools::sha256sum()`) or the `digest` package.

When the code is sourced rather than installed, tell it where the collection
registry is. Every adaptation load that does not name a `filename` reads it,
and without it the load stops with `datalib_error_config_missing`:

```r
options(datalib.collections.path = "R/inst/collections.yml")   # from the repo root
```

## Configure

The archive root resolves in a fixed order, and **without touching the disk**:

| # | Stage (`source_stage`) | Where it comes from |
|---|---|---|
| 1 | `argument` | `root = "L:/datalib"` passed to any call |
| 2 | `env` | `DATALIB_ROOT` |
| 3 | `option` | `options(datalib.root = "L:/datalib")` |
| 4 | `config_generic` | the `datalib:` key of `~/.config/user_config.yml` |
| 5 | `config_package` | the same key of `~/.config/datalib_config.yml` |

`~` is `USERPROFILE` when it is set, as in Stata, and `HOME` otherwise. The
first non-empty candidate wins. It is normalised with `fs::path_norm()` but not
probed: a configured archive that is momentarily unreachable fails when a file
is opened, rather than resolving somewhere else. The two configuration files
are read block by block, keyed by your user name (`Sys.info()[["user"]]`): the
root comes from the first whose block carries a non-empty `datalib:` key. R has
no global, discovery or demo stage; those are Stata's.

This leg **reads** those files; it does not write them. Authoring is opt-in and
lives on the Stata side (`datalib config, create` / `edit`). The file is two
lines; writing it by hand is equally fine.

```r
Sys.setenv(DATALIB_ROOT = "L:/datalib")   # or pass root = "L:/datalib" to any call

datalib_root()                   # the root, as a normalised path
datalib_root(report = TRUE)      # list(root, source_stage, source_file)
datalib_config()                 # your block, as a list ($datalib, $file, ...)
```

With nothing set, `datalib_root()` stops with class `datalib_error_root_unset`,
and the message says what to set. `datalib_config()` stops with
`datalib_error_config_missing` when there is no file, and with
`datalib_error_user_missing` when no file has a block for you.

`DATALIB_CONFIG` pins one file and turns the fallback off;
`DATALIB_CONFIG_DIR` moves the search elsewhere. The `config` and `configdir`
arguments of `datalib_root()` and `datalib_config()` do the same for one call.

## Use

```r
# load: the latest master vintage, announced
df <- datalib_get(country = "BRA", year = 2019, survey = "MICS")
df <- datalib(country = "BRA", year = 2019, survey = "MICS")   # the same function

# an adaptation: name its collection
df <- datalib(country = "ZWE", year = 2019, survey = "MICS",
              collection = "HLT", module = c("household", "adult"))

# deposit a data.frame (builds the IHSN folder, validates)
target <- datalib_put(df, country = "BRA", year = 2023, survey = "SAEB",
                      root = "L:/datalib")

# validate the archive
violations <- datalib_check(root = "L:/datalib")   # character(0) means conformant

# keep local copies of library files, each checked against the manifest
report <- datalib_clone("WLD_2023_TIMSS_v01_M/Data/Original",
                        to = "data/_datalib/datalib-edu", root = "L:/datalib-edu")
```

**The three verbs.**

- `datalib_get()` is `datalib()`, the front door: the same function object.
  `datalib(country, year, survey, module, collection, vm, va, latest, root,
  master, adaptation, wrk, filename, nomerge, nowarning)`.
  - `country`, `year` and `survey` are all required. A load argument without
    them is an error naming what is missing.
  - Master first: with no `collection`, the latest master loads. If the survey
    has no master and exactly one adaptation collection, that adaptation loads
    and the call says so. `collection` asks for an adaptation; `adaptation =
    TRUE` alone asks for `"HLT"`.
  - `vm`/`va` default to the latest vintage, announced, so a log records which
    delivery produced the numbers. If the survey has a working vintage
    `vWRK`, an omitted `vm` loads that instead. `1`, `"01"`, `"v01"`, `"V01"`
    mean the same, as do `"wrk"` and `"WRK"`; `wrk = TRUE` asks for the
    working vintage explicitly.
  - `nomerge = TRUE` loads the finest module alone; `nowarning = TRUE` drops
    the joining table. `root` is Stata's `library()`.
  - The result is a data.frame. Provenance is in its attributes:
    `datalib_idno`, `datalib_source`, `datalib_loaded`, `datalib_pkgversion`,
    `datalib_root`, `datalib_relpath` and `datalib_library_id` (which find
    the same vintage on another machine), `datalib_files` and
    `datalib` (Stata's `r()`).
- `datalib_put(data, country, year, survey, module, collection, vm = 1, va = 1,
  root, overwrite = FALSE, strict = TRUE)` writes `Data/Stata/<vintage>[_<module>].dta`
  and returns its path. With no `collection` it writes a master. An existing
  file is an error unless `overwrite = TRUE`: bump `vm`/`va` instead. With
  `strict = TRUE` the survey is then validated, and a violation is an error.
  It writes no metadata files (only the Python leg writes DDI and Dublin
  Core), and it has no `original` argument.
- `datalib_check(root, country, survey)` returns the violations as a character
  vector. `survey` is the survey folder name (`"BRA_2023_SAEB"`).

**Local copies.** `datalib_clone(paths, to, root, manifest, verify =
c("sha256", "size"), unrecorded = FALSE)`. Each file is copied to a `.part`,
hashed against the library's manifest row, and renamed only on a match.
`manifest` defaults to the `DATALIB_MANIFEST` environment variable. It returns,
invisibly, a data.frame with `path`, `status`, `check`, `reason`, `local` and
`bytes`. If any file failed, it stops with class `datalib_error_integrity`,
whose `result` field holds that report.

The contract-v1 functions carry the same names as the Stata commands. The
enumerators print the receipt the Stata command prints, through `message()`:

```r
datalib_countries()                              # data.frame: country
datalib_surveys("KEN")                           # country, year, survey, folder
datalib_vintages("BRA", 2015, "PNAD")            # folder, kind, master_version, ..., is_latest
datalib_adaptations("ZWE", 2019, "MICS")         # collection, master_version, ...
datalib_resolve("ZWE", 2019, "MICS")$data_stata  # paths only, no data read
datalib_files("ZWE", 2019, "MICS", section = "doc")
datalib_load("ZWE", 2019, "MICS", collection = "HLT",
             modules = c("household", "adult"))  # joined on registry keys
datalib_load("ZWE", 2019, "MICS", collection = "HLT",
             merge = FALSE, verbose = FALSE)      # named list of data.frames, silent
```

- `datalib_resolve()` defaults to `kind = "adaptation"` with collection
  `"HLT"`, and checks that the vintage folder exists. It returns a named list:
  the resolved coordinates (`root`, `country`, `year`, `survey`, `kind`,
  `collection`, `master_version`, `adaptation_version`), the folder names
  (`survey_folder`, `vintage_folder`, `file_stem`), and the paths (`path`,
  `data_stata`, `data_original`, `data_r`, `data_other`, `data_dat`, `doc`,
  `programs`).
- `datalib_files()` takes the same arguments plus `section` (`"data"`,
  `"data-original"`, `"data-r"`, `"data-other"`, `"data-dat"`, `"doc"`,
  `"programs"`) and `pattern`.
- `datalib_load(country, year, survey, modules, collection, kind,
  master_version, adaptation_version, filename, merge, root, verbose)` is
  master-first: adaptation only when a `collection` or `kind = "adaptation"`
  is given.
- Silence any receipt with `suppressMessages()`, the R spelling of Stata's
  `quietly`; `datalib_load(verbose = FALSE)` does the same.

**The saved catalogue and index** (2.4.0). These read what Stata's `datalib
catalog` and `datalib, index` saved. Nothing is scanned or walked here.

```r
df <- datalib_catalog(root = "L:/datalib")             # one row per vintage
df <- datalib_catalog("XAA", root = "L:/datalib")      # one country of it
df <- datalib_catalog(using = "host-a/catalog.csv", root = "D:/lib")
ix <- datalib_index(use = TRUE, root = "L:/datalib")   # one row per file
ix <- datalib_index("XAA", use = TRUE, root = "L:/datalib")   # a subtree
attr(df, "datalib")                                    # where the rows came from
```

- `datalib_catalog(country, root, refresh, using)` reads the copy saved
  beside the library (`.datalib/catalog.csv`). If that copy is missing or
  older, it reads your own copy under `catalog_cache`, but only when that copy
  can show it describes this library. `abspath` is each vintage's folder on
  this machine.
- `datalib_index(path, root, use, using)` reads the newest complete saved
  walk. It reads a partial walk only when no complete one can be read, and
  then says it is partial.
- `using` reads a file saved on another machine. The file is checked against
  its `.yml` sidecar and placed under a folder here that holds the same
  library: `root`, the configured root, or your `libraries:` block. When no
  folder qualifies, it stops and names the host and root the file records.
- With no saved copy, it stops and names the Stata command that makes one.
  `refresh = TRUE`, or an index without `use`, does the same, because R does
  not scan or walk yet.

**Older names.** `dl_put()` and `dl_check()` are the same functions as
`datalib_put()` and `datalib_check()`; `dl_clone()` takes the same arguments
as `datalib_clone()` and calls it. `dl_root()` calls `datalib_root()` and
returns the path with forward slashes and no trailing separator. `dl_get()`
keeps its original defaults: `vm` and `va` pinned to 1, where `datalib_get()`
loads the latest. The path helpers
`dl_survey_id()`, `dl_version_name()`, `dl_parse_id()`, `dl_version_dir()`,
`dl_data_file()` and `dl_find_latest()` are exported too.

**Errors.** Conditions carry a class you can catch with `tryCatch()`:
`datalib_error_input`, `datalib_error_not_found`,
`datalib_error_config_missing`, `datalib_error_user_missing`,
`datalib_error_root_unset`, `datalib_error_mergekey`,
`datalib_error_integrity` (also from `datalib_catalog()` and
`datalib_index()`, when a saved copy does not match its sidecar), and from
`datalib_put()` (2.4.0)
`datalib_error_exists` (the file is already archived),
`datalib_error_unreadable` (a folder it cannot make, or a file it cannot
write) and `datalib_error_conformance` (`strict` found the tree
non-conformant). Each condition carries the Stata return code as `stata_rc`.

## Help

There are no Rd pages yet (no `R/man/`), so `?datalib_load` shows nothing. The
documentation is in the roxygen comments above each function in [`R/`](R/):
[`datalib.R`](R/datalib.R) (the front door and the three verbs),
[`config.R`](R/config.R), [`datalib_load.R`](R/datalib_load.R),
[`datalib_resolve.R`](R/datalib_resolve.R), [`datalib_files.R`](R/datalib_files.R),
[`datalib_clone.R`](R/datalib_clone.R), [`datalib_saved.R`](R/datalib_saved.R)
and the enumerators. Every argument of
every public function, in all three languages, is listed in
[`../config/surface.yml`](../config/surface.yml).

## Test

CI runs this leg on Ubuntu and Windows with `testthat`, `haven`, `yaml`, `fs`
and `withr` installed. From the repository root:

```r
testthat::test_dir("R/tests/testthat")
```

The test helper sources every file in `R/R/` when the package is not loaded,
and sets `datalib.collections.path` to `R/inst/collections.yml`. The tests read
the shared golden cases (`tests/cases_*.csv`) and the fixture library
(`tests/fixtures/library`), so they need the whole repository, not only `R/`.
CI calls this through `scripts/verify_r.R`, which is in the development
repository only.

## Version

This leg's version is the repository's `VERSION` file, which all three legs
share, repeated as `Version:` in [`DESCRIPTION`](DESCRIPTION).
`python/tests/test_version.py` fails when the two disagree. A loaded data.frame records the
version in its `datalib_pkgversion` attribute; when the code is sourced rather
than installed, that reads `"unknown"`.

## Divergences

Where this leg differs from the Stata leg, and why, is recorded in
`internal/divergence_register.md`: rows R1-R8 for R alone; P1, P2, P3, P5 and
P7, which apply to R as well as Python; K1-K7 for the collection-registry join;
L1-L4 for departures from upstream. Some rows are marked closed. The register
is in the development repository only, not the public mirror.

## Shared documents

- [`../README.md`](../README.md): overview, quick start, folder convention
- [`../00_documentation/taxonomy.md`](../00_documentation/taxonomy.md): the folder and naming specification
- [`../config/surface.yml`](../config/surface.yml): every argument, all three languages
- [`../config/folderplan.yml`](../config/folderplan.yml): what a vintage folder contains
- [`../examples/R/example_get_put_check.R`](../examples/R/example_get_put_check.R): runnable example
- [`../CHANGELOG.md`](../CHANGELOG.md): what changed and why
