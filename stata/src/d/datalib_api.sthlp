{smcl}
{hline}
{cmd:help datalib_api}{right:Version 2.3.0}
{right:Authors: Joao Pedro Azevedo and Minh Cong Nguyen}
{right:Date: 2026-12-10}
{hline}

{title:Title}

{p2colset 5 24 26 2}{...}
{p2col:{bf:datalib_* API}}Contract v1 -- the shared datalib function surface{p_end}
{p2colreset}{...}

{title:Description}

{pstd}
The {cmd:datalib_*} commands are the Stata face of the language-neutral datalib
contract (also implemented in R and Python -- same names, same semantics; see
{it:config/surface.yml} (every option of every public command, in all three
languages, enforced by a test) and {it:00_documentation/taxonomy.md} (the
folder and naming specification)).
inputs are case-normalized once, matching is exact, vintages are numeric
("latest" = numeric maximum), loaders never mutate data (module loads add only the
provenance columns; a {cmd:filename()} load is returned exactly as stored), and the
library root
resolves, in {cmd:datalib root}, from {opt root()} -> {cmd:${datalib}} -> env
{cmd:DATALIB_ROOT} -> {cmd:user_config.yml} -> {cmd:datalib_config.yml}, and only
if all five are empty does it fall back to on-disk discovery and then a demo
library you have built, announcing which it used. The {cmd:datalib_*} commands
below read {opt root()} (or {opt library()} where they take it), then
{cmd:${datalib}}, then {cmd:DATALIB_ROOT}, and not the configuration files:
{cmd:datalib config}, or a call to the front door, fills {cmd:${datalib}} from
them first.
The optional {cmd:datalib:} key is read by {cmd:datalib root} itself, from
{cmd:~/.config/user_config.yml} first and {cmd:~/.config/datalib_config.yml}
second -- no startup profile and no prior {helpb getuserconfig} call is needed.
Because it is stage 4/5, {cmd:datalib root} uses a configured root only when the
global and the {cmd:DATALIB_ROOT} environment variable are both empty; the front
door, which fills the global from the file first when it is empty, does not
wait for {cmd:DATALIB_ROOT} (see {help datalib##root:help datalib}). Separately,
{cmd:datalib_config.yml} alone may carry a {cmd:libraries:} block naming
additional archives by alias; that block is never read from
{cmd:user_config.yml}.

{title:Commands}

{p2colset 5 26 28 2}{...}
{marker resolve}{...}
{p2col:{cmd:datalib resolve}}Resolve (country, year, survey, kind, collection,
vintages) -> vintage folder and section paths. Pure; the conformance-critical
path algebra. Returns {cmd:r(vintage_folder)}, {cmd:r(file_stem)},
{cmd:r(data_stata)}, {cmd:r(data_original)}, {cmd:r(data_dat)}, {cmd:r(doc)},
{cmd:r(programs)}, resolved
{cmd:r(master_version)}/{cmd:r(adaptation_version)}, ...{p_end}
{marker catalog}{...}
{p2col:{cmd:datalib catalog}}The saved catalogue -> dataset in memory (requires
{opt clear}): one row per survey-vintage with country, year, survey, kind,
vintages, collection, folders, then {cmd:relpath}, {cmd:abspath} (the folder
on this machine), {cmd:has_yaml}, {cmd:producer}, {cmd:license} and
{cmd:modules}. It reads the copy saved beside the library, or this user's copy
when the library is out of reach, and never scans (since 2.2.0; before, it
scanned every time): with no saved copy it stops with error r(601) and names
{cmd:datalib catalog, clear refresh}, which scans, saves and reads. A copy
its sidecar does not describe -- its rows, bytes or walk id, or, where Stata
has Python, its SHA-256 -- is refused, error r(459). {opt using(file.csv)}
reads a catalogue saved anywhere, also on another machine, and finds the
library here: {opt root()} first, when it holds the same library, then the
root the copy records, by its id, its network address or the
{cmd:libraries:} block of the configuration (see {helpb _dtlb_catalog}).
{opt country()} keeps one country. {cmd:char _dta[datalib_*]} records the
walk, machine, library and the root used. {cmd:r(n)}, {cmd:r(source)},
{cmd:r(age_days)}, {cmd:r(root)}, {cmd:r(by)}, {cmd:r(walk_id)}.{p_end}
{marker countries}{...}
{p2col:{cmd:datalib countries}}{cmd:r(countries)} (sorted), {cmd:r(n)}.{p_end}
{marker surveys}{...}
{p2col:{cmd:datalib surveys}}Survey folders for a country; {cmd:r(surveys)},
{cmd:r(latest_year)}, {cmd:r(latest_survey)}, {cmd:r(n)}.{p_end}
{marker vintages}{...}
{p2col:{cmd:datalib vintages}}{cmd:r(masters)} (integers), {cmd:r(latest_master)},
{cmd:r(adaptations)} ({it:COLLECTION:vm:va} triples), {cmd:r(has_master)},
{cmd:r(has_adaptation)}. {opt library()} is accepted as well as {opt root()}
(since 1.16.3), as {cmd:datalib study} and {cmd:datalib list} accept it. Since
1.16.3 it also {it:shows} the vintages: after the one-line count, one row per
vintage -- masters by version, then each collection's adaptations by master and
adaptation version. The name is a link to {helpb datalib_study:datalib study}
on that vintage; after it, {cmd:[files]}, {cmd:[doc]} and {cmd:[programs]} are
links to {cmd:datalib files} on {cmd:Data/Stata}, {cmd:Doc} and {cmd:Programs},
each shown only when that section holds files (provenance sidecars not
counted; {cmd:Doc} and {cmd:Programs} with their sub-folders, since 2.3.0). {cmd:latest} marks the latest master -- the highest {cmd:vM} -- and,
for each collection, the latest adaptation: the one on the highest master
version, then the highest adaptation version on it, so {cmd:v02_M_v01_A}
is later than {cmd:v01_M_v03_A}. (A load that names no {opt vm()} looks for the
adaptation under the latest master only; see
{help datalib##adaptvintages:Adaptation vintages}.) Stata stops reading SMCL
past 825 characters of one line, and renders a {cmd:{c -(}stata{c )-}} link only while
its command is at most 253 characters, so on a long root a row drops
{cmd:[programs]}, then {cmd:[doc]}, then {cmd:[files]}; a name whose own link
would pass 253 characters is printed as plain text. Rows also fit
{cmd:c(linesize)}. {opt nolist} prints the count line alone;
{cmd:quietly datalib vintages} prints nothing. r() is unchanged.{p_end}
{marker adaptations}{...}
{p2col:{cmd:datalib adaptations}}Unique adaptation collections;
{cmd:r(collections)}, {cmd:r(n)} (empty when none).{p_end}
{marker files}{...}
{p2col:{cmd:datalib files}}List files in a resolved vintage section
({opt section(data|data-original|data-r|data-other|data-dat|doc|programs)};
{cmd:data-dat} is {cmd:Data/dat}, original data supplied as fixed-width
{cmd:.dat} files, such as IPUMS MICS extracts; it sits on the master, so pass
{opt kind(master)}), optionally
filtered with {opt pattern()} (e.g. {cmd:pattern(*.dta)}), matched without
regard to case; names come back as stored, also on Windows (since 1.16.1); a
missing section directory is an empty listing, not an error. Since 2.3.0
{cmd:doc} and {cmd:programs} include their sub-folders, as the folder
convention files documents in {cmd:Doc/Questionnaires}, {cmd:Doc/Reports} and
{cmd:Doc/Technical}: a file there comes back as a path relative to the
section, such as {cmd:Reports/report.pdf}, the folder's own files first, then
each sub-folder in turn; {opt pattern()} is matched on the file's own name, so
{cmd:pattern(*.pdf)} finds the PDFs at any depth. The data sections are flat
and list their top level. {cmd:r(files)},
{cmd:r(dir)}, {cmd:r(n)}. Since 1.16.2 it also {it:shows} the files: the count,
then up to 50 names, one per line, each a link that opens the file --
{cmd:describe using} for a {cmd:.dta}; the Viewer for {cmd:.do}, {cmd:.log},
{cmd:.csv}, {cmd:.txt} and other text; the operating system for {cmd:.pdf},
{cmd:.docx}, {cmd:.zip}, {cmd:.dat} and the rest ({cmd:.dat} extracts can be
too large for the Viewer). More than 50 files end in a line {it:... N more};
{cmd:r(files)} still holds them all. Provenance sidecars are never listed or
counted; since 1.16.3 a file that has one ({it:file}{cmd:.provenance.json})
is followed by a {cmd:[provenance]} link that opens the sidecar in the Viewer.
The link is left out where it would not fit the row (a long path or a narrow
window); the file's own link stays. {opt nolist} prints the count alone, and {cmd:quietly datalib files}
prints nothing. The same listing is printed by {cmd:datalib, ... doc} and
{cmd:datalib, ... programs}.{p_end}
{marker load}{...}
{p2col:{cmd:datalib load}}Load (and merge) modules -- thin wrapper over the
{cmd:_dtlb_load} engine with contract argument names: {opt modules()},
{opt kind(master|adaptation)}, {opt collection()}, {opt master_version()},
{opt adaptation_version()}, {opt nomerge}, {opt root()}. Also accepts
{opt filename()} to load one named file instead of registry modules,
{opt clear} to replace the data in memory, and {opt debug} for verbose
output. An adaptation of a registered collection (HLT, IPUMS) that declares
nothing about its modules is joined on the collection registry's keys, as in
the R and Python legs: for HLT, {cmd:hhmembers}' {cmd:hh_line_number} is read as
{cmd:line_number}, person modules chain {cmd:1:1} on
{cmd:svy_id cluster_id household_id line_number}, {cmd:household} attaches
{cmd:m:1} on {cmd:svy_id cluster_id household_id}, both outer; {cmd:ctrycode}
and {cmd:year} are added when absent. With {opt modules()} omitted it loads
the registry's modules the vintage has and names the absent ones in a note;
none present is error 601. See
{help _dtlb_load##join:how modules are joined}.{p_end}
{p2col:{cmd:datalib create}}Create (or, by default, only report) a vintage
folder tree -- plan {cmd:default}:
{it:Data/}{c -(}{it:Original,Stata,SPSS,R,Other}{c )-}{it:, Doc/}{c -(}{it:Questionnaires,Reports,Technical}{c )-}{it:,}
{it:Programs}. {opt plan()} selects {cmd:default}, {cmd:ihsn2014} or {cmd:minimal};
{opt data()} and {opt doc()} vary one axis each. The plan is defined once in
{it:config/folderplan.yml}. Without {opt create} it is side-effect-free.{p_end}
{p2col:{cmd:datalib config}}Mostly an alias of {helpb getuserconfig}: reads the
configuration files and publishes the per-operator globals (including
{cmd:${datalib}} from the optional {cmd:datalib:} key). {opt create} writes a
block if you have none; {opt edit} opens the file. These options are handled
here rather than passed through: {opt list} prints a full report -- every
configuration file found and which one wins, the libraries this machine knows,
the catalogue cache and the integrations; {opt libraries} returns the declared
{cmd:libraries:} block as data ({cmd:r(n)}, {cmd:r(file)}, frame
{cmd:dtlb_cfglibs}); {opt clearcache} empties the per-user catalogue mirror;
{opt retryvolumes} forgets volumes recorded unreachable; {opt libraryid}
[{opt root()}] gives an existing library an id, once, and {opt libraryid new}
gives a copied library an id of its own. {opt open()} opens a
folder in the file browser. The plain read never writes.{p_end}
{p2col:{cmd:datalib root}}Resolve the library root in the Stata precedence
order ({opt root()} -> {cmd:${datalib}} -> env {cmd:DATALIB_ROOT} ->
{cmd:user_config.yml} -> {cmd:datalib_config.yml}); returns
{cmd:r(root)}, {cmd:r(source_stage)}, {cmd:r(descended)}; {opt set} also fills
{cmd:${datalib}}. By default this is pure candidate selection, as in R and
Python: the first candidate present wins and the disk is never touched. Stata
returns the candidate as a literal string; R normalises it and Python returns a
{cmd:Path}, so the three agree on the resolved directory, not on its spelling. {opt find}
opts into Stata-only disk resolution -- a
candidate may name the library {it:or} the folder holding it
({it:cand}{cmd:/datalib} first, {cmd:r(descended)}=1), a directory that is not a
library is refused ({cmd:_dl_islib}), a configured-but-missing root is an error
rather than being substituted, and, only when stages 1-5 yield nothing at all, a library is discovered on disk
-- the working directory and its ancestors, then the operator's home
({cmd:r(source_stage)}={cmd:discovered}), then a demo library you have built
({cmd:demo}; none ships with the package). Eligibility is decided by
{cmd:_dl_islib}, both stages announce
themselves, neither may fill {cmd:${datalib}}, and discovery is refused
altogether in batch runs. {opt nodiscover} stops after stage 5. {opt find} is what {helpb datalib} uses;
the other wrappers take an exact {opt root()}. See {helpb datalib_root:datalib root}
for every stage and option.{p_end}
{p2col:{cmd:datalib browse}}Deprecated: use {helpb datalib_list:datalib list}
and {helpb datalib_study:datalib study}. It still works, and says so once per
session ({opt nowarning} silences the note). Navigation one level at a time:
the countries, then a country's surveys ({opt country()}), then a survey's
vintages ({opt survey()}, {opt year()}); {opt search()} filters,
{opt library()} names the library, {opt rescan} reads it again and
{opt nolinks} prints without clickable links. Returns {cmd:r(depth)},
{cmd:r(hidden)}, {cmd:r(nrows)} and {cmd:r(ncols)}.{p_end}
{p2colreset}{...}

{title:Examples}

{phang}{stata datalib_countries}{p_end}
{phang}{cmd:. datalib resolve, country(ZWE) year(2019) survey(MICS) collection(HLT)}{p_end}
{phang}{cmd:. datalib load, country(ZWE) year(2019) survey(MICS) collection(HLT) modules(household adult children) clear}{p_end}
{phang}{cmd:. datalib catalog, clear}{p_end}
{phang}{cmd:. datalib catalog, clear refresh}{p_end}
{phang}{cmd:. datalib catalog, clear using("//server/share/lib/.datalib/catalog.csv") root("L:/lib")}{p_end}

{title:Conformance}

{pstd}
Run the Stata suites with {cmd:do qa/run_tests.do} from the repository root; it
drives every suite and appends the result to {it:qa/test_history.txt}. The
acceptance leg installs the package as a user receives it:
{cmd:powershell -File qa/verify_install.ps1}. See {it:qa/TESTING_GUIDE.md}.

{pstd}
{cmd:datalib load} and {cmd:datalib catalog} reach real microdata. See
{help datalib##legal:data responsibility and legal notices}.{p_end}

{title:Authors and acknowledgements}

{pstd}{cmd:datalib} is joint work by {bf:Joao Pedro Azevedo} and
{bf:Minh Cong Nguyen}: the contract this API implements -- the folder grammar, the
resolver and the harmonized-adaptation model -- was designed together. These
{cmd:datalib_*} wrappers are the Stata face of it; R and Python implement the same
contract.{p_end}

{pstd}{bf:Citation.} If you use {cmd:datalib} in your research, please cite the
design paper as a draft:{p_end}

{p 8 8 2}Azevedo, Joao Pedro and Nguyen, Minh Cong. {it:Harmonized Microdata Access}
{it:with datalib: A Framework for Survey Data Management in Stata}. 2026.
Unpublished working draft; not submitted or forthcoming. Kept in {it:paper1_sj_stata/} in
{cmd:jpazvd/datalib-dev}.{p_end}

{title:Also see}

{psee}Online: {helpb datalib}, {helpb getuserconfig}{p_end}
