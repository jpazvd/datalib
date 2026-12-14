# datalib taxonomy — the shared specification

This is the **single source of truth** for how `datalib` organizes survey
microdata. The Stata command, the Python package, and the R package all implement
*this* document. It follows the **IHSN / World Bank Microdata Library** archival
convention.

## Two roots (keep them separate)

| Setting | Env var | Role | Example |
|---|---|---|---|
| raw staging | `RAWDATA` / `${rawdata}` | downloads as received (INEP, IBGE FTP); a pipeline convention (`profile_datalib.do`, `pipelines/`) that the package itself never reads | `F:/data` |
| **curated archive** | **`DATALIB_ROOT` / `${datalib}`** | the organized IHSN library | `F:/datalib` |

Nothing is hardcoded. Every tool resolves the archive root through the same
ordered chain, and the first non-empty candidate wins:

| # | Stage | Stata | R | Python |
|---|---|---|---|---|
| 1 | `argument` | `root()` | `root =` | `root=` |
| 2 | `global` | `${datalib}` | — | — |
| 3 | `env` | `DATALIB_ROOT` | `DATALIB_ROOT` | `DATALIB_ROOT` |
| 4 | `option` | — | `options(datalib.root=)` | — |
| 5 | `config_generic` | `~/.config/user_config.yml` | same | same |
| 6 | `config_package` | `~/.config/datalib_config.yml` | same | same |

**Resolution never touches the disk.** A candidate is selected, not verified.
This matters more than it looks: an archive that is momentarily unreachable — a
VPN down, a drive unmapped, a typo in the config — comes back as the path *you*
configured and fails when a file is actually opened. It is never replaced by
some other library whose numbers would not reconcile with yesterday's.

The two configuration files are read **block by block and never merged**: the
root comes from the first file whose block for your username carries a
non-empty `datalib:` key. A generic file that exists but has no such key falls
through to the package file — key presence decides, not file presence. The
resolver reports which stage supplied the root (`r(source_stage)` in Stata,
`report = TRUE` in R and Python), and the stage names above are byte-identical
in all three languages.

**Writing the file.** Resolution reads; it never writes. Authoring the file is a
separate, opt-in act, and only the Stata leg offers it: `getuserconfig, create`
writes `user_config.yml` when it is absent and appends your block when that is
what is missing, and `getuserconfig, edit` opens the file the reader would use.
Both are additive — neither ever rewrites a block that already exists, so a
second run cannot move a root that pipelines depend on. With no `root()`, the
`datalib:` key is written commented out rather than filled with a placeholder:
a path nobody chose would resolve happily and fail much later, at a `use`, as a
missing file rather than as missing configuration. The R and Python legs read
the same two files but leave authoring them alone, so anything they consume was
written deliberately by a person or by the Stata command.

Isolation hooks, for tests and for scripts that must not read a real home:
`DATALIB_CONFIG` pins exactly one file (fallback off); `DATALIB_CONFIG_DIR`
moves the search elsewhere (fallback preserved). Stata additionally accepts
`config()` and `configdir()` options, because Stata cannot set an environment
variable in its own session.

**Discovery.** When *nothing at all* is configured, the Stata leg may search for
a library near the working directory or in your home (stage `discovered`), and
fall back to a demo library you have built (stage `demo`). Discovery is
deliberately narrower than resolution: it is refused in batch runs, it never
fills `${datalib}`, and it announces itself. A configured root is never
replaced by it.

**Two homes, deliberately not unified.** `~/.config` holds operator
*configuration*, shared with sibling tools. `~/.datalib` holds datalib's own
*state* — the catalog registry cache, credentials, the audit log. They serve
different purposes and have different lifetimes; merging them would put
credentials in a file people share.

## Folder template

```
<DATALIB_ROOT>/
  <CCC>/                                    ISO3 country code
    <CCC_YYYY_SSSS>/                        survey folder
      <CCC_YYYY_SSSS_vNN_M>/                MASTER      (required, >=1)
        Data/{Original,Stata,SPSS,R,Other}   Doc/{Questionnaires,Reports,Technical}   Programs
      <CCC_YYYY_SSSS_vNN_M_vAA_A_CLCT>/     HARMONIZED  (0 or more)
        Data/{Original,Stata,SPSS,R,Other}   Doc/{Questionnaires,Reports,Technical}   Programs
```

- **CCC** — ISO3 country code (uppercase). **YYYY** — year data collection started.
- **SSSS** — survey acronym (uppercase; e.g. `MICS`, `DHS`, `SAEB`, `PNAD`).
- **vNN** — master version (`01`, `02`, …). **vAA** — adaptation version.
- The subfolders are the `default` plan in `config/folderplan.yml`; every one is
  created even when empty.
- **CLCT** — harmonization/collection code (e.g. `GMD`, `HLT`, `EDU`).
- **Data/dat** — a MASTER may also hold `Data/dat` (lower-case `dat`, as IPUMS
  MICS tooling writes it): original fixed-width `.dat` files. datalib lists it
  but never creates it; whatever writes the `.dat` files creates the folder
  (`datalib put` does not write there). List it on the master:
  `datalib files ..., kind(master) section(data-dat)`; without `kind(master)`
  the default resolution goes to an adaptation.

### The library's own dot-directory

```
<DATALIB_ROOT>/.datalib/
  marker          what this library is (`demo: true` and `id:` on a built demo; `readonly: 1` on a read-only one)
  catalog.csv     the shared catalogue cache, written by a scan
  scans.csv       who scanned it, from where, with what, and when -- newest first
```

Everything a datalib client keeps *about* a library lives here, in one
directory, so an archive travels with its own description and one scan serves
everyone who reads it. Root walkers skip any leading-dot name, so it is never
enumerated as a country. A `.datalib` **file** at the root is the marker an
earlier release wrote: readers still honour it, `datalib_makelib` converts it
into `.datalib/marker` when it rebuilds a library it owns, and a scan of such a
library keeps its catalogue in the per-user mirror only and says why the shared
copy is missing -- a scan never restructures an archive it did not create. The
per-user mirror
of the catalogue (`~/.datalib/catalog_cache/` since 2.2.0, or the folder set by
`catalog_cache:` in `datalib_config.yml`) is a separate matter and is not part
of this layout.

## MASTER vs HARMONIZED (the core rule)

- **MASTER** (`_M`) = the original data **as provided by the producer**. It is
  **immutable** once archived — never overwrite; publish a new `vNN` instead.
- **HARMONIZED** (`_A_CLCT`) = an adaptation/collection derived from a master,
  stored in its **own sibling folder** — never mixed into the master.

The two must never share a folder. `datalib check` (`_dtlb_check`) enforces this: a `_A_`
file inside a `_M` folder (or vice-versa) is a violation.

## Path resolution

```
<DATALIB_ROOT>/<CCC>/<CCC_YYYY_SSSS>/<version>/Data/Stata/<version>[_<module>].dta
```

`<module>` is an optional dataset within a version (e.g. `adult`, `children`,
`household`). Data file name = the version-folder name, plus `_<module>` if given.

## The get / put / check contract (same in all three languages)

| Operation | Meaning |
|---|---|
| **get** | resolve the path for `(country, year, survey[, module, collection, version, latest])` and load the dataset |
| **put** | deposit a dataset: build the IHSN skeleton, write `<version>[_<module>].dta`, preserve the raw `Original` (master only), generate DDI + Dublin Core + codebook (Python only, today), then `check` |
| **check** | validate an archive (or one survey) against this spec; return the list of violations |

`put` is where compliance is **enforced**: it refuses to overwrite an archived
MASTER (immutability), keeps MASTER/HARMONIZED separate by construction, and
`check`s the result before returning.

### Cross-language parity contract

**Principle:** Stata, Python, and R expose the **same functionality, the same option
names, and the same values** — a user moves between languages with minimal drift.
The canonical options are:

| option | meaning | values |
|---|---|---|
| `country` | ISO3 country | e.g. `BRA` |
| `year` | survey year | e.g. `2019` |
| `survey` | survey acronym | e.g. `MICS` |
| `module` | dataset within a version | e.g. `adult` (optional) |
| `collection` | harmonization code ⇒ HARMONIZED | e.g. `GMD` (omit ⇒ MASTER) |
| `vm` / `va` | master / adaptation version | integer; `get`: the latest vintage (announced), `put`: `1` |
| `latest` | let `year` (and `survey`) default to the latest on disk | boolean, default off |
| `root` | archive root | path; default: the resolution chain above |
| `overwrite` | replace an archived file | boolean, default off (MASTER immutable) |
| `strict` | validate (check) after `put` | boolean, default **on** |
| `original` | raw file preserved in `Data/Original` | path (MASTER only) |
| `ddi` | generate DDI/Dublin Core/codebook on `put` | boolean, default on |

Native-idiom **aliases** are accepted where a language has a strong convention
(Stata: `path()`=`root()`, `replace`=`overwrite`, `nostrict`=`strict` off), but the
canonical name works in all three, except where the parity note below says otherwise.

```
Stata   datalib get,   country(BRA) year(2019) survey(MICS) collection(GMD) module(adult) clear
        datalib put,   country(BRA) year(2023) survey(SAEB) collection(GMD) module(adult)
        datalib check, path("F:/datalib")
Python  datalib.get(country="BRA", year=2019, survey="MICS", collection="GMD", module="adult")
        datalib.put(df, country="BRA", year=2023, survey="SAEB", collection="GMD", module="adult")
        datalib.check(root="F:/datalib")
R       datalib_get(country="BRA", year=2019, survey="MICS", collection="GMD", module="adult")
        datalib_put(df, country="BRA", year=2023, survey="SAEB", collection="GMD", module="adult")
        datalib_check(root="F:/datalib")
```

> Parity is a work in progress: `datalib put` accepts the canonical names except `ddi`
> and `strict` (it takes `nostrict`/`nocheck`); Stata `check` takes `path()`, not
> `root()`; R `datalib_put` has no `original` or `ddi`. The remaining reconciliation
> (align `get`'s root option across languages, add `original`/`ddi` to R, and a
> shared cross-language parity test-suite) is tracked in
> internal/update_plan_2026-07-04_oldrepo.md.

### Local copies: clone (same in all three languages)

A project that reads library files keeps a local copy of them. `clone` is the
protocol for that copy: **look locally; if the file is not there, copy it from
the library; either way it must match the checksum the library records before
it is used.**

| option | meaning | values |
|---|---|---|
| `paths` | what to clone, relative to the library root | files or folders; a path may start at a survey or vintage folder (`WLD_2023_TIMSS_v01_M/Data/Original`) |
| `to` | the local root | `<root>/<path>` is cloned to `<to>/<path>` |
| `root` | the library root copied from | path; default the configured root |
| `manifest` | the reference checksums | the folder holding `<library>.tsv`, or that file; default `DATALIB_MANIFEST` |
| `verify` | how an existing local copy is checked | `sha256` (default) or `size` |
| `unrecorded` | clone files the manifest has no row for, unverified | boolean, default off |

**The reference is the manifest, not the sidecar.** The library's integrity
records come in two layers: a `<file>.provenance.json` sidecar beside each file,
and a manifest kept outside the library (one `<library>.tsv` per library root,
columns `path size_bytes sha256 status ...`, where `path` starts with the name of
the library root's folder). The manifest is the copy outside the files' failure
domain, so it is what a clone is checked against. A file with no row is refused
unless `unrecorded` is given; a row with status `damaged` carries no hash and is
always refused (a local copy of it is left in place). Both formats, and the
rules every integrity command follows, are specified in `provenance.md`. The manifest's paths are
not trusted to be paths: a row that is absolute, carries a drive letter, or has
a `.`, `..` or empty part is ignored; two rows for one path are an input error;
a requested path that matches a row only when case is ignored is refused, even
with `unrecorded`. `to` may not be the library root, sit inside it, or contain
it.

**Per file**: a local copy that matches is `kept`; otherwise the library copy
is written to `<local>.<pid>.part`, hashed, and renamed into place only if it
matches: `copied`. Anything else is `failed`, with the reason. A `.part` never
survives, and a local copy that did not match and could not be refreshed is
moved to `<local>.mismatch` (or the report says it could not be). Every file is attempted and reported, then the call fails
(Stata rc 459, R `datalib_error_integrity`, Python `IntegrityError`) if any
did.

```
Stata   datalib clone, paths("WLD_2023_TIMSS_v01_M/Data/Original") to("data/_datalib/datalib-edu") root("L:/datalib-edu")
Python  datalib.clone("WLD_2023_TIMSS_v01_M/Data/Original", to="data/_datalib/datalib-edu", root="L:/datalib-edu")
R       datalib_clone("WLD_2023_TIMSS_v01_M/Data/Original", to = "data/_datalib/datalib-edu", root = "L:/datalib-edu")
```

## Metadata (IHSN documentation)

Each version folder carries, alongside its data:
- `<id>.ddi.xml` — DDI-Codebook 2.5 (study + variable metadata)
- `<id>.dc.xml` — Dublin Core (discovery metadata)
- `Doc/<id>_codebook.md` — human-readable codebook

These are generated by the Python `put` (`ddi=True`) or `generate_ddi.py`, so the
data is documented at deposit time; the Stata and R `put` do not write them yet.
