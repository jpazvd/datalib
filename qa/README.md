# qa — smoke tests

Acceptance checks for `datalib`'s components. **There is no build step**: every
fixture is committed, so a clean clone can run the suites immediately. Each
`test_*.do` exercises the code under test and asserts against pinned counts
from the synthetic fixtures.

Four fixture sets live under `qa/fixtures/`:

- `api_live/` — a **verbatim capture** from the live IHSN catalogue (`BRA_2025_WBES_v01_M`), read by `test_nada_verbs.do` (NADAV-13..22). Never hand-edited; re-captured instead.
- `api_erf/` — a **verbatim capture** from a second NADA deployment (ERF), which quotes its JSON counts where IHSN writes them bare. Read by `test_nada_verbs.do` (NADAV-23..25).

- `library/` — the **filesystem** fixture: a complete datalib library of 8
  vintages across four fictional countries, committed and read by
  `test_catalog.do` and others. Its exact contents are pinned by
  `library/MANIFEST.txt`.
- `api/` — the **NADA API** goldens (small text JSON): committed and reviewed
  like code, inventoried in `fixtures/spec.yaml`, used by `run_smoke.do`
  through the `file://` transport (same code paths as the network, no
  network).

## Running locally

### Step 1 — nothing to build

There is no fixture build step. `qa/fixtures/library/` is **committed**: a
complete library of 8 vintages (6 masters + 2 adaptations) across four
fictional countries, 5 of them carrying `datalib.yaml`. See
`qa/fixtures/library/MANIFEST.txt`.

`qa/fixtures/build.sh` used to generate an uncommitted tree here. It was
retired: it named directories after real countries while holding invented
numbers, and `bash` is not on the PATH Stata's `shell` inherits on Windows, so
the suite that depended on it reported SKIPPED on the only platform the gate
runs on.

### Step 2 — run a test in Stata

**Interactive (recommended):**

```stata
. cd "C:/GitHub/myados/datalib-dev"
. do qa/test_catalog.do
```

**Batch (Windows):**

```bash
"/c/Program Files/Stata17/StataMP-64.exe" /e do qa/test_catalog.do
# log written to qa/logs/test_catalog.log
```

**Batch (macOS / Linux):**

```bash
stata-mp -b do qa/test_catalog.do
```

### Step 3 — clean up

The committed fixture tree is read, not modified — with one deliberate exception: a scan persists the shared catalogue into `qa/fixtures/library/.datalib/catalog.csv` and `scans.csv`, which `test_catalog.do` (TEST 11) requires and the root `.gitignore` excludes from commits. Suites that build a whole tree do so under Stata's temporary directory, which goes with the session.

Three kinds of thing are left behind here, all gitignored: the throwaway HOME directories the suites create (`qa/fixtures/_tmp_home*/` for `run_smoke.do`, and `_tmp_nada_home/`, `_tmp_nada_consol/`, `_tmp_nada_neg/`, `_tmp_verbs_home/` for `test_nada.do` and `test_nada_verbs.do`); the catalogue a scan persists into `qa/fixtures/library/.datalib/` (`catalog.csv`, `scans.csv`); and `qa/logs/`. Delete them freely; nothing reads them between runs.

## Test files

| Suite | File | What it asks | Checks |
|---|---|---|---|
| SMOKE | `run_smoke.do` | do the internals behave in place | 53 |
| CHECKERS | `test_checkers.do` | do the checkers classify vintages | 11 |
| CONFIG | `test_config_seam.do` | does the config seam resolve | 84 |
| CATALOG | `test_catalog.do` | does the catalogue scan, cache and filter | 38 |
| NADA | `test_nada.do` | is the catalogue client invariant to library configuration | 38 |
| NADAVERB | `test_nada_verbs.do` | does every verb parse a planted-hazard fixture and a real response | 28 |
| DISPATCH | `test_dispatch.do` | does the subcommand dispatcher route and guard | 9 |
| SEARCH | `test_search.do` | does a partial specification answer, and is nothing ignored | 19 |
| LOADDEF | `test_loaddefaults.do` | what a full specification loads | 9 |
| CONFORM | `test_conformance.do` | do the shared golden cases (`tests/cases_*.csv`) pass in Stata, against `tests/fixtures/library`, and the registry default (CONF-D) | 33 |
| INSTALL | `verify_install.do` | does the packaged install work (run through `verify_install.ps1`) | 37 |
| DET | `test_det.do` | pinned inputs, pinned answers | 70 |
| INT | `test_integration.do` | does the vendored yaml still satisfy us | 9 |
| DOC | `test_help_examples.do` | does the documentation match the code | 3 |
| VIEWS | `test_views.do` | do the display verbs put it on the screen | 190 |
| CLONE | `test_clone.do` | is every cloned file checked against the manifest (on temporary fixture libraries; needs Stata's Python) | 63 |

The counts are the ones the last recorded gate run produced -- 694 in total --
and `qa/test_history.txt` is where they come from. Treat them as the current
figure rather than a target: a suite that gains a check gains a number here on
the next run, and `run_tests.do` is the only thing that decides which suites
exist.

`run_smoke.do` builds the demo library it scans, rather than reading one out of
the repository: `examples/demo_library` was deleted in v1.1.0, and generating it
means the suite also proves the generator works.

`test_checkers.do` and `test_config_seam.do` take the repo root as an argument,
so they can run from a scratch directory whose `profile.do` shadows a machine
profile that would otherwise block batch Stata:

```bash
stata-mp -b do <repo>/qa/test_config_seam.do <repo>
```

`run_smoke.do` needs no fixture build (the API goldens are committed); run it
from the repo root the same way as `test_catalog.do`:

```bash
stata-mp -b do qa/run_smoke.do    # log: qa/run_smoke.log
```

Hosted CI cannot run the **Stata** suites (no Stata license — the same
constraint that keeps the datalib-unicef Stata conformance leg local), so they
are **manual pre-release gates**. CI does now exist for the rest:
`.github/workflows/tests.yml` runs the Python and R suites on Ubuntu and
Windows, plus the version, stamp and registry guards.

Run them through [`run_tests.do`](run_tests.do), which appends every run to
[`test_history.txt`](test_history.txt) -- red and incomplete runs included. See
[TESTING_GUIDE.md](TESTING_GUIDE.md).

That record is not ceremonial: `scripts/verify.ps1` and both workflows **fail**
when the last run is older than `VERSION`, is not `GATE GREEN`, left `INSTALL`
un-run, or left a suite unfinished. A release cannot quietly ship without
somebody having run the suites CI cannot.

It replaced a hand-written `stata-gate.txt` on 2026-08-06, after that file
recorded a suite `11/11` which had in fact hung and never completed.

## What `test_catalog.do` asserts

1. **Test 1 — scan counts** — fixture yields 8 versions = 6 master + 2 adaptation
2. **Test 2 — unfiltered list** returns all 8 rows
3. **Test 3 — filtered list** `country(XAA)` returns 4 rows (xhs v01_m, v02_m, v01_a_hcl; xsa v01_m)
4. **Test 4 — multi-filter** `country(XAA) year(2015) survey(XHS)` returns 3 rows (v01_m, v02_m, v01_m_v01_a_hcl)
5. **Test 5 — schema** `has_yaml == 1` for the 5 v01 masters that carry `datalib.yaml`
6. **Test 6 — YAML extraction** — `producer` field populated for those 5 rows when `yaml_read` is on the ado-path
7. **Test 7 — clear** drops the frame cleanly

Exit code 0 on success, 9 on any assertion failure.

## Why nothing shells out to `bash`

`shell bash "..."` from a do-file run via `StataMP-64.exe /e` hangs in some
Windows batch configurations, and `bash` is not on the PATH Stata's `shell`
inherits on Windows even when `git` is. That is why the fixtures are committed
rather than generated: a suite whose prerequisite cannot run on the only
platform the gate runs on is a suite that reports SKIPPED forever.
