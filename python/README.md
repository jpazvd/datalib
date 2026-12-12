# datalib (Python)

Access the IHSN-organized survey microdata archive — the Python member of the
`datalib` cross-language family (Stata / Python / R). See
[`../00_documentation/taxonomy.md`](../00_documentation/taxonomy.md) for the shared specification.

## Install

```bash
pip install -e python/          # from the repo root
```

Requires `pandas`, `pyreadstat` and `pyyaml`.

## Configure

The archive root resolves in a fixed order, and **without touching the disk**:

| # | Stage (`source_stage`) | Where it comes from |
|---|---|---|
| 1 | `argument` | `root="F:/datalib"` passed to any call |
| 2 | `env` | `DATALIB_ROOT` |
| 3 | `config_generic` | the `datalib:` key of `~/.config/user_config.yml` |
| 4 | `config_package` | the same key of `~/.config/datalib_config.yml` |

The first non-empty candidate wins and is returned as given — a configured
archive that is momentarily unreachable fails when a file is opened, rather than
resolving somewhere else. The two configuration files are read block by block
and never merged: the root comes from the first whose block for your username
carries a non-empty `datalib:` key.

This leg **reads** those files; it does not write them. Authoring is opt-in and
lives on the Stata side (`getuserconfig, create` / `edit`), so anything Python
consumes here was written deliberately — by a person or by that command — rather
than materialised by a failed read. The file is two lines; writing it by hand is
equally fine.

```bash
export DATALIB_ROOT=F:/datalib   # or pass root="F:/datalib" to any call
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

# deposit a dataset (builds the IHSN folder, writes DDI + codebook, validates)
datalib.put(df, country="BRA", year=2023, survey="SAEB",
            collection="GMD", module="adult")

# validate the archive
violations = datalib.check()          # [] means conformant

# keep local copies of library files, each checked against the manifest
report = datalib.clone("WLD_2023_TIMSS_v01_M/Data/Original",
                       to="data/_datalib/datalib-edu", root="L:/datalib-edu",
                       manifest="C:/GitHub/datalib-manifest/manifest")
```

- No `collection` ⇒ **MASTER** (original, immutable); with `collection` ⇒ **HARMONIZED**.
- An omitted `vm`/`va` loads the **latest** vintage and says so on stderr, so a
  log records which delivery the numbers came from. Pin one with `vm=1`.
- `get` takes the Stata front door's load options under the same names and in
  the order R's front door takes them:
  `get(country, year, survey, module, collection, vm, va, latest, root, master,
  adaptation, wrk, filename, nomerge, nowarning)`.
  `nomerge=True` returns the finest (base) module alone and names the modules
  it did not join; `nowarning=True` drops the join report and nothing else.
  Provenance is in `df.attrs["datalib"]`. (`metadata=` was removed: Stata has
  no such option; labels stay readable with `datalib.io.read_dta`.)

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

`datalib_load(country, year, survey, modules, collection, kind, master_version,
adaptation_version, filename, merge, root, verbose, columns,
convert_categoricals, engine)`: the Stata options first, then the pandas-only
reader options. `verbose=False` is Stata's `quietly`.

Where this leg differs from the Stata leg, and why, is recorded in
`internal/divergence_register.md` (rows P1-P7).

## Test

```bash
pip install -e "python/[test]"
pytest python/tests
```
