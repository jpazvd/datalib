# datalib (Stata)

Deposit, find, load and validate survey microdata kept in the IHSN folder
standard. This is the Stata member of the `datalib` family (Stata / Python / R).
A library is a folder tree: one folder per country or territory, one per survey,
one per vintage. Master vintages hold the data as received and are never
changed. Adaptation (harmonized) vintages sit in folders of their own beside
them. One command, `datalib`, reads, deposits and validates them, with the same
option names and values as the Python and R legs. See
[`../00_documentation/taxonomy.md`](../00_documentation/taxonomy.md) for the
shared specification.

## Install

```stata
net install datalib, from(https://raw.githubusercontent.com/jpazvd/datalib/main/)
```

What each part needs, as [`../datalib.pkg`](../datalib.pkg) states it:

- Stata 15 or newer for `datalib` itself.
- Stata 16 or newer for the catalogue and everything built on it, and for
  loading a vintage that describes its own modules.
- `datalib clone` needs Stata 16 or newer with Python configured
  (`python query`). It uses the Python standard library only.

`datalib list` also declares version 16, and bare `datalib` runs it.

The package installs 89 files. The YAML parser kept in `src/y/` is not one of
them. `yaml` is an **optional dependency**: `datalib` reads a vintage's
`datalib.yaml` without it, and uses it for richer catalogue metadata when it is
there. `datalib` refuses a `yaml` older than 2.0.0 rather than read its answers.

```stata
net install yaml, from(https://raw.githubusercontent.com/jpazvd/yaml/main/src/)
```

## Point it at a library

`datalib root` (also callable as `datalib_root`) resolves the library root in a
fixed order. Stages 1-5 **do not touch the disk**:

| # | Stage (`r(source_stage)`) | Where it comes from |
|---|---|---|
| 1 | `argument` | `root()`; on the front door, `library()` |
| 2 | `global` | `${datalib}` |
| 3 | `env` | `DATALIB_ROOT` |
| 4 | `config_generic` | the `datalib:` key of `~/.config/user_config.yml` |
| 5 | `config_package` | the same key of `~/.config/datalib_config.yml` |
| 6 | `discovered` | `candidates()`, then the working directory and up to three of its parents, then `~/datalib` and `~/.datalib/library` |
| 7 | `demo` | a demo library you built at `~/.datalib/demo`; failing that, an `examples/demo_library` folder located relative to the installed code |

That is the order of `datalib root` called on its own. The front door
(`datalib`, `datalib get`) changes it in one place: with no `library()` and
`${datalib}` empty, it first runs `getuserconfig`, which fills `${datalib}`
from the `datalib:` key of your configuration file. There, a root in the
configuration file beats `DATALIB_ROOT`, and `r(source_stage)` reports it as
`global`.

The first non-empty candidate in stages 1-5 wins and is returned as typed. A
configured archive that is momentarily unreachable fails when a file is opened,
rather than resolving somewhere else. A configuration file that exists but has
no block for your username, or a block with no `datalib:` key, is an error, not
an empty stage.

Stages 6 and 7 run only when stages 1-5 give nothing. A folder counts as a
library if it is named `datalib`, carries a `.datalib` marker, or holds a
`CCC/CCC_*` pair; each place is tried as `<place>/datalib` first, then as
itself. Both stages announce the library they picked, and neither fills
`${datalib}`. Both are refused in batch runs unless you add `discover`.
`nodiscover` stops after stage 5. No demo library ships with the package:
build one with `datalib makelib` (see **Practice library** below).

```stata
datalib root, root(L:/datalib) set        // pin it for the session (fills ${datalib})
datalib root                              // where did the root come from?
return list                               // r(root), r(source_stage), r(descended)
datalib root, find                        // also check the candidates on disk
datalib root, require(configured)         // stop unless the root was configured
datalib, country(BRA) year(2019) survey(MICS) library(D:/datalib) clear   // also fills ${datalib} for the session
```

`find` checks each configured candidate against the disk and may descend into
`<candidate>/datalib` (`r(descended)=1`). A candidate that is set but is not a
library is an error naming it; it is never replaced by a later stage.

**Configuration file.** Optional. `datalib config` is the Stata spelling of the
R and Python `datalib_config` / `datalib.config`; it passes most options to
`getuserconfig`, which stays callable.

```stata
datalib config                            // read the file; fills ${datalib} when it is empty
datalib config, create root(L:/datalib)   // write your block to ~/.config/user_config.yml
datalib config, edit                      // open it
datalib config, list                      // every config file, which root wins, the package version
datalib config, libraries                 // the libraries: block as data (frame dtlb_cfglibs)
datalib config, clearcache                // empty the per-user catalogue cache
datalib config, retryvolumes              // forget drives recorded as unreachable
datalib config, libraryid root(L:/datalib)   // give an existing library its id
```

`create` is additive. It appends your block and never rewrites one that
exists; with no `root()` the `datalib:` key is written commented out. Blocks are
keyed by username. A `libraries:` block, naming further archives by alias, is
read only from `datalib_config.yml`. The catalogue cache lives in
`~/.datalib/catalog_cache` unless a `catalog_cache:` key or the
`$datalib_catalog_cache` global names another folder.

`DATALIB_CONFIG` pins one file and turns the fallback off. `DATALIB_CONFIG_DIR`
moves the search to another folder. Stata cannot set an environment variable
in a session, so `config()` and `configdir()` on `datalib root`,
`datalib config` and `getuserconfig` do the same job.

**Which commands read which stages.** Only the front door (`datalib`,
`datalib get`) reads all seven, with the configuration file read before
`DATALIB_ROOT` (above). `datalib clone` reads stages 1-5 and never
discovers. `list`, `study`, `countries`, `surveys`, `vintages`,
`adaptations`, `files`, `catalog`, `create`, `resolve` and `load` read
`root()` (or `library()` where they take it), then `${datalib}`, then
`DATALIB_ROOT`; they do not read the configuration files. `datalib browse`
resolves `library()` through `datalib root, find set`, and otherwise reads
`${datalib}`. `datalib put` reads `root()` (alias `path()`) and then
`${datalib}`. `datalib check` needs `path()`. If your root is only in a
configuration file, run `datalib config` or a front-door call first: each fills
`${datalib}`.

## Use

```stata
* load by coordinates: the latest master vintage, announced
datalib get, country(BRA) year(2019) survey(MICS) clear
datalib, country(BRA) year(2019) survey(MICS) clear     // the same call

* an adaptation: name its collection
datalib, country(ZWE) year(2019) survey(MICS) collection(HLT) module(household adult) clear

* deposit the data in memory (builds the IHSN folder, validates)
sysuse auto, clear
datalib put, country(BRA) year(2023) survey(SAEB) root(L:/datalib)

* validate the archive
datalib check, path(L:/datalib)

* keep local copies of library files, each checked against the manifest
datalib clone, paths("WLD_2023_TIMSS_v01_M/Data/Original") to("data/_datalib/datalib-edu") root("L:/datalib-edu")
```

**The three verbs.**

- `datalib get` is the front door: `datalib get, ...` is exactly `datalib, ...`.
  Load options: `country()`, `year()`, `survey()`, `module()`, `collection()`,
  `vm()`, `va()`, `latest`, `master`, `adaptation`, `wrk`, `filename()`,
  `nomerge`, `nowarning`, `clear`, `library()`.
  - A full specification (country, year and survey) loads the latest master.
    If the survey has no master and exactly one adaptation collection, that
    adaptation loads and the call says so; `r(kind)` and `r(collection)`
    record which. With several collections it is an error, and so it is with
    `master` ("a master or nothing").
  - `collection()` asks for an adaptation; `adaptation` alone asks for
    collection `HLT`. `master` together with either is an error.
  - An omitted `vm()`/`va()` loads the latest vintage and says so, so a log
    records which delivery produced the numbers. If the survey has a working
    vintage `vWRK`, an omitted `vm()` loads that instead, with a louder
    notice. `1`, `01`, `v01` and `V01` mean the same, as do `wrk` and `vWRK`;
    the `wrk` option asks for the working vintage explicitly.
  - `nomerge` loads the finest module alone and names the others;
    `nowarning` drops the join report.
  - A partial specification is a search: `datalib, country(BRA)` lists what
    matches. A load option without a full specification is an error naming
    what is missing. Bare `datalib` runs `datalib list`; `datalib, nav` opens
    the folder navigator.
- `datalib put` deposits the data in memory, or a file with `using`. Options:
  `country()`, `year()`, `survey()`, `module()`, `collection()`, `vm()` and
  `va()` (both default to 1), `root()`, `original()`, `overwrite`, `nostrict`.
  With no `collection()` it writes a master, and `original()` copies the raw
  file into `Data/Original`. An existing file is refused (error 602) unless
  you add `overwrite`: publish a new vintage with `vm()`/`va()` instead. The
  result is then validated, and a violation is error 459. A library whose
  marker carries `readonly: 1` is refused. It writes no metadata files (only
  the Python leg writes DDI and Dublin Core). Returns `r(target)`,
  `r(version)`, `r(kind)`. Aliases: `path()` for `root()`, `replace` for
  `overwrite`, `nocheck` for `nostrict`.
- `datalib check, path()` validates the tree: survey folder names, vintage
  names, the required subfolders, master and adaptation files kept apart, and
  at least one master per survey. `country()` and `survey()` (the survey
  folder name, `CCC_YYYY_SSSS`) narrow it. Returns `r(violations)`,
  `r(surveys)`, `r(master)`, `r(harmonized)`.

**Local copies.** `datalib clone` copies each file to a `.part`, hashes it
(SHA-256) against the library's manifest row, and renames it only on a match.
Options: `paths()`, `to()`, `root()`, `manifest()` (default: the
`DATALIB_MANIFEST` environment variable), `verify(sha256|size)`,
`unrecorded`. A failure is error 459. The report is frame `dtlb_clone`; counts
are in `r(n)`, `r(n_kept)`, `r(n_copied)`, `r(n_failed)`.

**Find what is there.**

| Command | Answers |
|---|---|
| `datalib list` | what the library holds: views `country` (default), `survey`, `products`, `vintages`; filters such as `countrycode()`, `surveycode()`, `year()`, `kind()` |
| `datalib study` | a fact sheet for one vintage |
| `datalib countries` | `r(countries)`, `r(n)` |
| `datalib surveys, country()` | `r(surveys)`, `r(latest_year)`, `r(latest_survey)` |
| `datalib vintages` | `r(masters)`, `r(latest_master)`, `r(adaptations)`, and one row per vintage |
| `datalib adaptations` | `r(collections)`, `r(n)` |
| `datalib files` | the files in one section of a vintage: `section(data\|data-original\|data-r\|data-other\|data-dat\|doc\|programs)`, `pattern()` |
| `datalib catalog, clear` | the saved catalogue as a dataset, one row per survey-vintage; it never scans: `refresh` scans the library again and saves the result |
| `datalib browse` | deprecated: use `datalib list` |

**Contract verbs.** `datalib resolve` and `datalib load` take the contract
names shared with R and Python: `kind(master|adaptation)`, `collection()`,
`master_version()`, `adaptation_version()`, `root()`. `datalib load` also
takes `modules()`, `filename()`, `nomerge` and `clear`.

- `datalib resolve` returns paths only (`r(vintage_folder)`, `r(data_stata)`,
  `r(doc)`, ...) and reads no data. It defaults to `kind(adaptation)` with
  collection `HLT`.
- `datalib load` loads the latest master unless you name a `collection()` or
  `kind(adaptation)`.

**Add to a library.** `datalib create` plans a vintage folder and its
subfolders, and only reports unless you add `create`; `plan()` picks the
folder plan. `datalib put` and `datalib check` are above.

**Afterwards.** `datalib whence` reports the provenance a loaded dataset
carries about itself.

**Practice library.** `datalib makelib` writes a synthetic library (no real
microdata). `path()` defaults to `datalib` in the working directory, which
discovery then finds; `families()` picks the survey shapes.

```stata
datalib makelib, families(demo) path(mydemo)
datalib root, root(mydemo) set
datalib, country(XAA) year(2015) survey(XHS) clear
```

**Any folder tree.** `datalib, explorer` and `datalib, index` walk a tree that
does not follow the folder standard. They are options, not subcommands, because
they run outside the library rules. `index` replaces the data in memory with
one row per file, and saves the walk; `datalib, index use` reads a saved walk
back, on this machine or another, instead of walking again.

**Also installed.** `nada` (a NADA catalogue client), `ibge` (IBGE PNAD and
PNADC import), `getuserconfig`, and the `_dtlb_*` helpers that the commands
above call.

## Help

`help datalib` is the full reference. Every command has its own help file:

- [`datalib`](src/d/datalib.sthlp), [`datalib_api`](src/d/datalib_api.sthlp)
  (resolve, load, catalog, countries, surveys, vintages, adaptations, files,
  create, config)
- [`datalib_root`](src/d/datalib_root.sthlp),
  [`datalib_config`](src/d/datalib_config.sthlp),
  [`getuserconfig`](src/g/getuserconfig.sthlp)
- [`datalib_list`](src/d/datalib_list.sthlp),
  [`datalib_study`](src/d/datalib_study.sthlp),
  [`datalib_browse`](src/d/datalib_browse.sthlp),
  [`datalib_whence`](src/d/datalib_whence.sthlp)
- [`datalib_create`](src/d/datalib_create.sthlp),
  [`datalib_makelib`](src/d/datalib_makelib.sthlp),
  [`datalib_clone`](src/d/datalib_clone.sthlp)
- [`datalib_explorer`](src/d/datalib_explorer.sthlp),
  [`datalib_index`](src/d/datalib_index.sthlp)
- [`_dtlb_put`](src/_/_dtlb_put.sthlp), [`_dtlb_check`](src/_/_dtlb_check.sthlp),
  [`_dtlb_load`](src/_/_dtlb_load.sthlp) (how modules are joined)
- [`nada`](src/n/nada.sthlp), [`ibge`](src/i/ibge.sthlp)

Every option of every public command, in all three languages, is listed in
[`../config/surface.yml`](../config/surface.yml).

## Test

Run from the repository root:

```stata
do qa/run_tests.do              // every suite; appends the result to qa/test_history.txt
do qa/run_tests.do SMOKE        // one suite by name; the history is not touched
do qa/run_tests.do LIST         // the suites and their families
```

```powershell
# Acceptance: installs the package into a throwaway folder, then uses it.
# Name your Stata executable: the default path will not exist on most machines.
powershell -File qa/verify_install.ps1 -Stata "<path to your Stata executable, e.g. StataMP-64.exe>"
```

Sixteen suites run behind one runner. A suite is green only if its log carries
the completion sentinel. CI cannot run Stata: it checks instead that the last
record in [`../qa/test_history.txt`](../qa/test_history.txt) matches
`VERSION`, is `GATE GREEN`, ran `INSTALL` and left no suite unfinished. See
[`../qa/TESTING_GUIDE.md`](../qa/TESTING_GUIDE.md).

## Version

This leg's version is the repository's `VERSION` file, which all three legs
share. It is repeated in `d Version` in [`../datalib.pkg`](../datalib.pkg) and
[`../stata.toc`](../stata.toc).

`python/tests/test_version.py` fails when either manifest disagrees with
`VERSION`. Each command also carries its own version, in the `*!` line at the
top of its `.ado` and in `{right:Version ...}` in its `.sthlp`. Commands may
differ from the package version, but the same test requires each `.ado` and
its `.sthlp` to agree, apart from a short listed set of exceptions.
`datalib config, list` prints both, on two rows. `package` is the package
version: for an installed copy, the `d Version` line that `net install` recorded
in `stata.trk` (what `ado describe datalib` shows); for a checkout on the
adopath, `VERSION`. `datalib.ado` is that file's own stamp and path, which is
what `which datalib` prints. To ask which release is installed, read `package`
or `ado describe datalib`, not `which`. Since 2.3.0 a file changed in a
release is stamped once, with that release's number (a command that versions
on its own, such as `ibge`, gets its own next number instead), and a file left
alone keeps its older stamp. Releases before 2.3.0 could ship a stamp above the
package (2.2.1 shipped `datalib.ado` v2.2.3).

## Divergences

Where this leg departs from the upstream code it was ported from (rows 1-9),
and where the Python and R legs differ from it (rows P, R and K), is recorded
in `internal/divergence_register.md`, with the reason for each. The register is
in the development repository only, not the public mirror.

## Shared documents

- [`../README.md`](../README.md): overview, quick start, folder convention
- [`../00_documentation/taxonomy.md`](../00_documentation/taxonomy.md): the folder and naming specification
- [`../config/surface.yml`](../config/surface.yml): every option, all three languages
- [`../config/folderplan.yml`](../config/folderplan.yml): what a vintage folder contains
- [`../examples/stata/example_get_put_check.do`](../examples/stata/example_get_put_check.do): runnable example
- [`../CHANGELOG.md`](../CHANGELOG.md): what changed and why
