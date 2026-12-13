{smcl}
{* *! version 2.1.0  12Dec2026
{cmd:help nada}{right:Version 2.1.0}
{vieweralsosee "datalib" "help datalib"}{...}
{vieweralsosee "_dtlb_catalog" "help _dtlb_catalog"}{...}
{vieweralsosee "_dtlb_catalogregistry" "help _dtlb_catalogregistry"}{...}
{hline}

{title:Title}

{p2colset 5 18 20 2}{...}
{p2col:{cmd:nada}}The NADA catalogue client — search a remote IHSN/NADA catalogue{p_end}
{p2colreset}{...}


{title:Syntax}

{p 8 16 2}
{cmd:nada} {opt list}{cmd:,} {opt catalog(short)}
[{opt ctry(CCC)} {opt country(CCC)} {opt year(YYYY)} {opt survey(SSSS)}
{opt sk(text)} {opt all} {opt max_rows(#)} {opt lim:it(#)} {opt page(#)}
{opt registryhome(dir)} {opt nofet:ch}]

{p 8 16 2}
{cmd:nada} {opt study}{cmd:,} {opt catalog(short)}
{{opt idno(IDNO)} | {opt ctry(CCC)} {opt year(YYYY)} {opt survey(SSSS)}
[{opt vm(vNN)} {opt collection(HHHH)} {opt va(vNN)}]}
[{opt registryhome(dir)} {opt nofet:ch}]

{p 8 16 2}
{cmd:nada} {opt study}{cmd:,} {opt catalog(short)} {opt idno(IDNO)}
{opth saving(filename)} [{opt metaformat(ddi|json|rdf)} {opt replace}]

{p 8 16 2}
{cmd:nada} {opt vars}{cmd:,} {opt catalog(short)} {opt idno(IDNO)}
[{opt fid(Fn)} {opt lim:it(#)} {opt page(#)} {opt registryhome(dir)} {opt nofet:ch}]

{p 8 16 2}
{cmd:nada} {opt var}{cmd:,} {opt catalog(short)} {opt idno(IDNO)} {opt vid(Vn)}
[{opt registryhome(dir)} {opt nofet:ch}]

{p 8 16 2}
{cmd:nada} {opt docs}{cmd:,} {opt catalog(short)}
{{opt idno(IDNO)} | {opt ctry(CCC)} {opt year(YYYY)} {opt survey(SSSS)}
[{opt vm(vNN)} {opt collection(HHHH)} {opt va(vNN)}]}
[{opt registryhome(dir)} {opt nofet:ch}]

{p 8 16 2}
{cmd:nada} {opt files}{cmd:,} {opt catalog(short)}
{{opt idno(IDNO)} | {opt ctry(CCC)} {opt year(YYYY)} {opt survey(SSSS)}
[{opt vm(vNN)} {opt collection(HHHH)} {opt va(vNN)}]}
[{opt registryhome(dir)} {opt nofet:ch}]

{pstd}
{opt catalog()} is required by every verb. {cmd:nada} queries a remote
catalogue and nothing else, so naming the catalogue is naming the source;
there is no local default to fall back to.

{pstd}
{bf:Each verb consumes only the options shown on its own line, and an option
the verb does not consume is an error rather than a silent discard.} The
search options ({opt sk()}, {opt all}, {opt max_rows()}) belong to
{cmd:list}; the record options ({opt vm()}, {opt va()}, {opt collection()},
{opt idno()}) belong to {cmd:files} and {cmd:docs}. Passing one to the other verb stops with
a message naming the verb that does consume it — an option you typed must do
something.


{title:Description}

{pstd}
{cmd:nada} is the catalogue client. It {it:always} goes to the cloud: it
requires a connection, it checks no local archive, and it writes into no
archive. {cmd:list} runs the NADA REST search and builds the frame
{cmd:dtlb_apicatalog}; {cmd:study} reads one record's descriptive metadata into
{cmd:dtlb_study}; {cmd:files} calls the {cmd:data_files} endpoint and builds
{cmd:dtlb_files}; {cmd:docs} calls the {cmd:resources} endpoint and builds
{cmd:dtlb_docs}.

{pstd}
{cmd:study} is the fact sheet, and the place to start with an unfamiliar
record: title, country, producer, reference years, variable count, abstract,
and — the field worth reading first — {bf:Access}. That is the catalogue's own
{cmd:data_access_type}, and it decides whether the files {cmd:nada files} lists
can be obtained at all or whether a licence stands in the way. Its footer links
straight to {cmd:files}, {cmd:docs} and the catalogue's record page.

{pstd}
{cmd:nada} and {helpb datalib##nada:datalib nada} take the {bf:same grammar}
and differ by {bf:where the data comes from}, not by spelling:

{p 8 8 2}{cmd:. nada list, catalog(ihsn) ctry(BRA) year(2015)}{break}
the catalogue, every time — nothing is read from or written to a library

{p 8 8 2}{cmd:. datalib nada, catalog(ihsn) ctry(BRA) year(2015)}{break}
the local archive first, the catalogue only on a miss, then a deposit at a
resolved vintage with provenance stamped. Not yet available — see
{it:Also see} below.

{pstd}
So a user who knows one form knows the other. {cmd:nada} resolves no
{cmd:${datalib}}, calls no {helpb datalib_root:datalib root} and no {cmd:getuserconfig},
creates no folder, and writes no provenance. That property is a tested
{it:invariance}, not a convention: the same call returns identical output,
identical {cmd:r()} and identical return code whether {cmd:${datalib}} is
unset, set to a single library, or set inside a consolidated multi-library
tree — and every library tree is byte-identical afterwards.

{pstd}
This matters most on shared archives. A consolidated library holds several
teams' microdata in one tree, often on a network drive, read by people who did
not run your command; a catalogue client that quietly wrote there would be
editing other people's reference data as a side effect of a search.

{pstd}
There is no {cmd:scan} verb. {cmd:scan} walks the {it:local} archive, so it
would contradict this command's definition; it stays on
{helpb _dtlb_catalog}. Depositing what you fetched is {cmd:datalib nada}'s
job, and that command does not exist yet.

{pstd}
{bf:Note.} Every verb {it:rebuilds} its frame rather than appending to it, so a
second {cmd:nada list} replaces the results of the first. That is a change to
your session, not to your disk.

{pstd}
{bf:The cloud and your archive are different frames.} {cmd:nada} writes
{cmd:dtlb_apicatalog}; a local {cmd:datalib catalog} scan writes
{cmd:dtlb_catalog}. Neither disturbs the other, and neither can be mistaken for
the other: the two carry different columns, because a record on a remote
deployment has an {cmd:idno}, a {cmd:title} and a {cmd:url} pointing at its page
in the catalogue, and no path on your disk, while a scanned vintage has a path
and no idno. (The {cmd:url} here opens the record page; the download links are
the ones {cmd:nada docs} returns.) Searching a
catalogue therefore never costs you a scan you had already run, and
{helpb datalib_browse:datalib browse} -- which reads the local frame -- will not show you cloud
records as though they were yours.


{title:Options}

{dlgtab:Naming the catalogue}

{phang}
{opt catalog(short)} names the registered NADA catalogue to query, by its
short name (for example {cmd:ihsn}). Required. Catalogues resolve through
{helpb _dtlb_catalogregistry}.

{phang}
{opt registryhome(dir)} overrides the per-user directory the catalogue
registry is read from. Chiefly for testing.

{phang}
{opt nofetch} suppresses the network refresh of the catalogue registry, so
resolution uses only what is already cached or bundled.

{dlgtab:Naming the survey}

{phang}
{opt ctry(CCC)}, {opt country(CCC)} the ISO3 country code. Both spellings are
accepted — {cmd:ctry()} is the form the design note uses, {cmd:country()} the
form {helpb datalib} itself declares. Giving both with different values is an
error rather than a silent precedence rule.

{phang}
{opt year(YYYY)} the survey year.

{phang}
{opt survey(SSSS)} the survey code.

{phang}
{opt collection(HHHH)} the adaptation collection (harmonization stub).

{phang}
{opt vm(vNN)} the master vintage; {opt va(vNN)} the adaptation vintage. Same
spellings as {helpb datalib}.

{phang}
{opt idno(IDNO)} names the catalogue record directly, instead of building the
identifier from the country/year/survey triple.

{dlgtab:Search scope}

{phang}
{opt sk(text)} free-text search keywords passed to the NADA search endpoint.

{phang}
{opt all} fetches every matching page rather than the first one only. Without
it, one 100-row page is returned and {cmd:r(more_pages_available)} signals
that more exist — a deliberate cap, so an unfiltered search of a
12,000-survey catalogue cannot happen by accident.

{phang}
{opt max_rows(#)} bounds the total rows fetched under {opt all}. Default
{cmd:5000}.

{dlgtab:Saving the full metadata}

{phang}
{opth saving(filename)} writes the survey's {bf:complete} metadata to disk, in
the archive standard NADA is built on. Available on {cmd:study}.

{phang}
{opt metaformat(ddi|json|rdf)} which serialisation. Default {cmd:ddi} —
DDI 2.5 {cmd:codeBook} XML, carrying the whole study description, every
variable and every value label (about 115 KB for a 339-variable survey).
{cmd:json} is the same content as JSON; {cmd:rdf} is a compact RDF/XML record
for a harvester rather than a reader. An extension is supplied if you omit
one, so the file is not named for a format it does not hold.

{phang}
{opt replace} overwrites an existing file. Without it an existing file is
{bf:left untouched} and the refusal offers a one-click
{bf:[Overwrite it]} — so a second click on the fact sheet's metadata links
asks rather than destroys what the first one fetched.

{pstd}
Each format writes its own name, because {cmd:ddi} and {cmd:rdf} are both XML
and a shared extension meant the second download silently replaced the first:

{p 8 8 2}{cmd:<idno>.ddi.xml}   {cmd:<idno>.ddi.json}   {cmd:<idno>.rdf.xml}

{pstd}
The export confirms what arrived — {cmd:r(saved)} and {cmd:r(saved_bytes)},
reported after the fact sheet — and fails rather than returning quietly if the
file is missing or empty. HTTP 200 is not proof of a file.

{pstd}
{bf:This is metadata, not data, and it downloads freely even where the
microdata does not.} {cmd:BRA_2025_WBES_v01_M} reports
{cmd:data_access_type} {it:remote} — a licence stands between you and the
files — and its full DDI still comes down unauthenticated. So a study you
cannot yet obtain can still be documented, cited and planned against.

{dlgtab:The data dictionary}

{phang}
{opt fid(Fn)} restricts {cmd:vars} to one data file, using the file id
{cmd:nada files} reports ({cmd:F1}, {cmd:F2}, ...). {bf:The filter is applied
locally, not at the server}, and that is measured rather than assumed: the
public API ignores {cmd:?fid=}, {cmd:?file_id=} and the {cmd:/variables/F1}
path form alike, returning the whole record's variables every time.
Server-side filtering exists only on the key-gated {cmd:datasets/} route.

{phang}
{opt vid(Vn)} names one variable for {cmd:var}. Variable ids come from
{cmd:nada vars}.

{dlgtab:Reading the result}

{phang}
{opt limit(#)} records shown per page. Default {cmd:20}. This governs the
{it:display} only — every retrieved record is in {cmd:dtlb_apicatalog} whatever
{opt limit()} says.

{phang}
{opt page(#)} which page of the retrieved records to show. Default {cmd:1}.
The {bf:[Prev]} / {bf:[Next]} and numbered page links re-issue your own search
with a different {opt page()}, filters and all, so navigating never silently
changes the result set.

{pstd}
{cmd:vars} returns the codes, so the drill-down is scriptable as well as
clickable:

{synoptset 30 tabbed}{...}
{synopt:{cmd:r(n_vars)}}variables returned (after any {opt fid()} filter){p_end}
{synopt:{cmd:r(n_total)}}variables in the whole record{p_end}
{synopt:{cmd:r(n_returned)}}how many made it into the macros below{p_end}
{synopt:{cmd:r(vids)}}every variable id, space separated, ready for {cmd:foreach}{p_end}
{synopt:{cmd:r(names)}}every variable name, likewise{p_end}
{synopt:{cmd:r(var_}{it:k}{cmd:_vid)}}id of variable {it:k} — what {cmd:var} takes{p_end}
{synopt:{cmd:r(var_}{it:k}{cmd:_name)}}its name{p_end}
{synopt:{cmd:r(var_}{it:k}{cmd:_label)}}its label{p_end}

{pstd}
The macros are capped at 100 variables; the frame always holds every row, and
{cmd:r(n_returned)} says which case you are in. So

{phang2}{cmd:. nada vars, catalog(ihsn) idno(BRA_2022_FIES_v01_M_v01_A_OCS) fid(F5)}{p_end}
{phang2}{cmd:. local vids `"`r(vids)'"'}{p_end}
{phang2}{cmd:. foreach v of local vids {c -(} ... {c )-}}{p_end}

{pstd}
{bf:The rows are active.} Each record's {bf:idno} is a link that runs
{cmd:nada files} for it — the next level down — and its {bf:title} opens the
catalogue's own record page, which is where the documentation, questionnaires,
programs and data-access route live. Neither is reachable through the REST API,
so the title link is how you get to them.


{title:Stored results}

{pstd}
{cmd:nada} returns its engine's results verbatim. {cmd:list} returns

{synoptset 28 tabbed}{...}
{p2col 5 28 32 2: Scalars}{p_end}
{synopt:{cmd:r(rows_found)}}rows matching the query in the catalogue{p_end}
{synopt:{cmd:r(rows_returned)}}rows placed in the frame{p_end}
{synopt:{cmd:r(pages_fetched)}}pages retrieved{p_end}
{synopt:{cmd:r(more_pages_available)}}1 if more pages match than were fetched{p_end}
{synopt:{cmd:r(status_code)}}HTTP status; 0 is a transport failure{p_end}
{p2col 5 28 32 2: Macros}{p_end}
{synopt:{cmd:r(api_url)}}the URL of the first request{p_end}

{pstd}
and {cmd:files} returns

{synoptset 28 tabbed}{...}
{p2col 5 28 32 2: Scalars}{p_end}
{synopt:{cmd:r(n_files)}}number of files on the record{p_end}
{synopt:{cmd:r(total_bytes)}}their total size{p_end}
{synopt:{cmd:r(has_stata)}}1 if any file is Stata-format{p_end}
{synopt:{cmd:r(status_code)}}HTTP status{p_end}
{p2col 5 28 32 2: Macros}{p_end}
{synopt:{cmd:r(frame)}}{cmd:dtlb_files}{p_end}
{synopt:{cmd:r(idno)}}the resolved study identifier{p_end}
{synopt:{cmd:r(api_url)}}the URL requested{p_end}
{synopt:{cmd:r(file_}{it:k}{cmd:_name)}}name of file {it:k}, for {it:k} = 1..5{p_end}
{synopt:{cmd:r(file_}{it:k}{cmd:_format)}}its format{p_end}
{synopt:{cmd:r(file_}{it:k}{cmd:_size)}}its size{p_end}


{title:Catalogues}

{pstd}
{opt catalog()} names which NADA library to query. These ship in the bundled
registry; {helpb _dtlb_catalogregistry} resolves them, and a user override at
{cmd:~/.datalib/catalogs.yaml} can add more or replace any of them.

{synoptset 12 tabbed}{...}
{synopthdr:short}
{synoptline}
{synopt:{cmd:wb}}World Bank Microdata Library — {it:default entry}; needs an API key{p_end}
{synopt:{cmd:ihsn}}IHSN Central Catalog — no authentication{p_end}
{synopt:{cmd:erf}}Economic Research Forum{p_end}
{synopt:{cmd:fao}}Food and Agriculture Organization{p_end}
{synopt:{cmd:india}}Government of India{p_end}
{synoptline}

{pstd}
All five were reachable when the registry was written; {cmd:wb}, {cmd:ihsn},
{cmd:erf} and {cmd:fao} answered when this help page was last verified
(2026-08-16), and {cmd:india} did not respond from the network used. Every
entry but {cmd:wb} is flagged {it:metadata only}: the catalogue serves records
freely, while the microdata behind them is reached through the producer's own
request or licence route.

{pstd}
{bf:The microdata has no direct-download step, and that is the API's shape,
not an omission here.} The {cmd:data_files} endpoint returns each file's name,
description and case/variable counts; it does {it:not} return a download URL,
a size or a MIME type on any deployment tested. So for the {it:data},
{cmd:nada} takes you as far as knowing exactly which record and which file you
want — after that the producer's terms decide how you get it.

{pstd}
{bf:The documentation is different, and it really does download.}
{cmd:nada docs} lists the questionnaires, technical reports and tabulations
attached to a record, and each filename is a live link: verified 2026-08-16,
those URLs return HTTP 200 with {cmd:content-disposition: attachment}, no
login, and exactly the byte count they declare. This is the only endpoint in
the API for which that is true.


{pstd}
{cmd:docs} additionally returns, for each document {it:k} (all of them, up to
50 — a documentation list is a handful, not the hundreds a file list can run
to, so the usual first-five cap does not apply):

{synoptset 28 tabbed}{...}
{synopt:{cmd:r(n_resources)}}number of documents{p_end}
{synopt:{cmd:r(filenames)}}every filename, as a quoted list ready for {cmd:foreach}{p_end}
{synopt:{cmd:r(res_}{it:k}{cmd:_filename)}}file name{p_end}
{synopt:{cmd:r(res_}{it:k}{cmd:_url)}}the download URL{p_end}
{synopt:{cmd:r(res_}{it:k}{cmd:_title)}}document title{p_end}
{synopt:{cmd:r(res_}{it:k}{cmd:_type)}}e.g. {cmd:Document, Questionnaire [doc/qst]}{p_end}
{synopt:{cmd:r(res_}{it:k}{cmd:_format)}}MIME type{p_end}
{synopt:{cmd:r(res_}{it:k}{cmd:_size)}}bytes{p_end}


{title:Examples}

{pstd}
Each of these was run against the live catalogue on 2026-08-16 and the row
counts below are what came back.

{pstd}Save the full DDI metadata for a survey{p_end}
{phang2}{cmd:. nada study, catalog(ihsn) idno(BRA_2025_WBES_v01_M) saving(wbes_2025) metaformat(ddi)}{p_end}

{pstd}The fact sheet for one record{p_end}
{phang2}{cmd:. nada study, catalog(ihsn) idno(BRA_2025_WBES_v01_M)}{p_end}

{pstd}List a record's documentation, with clickable downloads{p_end}
{phang2}{cmd:. nada docs, catalog(ihsn) idno(BRA_2025_WBES_v01_M)}{p_end}

{pstd}Loop over every document the record carries{p_end}
{phang2}{cmd:. nada docs, catalog(ihsn) idno(BRA_2025_WBES_v01_M)}{p_end}
{phang2}{cmd:. local fns `"`r(filenames)'"'}{p_end}
{phang2}{cmd:. foreach f of local fns {c -(}}{p_end}
{phang2}{cmd:.     display as text "`f'"}{p_end}
{phang2}{cmd:. {c )-}}{p_end}

{pstd}Search one country and year — 2 records{p_end}
{phang2}{cmd:. nada list, catalog(ihsn) ctry(BRA) year(2025)}{p_end}

{pstd}Free-text search — 33 records{p_end}
{phang2}{cmd:. nada list, catalog(ihsn) sk(Brazil enterprise)}{p_end}

{pstd}Every matching page rather than the first, bounded{p_end}
{phang2}{cmd:. nada list, catalog(ihsn) sk(household budget) all max_rows(500)}{p_end}

{pstd}The files one record carries{p_end}
{phang2}{cmd:. nada files, catalog(ihsn) idno(BRA_2025_WBES_v01_M)}{p_end}

{pstd}The same record named through the grammar instead of the identifier{p_end}
{phang2}{cmd:. nada files, catalog(ihsn) ctry(BRA) year(2025) survey(WBES) vm(v01)}{p_end}

{pstd}A different catalogue — the same two verbs{p_end}
{phang2}{cmd:. nada list, catalog(fao) ctry(AFG)}{p_end}

{pstd}
Walking from a search to a file list is the normal path: {cmd:list} fills
{cmd:dtlb_apicatalog} with one row per record including its {cmd:idno}, and that
{cmd:idno} is what {cmd:files} takes.

{phang2}{cmd:. nada list, catalog(ihsn) sk(Brazil enterprise)}{p_end}
{phang2}{cmd:. frame dtlb_apicatalog: list idno title in 1/5, noobs}{p_end}
{phang2}{cmd:. nada files, catalog(ihsn) idno(BRA_2025_WBES_v01_M)}{p_end}
{phang2}{cmd:. frame dtlb_files: list file_id file_name case_count var_count, noobs}{p_end}


{title:Data responsibility}

{pstd}
See {help datalib##legal:data responsibility and legal notices}. Metadata
retrieved from a catalogue remains subject to that catalogue's and the data
producer's terms of use.


{title:Also see}

{psee}
Manual:  {helpb datalib}, {helpb _dtlb_catalog}, {helpb _dtlb_catalogregistry}
{p_end}
