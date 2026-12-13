{smcl}
{* *! version 2.1.2  13Dec2026}{...}
{hline}
help for {hi:_dtlb_catalog}{right:datalib helpers}
{hline}

{title:Title}

{p2colset 5 22 24 2}{...}
{p2col:{cmd:_dtlb_catalog}}Frame-backed survey catalog — local filesystem or remote NADA catalog{p_end}
{p2colreset}{...}

{title:Syntax}

{p 8 16 2}
Add to Syntax, after the scan line:

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt load} [{opt path(dir)}]

and to Description:

{pstd}
{cmd:scan} also WRITES the catalogue it built, so one scan serves every later reader. Two copies: the authoritative one beside the library, in its own dot-directory {cmd:<root>/.datalib/} next to the marker -- {cmd:catalog.csv}, the inventory, and {cmd:scans.csv}, the provenance log, newest first -- and a per-user mirror under {cmd:~/.config/datalib_cache/}. Both are CSV so R and Python read them as readily as Stata. On a library whose {cmd:.datalib} is still the legacy marker FILE the shared copy cannot be written; the mirror still is, and the caller is told why. When either copy cannot be written -- a read-only drive, a folder without write access -- the scan says which file failed and with what error code, keeps the catalogue in memory in frame {cmd:dtlb_catalog_unsaved}, and shows the line that saves it elsewhere: {cmd:frame dtlb_catalog_unsaved: export delimited using "}{it:folder}{cmd:/catalog.csv", replace}. {cmd:datalib} and {cmd:datalib list}, which run the scan quietly, print the same note: the scan returns {cmd:r(save_note)}, {cmd:r(saved_lib)}, {cmd:r(saved_local)}, {cmd:r(lib_rc)}, {cmd:r(loc_rc)}, {cmd:r(libcsv)}, {cmd:r(loccsv)} and {cmd:r(unsaved)}, and the caller passes them to {cmd:_dtlb_catalog, savenote}. A rescan carries the earlier rows of {cmd:scans.csv} down by column name, so a log begun in an older layout keeps each value under its own column; a row that fits no known layout is dropped. The {cmd:datalib} column is read from the running {cmd:_dtlb_catalog.ado}'s own version stamp. Neither file holds an absolute path (since 2.1.2): each row carries {cmd:relpath}, its folder relative to the root, and {cmd:walk_id}, the scan that wrote it, and {cmd:load} rebuilds {cmd:path} from the root it is given. So a library reached as {cmd:L:} on one machine and by its network name on another serves both the same shared catalogue. The shared copy is trusted because of where it sits; the per-user mirror, whose name is derived from the root and can collide, is served only when the root in its own {cmd:scans.csv} is this root. A catalogue written by 2.1.1 or earlier, with absolute paths, is still read where every path lies under this root, and refused otherwise. Versions before 2.1.2 cannot read a 2.1.2 catalogue and rescan instead.

{pstd}
{cmd:load} serves that persisted catalogue into frame {cmd:dtlb_catalog} without walking the library. The mirror is used when its scan stamp matches the library's, or when the library carries no catalogue at all; otherwise the library copy is read. A loaded mirror is verified against the paths inside it before it is served. Returns {cmd:r(loaded)}, {cmd:r(age_days)}, {cmd:r(source)} ({cmd:library}, {cmd:local mirror}, {cmd:local mirror (library holds no catalogue)} or {cmd:local mirror (library not reachable)}) and {cmd:r(stamp)}.

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt list} [{opt country(CCC)} {opt year(YYYY)} {opt survey(SSSS)}]

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt list} {opt catalog(short)}
[{opt country(CCC)} {opt year(YYYY)} {opt survey(SSSS)} {opt sk(text)}
{opt all} {opt max_rows(#)} {opt ps(#)} {opt startpage(#)}
{opt registryhome(dir)} {opt nofet:ch}]

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt files} {opt catalog(short)}
{{opt idno(IDNO)} | {opt country(CCC)} {opt year(YYYY)} {opt survey(SSSS)}
[{opt version(vNN)} {opt adaptation(HHHH)} {opt aversion(vNN)}]}
[{opt registryhome(dir)} {opt nofet:ch}]

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt study} {opt catalog(short)}
[{opt saving(file)} {opt metaformat(ddi|json|rdf)} {opt replace}]
{{opt idno(IDNO)} | {opt country(CCC)} {opt year(YYYY)} {opt survey(SSSS)}
[{opt version(vNN)} {opt adaptation(HHHH)} {opt aversion(vNN)}]}
[{opt registryhome(dir)} {opt nofet:ch}]

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt resources} {opt catalog(short)}
{{opt idno(IDNO)} | {opt country(CCC)} {opt year(YYYY)} {opt survey(SSSS)}
[{opt version(vNN)} {opt adaptation(HHHH)} {opt aversion(vNN)}]}
[{opt registryhome(dir)} {opt nofet:ch}]

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt variables} {opt catalog(short)}
{{opt idno(IDNO)} | {opt country(CCC)} {opt year(YYYY)} {opt survey(SSSS)}}
[{opt fid(Fn)} {opt registryhome(dir)} {opt nofet:ch}]

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt vardetail} {opt catalog(short)} {opt idno(IDNO)}
{opt vid(Vn)} [{opt registryhome(dir)} {opt nofet:ch}]

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt clear}

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt registry}

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt clearcache}

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt savenote} [{opt path(root)} {opt savedlib(0|1)} {opt savedlocal(0|1)} {opt markerfile(0|1)} {opt notalib(0|1)} {opt saverc(#)} {opt librc(#)} {opt locrc(#)} {opt libcsv(file)} {opt loccsv(file)} {opt unsaved(frame)}]

{pstd}
{opt savenote} prints the note a scan prints about where its catalogue went,
for a caller that ran {cmd:scan} under {cmd:capture} or {cmd:quietly} and so
never saw it. Each option takes the {cmd:r()} value of the same meaning that
{cmd:scan} returned: {opt savedlib()} and {opt savedlocal()} are
{cmd:r(saved_lib)} and {cmd:r(saved_local)}; {opt markerfile()} and
{opt notalib()} are {cmd:r(marker_file)} and {cmd:r(not_a_library)};
{opt saverc()}, {opt librc()} and {opt locrc()} are {cmd:r(save_rc)},
{cmd:r(lib_rc)} and {cmd:r(loc_rc)}; {opt libcsv()}, {opt loccsv()} and
{opt unsaved()} are {cmd:r(libcsv)}, {cmd:r(loccsv)} and {cmd:r(unsaved)}.
{cmd:datalib} and {cmd:datalib list} call it when {cmd:r(save_note)} is 1.

{title:Description}

{pstd}
{cmd:scan} walks the local archive at {cmd:${datalib}} (or {opt path()})
and builds the frame {cmd:dtlb_catalog}, one row per master or adaptation vintage, parsing {cmd:datalib.yaml} metadata where the YAML library ({cmd:yaml} 2.0.0 or later) is available. With {cmd:yaml} 3.0.0 or later it reads with {cmd:yaml read, fastread}, the default parser written in Mata (same rows, faster, and no line expanded as a Stata macro); with 2.x it uses the default parser. Re-entry is {it:rebuild, not append}. {cmd:list} without {opt catalog()} filters and prints that frame.
{pstd} {bf:Two catalogues, two frames.} {cmd:list} {it:with} {opt catalog()} queries a remote NADA deployment instead, and builds {cmd:dtlb_apicatalog} -- a different frame with a different shape. The local frame carries 15 columns describing directories that exist on your disk ({cmd:path}, rebuilt for this machine, plus {cmd:relpath} and {cmd:walk_id}); the remote one carries the 13 they share plus {cmd:idno}, {cmd:title}, {cmd:source} and {cmd:url} -- 17 in all -- with {cmd:path} empty because there is no local file to point at.

{pstd}
{opt registry} answers "which libraries has this installation ever scanned"
into frame {cmd:dtlb_registry}, one row per library, read from the per-user
mirrors rather than from the libraries themselves -- a status question must
not hang on a dead share. {opt clearcache} erases those mirrors and reports
how many it removed. It is scoped deliberately narrow: the catalogues written
beside the libraries are shared, are not this machine's to discard, and are
left alone. Everything it does erase is rebuilt by one rescan, which is what
makes offering it safe at all.

{pstd}
They are deliberately not the same frame. Consumers that read the local
catalogue -- {helpb datalib_browse:datalib browse} among them -- reuse whichever frame they
find, so sharing a name meant one remote search could leave a browser
rendering cloud records as the user's archive, offering load links the local
loader must refuse. Separate names make that impossible rather than guarded
against. {cmd:clear} drops both, and every other frame these subcommands build.

{pstd}
{cmd:variables} builds the data dictionary into frame {cmd:dtlb_vars} (one row
per variable: {cmd:vid}, {cmd:fid}, {cmd:name}, {cmd:labl}), optionally
restricted to one data file with {opt fid()} — a LOCAL filter, because the
public API ignores every server-side form of it. {cmd:vardetail} returns one
variable in full into {cmd:dtlb_var}: question text, storage type, range and
summary statistics.

{pstd}
{cmd:study} returns one record's descriptive metadata into frame
{cmd:dtlb_study} — title, country, producer, reference years, variable count,
DOI, abstract, and {cmd:data_access_type}, which is the field that says whether
the microdata can be obtained at all.

{pstd}
{cmd:resources} (minimum abbreviation {cmd:res}) returns the record's attached
documentation — questionnaires, technical reports, tabulations — into frame
{cmd:dtlb_docs}. Unlike {cmd:files}, whose members carry no URL, each row here
carries an absolute {cmd:url} that downloads the file unauthenticated. It is
the only endpoint in the API for which that is true.

{pstd}
{cmd:list} with {opt catalog()} is the {cmd:api://} read story (NA-5):
rows come from the NADA REST search of the named catalog — {cmd:wb},
{cmd:ihsn}, or any entry resolvable by {helpb _dtlb_catalogregistry} — and
land in the same frame with the same structural columns (parsed from each
record's idno through {helpb _dtlb_idno}; blank when an idno does not
follow the convention), plus {cmd:idno}, {cmd:title}, and
{cmd:source} ({cmd:api:}{it:short}) columns.

{pstd}
Pagination is {bf:capped and visible}: NADA serves at most 100 rows per
page, and one page is fetched by default. When more rows match,
{cmd:r(more_pages_available)}=1 and a note says so — honest, instead of a
silent multi-minute network loop. {opt all} streams the remaining pages
(progress every 5 pages) up to {opt max_rows()} (default 5000), so even
{opt all} cannot fetch a 12,826-survey catalog by accident. A
{opt country()} filter keeps every realistic query under the cap.

{pstd}
{cmd:files} (NA-6) wraps the {cmd:data_files/{it:idno}} endpoint: the
complete file list for one survey lands in frame {cmd:dtlb_files}
({cmd:file_id}, {cmd:file_name}, {cmd:file_format}, {cmd:file_size},
{cmd:description}, {cmd:download_url}), and {cmd:r()} carries shortcuts
for the first 5 files plus {cmd:r(n_files)}, {cmd:r(total_bytes)}, and
{cmd:r(has_stata)} — worth checking before a multi-gigabyte
{cmd:copy} blocks for ten minutes. {cmd:clear} drops both frames.

{title:Options}

{phang}{opt catalog(short)} — catalog short name from the registry
({helpb _dtlb_catalogregistry}). Required for {cmd:files}; switches
{cmd:list} to the REST path.{p_end}

{phang}{opt sk(text)} — free-text search terms for the NADA search
({opt survey()} is folded into it on the REST path; spaces are encoded).{p_end}

{phang}{opt all} — fetch every matching page (bounded by
{opt max_rows()}).{p_end}

{phang}{opt max_rows(#)} — hard cap on fetched rows with {opt all};
default 5000.{p_end}

{phang}{opt ps(#)} — rows per request; default 100. The old comment claiming
NADA caps this at 100 was {bf:wrong}: measured 2026-08-16 against
catalog.ihsn.org, {cmd:ps=200} returned 200 rows and {cmd:ps=500} returned 500.
The 100 was our own ceiling, and it was why a 179-record search could only ever
surface 100 of them.{p_end}

{phang}{opt startpage(#)} — which catalogue page the fetch begins at; default
1. Without it the loop always started at page 1, so there was no way to ask the
catalogue for page 3 — display paging could only shuffle around inside whatever
the first request happened to return.{p_end}

{phang}{opt idno(IDNO)} — study identifier for {cmd:files}, any case
(normalised through {helpb _dtlb_idno}). Without it, the
{opt country()}/{opt year()}/{opt survey()} triple is used;
{opt version()} defaults to {cmd:v01} with a note.{p_end}

{phang}{opt registryhome(dir)}, {opt nofetch} — passed through to
{helpb _dtlb_catalogregistry} (isolation/testing and offline use).{p_end}

{title:Stored results}

{pstd}{cmd:scan}: {cmd:r(n_versions)}, {cmd:r(n_masters)},
{cmd:r(n_adaptations)}, {cmd:r(path)}. Filesystem {cmd:list}:
{cmd:r(N)}.{p_end}

{pstd}REST {cmd:list} (NA-5 contract): {cmd:r(rows_found)},
{cmd:r(rows_returned)}, {cmd:r(pages_fetched)},
{cmd:r(more_pages_available)}, {cmd:r(status_code)}, {cmd:r(api_url)},
plus {cmd:r(N)} (= rows returned).{p_end}

{pstd}{cmd:files} (D-4, both shapes): {cmd:r(frame)}={cmd:dtlb_files},
{cmd:r(idno)}, {cmd:r(n_files)}, {cmd:r(total_bytes)},
{cmd:r(has_stata)}, {cmd:r(status_code)}, {cmd:r(api_url)}, and
{cmd:r(file_}{it:k}{cmd:_name)} / {cmd:r(file_}{it:k}{cmd:_format)} /
{cmd:r(file_}{it:k}{cmd:_size)} for the first {it:k} ≤ 5 files (macros
truncate at 5 with a note; the frame is always complete).{p_end}

{title:Examples}

{phang}{cmd:. _dtlb_catalog, scan}{p_end}
{phang}{cmd:. _dtlb_catalog, list country(XAA) year(2015) survey(XHS)}{p_end}
{phang}{cmd:. _dtlb_catalog, list catalog(wb) country(XAA)}{p_end}
{phang}{cmd:. _dtlb_catalog, list catalog(ihsn) all max_rows(2000)}{p_end}
{phang}{cmd:. _dtlb_catalog, files catalog(wb) country(XAA) year(2015) survey(XHS)}{p_end}
{phang}{cmd:. _dtlb_catalog, clear}{p_end}

{title:Remarks}

{pstd}
The REST paths speak plain NADA (the same endpoints the {cmd:nadar},
{cmd:PyNADA}, and {cmd:nadaverse} clients wrap); parsing is the minimal
{cmd:__dtlb_json} field extractor, whose assumptions the committed
fixture tree under {cmd:qa/fixtures/api/} pins — run
{cmd:do qa/run_smoke.do} after changes. The variables/dictionary endpoint
is deliberately deferred (N2, v1.5), as is default auto-pagination (N1).
NA-5/NA-6 of {cmd:internal/datalib_nada_improvement_plan.md}.

{title:Authors}

{pstd}Joao Pedro Azevedo, UNICEF (jpazevedo@unicef.org){p_end}
{pstd}Minh Cong Nguyen, World Bank{p_end}

{title:Also see}

{psee}Help: {helpb _dtlb_catalogregistry}, {helpb _dtlb_idno},
{helpb __dtlb_api_read}, {helpb datalib}{p_end}
