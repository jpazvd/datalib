{smcl}
{* *! version 2.3.0  15Dec2026}{...}
{hline}
help for {hi:_dtlb_catalog}{right:datalib helpers}
{hline}

{title:Title}

{p2colset 5 22 24 2}{...}
{p2col:{cmd:_dtlb_catalog}}Frame-backed survey catalog — local filesystem or remote NADA catalog{p_end}
{p2colreset}{...}

{title:Syntax}

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt scan} [{opt path(dir)} {opt defer:fail}]

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt load} [{opt path(dir)}]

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
{cmd:_dtlb_catalog}{cmd:,} {opt cachedir} [{opt cfgfile(file)}]

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt savenote} [{opt path(root)} {opt savedlib(0|1)} {opt savedlocal(0|1)} {opt markerfile(0|1)} {opt notalib(0|1)} {opt saverc(#)} {opt librc(#)} {opt locrc(#)} {opt libcsv(file)} {opt loccsv(file)} {opt unsaved(frame)} {opt sharedwith(root)} {opt libstep(step)} {opt locstep(step)} {opt refused(0|1)} {opt keptn(#)} {opt savefail(0|1)}]

{pstd}
{opt savenote} prints the note a scan prints about where its catalogue went,
for a caller that ran {cmd:scan} under {cmd:capture} or {cmd:quietly} and so
never saw it. Each option takes the {cmd:r()} value of the same meaning that
{cmd:scan} returned: {opt savedlib()} and {opt savedlocal()} are
{cmd:r(saved_lib)} and {cmd:r(saved_local)}; {opt markerfile()} and
{opt notalib()} are {cmd:r(marker_file)} and {cmd:r(not_a_library)};
{opt saverc()}, {opt librc()} and {opt locrc()} are {cmd:r(save_rc)},
{cmd:r(lib_rc)} and {cmd:r(loc_rc)}; {opt libcsv()}, {opt loccsv()} and
{opt unsaved()} are {cmd:r(libcsv)}, {cmd:r(loccsv)} and {cmd:r(unsaved)};
{opt sharedwith()} is {cmd:r(shared_with)}; {opt libstep()} and
{opt locstep()} are {cmd:r(lib_step)} and {cmd:r(loc_step)}, the step at which
a copy failed -- {cmd:export}, {cmd:copy} or {cmd:readback} (nothing was
replaced), {cmd:replace} or {cmd:verify} (the CSV), {cmd:replace_yml} or
{cmd:verify_yml} (its sidecar), or {cmd:log} (the history) -- from which the
note is worded; {opt refused()} and {opt keptn()} are {cmd:r(save_refused)} and
{cmd:r(kept_n)}, and {opt savefail()} is {cmd:r(save_failed)}.
{cmd:datalib}, {cmd:datalib list}, {cmd:datalib catalog} and {cmd:datalib browse}
call it when {cmd:r(save_note)} is 1, and stop with r(603) when
{cmd:r(save_failed)} is 1.

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt indexsave} {opt root(root)} [{opt path(subtree)} {opt maxdepth(#)} {opt maxnodes(#)} {opt pattern(glob)} {opt sizes(0|1)} {opt dirs(0|1)} {opt complete(0|1)} {opt stoppedby(why)} {opt nnodes(#)} {opt nfiles(#)} {opt ndirs(#)} {opt bytes(#)} {opt seconds(#)} {opt saving(file.csv)} {opt replace}]

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt indexlast} {opt root(root)} [{opt path(subtree)}]

{pstd}
{opt indexsave} saves the index {helpb datalib_index} has in memory (since
2.2.0), as the catalogue is saved: beside the library in
{cmd:<root>/.datalib/index/}, and a per-user copy in an {cmd:index/}
subfolder of the folder the per-user catalogue copies use. Each copy is a CSV
whose rows carry the {cmd:walk_id} of the walk, a sidecar beside it (the
catalogue's format, {cmd:kind: "index"}, and a {cmd:walk:} section: path,
{opt maxdepth()}, {opt maxnodes()}, {opt pattern()}, {opt sizes()},
{opt dirs()}, complete, stopped_by, nodes, n_files, n_dirs, bytes and
seconds; complete is false for any walk saved as a partial), and a row in the {cmd:scans.csv} beside it, newest first. The
options describe the walk: {opt nnodes()}, {opt nfiles()} and {opt ndirs()}
are the folders walked, files indexed and folders listed; {opt bytes()} is -1
when sizes were not measured; {opt stoppedby()} is {cmd:maxnodes} or
{cmd:break} when {opt complete(0)}. A walk of the whole tree with the default
pattern and no depth limit is {cmd:index.csv}; a subtree is
{cmd:index__}{it:slug}{cmd:.csv}, its path made safe for a file name, cut to
60 characters, and followed by a hash of the whole path. A walk that did not
cover its tree -- stopped by {opt maxnodes()} or Break, or limited by
{opt pattern()} or {opt maxdepth()} -- is saved as {cmd:index.partial.csv}
(or {cmd:index__}{it:slug}{cmd:.partial.csv}) and never replaces a complete
index; a complete walk removes the partial it supersedes once its own pair is
in place, even when its history row cannot be written. Nothing is written
into a tree that is not a library, nor beside a library whose {cmd:.datalib}
is still a marker FILE: the per-user copy is still written, and the note says
why. Each file is written, read back and only then put in place, as the
catalogue's are. {opt saving()} writes one more pair at {it:file.csv};
an existing {it:file.csv} or {it:file.yml} is kept unless {opt replace} is
given, and the code is returned in {cmd:r(csv_rc)} (602 for an existing
file), which {helpb datalib_index} returns as its error. It then prints where
each copy went, and why one did not, worded by the step at which it failed.

{pstd}
{opt indexlast} reads how fast the last walk of the same path went, for the
opening estimate of the next: the newest walk of at least 25 folders in this
computer's history, else in the library's; failing that, the newest walk of
the path. It returns {cmd:r(found)}, and when found {cmd:r(nodes)},
{cmd:r(seconds)}, {cmd:r(rate)} (seconds per folder), {cmd:r(walked_at)},
{cmd:r(file)} and {cmd:r(from)} ({cmd:local} or {cmd:library}).

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt read} [{opt root(root)} {opt using(file.csv)} {opt country(CCC)} {opt scanned}]

{p 8 16 2}
{cmd:_dtlb_catalog}{cmd:,} {opt indexread} [{opt root(root)} {opt path(subtree)} {opt using(file.csv)}]

{pstd}
{opt read} puts a saved catalogue into memory, one row per vintage, the way
{helpb datalib_api:datalib catalog} shows it (since 2.2.0): it never scans.
With {opt root()} it reads the copy {cmd:load} would serve; with
{opt scanned} it takes the catalogue the scan just built. With
{opt using()} it reads that file and its sidecar, wherever they came from,
and finds the library on this machine, in this order: (1) {opt root()}
holds a library with the same id, or, when the copy records no id, the same
network address, or the copy records neither; (2) the copy was made on this
computer and the root it records still holds the library; (3)
{cmd:$datalib}, else {cmd:DATALIB_ROOT}, holds a library with the same id,
or, when the copy records no id, the same network address; (4) an entry of
the {cmd:libraries:} block of the configuration has the copy's library name
or holds its id; (5) the network address the copy records can be reached
and still holds the library. A folder found by (2), (4) or (5) "holds the
library" when the copy records no id or the folder's marker holds the same
id: a folder that holds another library, or none, is passed over (since
2.2.5). When none of these holds it stops with error r(601), naming the
machine, root and address the copy records. A CSV its sidecar does not
describe -- its rows, bytes or walk id, or, where Stata has Python, its
SHA-256 -- is refused, error r(459). The first, middle and last vintage are
looked for under the root; one that is missing is a warning, not an error.

{pstd}
The data in memory keep the columns {cmd:datalib catalog} always had --
{cmd:country year survey kind master_version adaptation_version collection
survey_folder vintage_folder} -- followed by {cmd:relpath}, {cmd:abspath}
(the folder on this machine), {cmd:has_yaml}, {cmd:producer}, {cmd:license}
and {cmd:modules}. {cmd:char _dta[]} records where they came from:
{cmd:datalib_kind}, {cmd:datalib_walk_id}, {cmd:datalib_created},
{cmd:datalib_host}, {cmd:datalib_library_id}, {cmd:datalib_library_name},
{cmd:datalib_recorded_root}, {cmd:datalib_root_unc}, {cmd:datalib_root_used},
{cmd:datalib_read_from} and {cmd:datalib_read_at}.

{pstd}
{opt indexread} does the same for a saved index ({helpb datalib_index:datalib, index use}).
Of the copies of the walk of {opt path()} -- beside the library and per user,
complete and partial -- the newest complete one that its sidecar describes is
read; a partial one only when no complete one can be read. A refused copy is
passed over and named in {cmd:r(refused_csv}{it:#}{cmd:)},
{cmd:r(refused_yml}{it:#}{cmd:)} and {cmd:r(refused_why}{it:#}{cmd:)}, whether
or not another is served; {cmd:r(complete_refused)} counts those that were
complete walks. A copy of this user's, kept under this library's key, that
describes another folder -- a copy of the library, say -- is passed over and
named in {cmd:r(dropped_csv}{it:#}{cmd:)} and
{cmd:r(dropped_why}{it:#}{cmd:)}, counted in {cmd:r(ndropped)}. With
{opt using()} the file is re-rooted by the rules above. It also says when the
library's catalogue was scanned after the walk. The index's chars add
{cmd:datalib_walk_path} and {cmd:datalib_complete}.

{title:Description}

{pstd}
{cmd:scan} walks the local archive at {cmd:${datalib}} (or {opt path()})
and builds the frame {cmd:dtlb_catalog}, one row per master or adaptation vintage, parsing {cmd:datalib.yaml} metadata where the YAML library ({cmd:yaml} 2.0.0 or later) is available. With {cmd:yaml} 3.0.0 or later it reads with {cmd:yaml read, fastread}, the default parser written in Mata (same rows, faster, and no line expanded as a Stata macro); with 2.x it uses the default parser. Re-entry is {it:rebuild, not append}. {cmd:list} without {opt catalog()} filters and prints that frame.

{pstd}
{cmd:scan} also WRITES the catalogue it built, so one scan serves every later reader. Two copies: the authoritative one beside the library, in its own dot-directory {cmd:<root>/.datalib/} next to the marker -- {cmd:catalog.csv}, the inventory, and {cmd:scans.csv}, the provenance log, newest first -- and a per-user mirror in {cmd:~/.datalib/catalog_cache/} (see {it:Where the per-user mirror lives}, below). Both are CSV so R and Python read them as readily as Stata. On a library whose {cmd:.datalib} is still the legacy marker FILE the shared copy cannot be written; the mirror still is, and the caller is told why. When a copy cannot be written -- a read-only drive, a folder without write access -- the scan prints a warning naming that copy, the file it was to write and the error code, and goes on: the other copy is in place and is what readers get. When {it:neither} copy is saved (since 2.3.0), the scan keeps the catalogue in memory in frame {cmd:dtlb_catalog_unsaved}, shows the line that saves it elsewhere -- {cmd:frame dtlb_catalog_unsaved: export delimited using "}{it:folder}{cmd:/catalog.csv", replace} -- and stops with r(603); with {opt deferfail} it returns instead, with {cmd:r(save_failed)} 1, for a caller that runs it under {cmd:capture} and stops on its own. A copy not written on purpose is not a failure: a folder that is not a library and a marker left as a file get a note, and stop the scan only when the per-user copy is lost too. A walk that finds no vintages is not saved over a catalogue that lists some (since 2.3.0): a share that reads as empty while it reconnects, or a folder moved out for a moment, looks like an empty library, and saving it emptied the shared catalogue for every reader. Both copies are left as they were, a warning names them, and the scan returns {cmd:r(save_refused)} 1 and {cmd:r(kept_n)}, the vintages they list; to record a library that really was emptied, delete the saved catalogue and scan again. {cmd:datalib}, {cmd:datalib list}, {cmd:datalib catalog} and {cmd:datalib browse}, which run the scan quietly, print the same note: the scan returns {cmd:r(save_note)}, {cmd:r(saved_lib)}, {cmd:r(saved_local)}, {cmd:r(lib_rc)}, {cmd:r(loc_rc)}, {cmd:r(libcsv)}, {cmd:r(loccsv)}, {cmd:r(unsaved)}, {cmd:r(shared_with)}, {cmd:r(save_failed)}, {cmd:r(save_refused)} and {cmd:r(kept_n)}, and the caller passes them to {cmd:_dtlb_catalog, savenote} (the last four as {opt sharedwith()}, {opt savefail()}, {opt refused()} and {opt keptn()}). A rescan carries the earlier rows of {cmd:scans.csv} down by column name, so a log begun in an older layout keeps each value under its own column; a row that fits no known layout is dropped. The {cmd:datalib} column is the version of the datalib package that wrote the row, read as {helpb datalib_config:datalib config, list} reads it: from {cmd:stata.trk} for an install, from {cmd:VERSION} for a checkout, {cmd:unknown} when neither says (since 2.3.0). Before 2.3.0 it was the running {cmd:_dtlb_catalog.ado}'s own version stamp, which tracks that one file: a library scanned with 2.2.1 installed records {cmd:2.2.6}. Neither file holds an absolute path (since 2.1.2): each row carries {cmd:relpath}, its folder relative to the root, and {cmd:walk_id}, the scan that wrote it, and {cmd:load} rebuilds {cmd:path} from the root it is given. So a library reached as {cmd:L:} on one machine and by its network name on another serves both the same shared catalogue. The shared copy is trusted because of where it sits; the per-user mirror, whose name is derived from the root and can collide, is served only when the root in its own {cmd:scans.csv} is this root. A catalogue written by 2.1.1 or earlier, with absolute paths, is still read where every path lies under this root, and refused otherwise. Versions before 2.1.2 cannot read a 2.1.2 catalogue and rescan instead. The per-user mirror is named by the library rather than by its spelling (since 2.2.0): by the {cmd:id:} in its marker (see {helpb datalib_config:datalib config, libraryid}), else by the network address of the drive it sits on, else by its root. Every spelling of one library therefore shares one mirror. {cmd:scans.csv} records {cmd:root_unc} and {cmd:library_id}, and the mirror is served when its log names this library's id, its network address or this root. Copying a library folder copies its id, so an id alone is not enough while the root the log names is still a library: that mirror describes the other folder and is not served. Served under another root, {cmd:r(source)} says {cmd:(scanned as }{it:root}{cmd:)}; a scan that finds the mirror held by another folder with the same id returns it in {cmd:r(shared_with)} and says so, with the {cmd:datalib config, libraryid new} line that gives a copy its own id. On Windows the address of a mapped drive comes from the {cmd:zDrive}/{cmd:zDriveUNC} pair in the configuration when it names that drive, else from Windows through Stata's Python; without either it is left empty. A mirror named by the root before 2.2.0 is read until the next scan, which moves its history into the new one. Each CSV has a sidecar beside it (since 2.2.0): {cmd:catalog.yml} next to {cmd:catalog.csv}, and {it:key}{cmd:.yml} next to the per-user copy. It records the walk that wrote the CSV ({cmd:walk_id}), when, the machine, user, platform and package version ({cmd:datalib:}, as in {cmd:scans.csv}), the library's id, name, root and network address, and the file's name, rows, bytes and columns (and its SHA-256 where Stata has Python), every string in double quotes. Two fields say {it:library} and mean different things: the {cmd:library} column of {cmd:catalog.csv} is the root's own folder name ({cmd:datalib} for {cmd:L:/datalib}), the same for every user; the sidecar's {cmd:library: name:} is the name the scanning user's configuration gives that root in its {cmd:libraries:} block ({cmd:main}, say), empty when no entry names it. Each file is written to a temporary name beside its target, read back, and only then put in place, the CSV before its sidecar. A copy that does not read back from its temporary name is removed and the file that was there is left as it was (error r(693)). A CSV that is put in place and then does not read back, or whose sidecar cannot be put in place after it, stays where it is: readers refuse that pair until the next scan writes it again, and the note says so. Each row of {cmd:scans.csv} also records {cmd:replaces}, the stamp the library's own log carried when the scan was saved. {cmd:load} refuses a CSV whose sidecar does not describe it -- other bytes, other rows, or a row with another {cmd:walk_id} -- or whose sidecar cannot be read, is not format 1, or describes something other than a catalogue, and returns {cmd:r(refused_csv)}, {cmd:r(refused_yml)} and {cmd:r(refused_why)}. When the copy it chose is refused it tries the other: a refused library copy falls back to the per-user copy, served with {cmd:r(source)} {cmd:local mirror (library copy refused)}, and a refused per-user copy to the library's, served as {cmd:library (local mirror refused)}. When both are refused, {cmd:datalib list} says so, naming both files, and scans again. A CSV with no sidecar (2.1.2 and earlier) is read as before. {cmd:_dtlb_catalog, sidecar path(}{it:file}{cmd:)} reads a sidecar into {cmd:r()}, each field named by its path with {cmd:_} between levels ({cmd:r(walk_id)}, {cmd:r(library_root)}, {cmd:r(file_rows)}), and {cmd:r(found)}.

{pstd}
{cmd:load} serves that persisted catalogue into frame {cmd:dtlb_catalog} without walking the library. The mirror is used when its scan stamp matches the library's; when its log names, as {cmd:replaces}, the stamp the library still carries -- the user's last scan could not write the library's copy, so the mirror is the newer one, until anyone rescans the library; or when the library carries no catalogue at all. Otherwise the library copy is read. A mirror is served only when its log proves it describes this library (above). Returns {cmd:r(loaded)}, {cmd:r(age_days)}, {cmd:r(source)} ({cmd:library}, {cmd:local mirror}, {cmd:local mirror (newer than the library copy)}, {cmd:local mirror (library holds no catalogue)}, {cmd:local mirror (library not reachable)}, {cmd:local mirror (library copy refused)} or {cmd:library (local mirror refused)}, a mirror's followed by {cmd:(scanned as }{it:root}{cmd:)} when its log names another root) and {cmd:r(stamp)}.

{pstd} {bf:Two catalogues, two frames.} {cmd:list} {it:with} {opt catalog()} queries a remote NADA deployment instead, and builds {cmd:dtlb_apicatalog} -- a different frame with a different shape. The local frame carries 15 columns describing directories that exist on your disk ({cmd:path}, rebuilt for this machine, plus {cmd:relpath} and {cmd:walk_id}); the remote one carries the 13 they share plus {cmd:idno}, {cmd:title}, {cmd:source} and {cmd:url} -- 17 in all -- with {cmd:path} empty because there is no local file to point at.

{pstd}
{opt registry} answers "which libraries has this installation ever scanned"
into frame {cmd:dtlb_registry}, one row per library, read from the per-user
mirrors rather than from the libraries themselves -- a status question must
not hang on a dead share. {opt clearcache} erases those mirrors and reports
how many it removed. It is scoped deliberately narrow: the catalogues written
beside the libraries are shared, are not this machine's to discard, and are
left alone. Everything it does erase is rebuilt by one rescan, which is what
makes offering it safe at all. It removes only the files directly in the
folder, never a subfolder, and since 2.2.0 it empties the folder datalib 2.1
used as well ({cmd:r(olddir)}).

{pstd}
{bf:Where the per-user mirror lives} (since 2.2.0). In order:
the global {cmd:$datalib_catalog_cache}, for this session only; else
{cmd:catalog_cache:} {it:folder} in your block of {cmd:datalib_config.yml}
(see {helpb datalib_config:datalib config}); else {cmd:~/.datalib/catalog_cache},
datalib's per-user state folder, beside the registry cache. A leading {cmd:~}
is your home folder. Until 2.1 the mirror went to {cmd:~/.config/datalib_cache}
(or the folder {cmd:DATALIB_CONFIG_DIR} named), which holds configuration;
{cmd:DATALIB_CONFIG_DIR} now moves the configuration files only. A copy left
in the 2.1 folder is still read and listed by {opt registry}, the next save of
its library moves it, and {opt clearcache} empties that folder too. The
configuration is read once per session; {cmd:datalib config} and
{opt clearcache} make the next call read it again.
{opt cachedir} reports the folder in {cmd:r(dir)}, which setting chose it in
{cmd:r(src)} ({cmd:session}, {cmd:config} or {cmd:default}), the
configuration file consulted in {cmd:r(cfgfile)}, and the 2.1 folder in
{cmd:r(olddir)}; {opt cfgfile()} reads that file instead of your own, and is
what the tests use. The QA gate sets the global to its scratch folder, so a
test run leaves nothing in yours.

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

{pstd}{cmd:indexsave}: {cmd:r(saved_lib)}, {cmd:r(saved_local)},
{cmd:r(saved_csv)}, {cmd:r(lib_rc)}, {cmd:r(loc_rc)}, {cmd:r(csv_rc)},
{cmd:r(lib_step)}, {cmd:r(loc_step)}, {cmd:r(libcsv)}, {cmd:r(loccsv)},
{cmd:r(csvfile)}, {cmd:r(partial)}, {cmd:r(not_a_library)},
{cmd:r(marker_file)}, {cmd:r(walk_id)} and {cmd:r(name)}.{p_end}

{pstd}{cmd:read} and {cmd:indexread}: {cmd:r(found)}, {cmd:r(n)},
{cmd:r(age_days)}, {cmd:r(source)}, {cmd:r(by)} (how the root was found:
{cmd:host}, {cmd:id}, {cmd:unc}, {cmd:given}, {cmd:name}, {cmd:libid} or
{cmd:address}), {cmd:r(root)} (the root used), {cmd:r(reachable)},
{cmd:r(nchk)}, {cmd:r(nmiss)} and {cmd:r(miss}{it:#}{cmd:)},
{cmd:r(csv)}, {cmd:r(yml)}, {cmd:r(walk_id)}, {cmd:r(created)},
{cmd:r(host)}, {cmd:r(user)}, {cmd:r(library_id)}, {cmd:r(library_name)},
{cmd:r(recorded_root)} and {cmd:r(root_unc)}; {cmd:r(noroot)} when no root
was found; {cmd:r(refused_csv)}, {cmd:r(refused_yml)} and
{cmd:r(refused_why)} for a refused file. {cmd:indexread} adds
{cmd:r(partial)}, {cmd:r(walk_path)}, {cmd:r(stopped_by)}, {cmd:r(nodes)},
{cmd:r(catalog_newer)}, {cmd:r(catalog_stamp)}, {cmd:r(nrefused)} and
{cmd:r(refused_csv}{it:#}{cmd:)}, {cmd:r(refused_yml}{it:#}{cmd:)},
{cmd:r(refused_why}{it:#}{cmd:)}.{p_end}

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
