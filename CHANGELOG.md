# Changelog

All notable changes to **datalib** are documented in this file.
Format is based on [Keep a Changelog](https://keepachangelog.com/).
Commit hashes in the 2026-07-04 entry reference the mirror repo (jpazvd/datalib, branch `trip`), where that work was first committed before being ported here.

Entries are version-headed from v1.1.0 onwards; the date-headed entries below it are kept as they were written.

## v2.4.0 — 2026-12-30

### Added

- **R reads the saved catalogue and index: `datalib_catalog()` and
  `datalib_index(use = TRUE)`** (plan phase E3). They are a port of Python's
  `datalib.catalog()` / `datalib.index()` (`saved.py`), routine by routine,
  with the same rules:
  - which copy is served, the library's or this user's own;
  - when this user's copy proves it describes the library: by root,
    network address or id, and never when the recorded root is a copy of the
    library;
  - the pairing rule: rows, bytes, SHA-256 and `walk_id` against the sidecar;
  - the partial-walk rule;
  - the re-root rules for a file named by `using`.

  The rows come back with `abspath` for this machine. `attr(df, "datalib")`
  says where they came from. The per-user copies have the names the Stata leg
  gives them, so R finds a copy that Stata or Python saved. R only reads:
  `refresh = TRUE`, or an index without `use`, is an input error that names
  the Stata command to run. Errors carry the taxonomy's classes
  and Stata's codes: not found (601), refused by the sidecar
  (`datalib_error_integrity`, 459), input (198). `R/tests/testthat/test-saved.R`
  runs Python's cases from `test_saved.py` on the same cross-language fixture
  (`qa/fixtures/portable`). Differences from Python are in divergence row R8.

- **Python scans a library: `datalib.catalog(refresh=True)`** (plan phase
  E2b). `python/datalib/scan.py` ports Stata's scan writer routine by routine
  (`_dtlb_catalog_scan`, `_save`, `_pairwrite`, `_logrow`, `_keptrows`,
  `_savenote`). A scan:
  - walks `<root>/<CCC>/<CCC>_YYYY_SSSS/<vintage>`, one row per vintage
    folder, with producer, license and modules from a master's
    `datalib.yaml`;
  - saves the catalogue beside the library and this user's copy of it. Each
    CSV and its sidecar is written to a temporary file, read back, and only
    then put in place; then a row is added to `scans.csv` (newest first, 200
    kept, older rows moved to their columns by name);
  - writes nothing into a folder that is not a library, or beside a marker
    kept as a file;
  - does not save an empty walk over a catalogue that lists vintages (#231);
  - says which copy failed and where it was to go. When no copy is saved it
    raises `FileUnreadable` (Stata's r(603)), with the scanned rows on the
    error as `.rows` (#235).

  On the fixture library the rows equal the ones Stata 17 saved, apart from
  `walk_id`. Stata reads the pair Python writes, and so does R's reader
  (#254). With no saved catalogue, the message now names
  `datalib.catalog(refresh=True)` rather than the Stata command.
  `python/tests/test_scan.py` runs the scan cases of `qa/test_catalog.do`
  (TESTS 11-15b, 12, 12c, 12e, 16c, 16d and 19-21). Differences from Stata
  are in divergence row P13.

- **Python walks a tree: `datalib.index()` without `use`** (plan phase E2b,
  the rest of it). `python/datalib/walk.py` ports Stata's `datalib, index`
  and its save routines (`_indexlast`, `_indexsave`, `_indexput`,
  `_indexnote`). It takes the walk's options: `maxdepth`, `maxnodes` (400),
  `sizes`, `dirs`, `pattern`, `saving` and `replace`. A walk:
  - lists the tree breadth first, one row per file and, with `dirs`, per
    folder, and stops at the `maxnodes` cap, which is announced with what it
    would take to raise it;
  - prints a line every 60 seconds with the rate so far, and opens with the
    rate of the last walk of the same folder of 25 folders or more;
  - saves the index beside the library when the tree is one, and per user
    always, each pair read back before it is put in place, then a history
    row. A walk that did not cover the tree (the cap, Ctrl+C, `pattern` or
    `maxdepth`) is saved as `.partial` and never replaces a complete one; a
    complete walk removes the partial. Ctrl+C saves what was walked, then
    stops the call;
  - writes one more pair with `saving="<file>.csv"`, and refuses to overwrite
    it or its sidecar without `replace` (`TargetExists`, rows on `.rows`).

  On the fixture library the rows equal the ones Stata 17's walk saved, in
  the same order, apart from `walk_id`; Stata and R read the index Python
  writes. With no saved index, the message now names `datalib.index(...)`
  rather than the Stata command. `python/tests/test_walk.py` runs the checks
  of `qa/test_catalog.do` TEST 17. Differences from Stata are in divergence
  row P14.

- **Loaded data says which library it came from, in terms that hold on
  another machine** (plan phase F). Until now the data carried only the
  vintage folder's path on the machine that loaded it. Stata, R and Python
  now also record:
  - the library root it was loaded through;
  - the vintage folder relative to that root (`relpath`, forward slashes);
  - the library's id, read from `.datalib/marker`, or nothing when the
    marker has none (`datalib config, libraryid` adds one).

  Stata stamps the `_dta` characteristics `datalib_root`, `datalib_relpath`
  and `datalib_library_id` on every load that stamps `datalib_source`.
  `datalib whence` prints them and returns `r(root)`, `r(relpath)` and
  `r(library_id)`. R adds the same names as attributes, and Python adds
  `root`, `relpath` and `library_id` to `df.attrs["datalib"]`. On one library
  copy with an id, the three give the same `relpath` and `library_id`. The
  plan also listed the walk of the saved catalogue the vintage was found
  through, but no loader finds a vintage through the saved catalogue (each
  lists the library's folders), so there is none to record. Differences
  between the languages are in divergence row P15.

### Changed

- **`dev` moves to 2.4.0**, the first PR of the cycle (#219). `VERSION` and
  the six surfaces that repeat it (`R/DESCRIPTION`, `pyproject.toml`,
  `__init__.py`, `datalib.pkg`, `stata.toc`, `CITATION.cff`) and the README
  table now say 2.4.0. The bump moves no file stamp: a file is restamped only
  when a PR changes it.
- **R and Python: `put` raises the taxonomy's classes.** Three of the five
  rows of `config/error_taxonomy.csv` marked `planned` are built and raised,
  by `datalib.put()` and `dl_put()`:
  - `target_exists` (Stata 602): the file is already archived and
    `overwrite` was not given. Python `TargetExists`, R
    `datalib_error_exists`.
  - `file_unreadable` (603, and 693 for a folder): a vintage folder cannot
    be made, or the file to overwrite cannot be written. Python
    `FileUnreadable`, R `datalib_error_unreadable`. Python checks a read-only
    target before writing, because pyreadstat 1.3.3 ends the Python process,
    uncatchably, when it writes over one (exit 127); R wraps haven's error.
  - `conformance_failed` (459): `strict` found the tree non-conformant after
    the write. Python `ConformanceError`, R `datalib_error_conformance`.

  Each Python class also inherits what `put` raised before
  (`FileExistsError`, `OSError`, `RuntimeError`), and each R condition keeps
  `error` in its class vector, so existing handlers still fire. R conditions
  carry the Stata code as `stata_rc`. The other two rows are settled rather
  than built: `data_would_be_lost` (4) is now `stata_only`, with no R or
  Python class, because it guards data held in Stata's memory and R and
  Python return data frames; `transport_failed` (677) stays `planned` until R
  or Python has a remote catalogue client. `test_error_taxonomy.py` now
  requires a `raised` row's Python exception to be raised somewhere (it
  used to be enough to define it), and accepts `stata_only` only for a row
  that names no class.

### Fixed

- **A local disk is no longer recorded as offline.** On any drive but C:, one
  lookup of a folder that was not there recorded the whole drive in
  `~/.datalib/offline_volumes.txt`, and every later session skipped it. The
  guard meant for mapped network drives could not tell a local disk from one:
  `net use` lists mapped letters only and calls the rest "unknown", and only
  "connected" ever cleared the record. On one machine F:, a local disk
  holding a library and this checkout, had been recorded since 10 Aug 2026.
  `_dl_islib` now asks Windows for the drive type (`GetDriveTypeW`, which
  touches no share): a fixed, removable, optical or RAM disk is never
  recorded, and a record an earlier version left for one is dropped on the
  next lookup, with a note. Network drives and letters Windows cannot classify
  keep the old rule. Needs Stata 16 or later with Python; without it nothing
  changes. `datalib config, retryvolumes` still forgets every record.
- **`datalib config, list` makes nada a link only when `nada.ado` is there.**
  The row keyed on `catalogs.yaml` alone, so a registry left in PLUS by an
  older install linked a command that was not installed, breaking the rule
  the other rows follow. It now says `not installed`, as the ibge row does.

### Tests

- **The QA gate no longer reads or writes the operator's offline-drive
  record.** Each run keeps its own in its scratch folder, as #229 did for the
  catalogue cache, and puts the setting back at the end. CONFIG's CFG-94 looks
  up a library that is not there inside the checkout; with the checkout on F:,
  it wrote F: into the operator's record, and DET and VIEWS then skipped the
  committed fixture. New CONFIG checks V18–V21 cover the local-disk rule (V21
  on the disk this checkout is on), CFG-91d the nada row, and
  `test_qa_scratch.py` the redirect.
- **Two checks no longer pass by accident of the machine.** CATALOG's T15b(3)
  compared the scan log's `datalib` column with `_dtlb_catalog.ado`'s stamp;
  since #226 that column is the package version, so it passed only while the
  stamp and `VERSION` agreed, and failed on this bump. It now reads `VERSION`.
  CONFIG's D5a ("nothing configured, no demo: resolution fails") ran
  discovery from the checkout, whose parent folders can hold a real library
  (F:/datalib); it runs from the scratch folder now.

## v2.3.0 — 2026-12-21

### Changed

- **A file's version stamp now says which release changed it (#219).** A file
  changed in a pull request must carry a stamp above the released copy on
  `main` and at least `VERSION`; it may equal the copy on `dev`. The rule used
  to be "above the base branch's copy", so every PR in a cycle raised the
  stamp again, and by release day it ran ahead of the package: 2.2.1 shipped
  `datalib.ado` stamped v2.2.3, and `which datalib` read as the wrong release
  installed. `dev`'s `VERSION` now moves to the next release at the start of
  a cycle, and each file changed in that cycle is stamped with it once; a
  stamp may equal the copy on `dev` but not fall below it.
  `scripts/check_versions.py` takes `--released origin/main`, and CI passes
  it. `scripts/bump_version.py --touched origin/dev` follows the same rule
  without changing `VERSION`, leaves a file that already passes alone, and
  stamps a command that versions ahead of the package with the next patch of
  its released stamp. It reads a file's stamp with the checker's own reader,
  so it can raise every stamp form the checker judges, and it fails (exit 1)
  on a touched file that has lost its stamp. Both scripts reject a malformed
  `VERSION` with their own message.
- **`scripts/bump_version.py` also updates the README's component table**,
  which `test_version.py` already required to equal `VERSION`.
- **`datalib config, list` shows the package version (Stata; #219).** The
  `package` row now gives the package version and where it came from: for an
  installed copy, the last `datalib.pkg` entry in the `stata.trk` of the ado
  folder it was installed into, PLUS or one chosen with `net set ado` (what
  `ado describe datalib` shows), flagging several entries because
  `ado uninstall datalib` then refuses; for a checkout, `VERSION`. The file
  is read so that no other package's line in it can stop the report. The
  `datalib.ado` stamp, which is what `which datalib` prints, has a row of its
  own. `r(version)` is now the package version; the stamp moved to the new
  `r(ado_stamp)`, with `r(pkg_origin)`, `r(pkg_from)` and `r(n_pkg_entries)`.
- **A library on the network is checked by asking its file server, in Stata,
  R and Python (#230).** Before a library root is read, datalib finds the
  server behind it and tries to open a connection to its file-sharing port
  (445, or 2049 for NFS), limited to 2 seconds:
  - the server is found with `net use` for a Windows drive letter, in the path
    for `//server/share`, and in the mount table on macOS and Linux;
  - one that does not answer is skipped at once, with `<root> was not read:
    its server <server> did not answer on port 445 within 2 s.`, the same
    sentence in all three;
  - one that answers is read, even when Windows lists the drive as
    `Disconnected`.

  Stata used to go by Windows' list of mapped drives, and R and Python had no
  check at all. That list is wrong both ways. On 17 Dec 2026 it listed L: as
  `OK` while the NAS behind it answered nothing, so each library on L: waited
  out the operating system's timeout and a reinstall took 31 minutes; and it
  listed Z: as `Disconnected` while Azure Files answered in 0.16 s.
  - **Where it runs:** Stata's `_dl_islib`, so `datalib root, find`,
    `datalib`, `datalib config, list` (which shows such a library as
    `NO ANSWER`), `datalib list` and `datalib browse`; R's `dl_require_root()`;
    Python's `_library_root()`.
  - **Cost:** an answer is reused for 10 seconds. The local disk and unmapped
    letters are never asked. Without Stata's Python, or with the limit set to
    0, Stata goes by Windows' list as before.
  - **The limit:** `global datalib_probe_timeout`, R's
    `options(datalib.probe_timeout =)`, or the environment variable
    `DATALIB_PROBE_TIMEOUT` for all three. It is whole seconds (R's sockets
    take nothing finer), with a fraction rounded up.
  - **One file, two languages:** Stata and Python run the same file,
    `python/datalib/_reach.py`, shipped to Stata as
    `stata/src/_/__dtlb_reach.py` and checked byte for byte; R's `reach.R`
    follows the same rules. The package now ships 94 files.

### Fixed

- **The IPUMS registry entry describes API v2 (#223).** `harmonizations.yaml`
  gave the IPUMS endpoint as `https://api.ipums.org/extracts/v1`, and the
  comments in the unshipped `_dtlb_ipums_extract` skeleton sent the key as
  `Authorization: Bearer <key>`. The shipped transport `__dtlb_ipums_api_read`
  uses API v2 with the raw key, as IPUMS documents. The entry now gives the
  API's base, `https://api.ipums.org` (the transport's default), with a new
  `api_version: 2` field, and its notes give the v2 paths and contract. The
  registry's schema comment defines `api_endpoint` as the base and
  `api_version`, and says that `auth: api_key` means the raw key, unlike
  `auth: bearer`. The skeleton's comments now match. No code reads these
  fields yet, so nothing changes when datalib runs.
- **A drive read as disconnected no longer stays skipped for the whole Stata
  session** (#226). datalib asks Windows whether a mapped drive is connected
  before touching it, so that a dead share costs 0.1 s rather than minutes.
  It kept that answer for the session, so a drive that came back stayed
  skipped. `net use` said OK and the folder listed in under a second, but
  `datalib` still refused the library until `datalib config, retryvolumes` or
  a restart. Now an answer that would skip the drive is asked again on every
  call, and no longer marks the drive dead. The refusal message says the
  reading was just taken, and no longer sends you to `retryvolumes`. For an
  idle share that Windows itself still calls disconnected, it says to open
  the drive once. `datalib config, list` shows such a library as
  `DISCONNECTED L:` rather than "not found".
- **The catalogue records which datalib release scanned it** (Stata; #226).
  The `datalib:` field of `catalog.yml`, `index.yml` and the per-user
  sidecars, and the `datalib` column of each `scans.csv`, carried the version
  stamp of one internal file, `_dtlb_catalog.ado`. File stamps move with each
  change to that file, so a library scanned with 2.2.1 installed recorded
  `2.2.6`. These fields now record the package version, read the way
  `datalib config, list` reads it (#219): from `stata.trk` for an install,
  from `VERSION` for a checkout, `unknown` when neither says. The reader moved
  out of `datalib_config.ado` into a new helper, `__dtlb_pkgversion`, which
  both call. Rows written before 2.3.0 keep the stamp they recorded. The
  help now also says that `catalog.csv`'s `library` column is the library's
  folder name, while the sidecar's `library: name:` is the name the scanning
  user's configuration gives it.
- **"No vintages found" no longer sticks for the session** (Stata; #231).
  `datalib list` kept the catalogue it last read for the rest of the session,
  and a result with no rows was kept like any other. Once one call found
  nothing, every later call reused the empty answer: on 15 Dec one session
  said "No vintages found under L:/datalib" while a fresh one loaded 1,080
  vintages from the saved catalogue. An empty answer is no longer kept. And
  the frame now records which library it holds, because other commands
  (`datalib catalog`, the search below) fill the same frame: `datalib list`
  could show another library's catalogue as this one's. The message for an
  empty library now offers `datalib list, rescan`, and that link, like the
  one under the table, names the library it was shown for.
- **A scan that finds no vintages is not saved over a catalogue that lists
  some** (Stata; #231). A network share that reads as empty while it
  reconnects, or a folder moved out for a moment, looks exactly like an
  empty library, and saving that scan emptied the shared catalogue that
  every reader of the library uses, and the user's own copy, until someone
  scanned again. Both copies are now left as they were, a warning names
  them, and `r(save_refused)` and `r(kept_n)` say so. A library that really
  is empty, with nothing saved for it, is saved as before.
- **`datalib` with part of a specification reads the saved catalogue**
  (Stata; #231). `datalib, year(2015)` and the like walked the whole library
  on every call, and each walk rewrote the shared catalogue: on a
  1,080-vintage network library, about five minutes a call. It now answers
  from the saved catalogue, as `datalib list` does, says how old that is,
  and walks the library only when no catalogue is saved.
- **`datalib list, survey` with filters that match nothing** said "Nothing
  matches" instead of stopping with r(111) (Stata; #231). The other three
  views already did.
- **Saving the catalogue: a warning for each copy that fails, an error only
  when neither is saved** (Stata; #235). A scan saves the shared copy beside
  the library and the user's own copy. A copy that can't be written is now a
  warning naming that copy and its file, whichever copy it is; the shared
  copy's failure used to be a note. The command goes on, since the other
  copy is in place. The catalogue is kept in frame `dtlb_catalog_unsaved`,
  with the line that exports it, only when no copy was saved, and the
  command then stops with r(603). Before, it finished with rc 0, so a
  do-file carried on as if the scan had been saved. A copy not written on
  purpose (a folder that is not a library, a marker left as a file, the
  refused empty scan above) is not a failure. Callers that run the scan
  under `capture` pass the new `deferfail` option, which returns
  `r(save_failed)` instead of the error, so `datalib list` no longer reads
  the whole library a second time to show it.
- **`datalib list` says "just scanned" only on the call that scanned**
  (Stata; #237). After one scan, by `datalib list` or `datalib browse`,
  every later listing in the session printed `Inventory: just scanned`,
  even when it reused the catalogue held in memory. The label never aged:
  a session left open for days still said "just scanned", and the rescan
  link was never shown. Later calls now give the catalogue's age, as they
  already did for a catalogue loaded from disk: `scanned today`, `1 day
  old`, and so on, each with the rescan link.
- **Every Load link `datalib study` offers opens its data** (Stata; #241).
  With no modules declared, `study` made a module of every `.dta` in
  `Data/Stata`, removing the `<idno>_` stem wherever it occurred and keeping
  a name without it whole. But `datalib, module(m)` opens `<idno>_<m>.dta`
  only. So the Load links of a master filed with its producer's file names
  (`producer_file.dta`, `AFHR70FL.DTA`), and of a vintage deposited as one
  `<idno>.dta` (#201), stopped with r(601). Now the modules are the files
  whose names start with `<idno>_`, as the loader reads them. Every other
  `.dta` is listed under `Other data files`, and its link opens it by name
  with `filename()` and `data`. `<idno>.dta` with no module file beside it is
  the vintage's data, and its link is the call with no `module()`.
  `r(modules)` holds the modules only; the new `r(other_files)` and
  `r(n_other_files)` give the rest. The loader is unchanged.
- **`Doc` and `Programs` are listed with their sub-folders** (Stata, R,
  Python; #242). The folder convention files documents in
  `Doc/Questionnaires`, `Doc/Reports` and `Doc/Technical`, and
  `datalib create` makes those three folders. But every listing of the two
  sections read the top level only. So in a vintage laid out the standard
  way, `datalib study` reported `Doc 0 file(s)` and `r(n_doc)` 0, `datalib, doc`
  said Doc held no files, `datalib files, section(doc)` listed none, and
  `datalib vintages` offered no `[doc]` link, however many documents there
  were. Now `datalib files` (Stata), `datalib_files()` (R) and `files()`
  (Python), for `doc` and `programs`, list the files of the sub-folders too,
  as paths relative to the section (`Reports/report.pdf`). Each folder's own
  files come first, in the order they had before, then each sub-folder in
  turn. `pattern()` is matched on the file's own name, so `*.pdf` finds the
  PDFs at any depth. So do `datalib, doc` and `datalib, programs`, the older
  `_foldernav` DOC and PROGRAMS views, `study`'s counts and `vintages`'
  links. Provenance sidecars are still not listed or counted. Folders named
  with a leading `.` are not walked. A link to a folder (a symbolic link, or
  a junction on Windows) is walked like the folder, in all three languages,
  since Stata cannot tell the two apart. The walk stops 20 levels down. A
  flat folder lists exactly as before, and the data sections stay flat.
  Stata's walk is a new helper, `_dl_lstree`; the package now ships 91
  files.
- **A load that finds nothing to open says what the vintage holds** (Stata,
  R, Python; #245). A vintage's `Data/Stata` can hold files the loader does
  not open by module, such as a master filed under its producer's names
  (`AFHR70FL.DTA`). When a load found nothing, the error named what it had
  looked for but not what was there, worded differently in each language,
  and never mentioned `filename()`, the call that opens such a file. Now,
  with no module asked for, or with a module whose `<idno>_<module>.dta` is
  missing, the three say the same thing: what was looked for, then the
  `.dta` files the folder holds (sorted, ten named, then "and N more"), and,
  when one of them is neither `<idno>.dta` nor `<idno>_<module>.dta`, the
  call that opens it: `filename(AFHR70FL.DTA) data` in Stata,
  `filename = "AFHR70FL.DTA"` in R, `filename="AFHR70FL.DTA"` in Python. A
  folder with none says "It holds no .dta files." The error is still 601 and
  its class unchanged. The same applies to an HLT or IPUMS adaptation, where
  Stata now gives the registry's line first, as R and Python already did,
  instead of "holds neither". In Stata, every module asked for is checked
  before any is read, so a missing second module no longer leaves the first
  in memory in place of the caller's data. The helper is `_dl_dtalist`; the
  package now ships 92 files.

### Documentation

- **`help datalib` no longer copies its helpers' internals.** Its Subroutines
  and Return Macros sections had drifted from the code: one helper was said to
  prompt for a new collection, another to serve commands that do not call it,
  and the return lists missed most of what the helpers return. One Internals
  table now links to each helper's own help page, and Saved Results says what
  `datalib` passes on. `_dtlb_adaptcheck` and `_dtlb_svycheck` list the results
  they actually return.
- **The per-user catalogue copy is named where it lives**, in `help datalib list`
  and the internal `__dtlb_userhome` page: `~/.datalib/catalog_cache` since
  2.2.0, not `~/.config/datalib_cache`.
- **The examples in `help datalib list` show what their captions say.** Three
  captions promised vintages while their commands drew the survey view, which
  gives one row per survey, and a fourth promised the adaptations of one
  survey while listing MICS surveys of every country. "Every vintage" and the
  two MICS examples now use the `vintages` view, "One country's vintages"
  reads "One country's surveys", and `datalib list, survey` keeps an example
  of its own, captioned with what it shows.

### Tests

- **A test suite run on its own no longer writes into your own catalogue
  cache (#229).** `qa/run_tests.do` points the per-user catalogue copies, and
  the configuration file the tests read, at the run's scratch folder. A suite
  run on its own did that only if it included `qa/_qa_scratch.do` itself, and
  13 of the 16 did not. `do qa/test_config_seam.do` left copies of the test
  fixture in `~/.datalib/catalog_cache`, and `datalib config, list` then
  showed it as a library. Every suite now includes `qa/_qa_scratch.do` before
  its first datalib command. At its end it includes the new
  `qa/_qa_scratch_end.do`, which, for a suite that made the scratch folder
  itself, restores your `$datalib_catalog_cache` and clears the other
  settings. It removes the folder when the suite passed and keeps it when one
  failed. Under `run_tests.do` it does nothing: the runner cleans up once,
  after the last suite. `verify_install.do` keeps its own cleanup. A new
  check, `python/tests/test_qa_scratch.py`, fails when a suite that
  `run_tests.do` runs lacks either include.

### Not in the package

- **Each MICS DDI sidecar records its codebook's own file time (#238).**
  `pipelines/mics/py/mics_ddi.py` filled a sidecar's `mtime` with the time
  the codebook was downloaded from the NADA catalogue, not the time of the
  file placed in the library. The library's integrity check compares that
  field with the file's modification time, to the second, so from the day
  after the 10 Dec 2026 deposit it reported all 350 codebooks as `changed`,
  although their bytes matched. The sidecar now takes `mtime` from the placed
  file, in the form the check writes, both for a new deposit and when a run
  adds a missing sidecar. The download time stays in `source.origin`. The
  sidecar is also written with LF line endings, like the library's other
  sidecars; on Windows it was written with CRLF.
  `python/tests/test_mics_ddi.py` checks both. The 350 sidecars of the
  10 Dec deposit were corrected in the library on 16 Dec 2026.

## v2.2.1 — 2026-12-14

A fix to 2.2.0: on a machine that has never used `~/.datalib`, your own copy of the catalogue and of the index is now saved.

### Fixed

- **Your own copy is saved when `~/.datalib` does not exist yet (Stata; #214).**
  2.2.0 moved the per-user copies to `~/.datalib/catalog_cache`, but created
  only the last folder of that path. Stata's `mkdir` does not make parents, so
  on a machine with no `~/.datalib` the save failed with r(603), and every
  scan warned that "your own copy of the catalogue could not be written". The
  copy beside the library was written and read, so nothing was lost, but the
  per-user copy, which is the fallback when the library is out of reach and
  the fast path when it is not, was never kept. The folder is now made with
  every missing parent, for the catalogue and for the index, and for a
  `catalog_cache:` folder whose parent is missing. Python and R only read
  these copies and are unaffected.

### Changed

- **`datalib config, list` names datalib's own folder.** The catalogue cache
  section opens with a `home` row for `~/.datalib` and what it holds. That row
  and the `local` row say "not made yet: the next scan makes it" when the
  folder does not exist.

## v2.2.0 — 2026-12-14

A library is identified by what it is, not by how one machine spells its path, and what was walked once is read back on any machine. Phases B to D of the index/catalogue portability plan, and phase E's readers, in Stata and Python. Python's scan and walk, R's catalogue functions and phase F come in 2.3.0.

### Added

- **An id in every library's marker (Stata).** `datalib makelib` writes an
  `id:` line, a UUID, into `.datalib/marker` and keeps it on `replace`
  (returned in `r(id)`). `datalib config, libraryid [root()]` gives an
  existing library one, once: an id already there is reported and never
  replaced, a plain folder is refused (rc 459), and a library the user cannot
  write to is refused (rc 603) with the line to add printed for someone who
  can. The id is drawn from Python's `uuid4` where Stata has Python, else
  from Mata, and neither moves the caller's random-number state. On the Mata
  path each quarter of the id comes from its own 31-bit hash of the source
  (time, machine, user, folders, the Stata process, a session counter), so
  two different sources collide only if all four hashes do; it is not a
  secret. The counter fixes a repeat found in review: two ids drawn in one
  second inside one session had the same source, and so the same id.
- **`datalib config, libraryid new` (Stata).** Copying a library folder
  copies its id, so a copy that is to be a library of its own shares the
  original's cache. `new` replaces the id in the copy's marker, keeps its
  other lines, and returns the old one in `r(oldid)`. Run on the copy only:
  every cache keyed by the old id is orphaned and rebuilt by the next scan.
- **`root_unc` is filled (Stata).** For a root on a mapped drive, from the
  `zDrive`/`zDriveUNC` pair when it names that drive, else from Windows
  (`WNetGetConnectionW` through Stata's Python: 0.25 s once per session, then
  0.017 s, measured; `net use` took 1.4 s and is not used). A network path is
  its own address. `scans.csv` gains `library_id`.

- **Each catalogue has a sidecar (Stata).** A scan writes `catalog.yml`
  beside `catalog.csv`, and `<key>.yml` beside the per-user copy: the walk
  that wrote the CSV (`walk_id`), when, the machine, user, platform and
  version, the library's id, root and network address, and the file's name,
  rows, bytes and columns (SHA-256 too where Stata has Python). Every string
  is quoted, so a version or a host never comes back as a number.
  `_dtlb_catalog, sidecar path()` reads one into `r()`.
- **The index is saved beside the library and per user (Stata).** A walk
  by `datalib, index` can take hours, and its result used to live only in
  memory unless `saving()` was given. It is now saved as the catalogue is:
  `<root>/.datalib/index/index.csv` when the tree is a library, and a
  per-user copy in an `index/` subfolder of the per-user catalogue folder,
  each with a sidecar (`kind: "index"`, and a `walk:` section with the path,
  limits, counts, seconds and what stopped it), every row carrying the
  walk's `walk_id`, and a row in the `scans.csv` beside it with the columns
  of plan section 4.4. Each file is written, read back, then put in place.
  A subtree is `index__<slug>.csv`, named by its path. A walk that did not
  cover its tree (stopped by `maxnodes()` or Break, or narrowed by
  `pattern()` or `maxdepth()`) is `index.partial.csv`, recorded as not
  complete in its sidecar and history, and never replaces a complete index;
  the next complete walk removes it once its own copy is in place, even if
  its history row cannot be written. A tree that is not a
  library is never written into: the per-user copy is kept and the note says
  why. The command says where each copy went, and why one did not, worded by
  the step that failed. `saving()` with a `.csv` name writes the CSV and its
  sidecar there; an existing `.csv` or `.yml` without `replace` (602), or a
  write that fails, is the command's error, as for a `.dta`, and the index
  stays in memory. Any other name still saves a `.dta`. New results:
  `r(walk_id)`, `r(libcsv)`, `r(loccsv)`, `r(saved_lib)`, `r(saved_local)`,
  `r(partial)`, `r(save_rc)`. `_dtlb_catalog, indexsave` and `indexlast`
  are the internals.
- **Progress on a clock, with an estimate (Stata).** The walk opens with the
  seconds per folder of the last walk of the same path of at least 25
  folders (this computer's history, else the library's; else 0.35 s), and the
  time the `maxnodes()` cap implies. Every 60 seconds it prints the time so
  far, the folders, files and queue, the measured rate, and a range for the
  rest: at least the folders already queued, at most the cap. Break stops the
  walk and what was walked is saved as a partial index; the command then ends
  with r(1).
- **`datalib, index use` reads the saved index back (Stata).** No walk: of
  the copies of the walk of `path()`, beside the library and per user, it
  reads the newest complete one whose sidecar describes it (rows, bytes,
  `walk_id` and, where Stata has Python, the SHA-256), and a partial one only
  when no complete walk can be read, labelled PARTIAL with what stopped it
  and the command that makes a complete one. A refused copy is passed over
  and named, also when another copy is read, and a partial read after a
  refused complete walk does not say that none is saved (all refused:
  r(459)). A copy of this user's, kept under this library's key, that
  describes another folder (a copy of the library) is passed over and named.
  With nothing saved it stops with r(601) and names the
  walk, as `datalib, index library(...)`. It says when the library's
  catalogue was scanned after the walk. `using()` reads an index saved
  anywhere, and cannot be combined with `path()` (r(198)). `datalib_index,
  use` is the same command underneath.
- **A catalogue or index from another machine is re-rooted (Stata).**
  `datalib catalog, clear using(file.csv)` and `datalib, index use
  using(file.csv)` read a copy made elsewhere and find the library here:
  first `root()`, when it holds a library with the same id (or, for a copy
  with no id, the same network address), or the copy records neither; else,
  on the machine that made it, the root it records; else the id (or, with no
  id, the network address) of `$datalib` or `DATALIB_ROOT`; else an entry of
  the `libraries:` block that has the copy's library name or holds its id;
  else the network address it records. A folder found by its recorded root,
  a name or the address is taken only when the copy records no id or the
  folder's marker holds the same id. When none places it: r(601), naming the
  machine, root and address. The first, middle and last row are looked for under the root
  found; a miss is a warning. The data in memory carry `char
  _dta[datalib_*]`: the walk, when, the machine, the library's id and name,
  the recorded root and address, the root used, the file read and when.
- **`library.name` in the sidecars (Stata).** The catalogue's and the
  index's sidecars record the alias the user's `libraries:` block gives the
  root (matched by path), or leave it empty.
- **`datalib.catalog()` and `datalib.index(use=True)` read the saved copies
  (Python).** The Python leg of `datalib catalog` and `datalib, index use`,
  ported routine by routine from the Stata reader (`python/datalib/saved.py`):
  the copy beside the library, else this user's own (found under the same
  name the Stata leg gives it, and proved the same way), else a file named by
  `using=`, re-rooted by the same five rules (`root=` first, and a folder
  taken only when its marker holds the copy's id). The same columns and
  order, `abspath`, the same refusals (`IntegrityError`, Stata's r(459)) --
  rows, bytes, `walk_id` and the SHA-256 -- and stops (`NotFoundError`,
  r(601)), the same receipt on stderr, naming the saved index copies it
  passed over, and `df.attrs["datalib"]` in place of the `_dta` chars and
  `r()`. `using=` with a subtree is refused (`InvalidArgumentError`, r(198)).
  The root used when none is given is `resolve_root()`'s, `DATALIB_ROOT` then
  the configuration file, where Stata's is `${datalib}` then `DATALIB_ROOT`
  (`${datalib}` only for `datalib, index use`); the divergence register
  records both (P10, P11). Reading only:
  `refresh=True`, and `datalib.index()` without `use`, raise
  `InvalidArgumentError` naming the Stata command, until the Python scan and
  walk land. `datalib.catalog` is now the function, as `datalib.config` is;
  `from datalib.catalog import ...` still reaches the module.

### Changed

- **`datalib catalog, clear` reads the saved catalogue; it no longer scans
  (Stata).** Before 2.2.0 it walked the library on every call, which on L:
  took minutes. It now reads the copy saved beside the library, or this
  user's copy when the library is out of reach, says which and how old, and
  never starts a scan: with no saved copy it stops with r(601) and names
  `datalib catalog, clear refresh`, which scans, saves and reads. A copy its
  sidecar does not describe -- rows, bytes, `walk_id` or, where Stata has
  Python, the SHA-256 -- is refused, r(459). The columns it always had
  come first, unchanged (`country year survey kind master_version
  adaptation_version collection survey_folder vintage_folder`), followed by
  `relpath`, `abspath`, `has_yaml`, `producer`, `license` and `modules`. The
  rows are now those of the catalogue scan (the rules `datalib list` uses),
  so a vintage folder the old walk listed and the scan does not is no longer
  a row. New results: `r(source)`, `r(age_days)`, `r(root)`, `r(by)`,
  `r(walk_id)`, `r(created)`, `r(host)`, `r(library_id)`, `r(library_name)`.

- **The per-user catalogue copies moved to `~/.datalib/catalog_cache`, and
  you choose the folder.** They used to go to `~/.config/datalib_cache`,
  which holds configuration; they are state, and test runs had left hundreds
  of them there (670 of 924 files on the maintainer's machine). In order: the
  session global `$datalib_catalog_cache`; else `catalog_cache:` in your block
  of `datalib_config.yml`; else `~/.datalib/catalog_cache`, beside the
  registry cache. `DATALIB_CONFIG_DIR` now moves the configuration files only.
  Copies in the old folder are still read and listed, each moves to the new
  one the next time its library is saved, and `datalib config, clearcache`
  empties both. `datalib config, list` shows the folder and which setting
  chose it; `_dtlb_catalog, cachedir` returns it. The warning for a copy that
  could not be written now names `catalog_cache:` and the global instead of
  the environment variable. The QA gate points the global (and the old
  folder, through a test hook) at its scratch folder, so a test run no longer
  writes to, moves out of or clears the operator's own cache.
- **The per-user catalogue cache is keyed by the library.** Named by the id,
  else by the network address, else by the root as before, so every spelling
  of one library shares one cache. The cache is served when its log names
  this library's id, network address or root. A cache named by the root
  before 2.2.0 is read until the next scan, which carries its history into
  the keyed one and removes it. When the id cannot be read because the
  library is out of reach, the cache is found by the root its log names.
- **An id alone proves less than a root or an address.** Because a copied
  folder carries the original's id, a cache whose log names this id but
  another root is not served while that other root is still a library; the
  caller rescans. Served under another root by id or address, the source says
  so: `r(source)` reads `local mirror (scanned as <root>)` and `datalib list`
  prints the root. A scan that finds the cache held by another folder with the
  same id says so, with the `libraryid new` line (`r(shared_with)`, passed to
  `savenote` by `datalib` and `datalib list`).
- **A catalogue is written, read back, then put in place.** Each file goes
  to a temporary name beside its target, is read back (bytes and checksum),
  and only then replaces the old one, the CSV before its sidecar. A copy
  that does not read back, or cannot be read back, is removed and the old
  file is left as it was; the scan says so (`r(693)`), and still writes the
  per-user copy. The note is worded from the step that failed
  (`r(lib_step)`, `r(loc_step)`), because a CSV that fails to verify after
  it was put in place, or a sidecar that could not replace the old one, has
  already changed the library. Replacing and removing files on a network
  share is retried on rc 603/608, which the NAS returns for a moment after a
  write (measured), and a scan log row that could not be written is now a
  failed save rather than a silent one. The warning about the reader's own
  copy is worded from its step as well: a copy put in place that did not
  verify is no longer reported as one that "could not be written", and with
  the library's copy saved it says that copy is read next, not that the next
  call scans again.
- **A per-user copy newer than the library's is served.** When a scan cannot
  write the library's copy (a share the user may only read) but writes the
  user's own, the user's log records the stamp the library's log carried
  then, in a new last column of `scans.csv`, `replaces`. While the library
  still carries that stamp, the user's copy -- the newer scan -- is served,
  as `local mirror (newer than the library copy)`; it used to be the
  library's older copy, while the scan's note said the new one was in use.
  Once anyone rescans the library, its stamp moves on and its copy is served
  again. A stamp is compared with a stamp, never with a clock, so machines in
  different time zones agree.
- **A catalogue its sidecar does not describe is refused.** Other bytes,
  other rows, or a row with another `walk_id`, or a sidecar that cannot be
  read, is not format 1 or is not a catalogue's. The other copy is then
  tried: a refused library copy falls back to the reader's own, served as
  `local mirror (library copy refused)` -- a release before 2.2.0 that
  rescans a library rewrites the CSV but not the sidecar, and without this a
  user who cannot write to the library would rescan on every call -- and a
  refused per-user copy to the library's, as `library (local mirror
  refused)`. When both are refused, `load` returns `r(refused_csv)`,
  `r(refused_yml)` and `r(refused_why)`, and `datalib list` names both files
  and scans again. A CSV with no sidecar (2.1.2 and earlier) is read as
  before.
- **`datalib config, clearcache` forgets each drive's network address**, so a
  drive remapped during the session is looked up again.
- **`datalib, index` prints progress on a clock** (every 60 seconds) instead of
  every 25 folders, which on a network share was a line every nine seconds and
  said nothing about how long was left.
- **Written by Stata only, for now.** The id, `libraryid`, the keyed
  cache and the saved index are written by the Stata client. Python reads the
  saved catalogue and index (above) and writes neither yet. R still names its
  caches by the root and leaves `root_unc` and `library_id` empty, and reads
  the shared catalogue as before. Python's scan and walk, and R's catalogue
  functions, come in 2.3.0.
- **The error taxonomy says which R and Python classes exist.**
  `config/error_taxonomy.csv` named an R class and a Python exception for
  five conditions that neither leg raises: a failed conformance check, data
  that would be lost, a target that exists, a file that cannot be read, and a
  remote source that cannot be reached. Stata exits with these codes; in R
  and Python these conditions end in a generic error. A new column,
  `r_py_status`, says `planned` for those five and `raised` for the rest.
  The classes come in 2.3.0.

### Removed

- **The six deprecated aliases: `_dlw`, `_mkdir`, `_vcheck`, `_svycheck`,
  `_ctrycheck` and `_adaptcheck`.** Each forwarded to its `_dtlb_` name
  (`_dtlb_load`, `_dtlb_mkdir`, `_dtlb_vcheck`, ...) with a once-per-session
  notice that said it would be removed in v2.0. Nothing in the package, its
  tests or the R and Python legs called them, and no do-file or ado-file in
  the other repositories on the maintainer's machine does either. A do-file
  that still calls one now stops with "command not found"; use the
  `_dtlb_` name, or the verb (`datalib load`). This frees six of the 100 files
  `net install` accepts (the package is now 94), for the commands phases C-F
  of the index/catalogue plan add. The help pages of `_dtlb_adaptcheck`,
  `_dtlb_ctrycheck`, `_dtlb_svycheck`, `_dtlb_vcheck` and `_dtlb_mkdir` now
  use those names in their titles, syntax and examples, where they still used
  the old ones; `datalib_explorer` and `datalib_api` point at `_dtlb_load`.
  `_dtlb_ctrycheck`'s help had shipped an editing note in place of its syntax
  line; it now shows the syntax.
- **`_dtlb_show` as a command of its own.** The list/grid/matrix renderer is
  now a subprogram of `datalib_browse.ado`, its only caller, and its help page
  is gone. `datalib browse` draws exactly what it drew before. A do-file that
  called `_dtlb_show` directly now stops with "command not found"; nothing in
  the package, its tests or the other repositories on the maintainer's machine
  did.
- **`_dl_demo`, `_dl_require_stage` and `__dtlb_rmdir` as files of their
  own.** The first two are now subprograms of `datalib_root.ado`, and
  `__dtlb_rmdir` of `ibge.ado` (3.0.6); each had one caller in the package.
  `datalib root` and `ibge` behave as before. `qa/verify_install.do` no
  longer expects the two `_dl_` files to ship, and `qa/test_loaddefaults.do`
  removes its test folders with Python's `shutil` instead of `__dtlb_rmdir`.
  The package is now 89 files.

### Fixed

- **A vintage deposited without a module loads (Stata, R; #201).** `put`
  with no `module` writes `<stem>.dta`. Python's `get` read it; R's reported
  "holds no module files" for what its own `put` had just written; and
  Stata's returned rc 0 having loaded nothing, the caller's data still in
  memory, so a do-file carried on with the wrong dataset. With no module asked
  for and no `<stem>_<module>.dta` beside it, all three now load `<stem>.dta`
  with the `ctrycode`/`year` columns and the provenance stamp, `r(modules)`
  empty; a vintage holding neither is error 601 in all three, never an empty
  success. `_dtlb_load` 2.2.1.
- **A root that starts with `/` is absolute (Stata, Python).** Only a drive
  letter or `//` counted, so on macOS and Linux every root
  (`/Volumes/datalib`, `/srv/datalib`) was put under the working directory,
  and the catalogue beside the library and the per-user copy were looked for,
  and written, under `<pwd>//Volumes/...`. In the Stata client since 2.0.0,
  and in the Python reader as ported; found by the Python leg's tests on
  Linux.
- **A sidecar string holding `$name` is written as it came in (Stata).** The
  quoting step expanded a global's name in a value on its second and third
  lines. A library path holding `$name` still stops datalib before the
  sidecar is written (measured); a `$` followed by a separator, as in an admin
  share (`\\server\d$\lib`), is not expanded by Stata.

- **The help says what the code does (Stata).** In `datalib.sthlp` (2.2.3),
  `datalib_api.sthlp` (2.2.2), `datalib_create.sthlp`, `datalib_clone.sthlp`
  and `datalib.pkg`:
  - `datalib load` is master-first, as bare `datalib` with a full spec is;
    `collection()` or `kind(adaptation)` asks for an adaptation, and
    `datalib resolve` defaults to the HLT one. The help, comments in
    `datalib.ado` and `datalib_load.ado`, and divergence register row 6 said
    `load` defaulted to HLT.
  - Divergence register row 2 said a partial specification errors 198; it
    has searched since 2026-08-15.
  - The front door loads only with all of `country()`, `year()` and
    `survey()`; with fewer it searches, and `nav` opens the navigator.
  - The root: `datalib root` runs every stage; the `datalib_*` commands read
    `root()` (or `library()`), then `${datalib}`, then `DATALIB_ROOT`, and
    not the configuration files. The front door fills `${datalib}` from the
    user's file first when the global is empty, so there the file comes
    before `DATALIB_ROOT`.
  - `browse` is marked deprecated (use `list`), with its real options and
    returns.
  - No demo library ships: "the bundled demo" now reads "a demo library you
    have built".
  - The layout. From `year()` on, `datalib.sthlp`'s Options table printed as
    raw markup: the `country()` entry had lost its `{p_end}` and an editing
    note had been pasted in after it (since 049e6ac, 7 Sep; in v2.0.0 to
    v2.1.2). The first Description paragraph and the Also-see blocks did not
    close cleanly, a braced folder list in `datalib_api.sthlp` and a bold
    phrase split over two lines in `datalib_create.sthlp` printed their markup.
    Rendered with `translate, translator(smcl2txt)`, dev's `datalib.sthlp`
    leaves 241 markup tokens in the text; the five help files here leave none.
  - Gone: references to files that do not exist (`config/grammar.md`,
    `tests/DIVERGENCES.md`, `paper/`), a help link to a private program
    (`_dl_islib`), `datalib_create`'s duplicated syntax block, a manifest
    path on one machine in `datalib_clone`'s example, and `datalib.pkg`'s
    claim that a YAML parser ships (the yaml package is optional).
- **The demo library in a working clone is found (Stata).** `_dl_demo`
  looked in `<repo>/stata/examples/demo_library`, where nothing is built,
  and not in `<repo>/examples/demo_library`, the folder its help names. Run
  on two copies of the code, each with a library there: the old code found
  none, the new one found it. `datalib_root` 2.2.1.
- **R's configuration errors carry the classes the taxonomy declares.** No
  library root (`datalib_error_root_unset`) lacked `datalib_error_input`,
  and it, a missing configuration file and a missing user block all lacked
  `datalib_error`, which `utils-errors.R` gives every datalib condition. A
  handler written against either general class missed them. All three are now
  built by `dl_stop`, as the others are, and carry the taxonomy's Stata code
  (198, 601, 459) as `stata_rc`.

### Tests

- TEST 16c (CATALOG): makelib writes an id and `replace` keeps it; the RNG
  state is unchanged on both paths; `libraryid` writes once, keeps the
  marker's other lines, refuses an unwritable library with the line to add
  and a plain folder; two Mata ids for one folder in one second differ; a
  copy of a folder sharing its id is not served the original's cache, is
  warned about, and gets its own id with `libraryid new`; a moved library
  is served by its id, its source naming the old root; with the id out of
  reach the cache is found by its log; with no id
  the network address keys the cache and is logged. TESTS 14, 15b and 16b
  expect the `library_id` column.
- TEST 12h (CATALOG): the cache folder comes from the session global, else
  `catalog_cache:` in the user's block (an alias of that name under
  `libraries:` does not count), else `~/.datalib/catalog_cache`; a copy left
  in the 2.1 folder is listed and moved by the next save; clearcache empties
  both folders and leaves subfolders alone. TEST 12e expects the warning to
  name `catalog_cache`.
- TEST 17 (CATALOG): a complete walk writes `index.csv` beside the library
  and per user, each described by its sidecar, every row carrying the walk;
  the history names the walk, the library and the file, newest first; a
  `maxnodes()` walk is `index.partial.csv` and leaves the complete index
  byte for byte, and opens with an estimate; Break (`$DTLB_TEST_BREAKAT`)
  saves a partial and returns 1, and the next estimate skips it; a complete
  walk removes the partial; a subtree is `index__<slug>.csv`; a library copy
  that does not read back (`$DTLB_TEST_NOREAD`) is not put in place while the
  per-user copy is saved; a plain folder is never written into; progress
  lines appear on the clock (`$DTLB_INDEX_TICK`); `saving()` writes a `.csv`
  with its sidecar, and an existing `.csv` or `.yml` without `replace` is
  error 602 and left as it was, a write that fails is an error, and a `.dta`
  is still written; a library the index cannot be written beside (a file where its
  `index/` folder must be) keeps the per-user copy and says so; a walk narrowed
  by `maxdepth()` or `pattern()` is recorded as not complete in its sidecar
  and history; a complete pair removes the partial even when its history
  cannot be written; a per-user copy that does not verify is said as such.
  Each new check was run against the code without its fix and failed. DSP-6, which
  indexes the committed fixture, removes what its walk saves there, and
  `test_dispatch.do` keeps its per-user copies in the run's scratch;
  `.gitignore` ignores `**/.datalib/index/`.
- TEST 18 (CATALOG): with nothing saved `datalib catalog` stops with r(601),
  names the scan and keeps the data; `refresh` scans, saves and reads with
  the contract columns first; a read leaves `scans.csv` as it was and
  `country()` keeps one country; a catalogue made on HOST-A under `X:/lib`
  (the new committed fixture `qa/fixtures/portable/`, made by
  `make_portable.py`) is re-rooted by its id row for row, then by each of
  the five rules in turn: `root()` before the root the copy records (a copy
  of the library elsewhere is read there); a recorded root, a name or an
  address whose marker holds another id, or a name whose marker holds none,
  is passed over; a copy nothing places stops with r(601) naming host, root
  and address. A CSV its sidecar does not describe is refused (r(459))
  naming both files, and an edit that keeps the length by its SHA-256
  (catalogue and index), which without Python reads as before; a missing
  vintage is a warning; a library out of reach is served from the user's
  copy and says so; `library.name` comes from the `libraries:` block;
  `datalib, index use` and `datalib_index, use` with nothing saved name the
  walk as `datalib, index library(...)`, and after one read its rows back;
  `using()` with `path()` is r(198); a complete index beats a newer partial,
  a damaged copy is passed over and named while another is read, and with
  every complete copy damaged the partial is read, labelled, and not said to
  be all that is saved; an index older than the last catalogue scan says
  so; an index from HOST-A is re-rooted by its id; this user's copy of a
  folder that shares the library's id is passed over and named.
  `$DTLB_TEST_CFGFILE` points the configuration at the run's scratch, so the
  gate never reads the user's own `libraries:` block.
- `python/tests/test_saved.py`: TEST 18 for the Python reader, case by case,
  on copies of the portable fixture with the saved files a scan or walk
  leaves put in place; plus both fallbacks between a refused library copy
  and this user's, a per-user copy proved by id (and refused when the root it
  records is a copy of the library, checked where the loader finds it), an
  older catalogue with absolute paths, and a subtree index found by its slug.
  The cases added with #200's fixes: an edit that keeps the length refused by
  its SHA-256, in a catalogue and an index; `root=` tried first, and a
  recorded root, a named library or an address holding another id (or none)
  passed over; a per-user copy newer than the library's served while the
  library holds the scan it replaced; a refused complete walk named while a
  partial one is served; this user's index walked under a copy of the
  library named, and other libraries' copies passed over without a word;
  `using=` with a subtree refused; a non-numeric year kept as text; a folder
  named `My datalib` taken as a library, as Stata's last word takes it. The
  per-user file names and index slugs are pinned to the values the Stata leg
  gives for the same roots and keys, including a POSIX root, a root with
  non-ASCII letters and one past 60 characters. Each fix was undone in turn
  in a copy of the package, and a test failed on every one (23 of 23).
- Each gate run builds its scratch trees in a folder of its own,
  `dlqa_<session>_<seconds>` under Stata's temp directory, and removes it at
  the end; `verify_install.ps1` uses `datalib_verify_run_<pid>`. Two gates
  running at once on one machine used to share `dltest12` and the other
  fixed names and fail each other with rc 603. Nothing shipped changes.
- `scripts/verify_r.R` names each R test that fails or errors: one
  `FAIL`/`ERROR <file>: <test>: <message>` line per expectation, before the
  `FAILED=… PASSED=…` tally, which stays the last line in the same form for
  the workflow and `scripts/verify.ps1`. The silent reporter printed only the
  counts, so a test that failed on one CI run and passed on the next could
  not be traced from the log. Nothing shipped changes.
- LD-10/LD-11 (LOADDEF), with the same two cases in `R/tests/testthat/test-load.R`
  and `python/tests/test_load_parity.py`: a vintage `put` without a module
  loads its one file, with or without `vm(1)`, replacing the data in memory;
  one with no data file is error 601. On the 2.2.0 loader, LD-10 and LD-11
  fail in Stata and LD-10 in R.
- TEST 16d (CATALOG): a sidecar value holding `$name` or a quote is written
  as it came in; `/srv/lib` is an absolute root and a relative one is put
  under the working directory; a per-user copy that does not verify is said
  as such and the library's copy is read next; a per-user copy newer than
  the library's is served while the library holds the scan it replaced, and
  the library's again once it is rescanned. The failure hooks of (g) and (h)
  name the library's CSV, not `/.datalib/`, which the per-user folder's path
  holds too, and (k) checks that both files are named. Each new check was
  run against the code without its fix and failed. TESTS 14 and 15b expect
  the `replaces` column.
- `python/tests/test_saved.py`: a sidecar whose hash is in upper case still
  matches, as Stata's compare ignores case too; with the case fold removed the
  test fails (review of #206).
- `R/tests/testthat/test-config-resolution.R`: CFG-08 checks the no-root
  error's whole class vector and its `stata_rc`; the missing-file and
  missing-block errors carry `datalib_error`.
- `python/tests/test_verbs.py` and `R/tests/testthat/test-verbs.R`: the
  front-door tests compared the load time too, which is to the second, so two
  loads that straddled a second failed them (#208's Python 3.12 run on
  Windows). They now check that both loads are stamped and compare the rest.
  With a 1.1-second pause between the loads, the old compare failed in both
  languages and the new one held.
- `python/tests/test_error_taxonomy.py`: a row marked `raised` names an R
  class and a Python exception that are built, and one marked `planned` names
  none that is. Marking a `planned` row `raised` fails it, and so does the
  reverse.
- Divergence register P12: the order in which this user's copies under other
  keys are looked at (Stata: the file system's; Python: sorted, ignoring
  case). It decides only between copies that tie on everything the reader
  ranks by (review of #206).

## v2.1.2 — 2026-12-13

The saved catalogue no longer records the scanner's drive letter, so every machine that reaches a shared library reads its catalogue, whatever it calls the drive.

### Fixed

- **A shared catalogue served only the machine that last scanned it
  (Stata).** Every row of `<root>/.datalib/catalog.csv` held the scanner's
  absolute path, and the loader refused the file unless the first path began
  with the root it was asked about. A library reached as `L:/datalib` on one
  laptop and as `S:/datalib` or a network path on another therefore made
  everyone but the last scanner do a full rescan, and each rescan took the
  catalogue away from the others. Now:
  - rows carry `relpath` (the folder relative to the root) and `walk_id`
    (the scan's stamp and host) instead of `path`, in both the shared copy
    and the per-user mirror;
  - `load` rebuilds `path` from the root it is given, spelled as a scan
    spells it, so a loaded catalogue and a fresh scan agree row for row;
  - the shared copy is trusted because it sits inside the root's own
    `.datalib`; the per-user mirror, whose name is derived and can collide,
    is served only when the root in its own `scans.csv` is this root;
  - a catalogue written by 2.1.1 or earlier is still served, converted to
    `relpath`, where every path lies under this root (case and separators
    ignored), and refused otherwise, as before.
- **`scans.csv` gains `root_unc` and `walk_id`** (format 3), appended so
  older rows are carried down by name and leave both empty. `root_unc` stays
  empty until the library-identity work fills it.

### Compatibility

- Versions before 2.1.2 cannot read a 2.1.2 catalogue (it has no `path`
  column): they discard it and rescan, and their scan writes the old format
  back. Upgrade every machine that shares a library.

### Tests

- TEST 16b (CATALOG): the file holds `relpath` and `walk_id` and no `path`;
  a library copy written under another root loads with paths rebuilt; an
  older file is converted under its own root and refused under another; a
  mirror whose log names another root is refused, and served when it names
  this one. TESTS 14 and 15b expect the format-3 header.

## v2.1.1 — not released on its own

Shipped as part of 2.1.2 (above); this entry lists what it added.

A scan whose catalogue could not be saved now says so, on every path a user takes, and shows how to keep the catalogue anyway.

### Fixed

- **A catalogue that could not be written was silent (Stata).** On a
  read-only library (L:, 12 Dec 2026) `datalib` printed "Inventory: just
  scanned" and nothing else, while the shared `<root>/.datalib/catalog.csv`
  had not been written. The writer recorded `r(saved_lib)=0`; no caller read
  it, and `datalib list` and the `datalib` search run the scan under
  `capture` and `capture quietly`, which swallowed even the two notes that
  did exist (a legacy marker file, a folder that is not a library). Now:
  - the scan says which copy failed, the file it tried and the error code;
    a failed per-user copy is a warning that names `DATALIB_CONFIG_DIR`;
  - the catalogue is kept in frame `dtlb_catalog_unsaved`, and the note gives
    the line that saves it elsewhere:
    `frame dtlb_catalog_unsaved: export delimited using "<folder>/catalog.csv", replace`.
    The frame survives the search dropping its own `dtlb_catalog`, and a later
    scan that saves cleanly drops it;
  - the scan returns `r(save_note)`, `r(saved_lib)`, `r(saved_local)`,
    `r(lib_rc)`, `r(loc_rc)`, `r(libcsv)`, `r(loccsv)` and `r(unsaved)`;
    `datalib`, `datalib list` and a direct `_dtlb_catalog, scan` print the
    same note through `_dtlb_catalog, savenote`;
  - paths are printed on their own lines, split at the line width: a path
    has no spaces to break at, and inside a paragraph the words after it
    were cut off.
- Tested in `qa/test_catalog.do` (TEST 12e) by putting a folder where each
  CSV must go, which fails the export the way a read-only drive does.

## v2.1.0 — 2026-12-13

The three verbs, get, put and check, now have one name each in every language, and the front door is `datalib` in all three. Nothing is renamed or removed: every older spelling still works.

### Added

- **`datalib get`, `datalib put`, `datalib check` (Stata).** `datalib get` is
  the front door: `datalib get, country() year() survey()` does exactly what
  `datalib, country() year() survey()` does, with the same options, defaults,
  answers and `r()`, and with no options it lists the library, as bare
  `datalib` does. It is not `datalib load`, which resolves through
  `datalib resolve` and defaults to an adaptation. A bare word after `get` is
  refused (rc 198). `datalib put` runs `_dtlb_put` and `datalib check` runs
  `_dtlb_check`, with the same options and `r()`; both `_dtlb_` names stay.
  Added without new files: the package is at the 100 files `net install`
  accepts, so the dispatcher routes to code that already ships. `datalib`
  2.1.0, help 2.1.0 (a new section, *The three verbs*). This carries out the
  decision of 14 August 2026 to promote `put` and `check` together. QA:
  `test_dispatch` DSP-9 compares `datalib get` with bare `datalib` for a load,
  a search and no options (rc, data signature and every `r()` macro and
  scalar) and refuses a bare word after `get`; DSP-10 compares `datalib check`
  with `_dtlb_check` field by field; DSP-1 now routes `put` and `check`. On the
  dispatcher before the change all of them fail (rc 199).
- **`datalib_get()`, `datalib_put()`, `datalib_check()` (R).** The full verb
  names, beside `dl_put` and `dl_check`. Each is the same function as the one
  it names: `datalib_get` is `datalib()`, `datalib_put` is `dl_put`,
  `datalib_check` is `dl_check`. `datalib_get` is not `dl_get`, which keeps
  its original defaults (`vm` and `va` pinned to 1). QA: `test-verbs.R`.
- **`datalib()` in Python.** The front door under the package's own name, the
  same function as `datalib.get`, in two spellings: `from datalib import
  datalib; datalib(...)`, and `import datalib; datalib(...)`, which works
  because the package object is made callable. Static checkers such as
  Pylance flag the second spelling, though it runs; the first is clean
  everywhere. Python also gains R's full names, `datalib.datalib_get`,
  `datalib_put` and `datalib_check`, like its other `datalib_<verb>` names.
  QA: `test_verbs.py`.
- **`datalib.root()` and `datalib.config()` (Python).** The two verbs whose
  short names were missing: each is the same function as `datalib_root` /
  `datalib_config`, so every `datalib.datalib_<verb>` now has its
  `datalib.<verb>`. `datalib.config` covers the attribute of the `config`
  submodule, as `load` and `clone` already do theirs; `from datalib.config
  import ...` still works. QA: `test_verbs.py` checks the rule for every
  `datalib_<verb>` name, so a new one cannot arrive without its short name.

### Changed

- The README's quick-start table uses the verb names in all three languages.
- **One naming rule, followed throughout.** What the documentation tells a
  user to type is now `datalib <verb>` in Stata, `datalib_<verb>()` in R and
  `datalib.<verb>()` in Python. In Stata that covers the help pages (syntax
  lines, examples and clickable examples, and the labels of links to other
  pages) and the messages that suggest a command, for example `datalib root,
  root(path) set` and `datalib config, create root(path)` in place of
  `datalib_root, ...` and `getuserconfig, ...`. The `index` and `explorer`
  pages now lead with `datalib, index` and `datalib, explorer`, which are what
  the dispatcher tells a user to type, where they used to call that the
  legacy spelling. Elsewhere it covers the R DESCRIPTION, the package
  description in `datalib.pkg`, the README, the taxonomy specification and the
  Stata and R examples (`dl_*` and `_dtlb_*` become the verb names). Every
  `datalib_<verb>`, `_dtlb_` and `dl_` name still works; `datalib.sthlp` now
  says so for all subcommands, not only for `put` and `check`. The taxonomy's
  Stata check example used `root()`, which `_dtlb_check` does not accept; it
  now uses `path()`. Stamps: every Stata file touched, and its pair, at
  2.1.0.
- `test_dispatch` DSP-1 prints its PASS line only when every subcommand
  reached its target; it used to print it after failures too.

## v2.0.1 — 2026-12-12

A patch release: two fixes in Stata, the same note on a master load in all three languages, the R licence field in the form CRAN expects, and the vendored `yaml` at 3.0.2.

### Fixed

- **An adaptation loads from the chosen master and collection (Stata).**
  With `adaptation` and no `va()`, `_dtlb_load` took the last adaptation
  vintage it found in the survey folder, across every master and collection.
  On a survey folder holding two collections (HLT and IPUMS, say) that could
  be a vintage the chosen collection does not have, and the load stopped with
  r(601). It now takes the latest adaptation of the chosen master in the
  chosen collection, as R and Python already did, and `r(adaptationvintages)`
  lists those vintages, sorted and without repeats. When there are none, the
  error names the collection and master it looked for. This closes divergence
  register R2. `_dtlb_load` 2.0.1. QA: `test_det` DET-09i/j/k on a fixture
  with a second collection's empty adaptation folders; on the code before the
  change all three fail with r(601).
- **A master load names each adaptation.** On a survey folder holding
  adaptations of more than one master or collection, the note read
  `Adaptation vintages available: v01 v01.` in Stata, and `HLT:v02:v01
  IPUMS:v02:v01.` in Python. All three languages now print
  `Adaptation vintages available: HLT v01 (master v02), IPUMS v01 (master v02).`,
  ordered by master, adaptation and collection, and return the distinct
  vintage numbers, sorted. QA: `test_conformance_load.py`
  `test_master_load_names_each_adaptation` and its R twin in
  `test-conformance-load.R`; DET-09k in Stata.
- **A link too long to run prints as its label (Stata).** A `{stata}` link
  runs only while its command is at most 253 characters; past that, Stata
  prints the whole directive as raw markup. On a library with a long path,
  `datalib study` (the counts, `[Data files]`, `[Documentation]`,
  `[Programs]`, `[Other vintages]`, the Load buttons and the error-path
  vintages link) and `datalib list` (the filter cells, the country drill, the
  product and vintage links, `[remove last filter]`, `[clear all]` and the
  page links) did that. Each now shows its label as plain text instead,
  through a small private helper in each of the two commands (a separate
  file would have taken the package past the 100 files `net install`
  accepts). `datalib_study`,
  `datalib_list` 2.0.1, with a note in each help file. QA: `test_views`
  VIEW-67a/b at library paths of 100 and 165 characters; on the code before
  the change both fail, with 6 and 5 lines of raw markup at 165.
- **The `_dtlb_load` help page is under its own name.** It still documented
  the command as `_dlw` and carried a stray editing note in its header. It
  now names `_dtlb_load`, says that `_dlw` is a deprecated alias, and
  explains how `va()` defaults (help `_dtlb_load` 2.0.1).

### Changed

- **R licence field.** `R/DESCRIPTION` now reads `License: MIT + file
  LICENSE`, with the two-line `R/LICENSE` that form requires (year and
  copyright holders). The licence itself is unchanged: MIT, as in the root
  `LICENSE`.
- **Vendored `yaml` 3.0.2** (yaml-dev tag `v3.0.2`, commit `3f72a89`). Six
  files change (`_yaml_fastread`, `_yaml_mataread`, `yaml`, `yaml_read` and
  the `yaml` and `yaml_whatsnew` help); a quoted value now reads the same
  whether or not it is wrapped over lines. `qa/vendor_yaml.checksums`
  regenerated; `test_integration` INT-01b pins 3.0.2.
- **The package cannot pass 100 files unnoticed.** `net install` reads at
  most 100 files from a package and installs nothing past that (r(640),
  "package file too long"); the package is at 100. `scripts/gen_pkg.py` now
  refuses to write a longer `datalib.pkg`, and `test_pkg_cap.py` checks the
  committed one.

### Not in the package

- **MICS DDI codebooks (PR #174).** The development repository gains
  `pipelines/mics/py/mics_ddi.py`, which builds DDI codebooks for MICS
  surveys from a public NADA catalogue. It is a maintainer tool: neither
  `net install` nor the public mirror ships it, and its test
  (`python/tests/test_mics_ddi.py`) skips where `pipelines/` is absent.

## v2.0.0 — 2026-12-11

A major version because the collection registry changed shape. `collections.yml` is now **contract 2**: it has a `birth` level with `keys_birth`, a line variable for each module, `default_modules` and `record_counters`. A reader written for contract 1 must be updated; datalib's own readers, in Stata, R and Python, accept contract 2 only. IPUMS adaptations also behave differently. They now join on keys that exist in the deposits (`sample cluster hhno` plus each module's line variable, never `serial`). With no `module()`, they load `hh hl` only.

Also in this release:

- Every view that counts files now lists them, each a link to the file (`datalib files`, `datalib study`, `doc`, `programs` and the folder views).
- `datalib vintages` lists every vintage. Each row links to its study screen and to its sections, and the latest master and adaptation are marked.
- `datalib study` shows each module's own keys.
- A `[provenance]` link after each listed file that has a `.provenance.json` sidecar.
- Fixes: #159 and #161, and r(601) on a vintage without `Data/Stata`.

This is the first release on `main` since v1.12.0. It also carries the changes logged under v1.13.0 to v1.16.0 below, which were versioned on `dev` but never released.

### Changed

- **A file with a provenance sidecar links to it in every file listing.**
  Since 1.14.2 the listings hide each `<file>.provenance.json`, so that a
  count is a count of files, which left the sidecars out of reach. The shared
  listing (`datalib files`, `datalib, ... doc|programs`, the DATA / DOC /
  PROGRAMS clicks) now puts a `[provenance]` link after each file that has
  one; it opens the sidecar in the Viewer, as any `.json` opens. Sidecars are
  still not listed as files, counts and every `r()` are unchanged, and a
  sidecar whose file is absent (an orphan) gets no row. The callers pass the
  sidecars from the folder listing they already read, through a new internal
  option `sidecars()` of `_dl_fileaction`, so no file is probed on the share.
  The match is exact, then without regard to case, and the link names the
  sidecar as stored. The link is left out, never the file's own, when its
  command would pass 253 characters, the row 780, or the visible row
  `c(linesize)`. `datalib files` keeps sidecars aside before `pattern()`, so
  `pattern(*.pdf)` keeps the link. R and Python return names, not rendered
  listings, and are unchanged (divergence register P8, R7).
  `_dl_fileaction`, `datalib_files`, `_foldernav` 1.16.3, `_dtlb_load` 1.17.1;
  help `datalib_api` 1.16.4, `_dtlb_load` 1.17.1, `_foldernav` 1.16.3. QA:
  `test_views` VIEW-66, 18 checks on a throwaway library (mixed case, a
  spaced name, an upper-case sidecar, an orphan, a 253-character case); on
  the code before the change 9 of them fail (66a, b2, c, c2, d, f, g, h, i).
  VIEW-64's `act64` now reads the link that carries the name rather than any
  link on its line: a row can now hold two.
- **`datalib vintages` lists every vintage, each a way in.** It printed one
  line, `3 masters (latest v03), 5 adaptations`, and no way to open any of
  them. After that line it now prints one row per vintage: masters by
  version, then each collection's adaptations by master and adaptation
  version. The name is a link to `datalib study` on that vintage; after it,
  `[files]`, `[doc]` and `[programs]` are links to `datalib files` on
  `Data/Stata`, `Doc` and `Programs` (the link `datalib study` builds), each
  shown only when that section holds files. The word `latest` marks the
  latest master (highest vM) and, per collection, the latest adaptation: the
  one on the highest master version, then the highest adaptation version on
  it, as the product table of `datalib list` takes the newest. A word rather
  than a symbol, because it needs no legend and survives a text log.
  - Rows stay under 780 characters of SMCL (`display` stops reading SMCL past
    825; VIEW-60) and within `c(linesize)` by dropping `[programs]`, then
    `[doc]`, then `[files]`. A second ceiling was measured while writing the
    tests: a `{stata "cmd":label}` link renders only while the quoted command
    is at most 253 characters, whatever the label and the line. A section
    link past it is dropped with the links to its right, so the order holds;
    a name whose own link would pass it (roots of some 160 to 185
    characters) is printed as plain text. `datalib study` and `datalib list`
    do not yet guard this second ceiling.
  - `library()` is accepted as well as `root()`, as on `datalib study` and
    `datalib list`. The new option `nolist` prints the count line alone;
    `datalib adaptations` and `datalib study` pass it. `r()` is unchanged, so
    the R and Python legs and the CONF cases are unaffected; the rows are
    Stata only.
  `datalib_vintages`, `datalib_adaptations`, `datalib_study` 1.16.3;
  `config/surface.yml` declares `library` and `nolist`. QA: `test_views`
  VIEW-65, 14 checks on a throwaway library with two collections; on the
  code before the change 13 of them fail (65a-65k except 65g2).
- **Every view that counts files now shows them, each a link to the file**
  (reported from Z: on 10 Dec 2026: `datalib files, ... section(data)`
  printed only `6 files in data`). One listing serves every view: the count,
  a rule, up to 50 names one per line, `... N more` past that, a rule. A
  click does what suits the file: `describe using` for a `.dta` (never
  `use, clear`); the Viewer for `.do`, `.log`, `.csv`, `.txt` and other text;
  the operating system for `.pdf`, `.docx`, `.zip`, `.dat` and the rest.
  `.dat` moved from the Viewer to the OS everywhere, `datalib explorer`
  included: an IPUMS `.dat` extract is large enough to freeze Stata in the
  Viewer. A link whose line would pass 780 characters is printed as a plain
  name (`display` stops reading SMCL past 825; VIEW-60). Provenance sidecars
  are never listed or counted, and names keep their case.
  - `datalib files` lists by default; the new option `nolist` prints the
    count alone, and `quietly datalib files` prints nothing. `r(files)`,
    `r(n)`, `r(dir)` and `r(section)` are unchanged, so the R and Python legs
    and the CONF-F cases are unaffected.
  - `datalib, ... doc` and `datalib, ... programs` print the same listing.
    Their links used to re-enter `datalib` with `filename()`; each now opens
    its file directly. `r(section)` is still `Doc` or `Programs`.
  - The DATA, DOC and PROGRAMS clicks of the folder navigation print the same
    listing. The DATA click describes a `.dta` where it used to load it with
    `clear`.
  - `datalib study`: each count above zero under Contents is a link to
    `datalib files` on that section, and a `Data/dat` row appears when the
    vintage has that folder. `[Data files]`, `[Documentation]` and
    `[Programs]` under Explore are offered only when that section holds
    files; `[Other vintages]` always.
  The listing is a mode of `_dl_fileaction` (`section()`), because
  `datalib.pkg` is at net install's 100-file limit and a helper of its own
  would need a slot. `datalib_files`, `datalib_study`, `_dtlb_load`,
  `_foldernav`, `_dl_fileaction` 1.16.2; `config/surface.yml` declares
  `nolist`. QA: `test_views` VIEW-64, 22 checks on a throwaway library (23
  off Windows); on the code before the change 13 of them fail (64a, c1-c3, f,
  f2, g1, g3, g4, h, j1, j3, j4).
- **BREAKING for anyone reading `collections.yml`: the collection registry is
  contract 2.** A module's level may now be `birth` (one row per birth, several
  per woman), keyed by a new `keys_birth`; a collection may name
  `default_modules` (what a load with no module list asks for; omitted, every
  module) and `record_counters` (variables that number records and identify
  nothing). The three readers (`_dtlb_modspec` 1.17.0,
  `R/R/utils-collections.R`, `python/datalib/registry.py`) pin contract 2 and
  stop on any other version; the three copies stay byte-identical.
- **An IPUMS adaptation loads `hh` and `hl` by default**, not every module.
  Person modules side by side share variables (`serial`, `psu`, the interview
  dates) and a join keeps the first module's values, so `ch`, `fs`, `wm`, `mn`
  and `bh` load only when named in `module()` (R `module`/`modules`, Python
  `modules`). A second note says which of them the vintage has, for example
  `note: the IPUMS default is hh hl; this vintage also has ch fs wm mn, loaded
  only when you name them.` The absent-module note now reads `note: the IPUMS
  registry loads 2 modules by default; ...` and none present is still rc 601.
  HLT is unchanged: its default is every module. `_dtlb_load` 1.17.0; help
  for `datalib` 1.17.0, `_dtlb_load`, `_dtlb_mergeplan`, `_dtlb_modspec`.
- **The IPUMS birth history `bh` is a `birth`-level module.** `module(bh)`
  loads it alone (`linewm` read as `line_number`, the mother's line), and
  `module(hh bh)` attaches the household many-to-one on `sample cluster hhno`
  (outer). Asked for with any person module it stops with rc 198 (R
  `datalib_error_input`, Python `InvalidArgumentError`), naming what to do:
  load `bh` alone or with `hh`, and join the mother's module many-to-one
  yourself. `_dtlb_mergeplan` 1.17.0.

- **The catalogue reads `datalib.yaml` with `yaml read, fastread`** when the
  installed `yaml` is 3.0.0 or later. From 3.0.0, fastread is the default
  parser written in Mata: the same rows, so `yaml get` and `yaml list` read
  its frame unchanged, and it is faster. It expands no part of a line as a
  Stata macro, keys included (the default parser still expands keys). With yaml
  2.x the catalogue keeps the default parser: 2.x fastread had its own
  layout, which `yaml get` and `yaml list` do not read, so under `capture`
  it would have left producer, licence and modules empty without an error.
  `_dtlb_catalog, scan` returns `r(yaml_fastread)` (1 when it used fastread).
  `_dtlb_catalog` 1.16.0.
- **The yaml copy in `stata/src/y` is yaml v3.0.1** (tag `v3.0.1`, commit
  `e11e594`), up from v2.0.0 on an unmerged branch. 3.0.1 (9 Dec) reads a
  quoted value that runs over several lines whole, in all three readers;
  datalib's own calls are unchanged. It is used by the QA
  suites only; datalib does not ship it. The INT pin moves to 3.0.1, INT-04
  reads file headers in Mata (a `"'` in yaml's own header comment ended the
  test's compound quote, r(132)), `config/surface.yml` declares yaml's newer
  options (`rawkeys`; `noheader`, `timestamp`) and drops the four drift
  exemptions the refreshed help now covers.
- QA: `test_catalog` 6b scans the fixture with fastread and again with the
  default parser (test switch `$dtlb_test_yaml_nofast`) and requires the same
  producer, license and modules on every row.
- **`datalib study` shows each registry module's own keys.** For a module
  whose level and keys come from the collection registry it printed the
  collection's `keys_hh` or `keys_person`: IPUMS `bh`, a birth-level module,
  showed the person keys without `linenobh`, keys it is not unique on, and no
  row said that `line_number` is the loader's name for a raw column. A row
  now shows the keys of its module's level (`keys_birth` for birth) and, where
  the registry names a line variable, ends with it:
  `keys sample cluster hhno line_number (line_number from linech)`. The note
  follows the key list rather than sitting in it, so the list can be copied
  into a merge, and it names `line_number` because on `bh` that key is not the
  last one (`line_number linenobh (line_number from linewm)`). HLT's
  `hhmembers` shows `hh_line_number`. The row is closed before 780
  characters of SMCL and before `c(linesize)`, and continues on the 12-space
  indent of the Load line. Declared modules are unchanged. `datalib_study`
  1.16.4. QA: `test_views` VIEW-63c and 63h-63k.

### Fixed

- **INT-04 would have failed the 2.0.0 release on an untouched yaml tree.**
  It guarded the vendored yaml copy (`stata/src/y`) by failing on any stamp
  that contained datalib's VERSION. Eight vendored files carry yaml's own
  upstream stamp `*! v 2.0.0 26Jul2026`, so at datalib 2.0.0 it matched them.
  INT-04 now compares every file's length and Stata `checksum` with
  `qa/vendor_yaml.checksums`, recorded when the tree was vendored and checked
  against yaml-dev tag `v3.0.1`: all 18 files are byte-identical. It is now
  INT-04a (the list is readable), INT-04b (the folder holds exactly the listed
  files) and INT-04c (every file matches). A version number can no longer
  collide with it, and an edit that keeps the stamp is caught too.
  `qa/make_vendor_checksums.do` writes the list, and should be run only when
  re-vendoring. QA: INT-04c fails with one byte appended to `yaml_get.ado`,
  INT-04b fails with an extra file in the folder, and all of INT passes with
  VERSION set to 2.0.0.

- **`datalib study` stopped with r(601) on a vintage with no `Data/Stata`
  folder** and no modules in `datalib.yaml` (found while writing #164; older
  than it). With no modules declared it lists `Data/Stata` to infer them, and
  `: dir` on a missing directory is Stata's own rc 601. It now infers only
  when the folder exists, so the vintage is shown: no modules ("none
  declared, and there is no Data/Stata folder"), `no Data/Stata folder` under
  Contents, `r(n_data)` -1. `datalib_study` 1.16.3. QA: `test_views` VIEW-65a
  and 65a2 fail on the code before the fix.
- **A file link refused for safety was offered anyway.** `_dl_fileaction`,
  which turns a file name into a click, refuses a name it cannot quote safely
  (a double quote on Windows, a single quote elsewhere), but the refusal did
  not end the program: the lines after it overwrote the empty action with the
  OS opener. On macOS and Linux a name holding a single quote therefore still
  became `shell xdg-open '...'`, a shell injection when clicked. Each refusal
  now exits, and `r(ext)` is returned before the branches so it is set on
  every path. `_dl_fileaction` 1.16.2.
  QA: `test_shell_safety.py` checks that each refusal is followed by `exit`;
  it fails on the code before the fix.
- **Clicking a file in the `datalib, ... doc` listing failed** with rc 111
  when no data were in memory. The click ran `datalib, ... filename() doc
  clear`, which opened the file and then sorted and saved the data in memory
  as if a module had been loaded: with nothing loaded, `save` stopped with
  "no variables defined", and with data loaded it wrote the caller's data to
  a tempfile for nothing. `doc` and `programs` with `filename()` now only
  open the file. The listings no longer use this form (see Changed), but it
  stays reachable when typed. `_dtlb_load` 1.16.2.
- **IPUMS adaptations join on keys that exist** (rc 111 on every multi-module
  IPUMS load, e.g. `datalib, country(BLR) year(2019) survey(MICS) vm(v01)
  va(v04) collection(IPUMS) adaptation`). The registry keyed IPUMS on
  `svy_id household_id [line_number]`, "unverified against real IPUMS
  deposits"; no IPUMS file has them. The keys are now the ones verified on BLR
  and BGD 2019 MICS v04_A_IPUMS (unique, no missing values, every module's
  household found in `hh`, every `ch` and `wm` line found in `hl`):
  `sample cluster hhno` for households, plus `line_number` for persons, each
  module's own line variable read as `line_number` (`hl` `lineno`, `ch` and
  `fs` `linech`, `wm` `linewm`, `mn` `linemn`), plus `linenobh` for births.
  `ch`'s `linemc` (the mother's line) is kept as it is. `fg` is not listed: its
  daughter-line key is not verified on a real file. Same keys in Stata, R and
  Python.
- **`serial` is never a key, and every IPUMS load says so.** The IPUMS syntax
  sets `serial = _n-1` in each file separately: a record counter. Joined on
  `sample serial` -- which passes `isid` in every file -- 3,544 of 3,544 BLR
  2019 `ch` rows land on a different household. Its values are left as they
  are (loaders never mutate values); an IPUMS load prints `note: serial is a
  record counter (each IPUMS file numbers its own rows), not an identifier:
  never join on it. IPUMS households are identified by sample cluster hhno.`
  QA: the IPUMS fixture is rebuilt with the real names (`hh hl ch wm bh`),
  `serial = _n-1` in every file and a per-module household ref, so a join on
  the wrong key is caught (CONF-I, `test_conformance_load.py`,
  `test-conformance-load.R`); `CONF-Z` loads the BLR and BGD defaults from a
  real library when `DATALIB_ZSMOKE` names its root. VIEW-63c expects the new
  person keys.
- **`datalib study` on an undeclared IPUMS adaptation** (seen on
  `BLR_2019_MICS_v01_M_v04_A_IPUMS`, 10 Dec 2026). Three faults on one screen:
  - Every module showed `level` and `keys` with nothing after them, although
    the loader joins such an adaptation on the collection registry's keys. A
    module of an adaptation of a registered collection (HLT, IPUMS) that
    declares nothing, or only matches the legacy table, now shows the
    registry's level and keys, and the heading says *level and keys from the
    IPUMS registry*. A module with nothing at all says *no level or keys
    declared*.
  - The Load line put every module's link on one line. Each link replays the
    full command, so six modules made 876 characters and the sixth link
    printed as raw markup (`display` stops reading SMCL past 825 characters;
    VIEW-60). The Explore and Load links now run over as many lines as they
    need, each under 780 characters and the screen width.
  - With no `datalib.yaml` in the vintage, the Title row now says so, rather
    than Title, Producer and License being empty with no reason given.
  `datalib_study` 1.16.1. QA: `test_views` VIEW-63, on a throwaway IPUMS
  adaptation of seven modules; on the code before the fix 63a-d and 63g fail.
- **A rescan kept old `scans.csv` rows under a header with other columns**
  (#161). The log writer dropped the old header and copied the old rows as
  they were, so a log begun in format 1 (9 columns, `stata`, no `root`) had
  its rows read under the 10-column format-2 header: the vintage count in
  `root`, `seconds` empty. Old rows are now carried down by column name:
  under the old header when they have its number of fields, under the format-1
  layout when they have nine fields and say format 1 (which also repairs a log
  an earlier build already damaged), `stata` becoming `platform` as
  `Stata <n>`, a new column left empty. A row that fits no layout is dropped
  rather than kept misaligned. The `datalib` column was the constant `1.15.1`;
  it is now read from the stamp of the `_dtlb_catalog.ado` that is running.
  `_dtlb_catalog` 1.16.2. QA: `test_catalog` TEST 15b plants a format-1 log
  and a damaged one; on the code before the fix it fails.
- **On Windows, Stata listed file and folder names in lower case** (#159).
  Stata's `: dir` lowercases names on Windows unless given `respectcase`, so
  `datalib_files` returned `ken_2013_mics_..._bh.dta` where R and Python
  returned the real `KEN_2013_MICS_..._bh.dta`; the section listings
  (`datalib, ... doc`, the DOC, PROGRAMS and DATA clicks) showed lowercased
  names; and the catalogue's `path` column held lowercased paths. These
  listings now use `respectcase`. Because `respectcase` also makes the pattern
  case-sensitive, `datalib_files` lists the folder whole and matches
  `pattern()` itself, without regard to case, as R and Python do; the DATA
  click tests the `.dta` extension the same way. Lookups that match a pattern
  built from user input (`datalib_resolve`, `datalib_surveys`, the loader's
  folder search) are unchanged and stay case-insensitive. Opening a file was
  never affected: the Windows filesystem ignores case. `datalib_files`,
  `_dtlb_load`, `_foldernav`, `_dtlb_catalog` 1.16.1.
- QA: a new shared case file, `tests/cases_files.csv`, holds Stata, R and
  Python to the same file names, with mixed-case names and patterns in either
  case (CONF-F; `test_conformance_files.py`; `test-conformance-files.R`).
  `test_views` VIEW-61 uses mixed-case file names and checks the listings show
  them as stored (61m, 61n, 61o-q); `test_catalog` TEST 5b checks the `path`
  column. On the code before the fix, CONF-F f01-f03 and f05, VIEW-61m-q and
  TEST 5b fail.

### Added

- **The integrity records are specified**, in `00_documentation/provenance.md`:
  the manifest row (`<library>.tsv`) and the `<file>.provenance.json` sidecar
  (schema `datalib-provenance/1`), as the NAS library has carried them since
  22 Nov 2026; what each status (`verified`, `baseline`, `damaged`) says about a
  hash; a format for recording verified copies elsewhere (`copies`); an
  optional `build` object holding the record the building tool wrote (the IPUMS
  MICS v04 deposit keeps cso-toolkit's `dw_save` record there); a check
  for files cut short (`size_vs:<store>`, a size compared with another copy),
  added after 42 such files were found recorded `baseline`; and the
  nine rules every integrity command will follow. The commands themselves
  (`deposit`, `verify`, `mirror`, `retire`, `repair`) are planned, not built;
  nothing datalib does changes.
- QA: `python/tests/test_provenance_spec.py` holds the spec to synthetic
  examples in `qa/fixtures/integrity/` (3 valid sidecars, 20 broken ones that
  must each fail for the stated reason, the manifest they agree with), checks
  that the spec's field and column tables name exactly what is checked, and
  that the shared case list (`cases.csv`, INT-01..INT-30) is well-formed. The
  folder needed its own `.gitignore` allowlist line.

## v1.16.0 — 2026-12-06

A `data-dat` section for `Data/dat`: a master's original fixed-width `.dat`
files, as IPUMS MICS ships them, alongside its `Data/Original` and
`Data/Stata`.

### Added

- **`datalib files ..., kind(master) section(data-dat)`** (Stata),
  **`datalib_files(..., kind = "master", section = "data-dat")`** (R) and
  **`datalib.datalib_files(..., kind="master", section="data-dat")`** (Python)
  list `<vintage>/Data/dat`. `kind(master)` matters: the default resolution is
  an adaptation, which has no `Data/dat`. As with every
  section, `<file>.provenance.json` sidecars are not listed, and a missing
  folder is an empty listing, not an error.
- **`datalib_resolve`** returns the folder in all three languages:
  `r(data_dat)` (Stata), `$data_dat` (R) and `.data_dat` (Python).
- Tests: VIEW-62a/b/c/d (`qa/test_views.do`), `test_files_data_dat_section`
  (Python) and a `data-dat` case in `test-conformance-enumerate.R` (R).

### Not changed

- No folder plan in `config/folderplan.yml` creates `Data/dat`, and
  `datalib put` does not write there. The folder is made by whatever files the
  `.dat` files (for IPUMS MICS, the build's `ipumsmics place` and the library
  deposit), so a master without them has no empty `Data/dat`.

## v1.15.0 — 2026-11-25

A project's local copies of library files, each checked against the library's
manifest (owner approval, 2026-11-25).

### Decided (JP, 25 Nov 2026)

- `verify` defaults to `sha256`: a file must match its record before use; the
  size check is opt-in.
- The two internal help pages below are not installed, to stay within
  `net install`'s 100-file limit.
- A local copy that does not match its record is kept as `<file>.mismatch`,
  never deleted.
- The manifest is located by the `manifest` argument or `DATALIB_MANIFEST`
  only. A `manifest:` key in `datalib_config.yml` would change the config
  reader in three languages, so it comes in a later PR.

### Added

- **`datalib clone`** (Stata; also `datalib_clone`), **`datalib_clone()` /
  `dl_clone()`** (R) and **`datalib.clone()` / `datalib_clone`** (Python), with
  the same options and values in all three: `paths`, `to`, `root`, `manifest`,
  `verify` (`sha256` | `size`) and `unrecorded`. It clones a selection of
  library files into a local root: a local copy that matches its record is
  kept; otherwise the library copy is written to `<local>.<pid>.part` (a name
  no other process uses), hashed (SHA-256), and renamed into place only if it
  matches. A fresh copy is always hashed; `verify(size)` makes the check of an
  EXISTING local copy a size comparison (a row that records no size is
  hashed), and `verify` ignores case. A `.part` never survives, and a local
  copy that did not match and could not be refreshed is moved to
  `<local>.mismatch`, or the report says it could not be.
- The reference checksum is the library's **manifest** (datalib-manifest: one
  `<library>.tsv` per library root, kept by `dl_integrity.py`), named after the
  library root's folder and given by `manifest` or `DATALIB_MANIFEST`. Not the
  `<file>.provenance.json` sidecar: the manifest is the record kept outside the
  files' failure domain. A file with no row is refused unless `unrecorded`; a
  `damaged` row is always refused, and a local copy of it is left in place.
- The manifest's paths are not trusted to be paths. A row whose path is
  absolute, carries a drive letter, or has a `.`, `..` or empty part is
  ignored, with a note (it could read outside the library or write outside
  `to`); two rows for one path are an input error; a path that matches a row
  only when case is ignored is refused, even with `unrecorded`. `to` may not
  be the library root, sit inside it or contain it, so a clone never renames
  a library file.
- `paths` takes files or folders (a folder selects every file beneath it, at
  the source and in the manifest, minus sidecars, `.part` files and
  dot-folders), and may start at a survey or vintage folder
  (`WLD_2023_TIMSS_v01_M/Data/Original`), the country and survey folders then
  being filled in from the name. A survey or collection token is anything but
  `_`, as in the folder grammar, so `WLD_2017_PISA-D_v01_M` expands too. A
  folder's files are listed in byte order in all three languages.
- Every file is attempted and reported (`kept` / `copied` / `failed`, with the
  check used and the reason); a file-system error in any step of one file
  (checking the local copy, hashing the copy, the final rename, moving a
  mismatching copy aside) is that file's `failed` row, and the rest still run. Then, if any failed, the call fails with the new
  taxonomy row **`integrity_failed`**: Stata rc 459 (report in frame
  `dtlb_clone`), R `datalib_error_integrity` (report in `$result`), Python
  `IntegrityError` (report in `.result`).
- The Stata leg needs Stata 16+ with Python configured: Stata has no SHA-256,
  recursive walk or file rename, so those primitives run through Stata's Python
  integration (standard library only) rather than `shell`. Without a working
  Python link the ado file stops loading before its Python block, and the
  command refuses with rc 198 and the reason rather than failing the load with
  r(7100).
- QA: a new Stata suite, **CLONE** (`qa/test_clone.do`, CLN-1..CLN-22), and
  the same cases under the same ids in `python/tests/test_clone.py` and
  `R/tests/testthat/test-clone.R`, all on temporary fixture libraries; only
  CLN-12 (the `r()` results) is Stata's alone.
  `python/tests/test_help_links.py` now also fails when an installed help page
  links to a page `datalib.pkg` does not install.

### Changed

- `datalib.ado` dispatches `clone` (`datalib` 1.15.0; the subcommand table in
  `datalib.sthlp` lists it under "Working copies").
- `datalib.pkg` was at `net install`'s 100-file ceiling. To ship
  `datalib_clone.ado` and `.sthlp`, two maintainer help pages of the internal
  `__dtlb_*` layer, `__dtlb_extensions_probe.sthlp` and `__dtlb_userhome.sthlp`,
  are no longer installed (declared under `not_shipped` with the reason; they
  stay in the source tree). The installed pages that linked to them,
  `_dtlb_catalogregistry.sthlp` and `__dtlb_api_read.sthlp`, now name them as
  plain text.
- R: `digest` joins Suggests, as the hashing fallback for R older than 4.5
  (`tools::sha256sum()` otherwise).

## v1.14.2 — 2026-11-22

### Fixed

- **Provenance sidecars are no longer shown.** The NAS library is getting a
  `<file>.provenance.json` beside every file. The Stata listings that read a
  folder with `: dir ... files "*"` would have shown each sidecar as a file
  and doubled every count: the section listing behind `datalib, ... doc` /
  `programs` (`_dtlb_load`), the DOC and PROGRAMS clicks (`_foldernav`), the
  per-section counts of `datalib study`, and `datalib files`. All of them now
  drop names ending in `.provenance.json`, case-insensitively, whatever
  `pattern()` says. R's `datalib_files()` and Python's `datalib_files()` /
  `catalog.files()` do the same, so the three legs list the same files.
  Loaders were never affected: they only read `*.dta`. The adaptation
  folders' `.provenance` dotfile is a different file and is still listed.
- `datalib files`: `r(n)` and the "N files in ..." receipt counted with
  `wordcount()`, which splits on blanks, so a file named `final report.pdf`
  counted as two. They now count quoted names as one.
- QA: VIEW-61 (14 checks) lists and counts a library holding sidecars, names
  with spaces and an upper-case sidecar, through all five listings; 13 of them
  fail on the v1.14.1 code. The demo fixture carries two hand-added sidecars
  (`XAA_2015_XHS_v01_M`: `Doc/README.md` and the household `.dta`), recorded
  in its MANIFEST, and the R/Python fixture one beside the HLT household
  module.
- Stamps: `_dtlb_load`, `_foldernav`, `datalib_study` (.ado and .sthlp) and
  `datalib_files.ado` move to 1.14.2. `_foldernav`'s pair now agrees (it read
  1.12.0 / 1.12.1) and leaves `PAIRS_ALLOWED_TO_DIFFER`.

## v1.14.1 — 2026-11-22

### Changed

- With `module()` omitted, an undeclared adaptation of a registered collection
  (HLT, IPUMS) now loads the registry's modules **that the vintage has**, in
  registry order, joined as before, instead of asking for every module the
  registry lists and stopping with rc 601 on the first absent file. The absent
  ones are named in one note, worded the same in Stata, R and Python, e.g.
  `note: the IPUMS registry lists 7 modules; this vintage has 2 (hh wm). Not
  found: bh ch fs hl mn.` It is silenced by `quietly`, `suppressMessages()` /
  `verbose = FALSE`, and `verbose=False`. The IPUMS fixture vintage (hh, wm)
  now loads 3 rows where it errored.
- None of the registry's modules present is still an error (rc 601 /
  `datalib_error_not_found` / `NotFoundError`), now naming the modules
  expected. A module named in `module()` / `modules` is never trimmed: a
  missing one is still an error. Every subset joins under the registry rules
  (person modules chain 1:1, household modules attach m:1 when present), so no
  subset is refused. A departure from upstream, which errors: divergence
  register row 7.
- Stamps: `_dtlb_load` (.ado, .sthlp) and `datalib_api.sthlp` 1.14.0 -> 1.14.1.

### Fixed

- `datalib config, list`: with exactly one scratch library the note read
  "1 scratch library under the Stata temp directory are not listed". The verb
  now agrees with the count ("1 ... is", "n ... are"), as the demo line below
  it already did (`datalib_config` 1.15.5).
- QA: CFG-92d matched only the plural ("scratch librarie"), so it failed on a
  machine with a single scratch library; it now matches both forms. A new check,
  CFG-92h, holds the note's noun and verb to its count.

## v1.14.0 — 2026-11-22

The Stata leg joins undeclared HLT and IPUMS adaptations on the collection
registry, as the R and Python legs have since v1.13.0, so the three legs load
the same files into the same data (owner decision, 2026-11-21).

### Changed: how Stata joins an undeclared HLT or IPUMS adaptation

- An adaptation of a registered collection none of whose requested modules
  declares anything (no `module_schema:` in `datalib.yaml`, no `datalib_*`
  characteristics) is joined on the registry's keys instead of the legacy
  `svy_id household_id [line_number]`: HLT `hhmembers`' `hh_line_number` is
  read as `line_number`, person modules chain 1:1 on
  `svy_id cluster_id household_id line_number`, then `household` attaches m:1
  on `svy_id cluster_id household_id`. Both joins are outer, so a household
  with no interviewed person is a row. Keys are checked per module before
  anything is joined (missing variable: rc 111; not unique or missing values:
  rc 459). `r(mergespec_source)` is `registry`.
- Declared structure keeps precedence: `datalib.yaml`, then `_dta`
  characteristics, then the registry, then the legacy key families, which
  masters and unregistered collections keep.
- With `module()` omitted, such a vintage loads the modules the registry says
  the collection ships, no longer a list typed into `_dtlb_load.ado` (DTZ's
  list stays). For IPUMS that is all seven modules, as in R and Python, so a
  vintage missing some of them needs `module()`.
- `nomerge` there loads the first person module requested (else the first
  household one), renamed, and names the others; `cross()` is refused, since
  the registry declares no parent to pair on.
- Measured on the shared fixtures: `l02` now returns 5 rows (it returned 3),
  and `l01`, `l03`, `l04` load (they failed with rc 459 or 111).
- Every module load now adds `ctrycode` and `year` when the data lacks them,
  on the declared and `cross()` paths too, not only on the legacy path.
- A single module on the legacy key table is no longer refused when those keys
  do not identify its rows: nothing is joined on them. Declared keys are still
  checked on a single module. This is what made the masters `l05` and `l06`
  fail (rc 459).

### Added

- `stata/src/registry/collections.yml`, shipped by `datalib.pkg` (now 100
  files, `net install`'s ceiling). It is byte-identical to `R/inst/` and
  `python/datalib/`'s copies, which now share one header naming all three;
  `python/tests/test_collections_sync.py` fails when they differ.
  `_dtlb_modspec, collection()` reads it (hand-parsed, no yaml library), and
  `_dtlb_mergeplan, collection()` performs the registry join, ported from
  upstream's `_dlw.ado` v1.10 (`unicef-drp/datalib-unicef-dev` @ v0.9.33,
  a66b6b6).
- `qa/test_conformance.do`, suite `CONFORM`: the shared golden cases
  (`tests/cases_resolve.csv`, `cases_enumerate.csv`, `cases_load.csv`) in
  Stata, ported from upstream's `stata/tests/run_conformance.do` (parts 1, 2
  and 7). 12/10/6 pass. `verify_install.do` checks that the registry installs
  (V6e) and reads (V6f).

Stamps: `_dtlb_modspec` 1.6.0 → 1.14.0, `_dtlb_mergeplan` 1.10.2 → 1.14.0
(help 1.6.0 → 1.14.0, so the pair now agrees), `_dtlb_load` 1.12.5 → 1.14.0,
`datalib_api.sthlp` 1.12.3 → 1.14.0. Divergence register: P3 and R4 now hold
for Stata too.

## v1.13.0 — 2026-11-21

The R and Python legs reach the Stata leg's discovery-and-load surface
(phase 1 of parity with `datalib.ado`).

### R and Python: the contract-v1 discovery and load verbs

`datalib_resolve`, `datalib_files`, `datalib_countries`, `datalib_surveys`,
`datalib_vintages`, `datalib_adaptations` and `datalib_load`, plus the
front door (`datalib()` in R, `datalib.get()` in Python) with Stata's load
options: country, year, survey, module, collection, vm, va, latest, root,
master, adaptation, wrk, filename, nomerge, nowarning.

- Ported from `unicef-drp/datalib-unicef-dev` @ v0.9.33 (a66b6b6), with a
  provenance line in every ported file; where this repository's Stata leg
  differs from upstream, the Stata leg is the reference.
- Same names and argument order in both legs. The latest vintage is
  announced, the working vintage (vWRK) wins the default, and a survey with
  no master and one adaptation loads that adaptation and says so. Messages
  use Stata's wording; `verbose = FALSE` is Stata's `quietly`.
- Joins follow each vintage's declarations (`datalib.yaml`, then `_dta`
  characteristics). Undeclared HLT and IPUMS adaptations join on upstream's
  collection registry keys (`collections.yml`, keys include `cluster_id`,
  `hh_line_number` read as `line_number`), by owner decision. The Stata leg
  still uses the legacy key families; aligning it is a separate change.
- Loaded data carries its provenance: attributes in R, `df.attrs["datalib"]`
  in Python.
- The shared golden cases now run in R and Python: `tests/cases_resolve.csv`
  (12), `tests/cases_enumerate.csv` (10) and `tests/cases_load.csv` (6), with
  their fixture library, copied byte for byte from upstream. All pass in
  both legs.

### Changed for existing R and Python callers

- `dl_get` (R) and `datalib.get` (Python) are thin wrappers over the new
  front door. They now default to the announced latest vintage instead of
  v01, and to every module, joined, unless `module` is given.
- Python's `get(metadata=...)` is removed (no caller); labels stay readable
  through `datalib.io.read_dta`.
- Errors are typed: R conditions with the taxonomy classes, Python
  exception classes. `NotFoundError` is still a `FileNotFoundError` and
  `InvalidArgumentError` a `ValueError`, so existing handlers keep working.
- `config/error_taxonomy.csv`: `merge_key_invalid` covers Stata 459 (keys
  not unique) as well as 111.

Every departure from upstream and from the Stata leg is recorded in
`internal/divergence_register.md` (rows P1–P7, R1–R6, L1–L4).

## v1.12.0 — 2026-08-13

Eleven commands ported from the UNICEF sibling, and the guards that had to
exist before they could land.

### The contract-v1 commands

`datalib_resolve`, `datalib_countries`, `datalib_surveys`, `datalib_vintages`,
`datalib_adaptations`, `datalib_files`, `datalib_catalog`, `datalib_load`,
`datalib_create`, `datalib_index`, `datalib_explorer` — ported verbatim in name
and option spelling from `unicef-drp/datalib-unicef-dev`, so the two packages
stay diffable and a divergence shows up as a diff rather than being found by a
user. The delegates are this repository's own engine (`_dlw`, `_dtlb_catalog`),
not upstream's.

Verified against a real `datalib_makelib` tree rather than only parsed: four
countries enumerated, two surveys, two masters and one HCL adaptation resolved,
106 folders walked and 66 files indexed.

The R and Python columns in `config/surface.yml` are left **empty** rather than
guessed. These are Stata commands here; this repository's other legs carry a
`dl_*` and bare-verb vocabulary instead, and declaring a column we have not
implemented is the overclaim that file exists to prevent.

### Security: `_dl_fileaction` quoted POSIX paths in a shell that expands them

The click-to-open helper refused a filename containing a double quote, then
built `shell open "<path>"` on macOS and `shell xdg-open "<path>"` on Linux.
That guard was correct for `cmd`, where quoted metacharacters are inert — and
only for `cmd`. POSIX `sh` expands `$` and backticks **inside** double quotes,
so a file named `` `id`.csv `` sitting in an archive would execute on click.
Archives hold files from third parties, so the name is not necessarily one
anybody here chose.

Quoting is now per platform: double quotes on Windows refusing a double quote;
single quotes on POSIX refusing a single quote, since single quotes suppress
every expansion. Inherited from upstream at 0.9.26 rather than introduced here.

### Guards that now hold, in both directions

- **`test_shell_safety.py`** — every `shell` line in the shipped tree is
  declared with the reason it is safe, so a new one fails until someone writes
  that reason down. The review is forced when the line is added, not when it is
  exploited. `_dl_fileaction` had shipped with no behavioural test of any kind,
  which is how the defect above survived being reviewed, documented and
  measured against 55,703 real files.
- **`config/error_taxonomy.csv`** — rc 4 was declared `propagated` (raised by
  Stata on our behalf) while `datalib_index` raised it literally. Nothing
  objected, because `propagated` buys an exemption from the has-a-site check
  and the suite only ever looked for *missing* sites, never unexpected ones. An
  exemption checked in one direction is a hole; the converse check now exists.
- **`datalib_resolve` / `datalib_catalog`** listed the library root without
  confirming it exists, unlike their four sibling wrappers. `: dir` on a
  missing directory raises 601 on its own, so the return code was already
  right — what was missing was the message.

### Also

- `stata/src/` replaces `src/` as the source root, so the Stata leg sits beside
  `python/` and `R/` instead of claiming the top level.
- `datalib.pkg` is generated by `scripts/gen_pkg.py` and never hand-edited;
  `test_reachability.py` requires every shipped `.ado` to be public, called, or
  declared unreachable with a reason.
- `__dtlb_ipums_api_read` — a GET/POST transport for the IPUMS API, driven by a
  curl config file so that nothing user-controlled reaches the command line.
- `.lfsconfig` points at the `gh-lfs` store, verified end to end.

## v1.11.1 — 2026-08-12

Licence metadata reaches an installed user.

`LICENSE` (MIT, byte-standard so automated detection recognises it) and
`NOTICE`, which states the three things the licence text cannot: no
institutional endorsement — the software is not a product of, nor endorsed by,
UNICEF or the World Bank Group; provided as is, with no obligation to maintain
or assist; and **the licence covers the software, not the data**. Survey
microdata placed into an archive built with this package belongs to the
producers who collected it and keeps whatever terms they attach. The repository
ships no real microdata: the only datasets in it are synthetic, generated from
fixed distributions with a pinned seed.

Copyright is held by João Pedro Azevedo and Minh Cong Nguyen as individuals, in
their personal capacity.

## v1.11.0 — 2026-08-12

- `README.md` rewritten for a reader; maintainer material moved to `internal/`.
- Three of nadaverse's catalogs added to the registry, with the absence of the
  other three explained rather than left as a gap.
- Paper: Table 1 leads with the catalog-client / archive-manager distinction
  rather than presenting datalib as a fourth NADA client — none of the five
  clients surveyed is provider-flexible, and DDI support is not what separates
  them.

## v1.10.3 — 2026-08-12

The public surface is now declared in a file and enforced by a test, instead of
being described in prose and compared by reading.

### `config/surface.yml`

Every option of every public command, every documented `_dtlb_*` helper, the
vendored `yaml` family and `ibge`, in all three languages. `python/tests/
test_surface.py` asserts that the implemented surface **equals** the declared
one at every commit — set comparison for Stata, whose option order does not
constrain callers, ordered for R and Python, which match positionally.

The rule people want is "a parameter may not be added until it is documented".
That ordering cannot be tested — a test sees a snapshot of the tree, not its
history — so what is enforced is the equivalent invariant, which makes declaring
first the only way to land code.

Ported from `unicef-drp/datalib-unicef-dev` @ 0.9.34, structure and comparison
semantics intact, for the same reason `library()` was ported rather than
reinvented: this repository's rule is verbatim public names, so the two
declarations stay diffable and a divergence between the packages shows up as a
diff instead of being found by a user. Adapted where the packages genuinely
differ — paths, no subcommand dispatcher here, and three sections upstream has
no equivalent of (the fifteen helpers, the vendored `yaml` family, `ibge`).

### What its first run found

Six things, none of them hypothetical:

- **`_dtlb_load`'s `cross()` and `nowarning` were documented nowhere.** Both
  shipped in 1.10.0–1.10.2. `cross()` was also missing from the Syntax line.
  Now documented, along with `wrk` which was missing from that line too.
- **`ibge`'s `modules()`, `noisily` and `skipdatazoom` were documented
  nowhere.** Now documented. `modules()` is worth the reading: it is *not*
  `module()`, and names DataZoom modules rather than datalib ones.
- **`_dtlb_ipums_extract.ado` is in `src/` but not in `datalib.pkg`**, so it is
  not installed. That is deliberate and its header says why, but nothing
  recorded the intent where a reader would look. Now declared under
  `not_shipped` with the reason, and the manifest test fails if it silently
  reappears in the manifest *or* if any other file goes missing from it.
- **The vendored `yaml.sthlp` is behind `jpazvd/yaml`.** Four options
  (`yaml_list, noheader`, `yaml_read, verbose`, `yaml_validate, required` and
  `types`, `yaml_write, verbose`) exist in the vendored `.ado` files and are
  documented upstream but not in the copy here. Declared as
  `documented_upstream_only` rather than fixed: copying the help across without
  re-vendoring the `.ado` files would leave the page describing behaviour the
  pinned code may not have, which is worse than a visible gap.
- **There are fifteen `_dtlb_*` helpers, not the seven** the draft article
  claims, and **six core commands, not seven** (`getuserconfig` is the routine
  under `datalib_config`, not a command beside it — see v1.10.2's paper entry).

Every exemption is declared **by name**. A test that skipped anything it could
not find a help page for would have hidden the first two findings entirely.
Named exemptions have to be deleted when the gap closes; inferred ones never
come back.

### Also

- `internal/datalib_unicef_port_plan.md` — what else is worth bringing over from
  the UNICEF package, what is not, and why. Short version: that package has the
  API and the contract machinery; this one has the engine, and is ahead on all
  four commands they share.
- QA: **GATE GREEN, 241 checks**, 8 suites, Stata 17. `pytest python/tests`:
  200 passed, 26 skipped.

## v1.10.2 — 2026-08-12

An audit of `cross()` across every surface it touches. It shipped in 1.10.0
working on the path it was written for and unguarded everywhere else.

### Fixed

- **`cross()` was accepted and then silently dropped on two paths.** It is
  read at exactly one point, behind two gates, with no else-arm. Outside
  them the option evaporated and the command returned a plain single-module
  load with `rc 0` — which is worse than an error, because it looks like a
  successful cross. Measured before the fix:

  ```text
  . datalib, country(XAA) year(2021) survey(XSA) ///
        filename(XAA_2021_XSA_v01_M_student.dta) cross(teacher student) clear data
  rc=0  N=900  k=7      <- cross() never happened, nothing said so
  ```

  This is the defect 1.10.0 fixed for `nomerge`. Both paths now refuse and
  say why: `filename()` skips module resolution so there is nothing to pair,
  and an undeclared vintage has no declared key to pair on — the second now
  names which modules failed to declare, which the code already knew and
  discarded.

- **The pairing key was used without validation.** `joinby` with an empty
  varlist does not fail — it joins on every variable the two files happen to
  share. A vintage may declare a parent and leave `parentkeys:` blank, which
  `_dtlb_modspec` accepts as complete, so `cross()` could report
  `paired on ,` and a row count governed by coincidental column names.
  The key is now required to be non-empty and confirmed present in both
  files, in the spirit of `_dtlb_mergeplan`'s own rule that a declaration is
  a claim, not a fact. Two modules that are both roots are refused too:
  equal emptiness is not a shared parent.

- **The refusal a caller actually reaches never mentioned `cross()`.** There
  are two refusal sites for one condition. The one in `_dtlb_load` fires
  only when `module()` was left empty; naming both modules — the natural way
  to ask for both — refuses in `_dtlb_mergeplan`, which said the pairing
  "looks like data and is not" and told the reader to load them separately.
  That was made false by 1.10.0 and is now corrected: the message names
  `cross(modA modB)` and explains that the multiplication is measured for
  you.

- **A crossed dataset carried no provenance.** The cross path exited before
  the `char _dta[...]` block, so `datalib_whence` could not say which vintage
  the rows came from — visible in the article's own example log, where the
  merge examples report a source file and the cross example reports a bare
  `Contains data`. It now stamps the usual characteristics plus
  `datalib_cross`, naming the two modules paired.

- **`r(mergespec_source)` was always empty on the cross path.** It read
  `r(spec_source)`, which only `_dtlb_mergeplan` sets and this path never
  calls. It now reports what `_dtlb_modspec` answered, per module, and
  `mixed` when the two sides disagree. `r(unit)`, `r(n_modules)`,
  `r(filename1)` and `r(filename2)` are returned alongside.

- **A SMCL font directive was split across three source lines** in the
  Crossing section of `datalib.sthlp`, which Stata does not render. The
  brace-aware rewrapper prevents new splits but cannot rejoin an existing
  one, so this was introduced by hand-editing after the rewrap.

- **The 1.10.0 CHANGELOG said "Four refusals" and tabulated four.** Five
  shipped; the fifth landed in the same release after that paragraph was
  written.

### Added

- **DET-11l–o**, covering each of the above: the silent-drop paths, the
  refusal parity between the two sites, the stored results, and the
  provenance characteristics.

## v1.10.1 — 2026-08-11

`cross()` shipped in 1.10.0 documented but under-declared and untested. Both
are closed here. No behaviour changes.

### Fixed

- **The syntax diagrams now name every option.** `cross()` was described in
  the manuscript's option list and in the help's option table, but was missing
  from the command line at the top of each — the one line a reader scans to
  learn what the command accepts.

  Checked mechanically rather than by eye, by flattening the `\dunderbar{}`
  abbreviation macros and diffing each diagram against the `syntax` statement
  it claims to describe:

  ```text
  datalib:         24 declared -> diagram omitted ['cross']
  datalib_root:    10 declared -> diagram omitted NOTHING
  datalib_makelib:  6 declared -> diagram omitted NOTHING
  datalib_browse:   7 declared -> diagram omitted NOTHING
  ```

  So `cross` was the only omission anywhere, and it is now gone. The help's
  Syntax line named 12 of the 24 and deferred the rest to a bare
  `{it:options}`; it now names all 24.

### Added

- **DET-11: eleven checks for `cross()`.** It had no deliberate test. The only
  coverage was incidental — the DOC suite runs the clickable example in
  `datalib.sthlp`, which exercises the happy path and none of the refusals. A
  feature verified once by hand and never again is a feature waiting to
  regress.

  DET-11a–e cover the pairing itself: 240 teachers by 900 students gives 1,800
  rows, the plan reads `teacher x student`, both modules' columns arrive, and
  argument order does not change the result. DET-11c asserts the fan-out
  arithmetic in **both** directions — 7.50 and 2.00 — because a single figure
  would leave whichever side the caller cares about unmeasured, which is the
  whole reason the report prints two.

  DET-11f–k cover every refusal: wrong arity in both directions, an undeclared
  module, the same module named twice, one module an ancestor of the other,
  and a grandparent pair given backwards — the last two exercising the parent
  chain walk rather than an immediate-parent test.

## v1.10.0 — 2026-08-11

Combining modules that do not nest. Before this release, asking for two modules
that are each the finest level of their own branch produced a bare `rc 459` and
a message written in the vocabulary of one survey family; `nomerge` was accepted
and then silently ignored on the self-describing path.

### Added

- **`cross(modA modB)` on `datalib`** — deliberately pair two sibling modules
  on the key of their shared parent. This is the operation the default merge
  refuses to guess at, made explicit and named by the caller.

  It reports the multiplication it performed, in **both** directions, because
  either module may be the one the caller cares about and the factor differs
  for each:

  ```text
  cross(teacher student): paired on schid clsid, the key of their shared
  parent classroom.
    teacher rows      240
    student rows      900
    paired rows      1800
  The unit of observation is now the pair, not either module. Each teacher
  row appears 7.50 times on average and each student row 2.00 times, so any
  statistic computed on either from this table, without correction, is
  inflated by its own factor.
  ```

  Five refusals, all naming what is true of the arguments rather than of any
  one survey family (the fifth landed in this same release, after the
  paragraph above was first written):

  | Argument | Refusal |
  | --- | --- |
  | one module, or three | `cross() takes exactly two modules` |
  | a name not in the vintage | `not a declared module of this vintage`, with the declared list |
  | modules under different parents | names the parent each hangs off — or says a module *is* the root, rather than printing an empty parent name |
  | the same module twice | refused by name: it would otherwise be paired with its own siblings |
  | one an ancestor of the other | not an error in the data: says they nest, and to drop `cross()` because the default merge already joins them without duplicating a row |

  Ancestry is tested by walking the parent chain, not the immediate parent, so
  grandparent pairs are caught too, and in whichever order the two are typed.

### Changed

- **The two-leaf refusal now states the consequence.** It says the modules are
  each the finest level of their own branch, that merging them multiplies
  rather than extends the data, that every row of one would repeat once per row
  of the other under the same parent — and then offers `module()`, `cross()`,
  and `nomerge` as the three ways forward. The old text named a single survey
  family's levels and left the caller to infer why the command had stopped.

### Fixed

- **`nomerge` is honoured on the self-describing load path.** It was parsed,
  accepted, and then ignored: the planner ran and returned a joined dataset,
  so a caller who asked *not* to merge got a merge and no warning. It now loads
  the base module alone and names the modules it did not join.

  Note that "not merging" still requires choosing which module lands in memory,
  because Stata holds one dataset at a time.

## v1.9.1 — 2026-08-11

### Fixed

- **`help datalib` rendered corrupted text.** Not a markup error: the file's
  SMCL is well formed, with 121 balanced `{p_end}` directives. The source
  carried lines up to **515 characters**, and Stata's SMCL parser truncates
  over-long source lines mid-word. The symptom was dropped runs of characters
  inside words -- `sele ecific` for *selecting specific*, `the conf n files`
  for *the configuration files*, `reposito d}` for *repository.{p_end}* --
  and, where a truncation landed inside a directive, everything after it
  collapsed into one run-on indented block.

  Rewrapped to 78 columns by a brace-aware pass that treats each balanced
  `{...}` group as an unbreakable atom, so no directive can be split. Two
  clickable-example lines remain at 135 characters because they are single
  atoms; `datalib_root.sthlp` renders correctly at 148, so that is safe.
  Verified mechanically: the set of 483 SMCL directives is identical before
  and after, and the text is identical once whitespace is normalised.

- **The help file contradicted itself about its own version.** The header read
  1.9.0 and the footer 1.4.0, dated 2024-08-18.

- **It documented commands that no longer exist.** `_dlw` and `_mkdir` were
  renamed to `_dtlb_load` and `_dtlb_mkdir` in v1.0; six references survived.

- **Three examples described data they do not load.** `country(XAA)` was
  captioned as Brazil, `country(BGD) ... survey(XHS)` as the 2019 MICS survey
  for Bangladesh, and `country(XAA) year(2015) survey(XHS)` as the 2015 PNAD
  survey in Brazil. XAA is a synthetic country in the demo library and XHS a
  synthetic household survey; the captions now describe what the calls do.

## v1.9.0 — 2026-08-09

The defects an audit of the Stata Journal manuscript found in the CODE rather
than in the paper. They land first so the article documents shipped behaviour
instead of behaviour it wished for.

### Removed

- **`_dtlb_ipums_extract` is no longer shipped.** Its own header calls it a
  SKELETON / DESIGN STUB, it has no help file, and every path through it ends
  in a `TODO` display or an `exit 198`. A file like that has no business on a
  user's ado-path: `which` finds it and tab-completion offers it. The manifest
  entry returns, with a `.sthlp` beside it, in the release that implements the
  workflow.

  Note that `net install ..., replace` does not delete files dropped from a
  manifest, so existing 1.8.x installs keep a stale copy.

- **`ibge`'s `subfoldr()` and `filename()` options are gone.** Both are
  read-path options on `datalib`; `ibge` is an importer, and neither has any
  counterpart in `_dtlb_mkdir`, which is where its arguments go.

### Fixed

- **`ibge` declared four options and threw them away.** `path()`, `module()`,
  `master` and `adaptation` are `_dtlb_mkdir`'s own options, and `ibge` already
  forwarded six of their siblings — `vm()`, `va()`, `collection()`,
  `harmonization()`, `mkdir`, `overwrite`. These four were declared beside them
  and dropped on the floor, so `ibge, master` requested a master vintage from a
  call that never heard of it.

  They are now wired through, not deleted. The target existed; deleting would
  have removed a stated intention and forced the article to retract a claim it
  can instead simply keep. `panel` deposits a PANEL adaptation of its own, so
  combining it with `master` or `adaptation` is refused rather than silently
  resolved one way.

- **`ibge, country()` was discarded.** Both `_dtlb_mkdir` calls hardcoded BRA,
  so `ibge, country(XAA)` deposited into BRA without comment. BRA is the right
  destination — this module wraps DataZoom's readers for Brazilian household
  surveys — but that is now stated: `country()` defaults to BRA, is passed
  through, and anything else is refused.

- **`ibge, survey()` accepted anything.** An unrecognised acronym fell through
  every dispatcher branch and the command returned silently having done
  nothing. It is now validated up front, which makes `survey()` effectively
  mandatory: `ibge, year(2015)` previously reached `_dtlb_mkdir` and now exits
  198.

  The validation sits ABOVE the DataZoom guard deliberately. That guard exits
  when DataZoom is absent, so validation below it would be unreachable on every
  machine that does not already have DataZoom — including every machine on
  which these messages could be demonstrated.

- **A dispatcher branch that could never run.** The fourth branch compared
  `upper(survey)` against the mixed-case literal `"PNADCanual"`, which no input
  can match. The literal is corrected — and the branch is then explicitly
  refused as not yet supported, because it calls `datazoom_pnadcontinua_anual`,
  nothing in `qa/` exercises `ibge`, and it has therefore never been executed
  even once. Shipping an untested path as though it worked is the failure this
  release is about.

- **The IPUMS skeleton created a lowercase vintage tree.** It was the single
  place in `src/` spelling the inner folders `data/original`, `data/stata`,
  `doc` — agreeing with the manuscript's specification against every other file
  and against the loader that reads `Data/Stata` literally. A skeleton is a
  contract for its implementation, so a contract in the wrong case is worse
  than none.

### Changed — documentation that ships inside the package

- `datalib_config.ado`'s header claimed every option is passed through to
  `getuserconfig` and every `r()` is the one it returned. `list` and
  `retryvolumes` are handled locally and exit first, so neither reaches it and
  neither leaves anything in `r()`. The help file has said so since both
  options landed; the header did not, and the manuscript inherited the
  header's version.

- `qa/run_tests.do` described SMOKE as "does a fresh install behave". SMOKE adds
  `src/` to the adopath and tests the internals in place; INSTALL is the
  fresh-install leg.

- `datalib.pkg`'s Requires text named the wrong condition for the Stata 16
  floor. The gate is **declaration, not module count**: a single-module load of
  a self-describing vintage reaches version-16 code via `_dtlb_mergeplan`, and
  a multi-module load that falls through to the legacy per-collection path does
  not.

- `stata/src/registry/README.md` listed `_dtlb_ctrycheck` and `_dtlb_adaptcheck` as
  consumers of `countries.yaml` and `harmonizations.yaml`. Neither opens either
  file — both list directories and split folder names — and neither YAML ships.
  This is where the manuscript's identical claim came from.

- `ibge.sthlp` documented a `noclean` option that does not exist, and inverted
  the default of the one that does. The code declares `clean` and cleans only
  when it is given, so the help named an option that errors and described the
  opposite default. (Copilot, PR #69.)

- `datalib.sthlp` never documented `nowarning`, which `datalib.ado` declares and
  forwards. It now does, including the part that is easy to miss: it suppresses
  the per-module `r(rows_*)` and `r(distinct_*)` scalars along with the report,
  because they are returned from inside the same block.
## v1.8.5 — 2026-08-09

Documentation only; no behaviour changes.

### Changed

- `_foldernav.ado`'s in-file **Version History** gains its v1.8.4 entry. The
  file header said 1.8.4 while the history below still ended at v1.8.1, so the
  file could not be traced from its own contents. (Copilot, PR #67.)

- The v1.8.4 changelog entry quoted a `set trace on` line containing Stata's
  own backtick-quote nesting inside a single-backtick span, which does not
  render. Moved to a fenced block. (Copilot, PR #67; the first attempt at this
  changed nothing — the edit matched on `\n` against a CRLF file — and the note
  here claimed a fix that had not happened. Caught on PR #68 by reading the
  entry rather than the claim about it.)

  Both are one-line fixes that nonetheless move the release, because
  `check_versions.py` requires any modified versioned file to change its stamp
  — so a comment edit to a shipped `.ado` costs a PATCH bump, and letting one
  file run ahead of `VERSION` is the inconsistency #65 existed to remove.

## v1.8.4 — 2026-08-09

### Fixed

- **Section links died after a file load.** `DATA` / `DOC` / `PROGRAMS` resume
  from the folder the previous call left in `r(subfoldr)` — the most volatile
  store Stata has, and a chain exactly one command deep. Sibling clicks worked
  only because each relayed the incoming value forward with `return add`; the
  moment anything else `rclass` ran in between, the folder was gone.

  A file load is exactly that, so the links broke at the point they are most
  useful: someone has just opened the data and now wants the README beside it.
  Confirmed with `set trace on` — the trace shows an empty `prevfoldr` on the
  failing call, because `_dtlb_load`'s own `return add` had replaced `r()` with
  its load results, which carry no `subfoldr`:

  ```stata
  - local prevfoldr `"`r(subfoldr)'"'
  = local prevfoldr `""'
  ```

      datalib, subfoldr(XBB_2019_XHS_v01_M)   -> DATA / DOC / PROGRAMS
      datalib, subfoldr(DATA)                 -> lists the two .dta
      datalib, country(XBB) ... clear data    -> loads one
      datalib, subfoldr(DOC)                  -> "no longer known"

  The folder is now published alongside the root, which is the remedy this
  codebase already uses for the same reason: the SMCL links carry no
  `library()`, so the resolved root is published to `${datalib}` rather than
  scoped to one call. The folder needs publishing by the same argument.

  It is a **fallback, not a replacement** — `r(subfoldr)` still wins when it is
  there, so an immediate sibling click behaves exactly as before and the memo
  can never override a fresher answer. The root is remembered with it, so a
  memo taken in one library is refused rather than used to build a path in
  another.

### Testing

- `qa/test_config_seam.do` gains **L6** and **L7**. L6 asserts twice: first that
  an intervening `rclass` command really does wipe `r(subfoldr)` — without which
  the case would pass on a chain that was never broken — then that the click
  resolves anyway. L7 pins the refusal across libraries. 51 checks → 54.

## v1.8.3 — 2026-08-09

### Fixed

- **A drive Windows reports as *Reconnecting* is now dropped, not waited on.**

  `__dtlb_volstate` knew two states, connected and disconnected. Windows has a
  third: while a share is coming back it reports `Reconnecting Z:`. That word
  was unrecognised, so the command answered `"unknown"` — and `"unknown"` is
  the fail-safe answer that means *proceed as before*. A drive in that state
  still blocks on touch, so `direxists` went on paying the operating system's
  full timeout, which is the six minutes this guard exists to avoid.

  Waiting is the wrong trade even though the reconnect might succeed. A retry
  costs one command; an un-waited six minutes cannot be recovered. So the root
  is dropped and marked dead for the session, and reconsidered only on an
  explicit second attempt — `datalib_config, retryvolumes`.

  The state is now reported rather than flattened: `_dl_islib` returns
  `r(volstate)` and names it in the note, so "reconnecting" and "disconnected"
  stay distinguishable to whoever reads the message.

- **A healthy drive could be recorded offline for good.** The persisted memo
  was a one-way door. Guard (0) reloaded the record, guard (1b) asked the
  operating system and was told the drive was connected, and guard (2) skipped
  it anyway — the cheap authoritative answer obtained and then ignored.

  A volume the OS reports **connected** now clears its own record, in the
  session and in the file. The file is rewritten rather than truncated: other
  volumes on that list may still be dead and their record is still worth
  having. Only `connected` clears it; `unknown` must not, because that is the
  answer for a shell we could not run or a status word we did not recognise,
  and it is no evidence at all.

- **A missing directory was mistaken for an unreachable drive.** `direxists`
  returns 0 for two different facts — *this drive did not answer* and *this
  drive answered, and there is no such directory* — and the failure path
  condemned the whole volume either way, permanently.

  One lookup of a path that happened not to be there was therefore enough to
  hide every library on that drive, in that session and in all later ones. So:
  when the OS says the drive is connected, a missing directory is an ordinary
  missing directory. Nothing timed out, and nothing is remembered.

  Observed together on the author's machine: `S:` was recorded during a VPN
  outage, and every later session answered `No datalib library at: S:/datalib`
  for a share that was mounted, healthy, and named `datalib`. With the fix the
  same call resolves and lists 104 countries, and the stale record clears
  itself.

- **`_dtlb_mkdir` guarded a tree it was not writing to.** `path()` is a
  required option and every `mkdir` writes under it, but the read-only guard
  and the survey checks read `${datalib}` instead — a different tree whenever a
  caller passes anything else.

  Production never saw it: both callers pass `path(${datalib})`, so the two
  strings coincide. The QA suite did. It passes a scratch directory, and on a
  machine whose configured root is an offline share `_dl_isdemo` then walked up
  to **eight** levels of `confirm file` on that unrelated root, paying the
  operating system's timeout each time. `qa/test_checkers.do` stalled at C7 and
  never finished. The guards and checks now read `path()`, like the `mkdir`s
  they are guarding.

- **A guard in `_dtlb_mkdir` that could not run.** A hand-written emptiness
  check tested `${datalib}` while every `mkdir` in the command writes under
  `path()`. Rewording it to name `path()` only made clearer that the branch is
  unreachable: `path()` is a *required* option, and `syntax` rejects both a
  missing one and an empty one before that line. Removed rather than reworded —
  a message nobody can see cannot mislead, but it cannot help either, and
  keeping it implies a check `syntax` is already making.
  (Copilot on PR #63; removed in PR #64.)

- **`r(skipped_unreachable)`** replaces `r(skipped_disconnected)` as the name of
  the skip flag, which stopped being accurate once it also covered
  `reconnecting`. The old name is still returned for any caller that reads it,
  and `r(volstate)` says which state it actually was. (Copilot, PR #62.)

### Testing

- `qa/test_config_seam.do` gains **V1–V6**, the first coverage this guard has
  had. Every case pre-sets the volume state, so no case waits on a network —
  a test that probed a real mapped drive would be the exact wait being removed.
  V4 pins the invalidation, V5 that the file forgets one volume and not the
  others, and V6 the fail-safe: an unclassifiable state must neither skip nor
  clear, because a wrong answer there hides a reachable library, which is worse
  than a slow one. 45 checks → 51.

  The suite also redirects the persisted memo at a tempfile. Proving V2 red
  lets the case fall through to the probe, and without the redirect that writes
  a drive letter into the operator's own `~/.datalib/offline_volumes.txt` — a
  test that can make their library invisible tomorrow.

## v1.8.1 — 2026-08-08

### Fixed

- **Navigation printed folder names that do not exist on disk.** Stata's `: dir`
  lowercases directory names on Windows, and the compensating `upper()` over-shot:
  the canonical form is uppercase throughout *except* the `v` of `vNN`, so
  `ZZA_2022_XHS_v01_M` was displayed and linked as `ZZA_2022_XHS_V01_M`. Both the
  printed name (offered for copying) and the clickable link therefore failed on any
  case-sensitive filesystem. Windows hid it.

## v1.8.0 — 2026-08-08

The catalogue can be browsed as a clickable menu: list, grid or matrix.

### Added

- **`_dtlb_show`** renders a catalog frame in the Results window as a **list**,
  a **grid** or a **matrix**. These are not three programs. They are one pivot
  with zero, one or two dimensions bound to axes: a list never aggregates, a
  grid aggregates to *exists*, a matrix must aggregate because a cell can
  cover many records.

  **Only the matrix shows absence.** A list of what exists has no row for the
  survey nobody deposited; a cross-tab allocates a cell to every combination
  of its axes, so a gap is rendered. The question usually put to a catalogue
  is not "what do we have" but "do we have 2019 for this country", and that is
  answered by an empty cell.

- **`datalib_browse`** uses it for navigation, in three depths reached by
  clicking rather than retyping:

      datalib_browse                          countries by library
      datalib_browse, country(XAA)            surveys by year
      datalib_browse, country(XAA) survey(XHS)   DATA / CODE / DOC per vintage

  The third depth exists because a vintage on disk is three things. Someone
  opening a survey they did not build needs the harmonization script and the
  README at least as often as the dataset.

  `search()` reports how many rows it hid — a filtered view that looks like a
  full one is worse than no filter. Drilling is not counted as hiding: rows
  dropped by asking for XAA were not hidden from anyone.

- **`library` column on the catalog frame**, added to both the filesystem and
  the REST paths so the schema cannot depend on which built it.

### Notes

- **Not `tabdisp`.** Measured on Stata 17: it does not interpret SMCL in cells
  (a 14-character link that fits whole renders as literal markup, while the
  same string through `display` renders as a working link) and truncates
  string cells at 20 characters. Either alone rules it out for a clickable
  menu — which is why datalibweb's `dlw_display` is hand-rolled too.

- **Width arithmetic uses the label, not the markup.** Also measured: SMCL
  directives cost no display columns. A matrix wider than `c(linesize)`
  reports the columns it could not draw rather than truncating in silence.

- An adaptation is not reachable with `vm()` alone — that opens the master
  underneath it. Depth-3 links carry `va()` and `collection()`, so an
  adaptation row opens the adaptation.

## v1.7.0 — 2026-08-08

One case, everywhere — and a fixture check that can actually fail.

### Fixed

- **Two folder-case conventions were coexisting undetected.**
  `datalib_makelib` created UPPER-case vintage directories
  (`XAA_2015_XHS_v01_M`) while `_dtlb_idno` reported lower-case ones
  (`xaa_2015_xhs_v01_m`) as `r(folder)`, and the committed demo fixture was
  lower-case because Windows preserves the case a path was first created
  with. Every suite passed, on both spellings, because the Stata gate runs
  only on Windows — where the filesystem is case-insensitive and the defect
  is literally unobservable.

  The on-disk form is now the canonical upper form throughout, identical to
  the NADA IDNo, so `r(folder) == r(idno)`. The case-translation seam
  (red-team item R-E) is retired: it described a translation that only one
  half of the package performed. `_dtlb_idno`'s parse mode still accepts
  either case, so archives laid out under the old convention keep resolving.

  Consequence for callers: `r(folder)` changes value. It is a single-
  underscore helper, but anything that hard-coded the lower-case form should
  be re-checked.

- **`qa/fixtures/library/MANIFEST.txt` did not exist.** Four files plus
  `.gitignore` referenced it, and `qa/test_det.do`'s header called it "an
  executable spec ... which DET-01 asserts the builder still produces".
  DET-01 asserts vintage counts against a freshly built factorial tree and
  never reads the committed one. A drift check that nothing performs reads
  as coverage in a diff, which is worse than no check.

  The manifest now exists and pins all 66 fixture paths, case included.

- **`qa/test_det.do`'s header contradicted itself**, calling the fixture
  "generated, never committed" eleven lines above DET-08, which tests "the
  COMMITTED example library". Rewritten to name the two distinct fixtures.

### Added

- **`python/tests/test_fixture_manifest.py`** — the drift check the old
  comment claimed. It compares the manifest against `git ls-files` rather
  than the filesystem, so it is case-exact on any platform, and it runs in
  pytest on Linux where a case regression is visible. Also asserts the three
  naming rules directly: canonical upper directories, dataset named after its
  vintage, module token lower-case. Verified to fail on a reintroduced
  lower-case path and pass when restored.

## v1.6.0 — 2026-08-08

A dead network drive no longer freezes Stata, and you can see which
configuration is in force.

### Fixed

- **An unreachable root no longer hangs the session.** `direxists()` on a
  disconnected share blocks on the OS, and root resolution walks several
  candidates — so one dead drive was not one pause but one *per candidate*,
  which is why Stata appeared frozen rather than slow. Observed with
  `${datalib}` set to `Z:/datalib` and the VPN down; a bare `ls` on the same
  share hung identically, so this is the operating system, not Stata.

  Stata cannot bound a filesystem call, so the first probe of a dead share
  still costs one OS timeout. What is fixed is everything after it:

  - **Per-volume memoisation.** A volume that fails once is skipped for the
    rest of the session, with a note saying so.
  - **`global datalib_offline 1`** skips any root not on the system drive
    *without touching it* — measured at 0.004s against a share that otherwise
    never returns.

### Added

- **`datalib_config, list`** reports every configuration source, which one is
  in force, and whether its root is reachable — using the memo rather than
  probing, so the command that explains a hang cannot itself hang. It also
  names the **package** answering to `datalib`: two installs can both provide
  the command and whichever is first on the adopath wins silently, which makes
  "which datalib am I running" as important as "which root".

## v1.5.0 — 2026-08-08

Modules describe their own structure, and `datalib` plans the join from that
description instead of from a hardcoded table.

### Added

- **`module_schema:` in `datalib.yaml`.** Each module declares its `level`,
  `keys`, `parent` and `parentkeys`. This is the AUTHORITY, and it is
  language-neutral, so the R and Python clients read the same declaration and
  the golden conformance cases stay comparable. The same fields are mirrored
  into `_dta` characteristics, which is what lets a `.dta` carried out of its
  folder still know how to be linked.
- **`_dtlb_modspec`** resolves a module's declaration through
  `yaml → char → legacy` and reports which stage answered, in `r(source)`. A
  resolver that will not say how it decided cannot be audited.
- **`_dtlb_mergeplan`** validates, orders and executes a multi-module join.
  Keys must exist as variables and must actually identify rows, checked
  against the data in hand — a declaration is a claim, not a fact.
- **`datalib_whence`** reports the provenance a dataset carries about itself.
  It also states, every time, what that provenance does *not* assert: chars
  record origin and survive `collapse`, so `datasignature` is the question to
  ask about values.
- **Hierarchical demo libraries.** `datalib_makelib, families(demo)` now builds
  a household survey (`household` + `roster`) and a four-level school
  assessment (`school` + `classroom` + `teacher` + `student`), from fictional
  countries in ISO 3166-1's user-assigned ranges.
- `r(mergeplan)`, `r(mergespec_source)`, `r(modules)`, `r(n_modules)`,
  `r(unmatched)`.

### Changed — behaviour

- **`module()` now defaults to every module of the vintage, joined.** It
  previously defaulted to a per-collection list that is empty for any master
  without a recognised collection, so a plain master load returned an **empty
  dataset with `rc 0` and no message**. That defect is why every example in the
  article named its module explicitly.
- **Unmatched rows are reported by name** — "42 row(s) in `roster` have no
  match in `household`" — rather than as a bare `_merge` tabulation. `strict`
  promotes it to an error.
- **Generated libraries deliver CSV first.** `Data/Original` holds the CSV
  delivery, `Programs/` holds a harmonization script **named after the file it
  generates**, and `Data/Stata` is that script's output. Adaptations carry no
  invented delivery: their input is the master, recorded in a `.provenance`
  file naming it.
- **Canonical case is uppercase except the survey module token**:
  `XAA_2015_XHS_v01_M_household.dta`.

### Fixed

- **A cross-platform break that Windows was hiding.** `_dtlb_load` built the
  path it loads with uppercase `_M`/`_A` literals while `_dtlb_catalog` skipped
  any survey folder that was not lowercase. The two only ever coexisted because
  Stata's `: dir` lowercases directory names on Windows and preserves them
  elsewhere — so on Linux or macOS one of them fails. Folder matching is now
  case-insensitive, which fixes the disagreement without making existing
  lowercase archives invisible.
- **Sibling levels are refused rather than multiplied.** `module(teacher
  student)` is many-to-many at `classroom`; joining it returns one row per pair,
  which looks exactly like data. It now errors, naming both modules and their
  common parent.

## v1.4.0 — 2026-08-06

Two strands, released together: `va()` becomes `vm()`'s equal — with the fixture
bug that was hiding behind it — and QA gains one runner, an append-only record,
and three rules that came from failures. They arrived as separate pull requests
(#36 and #35) and are kept as separate strands below.

### Vintage resolution

#### Added

- **`va()` resolves like `vm()`.** The adaptation vintage now defaults to the
  latest, accepts all four spellings (`1`, `01`, `v01`, `V01`), announces a
  choice made on the caller's behalf, and errors rather than building a path
  with an empty vintage slot. The two options sit on the same command: `vm(2)`
  resolved while `va(2)` did not, and a caller had no way to see why.
- **`r(adaptationvintage)` and `r(avintage_source)`**, symmetric with the master
  pair, so a script can branch on how the adaptation vintage was arrived at.
- **A named error for the working-vintage/adaptation interaction.** Adaptations
  are built off *published* masters, so a survey with a `vWRK` that is asked for
  an adaptation without an explicit `vm()` is requesting a folder that cannot
  exist. It now says that and lists the published masters, instead of failing
  with a bare "file not found".

#### Fixed

- **`datalib_makelib` filled every adaptation vintage with the wrong filenames.**
  `_dl_mklib_vintage` parameterised the adaptation *directory* but hardcoded
  `v01` in the *file stem*, so a `v02` adaptation folder held files named
  `..._v01_a_...`. The directory appeared in `r(adaptationvintages)` while
  nothing in it could be loaded — and the checker asserting that list passed.
  This is the residue of the `_v01_a_` hardcoding that v1.3.0 only half fixed:
  the folder name was parameterised, the file name was not.

#### Tests

- **DET-09a..h**, eight checks. They discriminate on *data*, not row counts:
  both adaptation vintages carry 120 household records, so N cannot tell them
  apart, but the vintages are seeded differently — `v01` sums `hh_size` to 556
  and `v02` to 541. A resolver returning the wrong vintage fails rather than
  passes quietly.
- **DET-09g** pins the fixture defect above: every adaptation file stem must
  match its folder. 24 directories checked.

### QA framework

#### Added

- **`qa/run_tests.do`** — the single entry point, with the house modes
  (`full` / `<SUITE>` / `LIST`) used by `yaml-dev`, `wbopendata-dev` and
  `unicefData-dev`. It **orchestrates the eight existing suites rather than
  inlining them**: datalib already holds ~190 checks written over a year, and
  rewriting working tests into a monolith to gain a file layout is the opposite
  of Gould's (2001) argument that tests are never thrown away.
- **`qa/test_history.txt`** — appended by the runner on every full run, with
  date, duration, branch, version, Stata flavour, per-suite results and verdict.
  Red and incomplete runs are recorded like any other.
- **`qa/_scanlog.do`** — the log reader, in Mata. A Stata log echoes the suite's
  own source, so a line containing the two characters `"'` closes the quote
  early and kills a macro-expanded parser with `too few quotes` (r 132). Mata
  reads the file as data, so no content can be mistaken for syntax.
- **`qa/TESTING_GUIDE.md`** — what each suite asks, the prerequisites, and why
  each rule below exists.

#### Changed

- **`qa/stata-gate.txt` retired.** It was maintained by hand, and on 2026-08-06
  it recorded `test_checkers 11/11` for a run that never finished. Both
  workflows and `scripts/verify.ps1` now read the **last record** of the
  generated history, and additionally reject a run that is not `GATE GREEN`,
  that left `INSTALL` un-run, or that left any suite `incomplete`.
- **Every suite logs to `qa/logs/<suite>.log`.** They were split across three
  conventions, two of them CWD-relative, which is how a stale log from the
  previous day came to be reported as that day's result.
- **`INSTALL` is no longer invisible to the gate.** It launches its own Stata
  and cannot be `do`-ne, so the runner reads back its log and reports it as
  `external` — or `not-run`, which now blocks a release.

#### Fixed

- **A QA run no longer inherits the operator's library.** The machine profile
  publishes `${datalib}` through `getuserconfig`; when that is a network share,
  `_dtlb_mkdir` probes it and blocks indefinitely. This is what made
  `test_checkers` look like a hang in code it never reached. The runner clears
  `${datalib}` for the run and restores it afterwards.
- **The fixture build now verifies its own result.** `shell` returns 0 whether
  or not the command it launched succeeded, so the first version reported
  success while creating nothing — `bash` is not on the PATH `shell` inherits on
  this machine, though `git` is. CATALOG is reported `SKIPPED`, with the command
  to run, rather than silently passed over.

#### Known gaps

- `run_tests.do` cannot build the CATALOG fixtures where `bash` is unavailable
  to `shell`; it says so instead of failing quietly.
- The suites still keep their own `PASS:`/`FAIL:` conventions rather than a
  shared helper; the runner adapts to them. Unifying that is worth doing only if
  a suite is being rewritten anyway.

## v1.3.0 — 2026-08-06

Vintage resolution: a default, a working vintage, and a menu.

### Added

- **The working vintage, `vWRK`.** A folder named `<id>_vWRK_M` is the delivery
  **before a public release** — a real stage of the archive's lifecycle, not a
  scratch directory. Its precedence is deliberately asymmetric: it **wins the
  default** (asking for no particular vintage while a working copy exists almost
  always means you want it), but it **never overrides an explicit `vm()`**,
  because a pinned vintage is a reproducibility claim and silently substituting
  pre-release data would break the one promise the archive exists to keep. Pass
  the new **`wrk`** option to override deliberately. Loading it prints a louder
  notice than the numbered default, and `wrk` with no working vintage present is
  an error rather than a silent fall back.
- **`r(mastervintages)`, `r(adaptationvintages)`, `r(vintage)`,
  `r(vintage_source)`.** When a vintage is chosen *for* the caller, naming only
  the pick is half the story — you cannot tell whether it was the only option or
  one of five. The full menu is now returned, published deliveries and the
  working vintage together, and printed when there was a genuine choice.
- **One spelling rule for every vintage token**: `1`, `01`, `v01`, `V01` all mean
  `v01`; `wrk`, `WRK`, `vwrk`, `vWRK` all mean the working vintage. `_dtlb_idno`
  already accepted the numeric forms, so the two commands in the same package
  had disagreed about what a vintage looks like.
- **`qa/test_det.do` (DET, 29 checks)** and **`families(qa)`**, a complete
  factorial fixture — 3 countries x 2 years x 2 surveys, 2 master and 2
  adaptation vintages each, 48 vintages. `families(demo)` cannot support these
  tests: with one vintage present "latest" is right by default and a checker
  that returns the only item present passes whether or not it works.
- **`qa/test_help_examples.do` (DOC)** and **`qa/test_integration.do` (INT)**,
  adopting the QA families the sibling repositories already run.

### Fixed

- **`vm()` had no default at all.** Omitting it built a path with an empty
  vintage slot (`<ccc>_<yyyy>_<ssss>__M`) and could only fail with a bare "file
  not found" naming a directory that never existed. It now resolves to the
  latest vintage and says so.
- **`vm(01)` did not work either**: it built `..._01_M` against a folder named
  `..._v01_m`. `vm(v01)` was rejected outright with rc 100.
- **Every master load of a `household`- or `children`-named module failed with
  rc 100 after the data had already loaded.** `sort` ran against a key that is
  only defined for `HLT` and `DTZ` collections, so a master load reached it
  empty. The sibling blocks carried the equivalent guard; these two never did.
  Invisible until now because the missing `vm()` default failed first.
- **`_dl_mklib_survey` hardcoded `_v01_a_`**, so it could only ever build one
  adaptation vintage and `r(Anumvintages)` / `r(Alatestvintage)` were untestable
  by construction. New `adaptvintages()`, defaulting to `v01`.
- 24 help-file examples invoked the six **deprecated** command names scheduled
  for removal in v2.0 — half the clickable examples in the package taught
  commands we intend to delete.

### Known gaps

- `r(data<i>)` is not set on the `module()` path: the return sits in the
  `filename()` branch only, so the command's most obvious result is missing from
  its most common invocation.
- `va()` has none of the above — no default, no normalisation, no `wrk`
  handling.
- `_dtlb_put` advertises a `ddi` option its `syntax` does not have, and DDI /
  codebook generation exists only in the Python leg although `taxonomy.md`
  documents it as part of a deposit.

## v1.2.0 — 2026-08-06

`library()`: naming an archive on the command that reads it.

### Added

- **`datalib, library(`***path***`)`** names the archive for a call. It resolves
  through `datalib_root` in `find` mode, so a path that is not a library is
  refused up front with an actionable message rather than failing later as a bare
  *directory not found*, and it outranks `${datalib}`, `DATALIB_ROOT` and the
  configuration files.

  **Ported verbatim from `unicef-drp/datalib-unicef-dev` @ v0.9.33 (a66b6b6)**
  `stata/src/d/datalib.ado:123-157`, where the option already existed and worked.
  Verbatim because this package's naming rule is verbatim public names: a script
  written against either repository resolves its library the same way, and the two
  stay diffable. Upstream's neighbouring `explorer`/`update` options are *not*
  carried — they were out of scope for the v1.1.0 backport and nothing here needs
  them.

  Three properties came with the port that are easy to lose and silent when lost,
  so each is now pinned by a QA case (`qa/test_config_seam.do`, L1–L5):

  - The resolved root is **published to `${datalib}`**, deliberately. The clickable
    navigation links `_foldernav` writes carry no `library()` option, so the root
    has to persist or the next click would resolve somewhere else.
  - `datalib_root` is `rclass`, so resolving mid-command would wipe the click state
    the navigation carries in `r(subfoldr)`. The resolution is wrapped in
    `_return hold` / `_return restore`.
  - A validated library is **memoised** for the session, which keeps a slow network
    share off the critical path of every call; and a navigation click
    (`path()` + `subfoldr()`) does not re-resolve at all.

- **`datalib` now resolves the root itself** when nothing is configured. Calling it
  before setting `${datalib}` is no longer an error. This is what stops
  `datalib_root` being an orphan: before this release no `.ado` other than its own
  file ever called it, so its stage precedence, `find` validation and `require()`
  guard applied only if the operator invoked it by hand first.

### Changed

- `datalib.sthlp` documents `library()`, and states plainly what `path()` is: the
  **navigation-click base** that a generated link carries, not a way to override the
  archive root. The two coincide only on the first click from the top of a tree,
  which is why upstream added a second option rather than reusing `path()`.

## v1.1.0 — 2026-08-05

The configuration seam, a repository that carries no microdata, and the first CI.

### Added

- **A library-root resolver, in all three languages.** `datalib_root` /
  `resolve_root()` / `datalib_root()` resolve the root in a fixed order —
  argument, `${datalib}`, `DATALIB_ROOT`, then the `datalib:` key of
  `user_config.yml` and of `datalib_config.yml` — **without touching the disk**.
  The first non-empty candidate wins and is returned as given, so an archive
  that is momentarily unreachable fails at the file operation rather than
  resolving to a different library. `getuserconfig` / `datalib_config` read the
  two-file configuration; a configuration file is optional throughout.
  Backported from `unicef-drp/datalib-unicef-dev` @ v0.9.33 and generalized:
  no `Z:/` default and no directory probe of it, which is what made every Stata
  start-up touch a network share.
- **`getuserconfig, create` and `getuserconfig, edit`** (Stata only, ado v1.2.0)
  write the configuration file and open it. Both are additive: `create` writes
  `user_config.yml` when absent and appends the caller's block when that is what
  is missing, but never rewrites a block that already exists — so a second run
  cannot move a root that pipelines depend on, and it is safe in a start-up
  script. Without `root()` the `datalib:` key is written commented out rather
  than filled with a placeholder, because a path nobody chose would resolve
  happily and fail much later, at a `use`, as a missing file rather than as
  missing configuration. `edit` opens an existing file and never creates one;
  under `stata -b` it prints the path instead of opening a window. Neither
  touches `profile.do`. This is a reduced form of upstream's `init` / `profile` /
  `replace` / `edit` set: the destructive and machine-wide parts are left out.
- **Discovery, for the case where nothing is configured**: an eligible library
  near the working directory or in the operator's home, then a demo they have
  built. It is refused in batch runs, never fills `${datalib}`, and announces
  itself — a root nobody named must not arrive silently.
- **`datalib_makelib`** builds a complete synthetic library: the IHSN grammar,
  master and adaptation vintages, labelled datasets, `datalib.yaml` per vintage.
  `families()` reproduces the shapes this repository documents (`pnad`, `pnadc`,
  `saeb`, `mics`, `dhs`, and `demo`, which recreates the old example library
  exactly).
- **A version manifest.** `VERSION` is the single source of truth; seven other
  surfaces are checked against it by `python/tests/test_version.py`, including
  the new `CITATION.cff`.
- **The repository's first test CI** (`.github/workflows/tests.yml`): Python on
  Ubuntu and Windows × 3.10 and 3.12, R on both, plus the manifest guards and a
  job asserting the Stata gate record matches `VERSION`.
- **A per-file version-bump gate** (`.github/workflows/versioning-check.yml` +
  `scripts/check_versions.py`), adopted from `jpazvd/yaml-dev` and
  `jpazvd/wbopendata-dev` so the three repositories enforce one rule: a file you
  changed must carry a higher version than the base branch's copy. It is
  complementary to the manifest guards, which say nothing about whether an
  edited helper bumped its own stamp. Four adaptations were needed for this
  package's stamp and manifest formats; they are marked in the script.
- **A release gate.** `sync-to-public.yml` runs the manifest guards, checks that
  the tag is the version being shipped, and requires a green four-suite Stata
  record before publishing. `tests.yml` does not run on tags, so a tag push
  previously reached the public mirror with nothing having run on that ref.
- **`scripts/verify.ps1`**, the pre-release gate, and `qa/stata-gate.txt`, the
  record of the manual Stata runs that CI cannot perform.
- New Stata suites: `qa/test_checkers.do` (11) and `qa/test_config_seam.do` (40).
- **`CITATION.cff`**, so the public mirror renders a "Cite this repository"
  button and the citation version cannot drift from `VERSION`.

### Changed

- **This repository no longer contains microdata.** `examples/demo_library` is
  deleted — it is generated by `datalib_makelib, families(demo)`, which
  reproduces its inventory exactly — and the `.dta.zip` payloads under
  `01_data/011_stata` are untracked, living in a private Git LFS mirror that
  `scripts/pull-data.sh` fetches. A committed library could not have reached
  installed users anyway: `net install` places files in the PLUS tree by
  basename without preserving directories.
- **The package is named for what it is, not for one of its users.** `net install`
  announced "Access the UNICEF Microdata Library"; the Stata TOC, `datalib.pkg`,
  `R/DESCRIPTION` and `python/pyproject.toml` carried the same framing, and the
  language packages listed an institution as their author. The tool is in
  production at **both the World Bank and UNICEF** and is published for anyone
  else standing up an archive, so the metadata now says so and the packages are
  authored by people.
- **`python/datalib/metadata.py`'s DDI `producer` default is `"datalib"`**, was
  `"UNICEF datalib"`. Not cosmetic: that value is written into the metadata of
  every deposit made without an explicit `producer`, so the old default made
  each deposit assert an institution the depositor may have nothing to do with.
- **Minh Cong Nguyen (World Bank) added as co-author** across the package
  metadata, help files and citation record.
- `_foldernav` moved out of `_dtlb_load.ado` into its own file and is now in the
  package manifest. It had never shipped, so a clean install could not resolve
  the three calls `datalib` makes to it.
- Help files: `datalib.sthlp` now documents how the root is set, which it never
  did; 53 dead `{helpb}` links to pre-v1.0 names were repaired across 11 files;
  the read-only guard is documented on both write paths.

### Fixed

- `_dtlb_mkdir` built one of six sibling subfolders with the vintage marked `_A_`
  where `_M_` was meant, so `Data/Other` landed under a directory no resolver
  looks in.
- `_dtlb_svycheck`, `_dtlb_vcheck` and `_dtlb_adaptcheck` now normalise folder
  case before matching, and an adaptation name containing underscores yields its
  first token rather than the whole tail.
- `_foldernav`'s DATA, DOC and PROGRAMS sections no longer fall through into the
  generic navigation block, which emitted broken links for any subdirectory of
  `Doc/` or `Programs/`.
- `profile_datalib.do`: a dangling `else if`, and an unguarded `whereis github`
  that orphaned the following `else`.
- `qa/stata-gate.txt` was never tracked. Line 23 of `.gitignore` is a bare `*`
  and `qa/*.txt` was not allowlisted, so the record the release gate reads was a
  purely local artefact that no clone had.
## 2026-07-19

### Changed

- **Design-paper split into two self-contained folders** (executing the
  two-paper decision in `internal/paper_improvement_plan.md` §2.6 and
  `internal/paper2_multilang_plan.md`; combined `paper/` removed):
  - **`paper1_sj_stata/`** — the Stata Journal article. Trimmed to
    Stata-only per §2.6 Cuts A–D: `sec:platform` cut from 177 lines to a
    ~15-line companion-paper pointer (label kept — 14 inbound refs); the
    five forward-looking `[Planned]`/`[Background]` subsections
    (`sec:apifront`, `sec:wbrest`, `sec:nada`, `sec:dtlbrest`, `sec:audit`,
    327 lines) deleted and folded into the Roadmap; the six surviving
    inbound refs retargeted (two unrepointable clauses removed); software
    contribution 3 dropped (three→two, `\setcounter` fixed); abstract and
    keywords led Stata-first. 2,130 → 1,618 lines. No dangling refs — asserted
    by static validation when this was written, and since **confirmed by a real
    build**: TeX Live 2024, 32 pages, zero undefined references or citations.
    (The "no LaTeX toolchain here" note was wrong; TeX Live 2024 is installed.)
  - **`paper2_multilang/`** — the multi-language contract paper, as a
    **scaffold** (`datalib-contract.tex`) plus an **annotated outline**
    (`OUTLINE.md`): section-by-section arguments with an evidence ledger
    pinned to datalib-unicef v0.8.0, pre-drafted taxonomy/divergences
    tables, three recommended section additions (related work, worked
    example, limitations), the open-questions ledger, and a
    dependency-sorted writing order. The scaffold
    (`datalib-contract.tex`): framing, section skeleton, and
    the evidence inventory from the plan, with visible `\TODO{}` markers
    and `% TODO(datalib-unicef)` source comments wherever real material
    must be pulled from the deployment repo. Cites paper 1
    (`azevedo2026datalib`) for the convention; author block and host repo
    are deliberate placeholders (plan open questions 1–2 unresolved).
  - `.gitignore` whitelists both folders (the repo policy ignores
    `*.tex`/`.bib`/`.sty`/`.cls`/`.bst` outside a whitelisted paper dir);
    active `paper/…` references repointed at `paper1_sj_stata/…`
    (commit-pinned historical references left intact).

## 2026-07-18

### Added

- **`internal/datalib_multiprovider_plan.md`** — the MP plan: successor to
  the (now implemented) NADA-API plan, generalizing the `api://` read story
  into a provider-adapter architecture. Registry schema v2 (`adapter:`,
  `kind:`, `auth_env:`, `terms:`), a fixed adapter verb contract, and eight
  phases: MP-0 seam refactor, MP-1 Brazil dispatch unification (absorbs
  pipeline plan v1.1 — the Brazilian cases stay first-class in datalib-dev),
  MP-2 IPUMS extract lifecycle (IPUMS-International + IPUMS DHS), MP-3 DHS
  Program (ICF) discovery with honest gated-access hand-off, MP-4 NTLM /
  Windows-authenticated leg, MP-5 remote `api://` loads, MP-6 fixture and
  conformance expansion, MP-7 R/Python parity by contract (taxonomy.md
  extension + shared goldens). Stata-first throughout; ~28.5 person-days.
- **`internal/paper_improvement_plan.md`** — the design paper's improvement
  plan consolidated as a document (previously distributed across PR #12,
  `p0d_tracking.md`, and the paper's roadmap), with per-item status; the
  paper gained the §7.4 client-comparison table (`tab:nadaclients`) that
  closes PR #12's outstanding P2 item.
- **`examples/demo_library/`** — a committed five-survey demo archive
  (SYNTHETIC data + doc + code): BRA 2015 PNAD (v01/v02 masters + DTZ81
  adaptation), BRA 2021 SAEB, ZWE 2019 MICS (+ HLT adaptation), KEN 2014
  DHS, IND 2022 PLFS. 8 vintage folders, 13 labelled `.dta` files (~700 KB)
  with `data/original` CSV stand-ins, doc stubs, conversion programs, and
  `datalib.yaml` metadata incl. SHA-256 checksums; deterministic generator
  `build_demo.py` (a `SPEC` edit adds a survey). Wired into
  `qa/run_smoke.do` as checks S33–S36 (scan counts + YAML extraction);
  `.gitignore` whitelists the tree (plain `.dta` is not LFS-routed — only
  `*.dta.zip` is).

**NADA-API improvement plan v1 implemented** (NA-1 … NA-8 of
`internal/datalib_nada_improvement_plan.md`) — the read story of the `api://`
backend the design paper's §8.7 commits to, all against the plan's locked
decisions D-1 … D-5.

### Added

- **Multi-catalog registry (NA-1)** — `stata/src/registry/catalogs.yaml` (bundled
  fallback, `wb` + `ihsn`) and the canonical `docs/catalogs.yaml` (to be
  served via GitHub Pages at `https://jpazvd.github.io/datalib-dev/catalogs.yaml`;
  enable in repo Settings → Pages → `main`/`docs`). New
  `_dtlb_catalogregistry` resolves user override → 24h cache → canonical
  fetch → bundled fallback, reports `r(source)`, validates `auth_type`
  fail-closed, and gates user-override auth entries behind one-time
  `acceptauth` consent logged to `~/.datalib/audit.log` (R-A, R-B).
- **Transport + auth split (NA-2, NA-7)** — `__dtlb_api_read` (GET over
  `file://` fixtures or `http(s)://`; auth-header dispatch happens in this
  one funnel: `x-api-key` → `X-API-KEY`, `bearer` → `Authorization: Bearer`;
  Stata ≥16 guard on the network path with a clear message; default UA
  `datalib/0.9 (Stata <v>)`, `user_agent(browser)` for WAF-blocked hosts —
  header-bearing calls shell out to curl, since pure-Stata `copy` cannot set
  request headers); `__dtlb_credential` (`DATALIB_TOKEN` env var →
  `${datalib_token}` global → clear 198); `__dtlb_userhome` (literal-string
  `c(os)` dispatch, `os()` test override — R-L).
- **Extensions probe (NA-3)** — `__dtlb_extensions_probe` (`GET <host>/info`;
  404 = "no extensions", never an error; session-cached). Named per the R-K
  mitigation: it is feature detection for datalib's own REST extras, not
  "capability negotiation" with upstream NADA.
- **IDNo funnel (NA-4)** — `_dtlb_idno`: bidirectional folder ↔ IDNo
  translation (build + parse, case-insensitive in, canonical out, vintage
  forms `1/01/v01/V01`), the single point of case translation (R-E).
- **REST catalog read (NA-5, NA-6)** — `_dtlb_catalog, list catalog(<short>)`
  populates the catalog frame from a NADA search with **capped pagination**
  (`ps=100`, one page by default, `r(more_pages_available)`, `all` +
  `max_rows(5000)` with progress every 5 pages — the explicit IMP-4
  pushback); rows parse through `_dtlb_idno` (non-conforming idnos kept with
  structural columns blank); new `files` subcommand wraps
  `data_files/{idno}` returning frame `dtlb_files` **and** `r()` shortcuts
  for the first ≤5 files plus `n_files`/`total_bytes`/`has_stata` (D-4).
  Minimal `__dtlb_json` extractor for the NADA response shapes. First help
  file for `_dtlb_catalog`.
- **Fixture-backed smoke suite (NA-8)** — committed NADA API goldens under
  `qa/fixtures/api/` (inventoried in `qa/fixtures/spec.yaml`) exercised by
  `qa/run_smoke.do`: 32 checks across all NA components via the `file://`
  transport (same code paths, no network). Runs as a manual pre-release gate
  alongside `qa/test_catalog.do` (hosted CI has no Stata license, so the
  plan's `test.yml` leg is deferred with the P0d CI item).

### Changed

- `datalib.pkg` ships the new commands, help files, and the bundled
  `catalogs.yaml`; `.gitignore` whitelists `qa/fixtures/api/**` and ignores
  the smoke-test scratch homes; `stata/src/registry/README.md` and `qa/README.md`
  document the registry seam and the two fixture sets.

### Deferred (per the plan)

- NA-9 release-time live diff, auto-pagination, and the variables/dictionary
  endpoint (v1.5); ETag caching and `__dtlb_*` promotions (v2). See the
  plan's §8 tables.

## 2026-07-04

Three workstreams: hardening the **INEP SAEB downloader** (and fetching SAEB 2023);
starting **Phase 6 — IHSN/DDI documentation & conformance**; and prototyping a
**cross-language `datalib` accessor** (Stata / Python / R) over a shared taxonomy spec.

### Added

- **Stata `_dtlb_put`** — generic deposit command (the write side of the trio): builds
  the IHSN skeleton, writes `<version>[_module].dta`, preserves `Data/Original`, guards
  MASTER immutability, and gates on `_dtlb_check`. (`afde357`)
- **Python package** — `pyproject.toml` (pip-installable) + pytest suite (6 tests, all
  passing). (`1393a2c`)
- **R package** — `DESCRIPTION`/`NAMESPACE` + testthat tests; sources moved under `R/R/`. (`3c96e6d`)
- **Cross-language parity contract** in `docs/taxonomy.md` — canonical option names and
  values shared identically across Stata / Python / R. (`4c822ad`)
- **`docs/taxonomy.md`** — the shared datalib/IHSN specification: folder taxonomy,
  MASTER/HARMONIZED separation, path resolution, and the `get`/`put`/`check` contract
  implemented identically in Stata, Python, and R. (`d8ff746`)
- **Python `datalib` package** (`python/datalib/`) — `get()`/`put()`/`check()` over the
  IHSN archive. `put()` builds the skeleton, writes `<version>[_module].dta`, generates
  DDI + Dublin Core + codebook, and enforces MASTER immutability + MASTER/HARMONIZED
  separation; root from `DATALIB_ROOT`; `.dta` via pyreadstat. Verified end-to-end. (`62e4320`)
- **R `datalib` prototype** (`R/datalib.R`) — `dl_get()`/`dl_put()`/`dl_check()` mirroring
  the Python reference; resolves identical paths and validates the same archive
  (verified cross-language). (`0ea5282`)

- **`_ihsncheck.ado`** (+ `_ihsncheck.sthlp`) — IHSN structural conformance
  validator. Scans a datalib root, checks every survey/version folder against the
  IHSN template built by `_mkdir`, and **enforces MASTER (`_M`) vs HARMONIZED
  (`_A_CLCT`) separation** (a `_A_` file inside a `_M` folder, or vice-versa, is a
  violation). Case-insensitive; returns `r(violations)/r(surveys)/r(master)/r(harmonized)`;
  `strict` exits 459 for pipeline gating. (`53ce8fd`)
- **`02_programs/src/py/generate_ddi.py`** — IHSN metadata generator. From a Stata
  `.dta` (read via `pyreadstat`) it emits **DDI-Codebook 2.5 XML**, **Dublin Core
  XML**, and a human-readable **`_codebook.md`**, parsing country/year/survey/version
  from the IHSN filename and tagging each file MASTER or HARMONIZED. (`8e353c6`)
- **`UPDATE_PLAN.md`** — full-repo review synthesis + 7-phase update plan; documents
  the `F:/data` (raw staging) vs `F:/datalib` (curated IHSN archive) split and the
  MASTER/HARMONIZED separation requirement. (`273e596`)
- **SAEB 2023** added to `download-inep-saeb-microdata.py` — `microdados_saeb_2023.zip`
  (student microdata, single file in 2023) + `..._2023_educacao_infantil.zip`. (`b2ab625`)
- **`02_programs/src/py/README.md`** — documents the microdata download scripts:
  usage, `F:/data` destination, incremental/retry behavior, SAEB edition coverage
  1995–2023, and the SAEB 2025 status (not yet released). (`7adcf59`)

### Changed

- **Namespaced internal Stata helpers with `_dtlb_`** — renamed `_ihsncheck` →
  `_dtlb_check` (avoids collisions with generic names); legacy engine helpers
  (`_dlw`/`_mkdir`/…) scheduled for the same treatment in the Phase-2 refactor. (`afde357`)
- **`.gitignore`** now whitelists package manifests (`pyproject.toml`, `DESCRIPTION`,
  `NAMESPACE`, `*.toml`). (`4c822ad`)
- **SAEB downloader hardened** (`download-inep-saeb-microdata.py`): retry flaky INEP
  downloads up to 5× with backoff + connect/read timeouts (the server resets large
  transfers, `ConnectionResetError 10054`), removing partial files before each retry
  and returning `None` on final failure so a corrupt archive is never unzipped; skip
  extraction when a target folder is already populated (fully incremental re-runs);
  256 KB read chunks. (`e0f1ced`)

### Fixed

- **SAEB download destination** moved `C:/data` → `F:/data/INEP_Microdata/saeb`
  (`download-inep-saeb-microdata.py`), matching where the data tree lives on this
  setup and off the nearly-full C: drive. (`5729d60`)

### Data (not tracked in git)

- Downloaded **SAEB 2023** microdata to `F:/data/INEP_Microdata/saeb`
  (`microdados_saeb_2023.zip`, 661 MB, + educação infantil), extracting the
  grade-5/grade-9 student CSVs. Existing editions 1995–2021 (~21.8 GB) left untouched.
