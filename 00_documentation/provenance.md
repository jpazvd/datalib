# Integrity records: the manifest and the provenance sidecar

How a datalib library records what each of its files should be, and the rules
any tool that writes, copies, checks or retires a library file must follow.

Status: **the record formats below are in use** (on the NAS library since
22 Nov 2026, written by `dl_integrity.py` v1 in the `datalib-manifest`
repository; `datalib clone` reads the manifest since v1.15.0). **The commands
in the last section are planned, not built.** Nothing in this note changes what
datalib does today.

Machine-checked by `python/tests/test_provenance_spec.py`, against the examples
in `qa/fixtures/integrity/`.

## Two records, kept apart on purpose

| | Where | Travels with the file | Survives the file's failure |
|---|---|---|---|
| **Manifest** | Outside the library: one `<library>.tsv` per library root, in a git repository | No | **Yes** |
| **Sidecar** | Beside the file: `<file>.provenance.json` | **Yes** | No |

A copy job, a disk fault or a mistaken overwrite can damage a file and its
sidecar together. It can't reach a row committed elsewhere. So:

- **The manifest row is the reference.** A check compares the file with its
  row. (This is `clone`'s rule; see `taxonomy.md`, "The reference is the
  manifest, not the sidecar".)
- **The sidecar is the second witness.** It must agree with the row. A file
  and sidecar that agree with each other but not with the row are a finding:
  both may have been rewritten together.
- **A file is in the library only once its row is committed and pushed.**

## The manifest: `<library>.tsv`

One file per library root, named after the root's folder (`datalib-edu.tsv`
for `L:/datalib-edu`). Tab-separated, UTF-8, LF line endings, a header line,
**rows sorted by `path`** (byte order), one row per file. Sidecars have no rows.

| Column | Content |
|---|---|
| `path` | The file's path from the library's parent folder, `/`-separated, **starting with the library root's folder name**: `datalib-edu/WLD/WLD_2012_PISA/WLD_2012_PISA_v01_M/Data/Stata/INT_PAQ.dta` |
| `size_bytes` | Size in bytes |
| `sha256` | Lower-case hex SHA-256 of the whole file; **empty when `status` is `damaged`** |
| `status` | `verified`, `baseline` or `damaged` (below) |
| `action` | How the row was made: `fingerprint` (an existing file hashed as found), `deposit`, or a repair or copy action named by the tool |
| `origin` | Where the bytes came from, in words; may name a URL |
| `recorded_utc` | When the row was recorded, `YYYY-MM-DDTHH:MM:SSZ` |

A row changes only by a deliberate deposit or repair, in its own commit that
says why. Readers must not trust `path` to be a path (`clone`'s rules on
absolute paths, drive letters and `.`/`..` parts apply to every reader). A sidecar
whose `path` is absolute, starts with a drive letter, or has an empty, `.` or
`..` part is invalid.

## The sidecar: `<file>.provenance.json`

A JSON object, UTF-8. Schema `datalib-provenance/1`. Datalib's listings
already ignore these files (v1.14.2).

```json
{
  "schema": "datalib-provenance/1",
  "path": "datalib-edu/SSA/SSA_2024_PASEC/SSA_2024_PASEC_v01_M/Data/Stata/PASEC2024_GRADE10.dta",
  "format": "dta",
  "size_bytes": 237469371,
  "mtime": "2026-11-25T15:38:37Z",
  "sha256": "e0bf10ea27833dc879e9552f890b8c70cf06bcfac9761547714c54c931403b46",
  "integrity": {
    "status": "verified",
    "checks": ["no_robocopy_header"],
    "verified_against": [
      {"type": "copy_check", "ref": "<staged copy>", "matched": true, "detail": "SHA-256 re-read after copy"},
      {"type": "expected_sha256", "ref": "<where the expected hash came from>", "matched": true}
    ],
    "hashed_at": "2026-11-25T15:38:39Z",
    "hashed_by": "dl_integrity.py v1 on CORISCO"
  },
  "source": {"publisher": "CONFEMEN/PASEC", "collection": "PASEC2024", "origin": "<where the bytes came from>"},
  "copies": []
}
```

| Field | Required | Content |
|---|---|---|
| `schema` | yes | Exactly `datalib-provenance/1` |
| `path` | yes | As the manifest's `path`; equal to the row's |
| `format` | yes | The file's extension, lower-case, without the dot; `""` if none |
| `size_bytes` | yes | Integer; equal to the row's |
| `mtime` | yes | The file's modification time when hashed, UTC, `YYYY-MM-DDTHH:MM:SSZ` |
| `sha256` | yes | 64 lower-case hex characters, equal to the row's; **`null` when status is `damaged`** |
| `integrity.status` | yes | `verified`, `baseline` or `damaged`; equal to the row's |
| `integrity.checks` | yes | List of the structural checks run (vocabulary below) |
| `integrity.verified_against` | yes | List of comparisons (below); may be empty |
| `integrity.hashed_at` | yes | When the hash was taken, UTC |
| `integrity.hashed_by` | yes | The tool and version, and the machine |
| `integrity.note` | when damaged | Why the file is judged damaged |
| `source.publisher`, `source.collection`, `source.origin` | yes | Strings; may be empty except `origin` |
| `copies` | yes | List of verified copies elsewhere (below); may be empty |
| `build` | no | The record the tool that built the file wrote for it, kept as written (for example cso-toolkit `dw_save`'s sidecar, or `ipumsmics.build-file/1` for a generated build file). A `path` in it that named the build machine is replaced by the library path, and the old value is kept as `path_at_build`. The integrity fields never depend on it |

### Status: what the hash is worth

| Status | Meaning | `sha256` |
|---|---|---|
| `verified` | The hash was matched against something **independent** of this copy: a hash the publisher or an earlier record gave, a fresh download, another copy known good | the file's |
| `baseline` | The file passed the structural checks, but nothing independent was compared. The hash records the file as found, so every later copy can be checked against it | the file's |
| `damaged` | A structural check failed (a robocopy restart header, a zero-filled tail, a bad format signature), or the file's size differs from a good copy in another store (`size_vs:<store>`). No hash is recorded, so that nothing can certify a copy of it | `null` |

A `copy_check` alone **does not** make a file `verified`: it proves the copy
equals its source, not that the source was right. `dl_integrity.py` v1 also
accepts a `declared` entry (a person's word, no hash compared) as enough for
`verified`; that is weaker than the other types and is an open question for the
commands below.

### `integrity.checks` vocabulary

| Check | Passed means |
|---|---|
| `no_robocopy_header` | The file does not start with `9b 7a 38 00`, the header an interrupted `robocopy /Z` leaves in a full-size, mostly zero file |
| `tail_not_zero` | The last 64 KB are not all zeros |
| `format_magic:<what>` | The format's start (and, where it has one, end) signature is right, e.g. `format_magic:pdf+eof` |
| `size_vs:<store>` | The size equals the copy's in that store, e.g. `size_vs:Z:`; `integrity.note` names the listing compared. Failed: the file is cut short or padded |
| `empty` | The file is empty (recorded, not a failure; an empty file whose copy elsewhere is not empty fails `size_vs`) |
| `scan:<result>`, `class:<label>`, `flag:<label>` | Results carried over from the 21 Nov 2026 scan |

A cut-short file passes the header and tail checks: it has no restart header,
and its last bytes are whatever the copy reached. On 4 Dec 2026, 38 library
files and 4 staging files recorded `baseline` turned out shorter than their
Azure copies (2 and 4 of them empty), and were reclassified `damaged` with
`size_vs:Z:`. A hash of a file that nothing independent was compared with
records it; it does not show it is right.

### `integrity.verified_against` entries

`{"type": ..., "ref": ..., "matched": true|false}`, plus an optional `detail`
and `retrieved_utc`. Types in use:

| Type | Compared with |
|---|---|
| `copy_check` | The source of this copy, re-read after copying (not independent) |
| `expected_sha256` | A hash recorded earlier somewhere else; `ref` says where |
| `publisher_download` | A fresh download from the publisher |
| `sha256_equal` | Another copy, byte for byte |
| `declared` | A person's statement; no hash compared |

### `copies` entries

Empty in every sidecar written so far. When a tool verifies a copy of the file
in another store, it appends:

```json
{"store": "Z:", "path": "datalib/BGD/.../BGD_2025_MICS_v01_M.zip", "at": "2026-12-04T06:04:58Z",
 "by": "<tool and version, machine>", "read": "uncached", "sha256_matched": true}
```

`read` says how the copy was read for the check: `uncached` (the OS cache
bypassed), `server` (hashed on the machine that stores it), or `cached`
(which proves little on a network share). One sidecar then shows every place
its file has been verified.

`copies` is always a list, and every entry has `sha256_matched` exactly `true`:
a copy whose hash did not match is not a verified copy and is not recorded
here.

## The integrity contract

Every tool that writes, copies, checks or retires a library file follows these
rules, in every language. Rules 1, 3 and 4 are `clone`'s today.

1. **Nothing is written in place.** Write to a `.part` name, re-read it,
   compare its SHA-256, then rename it into place. A rename that would
   overwrite fails. (July 2026: an interrupted `robocopy /Z` left 3,798 library
   files full-size and mostly zeros.)
2. **Every library file has a sidecar**, written after the file is in place.
3. **The manifest row is the reference; the sidecar is the second witness.**
4. **A copy is accepted only if its hash matches the row.**
5. **A check of a copy on a network share bypasses caches**: re-read with OS
   caching off, or hash on the server. Otherwise it reads the copy still in
   memory, not what was stored.
6. **Every verified copy is recorded** in the sidecar's `copies`.
7. **A staging copy is deleted only after the library copy is checked**: it
   exists, its size and SHA-256 re-read now match the row, its sidecar holds the
   same hash. The staged file's own size and SHA-256 must also match the row,
   both when the check starts and again just before deletion; a staged file
   that differs is kept and reported, because its bytes were never preserved.
   What remains is a record of every file removed.
8. **Commands that delete or move are dry runs by default.**
9. **A load never silently reads a damaged file.**

## The commands (planned)

Each will be declared in `config/surface.yml` in the same change that builds
it, in Stata, R and Python together, and tested under shared case ids.

| Command | Does |
|---|---|
| `deposit` | From a plan of files and expected hashes: check on arrival, write under rules 1–2, add the manifest rows |
| `verify` | Check files against rows and sidecars: quick (size, header, tail, format end marker) or full (SHA-256); given another store's listing, also each size against it |
| `mirror` | Copy to a second store under rules 1, 4, 5 and 6 |
| `retire` | Empty a staging folder under rule 7 |
| `repair` | Replace a `damaged` file from another copy; move the old one out of the library. The repaired file is `verified` if the source's hash is independently known, otherwise `baseline` with the source named; a source that fails a structural check is refused |
| `clone` | **Exists (v1.15.0).** Local working copies, checked against the manifest |

The cases every leg must pass are listed in `qa/fixtures/integrity/cases.csv`.
