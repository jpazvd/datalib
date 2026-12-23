# datalib

[![Tag](https://img.shields.io/github/v/tag/jpazvd/datalib?label=tag)](https://github.com/jpazvd/datalib/releases)
[![Stata 16+](https://img.shields.io/badge/Stata-16+-1a5276.svg)](https://www.stata.com/)
[![Python 3.9+](https://img.shields.io/badge/python-3.9+-blue.svg)](https://www.python.org/downloads/)
[![R](https://img.shields.io/badge/R-package-276DC3.svg)](https://www.r-project.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Folder standard: IHSN](https://img.shields.io/badge/folders-IHSN%20standard-0b7a75.svg)](https://www.ihsn.org/)

**Trilingual Stata, Python and R library for keeping survey microdata as a
versioned, citable asset: deposit, discover, load and validate survey-versions
in the IHSN / World Bank Microdata Library folder standard**

**`datalib` treats survey microdata the way version control treats code** —
committed, reviewed, integrity-checked, citable.

Research teams treat code as a versioned asset. Data rarely gets the same
discipline: microdata typically lives on a shared drive, in a folder named by
whoever last copied it, with its citation buried in an e-mail thread. Yet a
nationally representative survey costs millions of dollars to field while a
re-analysis costs orders of magnitude less, so the highest-leverage intervention
in empirical research is not collecting more surveys but **sustaining more
analyses per survey**.

`datalib` makes that possible by encoding the archive discipline as executable
code rather than undocumented convention. It organizes microdata in the
[IHSN](https://www.ihsn.org/) / World Bank Microdata Library folder standard —
original **master** vintages (`CCC_YYYY_SSSS_vNN_M`, immutable) kept strictly
separate from **harmonized adaptations** (`..._vNN_M_vAA_A_HHHH`) — and gives
one interface to deposit, discover, load and validate survey-versions across
countries and vintages.

`datalib` is **in production use at the World Bank and at UNICEF**, and is
published for everyone else: national statistical offices, ministries, research
institutes, and any agency standing up an archive of its own. Nothing in it is
specific to either organization — the folder standard is IHSN's, the code reads
its paths from configuration, and the two deployments differ only in what they
put on disk. Treat it as a **worked example of how to build a microdata
archive** as much as a package to install: the conventions are the point, and
they are legible whether or not you run this code.

**One vocabulary in three languages.** Every language has the same three verbs —
`get` to load a survey-version by its coordinates, `put` to deposit one under the
standard, `check` to validate an archive — with the same option names and values,
and `datalib` itself as the front door. Behind them, a scan (in Stata, for now)
records what a library holds in a catalogue saved beside the library and in a
per-user copy, so the next question is answered without walking the shares
again.

| Component | Folder | Version | Requires | README | Changelog |
|---|---|---|---|---|---|
| **Stata** commands | [`stata/src/`](stata/src/) | 2.3.0 | Stata 15+ for `datalib`; 16+ for the catalogue, self-describing loads and `datalib clone` (with Python); optionally [`yaml`](https://github.com/jpazvd/yaml) 2.0.0+ for richer catalogue metadata | [stata/README.md](stata/README.md); [`help datalib`](stata/src/d/datalib.sthlp) | [CHANGELOG.md](CHANGELOG.md) |
| **Python** package `datalib` | [`python/`](python/) | 2.3.0 | Python 3.9+ | [python/README.md](python/README.md) | [CHANGELOG.md](CHANGELOG.md) |
| **R** package `datalib` | [`R/`](R/) | 2.3.0 | R with `haven`, `yaml` and `fs` | [R/README.md](R/README.md) | [CHANGELOG.md](CHANGELOG.md) |

How to install each is in [Quick start](#quick-start). Python and R install from
a clone: the Python package is not on PyPI (the `datalib` there is a different
package), and the R package is not on CRAN yet. The three carry one version,
the one in [`VERSION`](VERSION); `python/tests/test_version.py` fails when this
table, `datalib.pkg` (Stata), `datalib.__version__` (Python) or `R/DESCRIPTION`
disagree with it. Released versions are the
[tags](https://github.com/jpazvd/datalib/releases).

## Contents

- [Quick start](#quick-start)
- [Point it at a library](#point-it-at-a-library)
- [Data organization convention](#data-organization-convention)
- [Verify your install](#verify-your-install)
- [Documentation](#documentation)
- [Which repository is canonical](#which-repository-is-canonical)
- [Citation](#citation)

## Quick start

The same three verbs in **Stata, Python and R**, with identical option names and
values:

| | get — load by coordinates | put — deposit, IHSN-enforced | check — validate an archive |
|---|---|---|---|
| **Stata** | `datalib get, country(BRA) year(2019) survey(MICS) clear` | `datalib put, country(BRA) year(2023) survey(SAEB)` | `datalib check, path("$datalib")` |
| **Python** | `datalib.get(country="BRA", year=2019, survey="MICS")` | `datalib.put(df, country="BRA", year=2023, survey="SAEB")` | `datalib.check()` |
| **R** | `datalib_get(country = "BRA", year = 2019, survey = "MICS")` | `datalib_put(df, country = "BRA", year = 2023, survey = "SAEB")` | `datalib_check()` |

`get` is the front door under its verb name, so each language has a shorter
spelling that does exactly the same: bare `datalib, country(...) ...` in Stata,
`datalib(...)` in R, and `datalib(...)` in Python (`import datalib` or
`from datalib import datalib`). The older names still work: `_dtlb_put` and
`_dtlb_check` in Stata, `dl_put` and `dl_check` in R. R's `dl_get` also stays,
with its original defaults (`vm` and `va` pinned to 1, where `datalib_get`
loads the latest).

`put` is where the standard is enforced: it builds the folder skeleton, keeps
master and harmonized vintages in separate folders, and validates the result.

**DDI-Codebook and Dublin Core are written at deposit time by the Python leg
only** (`put(..., ddi=True)`, on by default). The Stata and R deposits build the
tree and validate it, and write no metadata files. Closing that gap is tracked;
until it does, do not read the table above as three equivalent implementations
of the same deposit.

**Vintages.** `vm()` names the master vintage and `va()` the adaptation vintage.
All of `1`, `01`, `v01` and `V01` mean the same thing, as do `wrk`, `WRK`,
`vwrk` and `vWRK` for the working vintage. **Omit `vm()` and the latest vintage
loads and is announced**, so a log records which delivery produced the numbers.
If the survey has a working vintage (`vWRK`), an omitted `vm()` loads that
instead, and says so.

**Keep a local copy, checked.** A project that reads library files from a local
copy clones them: a local copy that matches the library's manifest is kept,
anything else is copied to a `.part`, hashed (SHA-256) against the manifest
row, and renamed into place only on a match. Same verb, same options, in all
three languages:

| | clone — local copies, each checked against the manifest |
|---|---|
| **Stata** | `datalib clone, paths("WLD_2023_TIMSS_v01_M/Data/Original") to("data/_datalib/datalib-edu") root("L:/datalib-edu")` |
| **Python** | `datalib.clone("WLD_2023_TIMSS_v01_M/Data/Original", to="data/_datalib/datalib-edu", root="L:/datalib-edu")` |
| **R** | `datalib_clone("WLD_2023_TIMSS_v01_M/Data/Original", to = "data/_datalib/datalib-edu", root = "L:/datalib-edu")` |

The manifest (`manifest()` / `manifest=`, default: the `DATALIB_MANIFEST`
environment variable) holds one `<library>.tsv` per library root; a file with no
row is refused unless you pass `unrecorded`, and `verify(size)` /
`verify = "size"` checks existing copies by size instead of a full hash. See `help datalib_clone`.

**Install**

```stata
* Stata
net install datalib, from(https://raw.githubusercontent.com/jpazvd/datalib/main/)
```

To see which release is installed, use `ado describe datalib` or the `package`
row of `datalib config, list`. `which datalib` prints the version stamp of one
file, `datalib.ado`, which need not be the package's.

`datalib` reads a vintage's `datalib.yaml` without help, but richer YAML
metadata in the catalog needs the `yaml` parser, which is an **optional
dependency** — install it if you want it. Note the `/src/`: that repository
keeps its `stata.toc` one level down, and the URL without it fails with
`r(601)`.

**Version matters.** `datalib` calls yaml's 2.x `frame()` API. An older yaml
answers those calls at `rc 0` and answers them *wrongly* — producer and
license blank, modules holding every value in the file — and that reaches the
shared catalogue beside your library. `datalib` therefore requires **2.0.0 or
newer** and says so rather than parsing, so a stale copy degrades loudly
instead of quietly.

```stata
net install yaml, from(https://raw.githubusercontent.com/jpazvd/yaml/main/src/)
```
```bash
# Python (from a clone)
pip install -e python/
```
```r
# R (from a clone; packaging in progress)
for (f in list.files("R/R", pattern = "[.]R$", full.names = TRUE)) source(f)   # run from the repo root
options(datalib.collections.path = "R/inst/collections.yml")                   # needed for adaptation loads
```

**No archive to hand?** Build a synthetic one — the package ships the recipe,
not the data:

```stata
. datalib_makelib, families(demo) path(mydemo)
. datalib_root, root(mydemo) set
. datalib, country(XAA) year(2015) survey(XHS) clear
```

**Learn by running:** self-contained, temp-folder-safe examples in
[`examples/`](examples/) — one per language.

## Point it at a library

Every command reads a library root, resolved in this order and **without
touching the disk**:

| # | Stage | Stata | R / Python |
|---|---|---|---|
| 1 | argument | `root()`, or `library()` on `datalib` | `root=` |
| 2 | global | `${datalib}` | — |
| 3 | environment | `DATALIB_ROOT` | `DATALIB_ROOT` |
| 4 | generic config | `~/.config/user_config.yml` → `datalib:` | same |
| 5 | package config | `~/.config/datalib_config.yml` → `datalib:` | same |
| 6 | discovered | the working directory and its ancestors, then your home | — |
| 7 | demo | a demo library you built at `~/.datalib/demo` (none ships with the package; build one with `datalib makelib`); failing that, an `examples/demo_library` folder found relative to the installed code | — |

R also reads `options(datalib.root = ...)`, after `DATALIB_ROOT` and before the
config files.

Stata's front door (`datalib`, `datalib get`) reads the config files before
`DATALIB_ROOT`. With no `library()` and `${datalib}` empty, it first fills
`${datalib}` from the `datalib:` key, so a root there wins and is reported as
stage `global`. `datalib root` called on its own follows the table.

Stages 1-5 are pure candidate selection and never touch the disk. Stages 6 and
7 run **only** when 1-5 yield nothing at all; both announce which library they
picked, neither writes `${datalib}`, and both are refused in batch runs so an
unattended job can never read a library nobody named. `datalib_root,
nodiscover` stops after stage 5.

The first non-empty candidate wins, and is never probed or replaced by a later
stage (Stata returns it literally; R and Python normalise its spelling). A configured
archive that is momentarily unreachable therefore fails when a file is opened,
rather than resolving somewhere else whose numbers will not reconcile.

```stata
. datalib_root, root(F:/datalib) set     // pin it for the session
. datalib_root                           // and ask where it came from
```

**A configuration file is optional, not a prerequisite.** Run
[`getuserconfig`](stata/src/g/getuserconfig.ado) and, if you have no file, it prints
the exact path and the two lines it needs with your username already filled in.
Or have it write them:

```stata
. getuserconfig, create root(F:/datalib)   // writes ~/.config/user_config.yml
. getuserconfig, edit                      // opens it
```

`create` is additive: it appends your block if the file already serves other
operators, and never rewrites a block that exists, so it cannot move a root your
pipelines depend on. Only the Stata leg writes; R and Python read the same two
files.

**More than one archive?** Declare them by alias in `~/.config/datalib_config.yml`,
under your username. This block is read only from that file, never from
`user_config.yml`:

```yaml
<yourusername>:
  datalib: S:/datalib          # the root, stage 5 above
  libraries:
    main: S:/datalib
    edu:  S:/datalib-edu
```

```stata
. datalib config, list        // every config file, which root wins, every library, the cache, the integrations
. datalib config, libraries   // the declared block as data: r(n), r(file), frame dtlb_cfglibs
. datalib config, clearcache  // empty the per-user catalogue mirror (~/.datalib/catalog_cache/)
```

## Data organization convention

Three words are used precisely throughout, and mean one thing each:

| term | what it names | example |
|---|---|---|
| **folder** | the three named levels of the tree | country folder, survey folder, vintage folder |
| **subfolder** | the fixed structure inside a vintage folder | `Data/Stata/`, `Doc/Reports/` |
| **filename** | anything that is not a folder | `TJK_2009_TLSS_v01_M_hl.dta` |

> The 2014 source note this convention comes from calls the *vintage* level a
> "sub-folder". This repository deliberately reserves **subfolder** for the
> `Data/`, `Doc/` and `Programs/` structure, and calls the version level a
> **vintage folder**.

```text
datalib/                                          # library root
├── .datalib/                                     # the library's own folder (datalib writes it)
│   ├── marker                                    # what this library is: demo: true (with its id), or readonly: 1
│   ├── catalog.csv                               # shared catalogue, written beside the library on a scan
│   └── scans.csv
└── CCC/                                          # country folder (ISO-3; also WLD, ECA)
    └── CCC_YYYY_SSSS/                            # survey folder (YYYY = year collection STARTED)
        ├── CCC_YYYY_SSSS_vNN_M/                  # master vintage folder (data as received)
        │   ├── Data/
        │   │   ├── Original/                     # raw, as received — NEVER modified
        │   │   ├── Stata/                        # .dta — what the loader reads
        │   │   ├── SPSS/                         # .sav
        │   │   ├── R/                            # .rds / .RData
        │   │   └── Other/                        # formats without a folder of their own
        │   ├── Doc/
        │   │   ├── Questionnaires/               # questionnaires (PDF, XLS, …)
        │   │   ├── Reports/                      # survey reports, papers, briefs
        │   │   └── Technical/                    # code lists, manuals, sampling, maps
        │   └── Programs/                         # entry, editing, tabulation, analysis
        │
        └── CCC_YYYY_SSSS_vNN_M_vAA_A_HHHH/       # adaptation vintage folder (harmonized)
            ├── Data/{Original,Stata,SPSS,R,Other}/
            ├── Doc/{Questionnaires,Reports,Technical}/
            └── Programs/
```

Every subfolder is created **even when it has no content** — an empty
`Doc/Technical/` asserts "we looked, there is none", which is information. The
plan is defined once, in [`config/folderplan.yml`](config/folderplan.yml), and
shared by all three languages; `_dtlb_folderplan` resolves it for the Stata leg.

### Naming the folders

**Survey folder** — `CCC_YYYY_SSSS`

- **CCC** ISO-3166 alpha-3 country code (`ZWE`, `ALB`, `TJK`; or `WLD` / a regional code)
- **YYYY** survey year, four digits — the year data collection *started*
- **SSSS** survey acronym (`MICS`, `DHS`, `LSMS`, `PNAD`, …)

**Master vintage folder** — `CCC_YYYY_SSSS_v01_M`

- `v01_M` version 01, **M** for master: the full dataset, typically as provided
  by the country
- Later versions are `v02_M`, `v03_M`, … Earlier versions are **kept, never
  replaced** — a published vintage is immutable.

**Adaptation vintage folder** — `CCC_YYYY_SSSS_v01_M_v01_A_HLT`

- **A** for adaptation, `HHHH` for the collection (`HLT`, `IPUMS`, `ECAPOV`,
  `GLAD`, …)
- The `vNN` *before* `_A` is the master it was built from; the `vAA` *after* is the
  adaptation's own version. Adaptation vintages are numbered **within** a
  master, so `v02_M_v01_A_HLT` is the first HLT built on master 2 and says
  nothing about HLT under master 1.

**Example** — `TJK_2009_TLSS_v01_M_v01_A_HLT` is the Tajikistan 2009 Living
Standards Survey, master v01, HLT adaptation v01.

The full specification is
[`00_documentation/taxonomy.md`](00_documentation/taxonomy.md).

## Verify your install

Sixteen Stata suites behind one runner, plus the cross-language legs. **Invoke
from the repository root.**

```stata
* Every suite; appends the result to qa/test_history.txt
. do qa/run_tests.do
```

```powershell
# Acceptance: installs the package, then uses it as a user would
powershell -File qa/verify_install.ps1
# or point it at a different Stata:
powershell -File qa/verify_install.ps1 -Stata "C:\Program Files\Stata18\StataSE-64.exe"
```

What each suite checks:

| Suite | Question it answers |
|---|---|
| `SMOKE` | Do the internals behave in place? |
| `CHECKERS` | Do the folder-name checkers and vintage builder behave? |
| `CONFIG` | Does the library root resolve — and refuse — as specified? |
| `CATALOG` | Does the catalogue scan, cache and filter? |
| `NADA` | Is the catalogue client invariant to library configuration? |
| `NADAVERB` | Does every verb parse a planted-hazard fixture and a real response? |
| `DISPATCH` | Does the subcommand dispatcher route and guard? |
| `SEARCH` | Does a partial specification answer, and is nothing ignored? |
| `LOADDEF` | What does a full specification load? |
| `CONFORM` | Do the shared golden cases (`tests/cases_*.csv`) and the registry default pass in Stata? |
| `INSTALL` | Does the **package a user receives** work? |
| `DET` | Deterministic behaviour over a synthetic library |
| `INT` | Does the vendored `yaml` coexist with a user's own? |
| `DOC` | Do the documented examples still run? |
| `VIEWS` | Do the display verbs put it on the screen? |
| `CLONE` | Is every cloned file checked against the manifest? |

How many checks each suite ran, and whether the gate was green, is recorded
for every run in [`qa/test_history.txt`](qa/test_history.txt). The counts are
not copied here, because they change whenever a suite gains a check.
`qa/run_tests.do` is the only thing that decides which suites exist.

`SMOKE` and `INSTALL` are **not** redundant, and the difference is the point.
`run_smoke.do` adds `src/` to the adopath and tests the internals where they
sit: it proves the code is right but cannot see packaging faults, because it
never installs anything. `verify_install` performs a real `net install` from
`datalib.pkg` into a throwaway directory, redirects `PLUS` and `PERSONAL` there
so nothing resolves from your existing setup, and runs **only from that
install**.

That distinction is not theoretical. `INSTALL` is what caught a registry file
that was listed in the manifest in a way that silently discarded it, and — more
recently — a helper added to `src/` and never registered, which every other gate
passed while the installed package was broken.

The Python and R suites also run in CI
(`.github/workflows/tests.yml`, in the development repository) on Ubuntu and
Windows. **The Stata suites cannot**: the runners have no license, and batch
Stata on Windows returns no usable exit code. They are a manual gate whose
result is written to [`qa/test_history.txt`](qa/test_history.txt), and CI fails
when the last recorded run's version differs from `VERSION`, is not `GATE GREEN`,
did not run `INSTALL`, or left a suite unfinished — rather than pretending it ran. See
[`qa/TESTING_GUIDE.md`](qa/TESTING_GUIDE.md).

## Documentation

| | |
|---|---|
| `help datalib` | the command surface, in Stata |
| [`00_documentation/taxonomy.md`](00_documentation/taxonomy.md) | the folder and naming specification |
| [`config/surface.yml`](config/surface.yml) | every option of every public command, in all three languages — machine-readable, and enforced by a test |
| [`config/folderplan.yml`](config/folderplan.yml) | what a vintage folder contains |
| [`examples/`](examples/) | runnable, one per language |
| [`CHANGELOG.md`](CHANGELOG.md) | what changed and why |

**Language guides**, one per leg:

- [`stata/README.md`](stata/README.md): Stata
- [`python/README.md`](python/README.md): Python
- [`R/README.md`](R/README.md): R

## Which repository is canonical

There are two development repositories, and they are not copies of one another.

| | Repository | Holds |
|---|---|---|
| **Generic** | `jpazvd/datalib-dev` → public mirror [`jpazvd/datalib`](https://github.com/jpazvd/datalib) | the package: the folder grammar, the resolver, the checkers, the three language legs |
| **Deployment** | `unicef-drp/datalib-unicef-dev` | one organization's configuration, drive topology and pipelines on top of it |

**Generic work belongs here and flows down.** Anything true of an archive
regardless of who runs it — a folder rule, a resolution stage, a checker, a bug
fix — lands here first. A deployment repository carries only what is specific to
it: which drives exist, which surveys are acquired, which credentials apply.

Public names are kept **verbatim** across ports, so the two repositories'
conformance cases stay diffable and a divergence shows up as a diff rather than
as two suites that merely look similar. Every ported file names its origin in a
provenance header.

## Citation

See [`CITATION.cff`](CITATION.cff). A draft design paper (Azevedo & Nguyen,
working draft) gives the full rationale.

## License

**MIT.** Copyright (c) 2024-2026 João Pedro Azevedo and Minh Cong Nguyen, as
individuals. The full licence text is in [`LICENSE`](LICENSE) and the notices
below are in [`NOTICE`](NOTICE); a summary of both ships with the package, in
the header of [`datalib.pkg`](datalib.pkg).

Three things the licence text itself does not say:

- **No institutional endorsement.** This is not a product of, nor endorsed by,
  UNICEF or the World Bank Group. Affiliations shown anywhere in this repository
  are for identification only. That the software is used at those institutions
  is a fact about where it runs, not a claim of institutional backing.
- **Provided as is**, without warranty or support of any kind, and with no
  obligation to maintain, update or assist.
- **The license covers the software, not the data.** Survey microdata a user
  places into an archive built with this package belongs to the producers who
  collected it and keeps whatever terms they attach. This repository ships no
  real microdata — the only datasets in it are synthetic, generated from fixed
  distributions with a pinned seed.

`NOTICE` is separate rather than appended to `LICENSE` so the license stays
byte-standard MIT and automated detection recognizes it.
