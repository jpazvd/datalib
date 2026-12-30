# datalib (Python)

Access the IHSN-organized survey microdata archive — the Python member of the
`datalib` cross-language family (Stata / Python / R). See
[`../00_documentation/taxonomy.md`](../00_documentation/taxonomy.md) for the shared specification.

## Install

```bash
pip install -e python/          # from the repo root
```

Requires Python 3.9 or newer, with `pandas`, `pyreadstat` and `pyyaml`.

## Configure

The archive root resolves in a fixed order, and **without touching the disk**:

| # | Stage (`source_stage`) | Where it comes from |
|---|---|---|
| 1 | `argument` | `root="L:/datalib"` passed to any call |
| 2 | `env` | `DATALIB_ROOT` |
| 3 | `config_generic` | the `datalib:` key of `~/.config/user_config.yml` |
| 4 | `config_package` | the same key of `~/.config/datalib_config.yml` |

The first non-empty candidate wins. It is returned as a `Path` and is never
probed: a configured archive that is momentarily unreachable fails when a file
is opened, rather than resolving somewhere else. The two configuration files
are read block by block and never merged: the root comes from the first whose
block for your username carries a non-empty `datalib:` key.

This leg **reads** those files; it does not write them. Authoring is opt-in and
lives on the Stata side (`datalib config, create` / `edit`; `getuserconfig` is
the same command under its older name), so anything Python consumes here was
written deliberately — by a person or by that command — rather than
materialised by a failed read. The file is two lines; writing it by hand is
equally fine.

```bash
export DATALIB_ROOT=L:/datalib   # or pass root="L:/datalib" to any call
```

```python
from datalib import resolve_root, getuserconfig

resolve_root()                       # -> Path
resolve_root(report=True)            # -> RootResolution(root=..., source_stage=...)
getuserconfig()                      # -> UserConfig for this user
```

None of this is required: a configuration file is a convenience for pinning a
root per machine. With nothing set, `resolve_root()` raises `DatalibRootNotSet`
(which is also a `ValueError`, so older `except ValueError` handlers still
work) and the message says what to set.

`DATALIB_CONFIG` pins a single file and turns the fallback off;
`DATALIB_CONFIG_DIR` moves the search elsewhere. Both exist so tests and
scripts need never read a real home directory.

## Use

```python
import datalib

# read a harmonized module as a DataFrame
df = datalib.get(country="BRA", year=2019, survey="MICS",
                 collection="GMD", module="adult")

# deposit a dataset (builds the IHSN folder, writes DDI, Dublin Core and a codebook, validates)
datalib.put(df, country="BRA", year=2023, survey="SAEB",
            collection="GMD", module="adult")

# validate the archive
violations = datalib.check()          # [] means conformant

# keep local copies of library files, each checked against the manifest
# (manifest= defaults to the DATALIB_MANIFEST environment variable)
report = datalib.clone("WLD_2023_TIMSS_v01_M/Data/Original",
                       to="data/_datalib/datalib-edu", root="L:/datalib-edu")
```

`datalib(...)` (after `import datalib`, or `from datalib import datalib`) is
`datalib.get(...)`. Each verb also has its Stata-style name: `datalib_get`,
`datalib_put`, `datalib_check`, `datalib_clone`, `datalib_load`,
`datalib_resolve`, `datalib_files`, `datalib_countries`, `datalib_surveys`,
`datalib_vintages`, `datalib_adaptations`, `datalib_catalog`,
`datalib_index`; the short names `load`, `resolve`, `files`, `countries`,
`surveys`, `vintages`, `adaptations`, `catalog`, `index` work too (the last
two read the saved catalogue and index, below).
`datalib.root` and `datalib.config` are `resolve_root` and `getuserconfig`.

- No `collection` ⇒ **MASTER** (original, immutable); `collection=` or
  `adaptation=True` ⇒ **HARMONIZED** (collection `HLT` unless named). With no
  master on disk and one adaptation collection, that adaptation loads and the
  call says so; `master=True` makes that an error instead.
- An omitted `vm`/`va` loads the **latest** vintage and says so on stderr, so a
  log records which delivery the numbers came from. If the survey has a
  working vintage (`vWRK`), an omitted `vm` loads that instead. Pin one with
  `vm=1`; `wrk=True` asks for `vWRK` explicitly. `1`, `"01"`, `"v01"` and
  `"V01"` mean the same, as do `"wrk"` and `"vWRK"`.
- `get` takes the Stata front door's load options under the same names and in
  the order R's front door takes them:
  `get(country, year, survey, module, collection, vm, va, latest, root, master,
  adaptation, wrk, filename, nomerge, nowarning)`.
  `year` and `survey` have no defaults: pass them, or pass `year=None,
  survey=None` with `latest=True`, which takes the latest on disk
  (`get("BRA", year=None, survey=None, latest=True)`). `root=` is the Stata
  front door's `library()`.
  `nomerge=True` returns the finest (base) module alone and names the modules
  it did not join; `nowarning=True` drops the join report and nothing else.
  Provenance is in `df.attrs["datalib"]`, among it `root`, `relpath` and
  `library_id`, which find the same vintage on another machine (Stata's
  `datalib whence`). (`metadata=` was removed: Stata has
  no such option; labels stay readable with `datalib.io.read_dta`.)
- `put(data, country, year, survey, module, collection, vm=1, va=1, root,
  original, overwrite=False, ddi=True, strict=True, label, column_labels,
  value_labels)` returns the path it wrote. An existing file raises
  `FileExistsError` unless `overwrite=True`: bump `vm`/`va` instead. A failed
  check after the deposit raises `RuntimeError`. `original=` copies the raw
  file to `Data/Original` (masters only).
- `check(root, country, survey)` returns a list of violations. `survey` is the
  survey folder name (`"BRA_2023_SAEB"`).
- `clone(paths, to, *, root, manifest, verify="sha256", unrecorded=False)`
  returns a DataFrame, one row per file (`path`, `status`, `check`, `reason`,
  `local`, `bytes`). If any file fails, it raises `IntegrityError` with that
  DataFrame in `.result`.

The contract-v1 verbs carry the same names as the Stata commands, and the
enumerators print the receipt the Stata command prints (stderr), e.g.
`  KEN: 2 surveys (latest MICS 2022)`:

```python
datalib.datalib_countries()                              # ['BRA', 'KEN', ...]
datalib.datalib_surveys("KEN")                           # ['KEN_2014_DHS', ...]
datalib.datalib_vintages("BRA", 2015, "PNAD").masters    # (9, 10)
datalib.datalib_adaptations("ZWE", 2019, "MICS")         # [AdaptationInfo(name='HLT', n_vintages=1), ...]
datalib.datalib_resolve("ZWE", 2019, "MICS").data_stata  # paths only, no data read
datalib.datalib_files("ZWE", 2019, "MICS", section="doc")
datalib.datalib_load("ZWE", 2019, "MICS", collection="HLT",
                     modules=["household", "adult"])     # joined on registry keys
datalib.datalib_load("ZWE", 2019, "MICS", collection="HLT",
                     merge=False, verbose=False)         # {module: DataFrame}, silent
```

`datalib_resolve` and `datalib_files` default to `kind="adaptation"` with
`collection="HLT"`, as Stata's `datalib resolve` does. `get` and
`datalib_load` are master-first. Pass `kind="master"` to resolve a master.

`datalib_load(country, year, survey, modules, collection, kind, master_version,
adaptation_version, filename, merge, root, verbose, columns,
convert_categoricals, engine)`: the Stata options first, then the pandas-only
reader options. `verbose=False` is Stata's `quietly`. The enumerators have no
such switch; their receipts go to stderr, so redirect it to silence them
(`contextlib.redirect_stderr`).

Errors are typed and exported from `datalib`: `InvalidArgumentError` (a
`ValueError`), `NotFoundError` (a `FileNotFoundError`; subclasses
`CountryNotFound`, `SurveyNotFound`, `VintageNotFound`,
`FileNotFoundInLibrary`), `MergeKeyError`, `ConfigFileNotFound`,
`UserBlockNotFound`, `DatalibRootNotSet`, `IntegrityError`, and the three
`put` raises: `TargetExists` (a `FileExistsError`) for a file already
archived, `FileUnreadable` (an `OSError`) for a folder it cannot make or a
read-only file it is told to overwrite, and `ConformanceError` (a
`RuntimeError`) when `strict` finds the tree non-conformant. All are
subclasses of `DatalibError`.

### The saved catalogue and index

A scan of a library and a walk of a tree are saved -- beside the library, and
a copy for each user -- so they are read back rather than done again. Python
reads them as the Stata leg does (`datalib catalog`, `datalib, index use`),
and scans a library and walks a tree as it does (`datalib catalog, refresh`,
`datalib, index`):

```python
cat = datalib.catalog(refresh=True)                     # scan, save, return
cat = datalib.catalog()                                 # one row per vintage
cat = datalib.catalog("XAA", root="L:/datalib")         # one country
idx = datalib.index(use=True, root="L:/datalib")        # the saved index
idx = datalib.index("XAA/XAA_2015_XHS", use=True)       # of a subtree
idx = datalib.index("XAA", root="L:/datalib")           # walk, save, return
idx = datalib.index(root="Z:/staging", maxnodes=2000, dirs=True, sizes=True)
cat = datalib.catalog(using="from-another-pc/catalog.csv", root="D:/lib")
cat.attrs["datalib"]                                    # where the rows came from
```

Each row has `relpath` and `abspath`, this machine's folder. A copy made on
another machine (`using=`) is placed here by the root you name with `root=`,
the library's id, its name in your `libraries:` block or its network address,
never by a guess: a folder whose marker holds another library's id is passed
over. When nothing places it, `NotFoundError` names the machine and root it
records. A copy that does not match its sidecar (its bytes, rows or SHA-256)
raises `IntegrityError`, or is passed over for another saved copy that
does. With nothing saved, `NotFoundError` names the scan that makes one.

A scan (`refresh=True`) saves the catalogue beside the library and your own
copy of it. Each file is written to a temporary name, read back, and only
then put in place. Nothing is written into a folder that is not a library,
and a scan that finds no vintages is not saved over a catalogue that lists
some. A copy that cannot be written (a read-only share) is a warning naming
where it was to go. When neither copy can be written, `FileUnreadable` stops
the call, with the rows it found on the error as `.rows`.

A walk (`datalib.index()` without `use`) lists the tree breadth first, one
row per file (`pattern="*.dta"` narrows them; `dirs=True` adds one per
folder, `sizes=True` the sizes). It stops at `maxnodes` folders (400): on a
network share a folder takes about 0.35 s to open, so the cap is there, and
announced. A line is printed every minute with the rate so far, and the walk
opens with the rate of the last walk of the same folder. The index is saved
beside the library when the tree is one, and in your own folder always. A walk
that did not cover the tree (the cap, Ctrl+C, `pattern` or `maxdepth`) is
saved as partial and never replaces a complete one. `saving="tree.csv"`
writes one more copy there.

### Where it differs from Stata

Where this leg differs from the Stata leg, and why, is recorded in
`internal/divergence_register.md`: rows P1-P15 (P3 closed; P9-P14 for the
saved catalogue and index, P15 for the library on loaded data), K1-K7 for the collection-registry join, and L1-L4
for departures from upstream. The register is in the development repository
only, not the public mirror.

## Help

`help(datalib.get)` and the other docstrings are the full reference. Every
argument, in all three languages, is listed in
[`../config/surface.yml`](../config/surface.yml).

## Test

```bash
pip install -e "python/[test]"
pytest python/tests
```

Run from a full clone: the tests read files outside `python/`, among them
the shared golden cases and fixture library in `tests/`, `config/`, the Stata
sources and `VERSION`. CI runs them on Ubuntu and Windows with Python 3.10 and
3.12.

## Version

2.2.0, in `datalib.__version__` and `python/pyproject.toml`.
`python/tests/test_version.py` fails when either differs from the repository's
`VERSION` file, which all three legs share.

## Shared documents

- [`../README.md`](../README.md): overview, quick start, folder convention
- [`../00_documentation/taxonomy.md`](../00_documentation/taxonomy.md): the folder and naming specification
- [`../config/surface.yml`](../config/surface.yml): every argument, all three languages
- [`../config/folderplan.yml`](../config/folderplan.yml): what a vintage folder contains
- [`../examples/python/example_get_put_check.py`](../examples/python/example_get_put_check.py): runnable example
- [`../CHANGELOG.md`](../CHANGELOG.md): what changed and why
