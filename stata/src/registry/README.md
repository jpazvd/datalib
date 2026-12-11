# datalib registry

YAML-backed configuration for datalib's catalog and validation machinery.

## Files

| File | Schema | Used by |
|---|---|---|
| `countries.yaml` | `<ISO3>: {name, region, income_level, unicef_region, ...}` | `__dtlb_regname` (name + region/income/UNICEF region); `datalib list` populates the country view and answers `region()` / `income()` from it |
| `harmonizations.yaml` | `<HHHH>: {name, scope, domain, ...}` | `__dtlb_regname` — display enrichment only, see note below |
| `surveys.yaml` | `<CCC_SSSS>: {name, producer}` | `__dtlb_regname` — display enrichment only, see note below |
| `catalogs.yaml` | `<short>: {name, base_url, api_version, auth_type, ...}` | `_dtlb_catalogregistry`, `_dtlb_catalog` REST paths |
| `collections.yml` | `contract_version: 2`; `collections: <NAME>: {keys_hh, keys_person, [keys_birth], [default_modules], [record_counters], modules: {<m>: {level, linevar}}}` | `_dtlb_modspec, collection()` -- how an undeclared HLT/IPUMS adaptation joins (see below) |
| `examples/datalib.yaml` | per-survey metadata template | reference for survey owners |

> **No checker opens any of these files.** `_dtlb_ctrycheck` and
> `_dtlb_adaptcheck` list directories and split folder names —
> `_dtlb_ctrycheck.ado:36` and `_dtlb_adaptcheck.ado:28` are both
> `local list : dir ...`. What reads the three name registries is
> `__dtlb_regname`, and it turns a code into a name -- and, for countries, into
> a region, an income level and a UNICEF region -- for display: an unregistered
> code returns empty and succeeds. **Enrich, never gate.** A
> registry that could refuse a code would make adding a country or a survey an
> edit to this package rather than a folder on disk, which is the opposite of
> the point.
>
> **One exception, and it is not a gate.** `datalib list, region()` and
> `income()` filter on fields only the registry supplies, so a row whose code
> the registry does not carry cannot be classified either way. Those calls
> exclude it -- and say so, counting it in `r(unclassified)` and naming it in
> the view's footer, rather than dropping it silently. The row still LISTS
> whenever no such filter is applied.
>
> This table claimed until 1.9.0 that the checkers consumed these files, and the
> Stata Journal manuscript inherited the claim from it — which is why the
> correction belongs here and not only in the paper. It then over-corrected, and
> said the files were read by nothing and shipped by nothing. Both stopped being
> true when `__dtlb_regname` landed: `datalib.pkg` now installs all three.

## How files are read

These are the primitives available, and how a consumer *would* read the files —
not a description of anything a shipped `.ado` does today.

The vendored YAML library at [`../y/`](../y/) provides the parsing primitives:

```stata
yaml read using "registry/countries.yaml", frame(countries)
yaml read using "registry/harmonizations.yaml", frame(harmonizations)
```

Per-survey metadata (`datalib.yaml` files inside each survey folder) is read by
`_dtlb_catalog, scan` during catalog construction.

`catalogs.yaml` is the exception: it is parsed directly by
`_dtlb_catalogregistry` (no dependency on the vendored library, since the
registry sits upstream of everything else in the `api://` stack), and the copy
and the copy here is the **bundled fallback** — which, today, is what actually answers. `_dtlb_catalogregistry` resolves in order: `~/.datalib/catalogs.yaml` (user override, wins whenever it carries the requested short name), `~/.datalib/cache/catalogs.yaml` (a canonical fetch under 24h old), `https://jpazvd.github.io/datalib-dev/catalogs.yaml`, then this file. The GitHub Pages step is **not live**: `jpazvd/datalib-dev` is private with Pages disabled, so that URL 404s, the cache never fills, and every resolution falls through to the bundled copy — see the header of `_dtlb_catalogregistry.ado`. `docs/catalogs.yaml` is the copy that would be served if Pages were published; `python/tests/test_registry_sync.py` keeps the two payload-identical, so keep them in step at release time.
Resolution order and the consent rule for custom auth entries are documented
in `help _dtlb_catalogregistry`. Keep this fallback byte-identical to
`docs/catalogs.yaml` at release time.

`collections.yml` is the other exception, and the one registry here that is
**not** display enrichment: it decides how modules join. For an adaptation of a
registered collection (HLT, IPUMS) whose modules declare nothing of their own
(no `module_schema:` in `datalib.yaml`, no `datalib_*` chars), `_dtlb_load`
defaults to its default modules (every module, unless it names
`default_modules`: IPUMS `hh hl`) that the vintage actually has (the absent
ones named in one note, the vintage's other registry modules in a second; none
present is rc 601) and `_dtlb_mergeplan, collection()` joins them on its keys:
person modules 1:1, household modules m:1, both outer, with each module's
`linevar` read as `line_number` (HLT `hhmembers`' `hh_line_number`; IPUMS
`lineno`, `linech`, `linewm`, `linemn`). A `birth` module (IPUMS `bh`) is the
base of its own join, households m:1, and is refused next to a person module.
Contract 2 (2026-12-10) verified the IPUMS keys on real deposits --
`sample cluster hhno [line_number]` -- and names `serial` a record counter
(`_n-1` in each file): never a key, announced on every IPUMS load. `_dtlb_modspec,
collection()` hand-parses it (no yaml library needed) and finds it beside
itself -- here in a source tree, in the installation's `c/` directory once
`net install` has put it there -- and a missing file is error 601, never a
quiet fall back to other keys. It is ported from upstream
(`unicef-drp/datalib-unicef-dev` v0.9.33, `config/collections.yml`), and the R
and Python legs read byte-identical copies (`R/inst/collections.yml`,
`python/datalib/collections.yml`); `python/tests/test_collections_sync.py`
fails when the three differ.

## Schema validation

Each top-level YAML must validate against an implicit schema:

"- **`countries.yaml`** — keys are ISO 3166-1 alpha-3 codes, including four permanently *user-assigned* codes reserved for the demo library (see below). Required field: `name`. The generated fields, in rough order of coverage, are `m49`, `iso2`, `region` (World Bank), `income_level`, `sdg_region`, `sdg_commission`, `who_region`, `uis_region`, `unicef_rep_region`, `unicef_region`, `unfpa_region`, plus boolean flags (`sids`, `ldc`, `lldc`, `lifdc`, `malaria`, `vas_priority`, `oecd_fragile`, `unesco_region`, `unicef_humanitarian`, `unicef_highburden`). Not every entry carries every field — `region` and `income_level` are present on 221 of 254 — and `__dtlb_regname` returns empty for any it does not find.

  **The four demo countries.** `QMA` Ruritania, `XAA` Arcadia, `XBB` Borduria and `ZZA` Syldavia are registered with `region`, `income_level`, `unicef_region` and `synthetic: yes` so that a library built by `datalib_makelib, families(demo)` fills its region/income/UNICEF columns and `datalib list`'s filters can be exercised against it. `region` x `income_level` is a deliberate 2x2, one country per cell. They come from ISO 3166-1's user-assigned ranges, so the upstream API can never return them, and `scripts/update_countries_registry.do` carries them forward verbatim on every regeneration. `datalib_makelib.ado`'s demo block is the human-facing source; `python/tests/test_demo_registry.py` holds the two in step."

- **`harmonizations.yaml`** — keys are uppercase short codes (≤ 6 chars).
  Required fields: `name`, `description`, `scope`, `domain`. Conditional:
  `region` (if scope=regional), `country` (if scope=national).

- **`surveys.yaml`** — keys are `<ISO3>_<SSSS>`, the country code and the survey
  acronym joined by an underscore. Required field: `name`. Optional: `producer`.
  The key is compound because the same acronym names a different survey in each
  country that runs one, so `__dtlb_regname` requires `country()` here and will
  not fall back to a bare survey code.

- **Per-survey `datalib.yaml`** — required fields: `country`, `year`,
  `survey`, `version_master`. Adaptations array, statistics, and integrity
  fields are optional/auto-populated.

"## Adding a country

`countries.yaml` is **generated** by `scripts/update_countries_registry.do` from the UNICEF Country and Region Metadata API (via `crmeta`, which is not part of datalib). Do not hand-edit the generated fields — re-run the script instead. Entries the API does not list are preserved verbatim by the script's `_dtlb_carryfwd` step, which is how `WLD` and the four synthetic demo codes survive a refresh; a code the API DOES list will be overwritten by any hand edit.

The file is one alphabetical run of ISO3 keys, not a set of region blocks.

After regenerating, run the registry guards CI runs:

```bash
python -m pytest python/tests/test_registry_encoding.py python/tests/test_demo_registry.py python/tests/test_registry_sync.py -q
```"

## Adding a harmonization

Append to `harmonizations.yaml` under the appropriate scope/region block. New
harmonization tags must be ≤ 6 uppercase characters to fit the
`CCC_YYYY_SSSS_vNN_M_vNN_A_HHHH` folder convention.

## Adding a survey name

Usually: don't. `surveys.yaml` is the LAST fallback before printing the code
plain, because the archive — not this package — is what should carry the names
of what it holds. The planned precedence is

```text
vintage title -> library registry -> user override -> this file -> the code
```

**Only the last two rungs exist today.** `__dtlb_regname` reads this file and
prints the code plain when it finds nothing. The three above it arrive with the
`datalib put` subcommand of the redesign, which will record the survey name into
the vintage's `datalib.yaml` and into a registry in the library root. The
deposit helper that exists now, `_dtlb_put`, writes no metadata files at all —
see its header.

Either way this file is short by design, and it staying short is the design
working. Append here only for a programme the package itself can acquire and
name; anything broader belongs in the archive that holds the data, not in a
Stata package. See `internal/subcommand_redesign_plan.md` §5.

## Why YAML and not `.dta`?

- **Diff-able** — meaningful pull-request reviews
- **Source-of-truth without binary** — git history is the changelog
- **Editable without Stata** — researchers and metadata curators don't need
  Stata to update the registry
- **Mirrors `wbopendata-dev` pattern** — same library handles both
