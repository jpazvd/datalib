{smcl}
{hline}
{help datalib}{right:Version 2.3.0}
{right:Date: 2026-12-17}
{hline}

{title:Title}
{p2colset 9 24 22 2}{...}
{p2col :_dtlb_load}{hline 1} Data Loading and Processing Utility.{p_end}
{p2colreset}{...}

{title:Syntax}
{p 6 16 2}{cmd:_dtlb_load} [varlist] {cmd:,} {cmd:country(string)} {cmd:year(string)} {cmd:survey(string)} [{cmd:MODule(string)} {cmd:filename(string)} {cmd:MASter} {cmd:adaptation} {cmd:LATest} {cmd:collection(string)} {cmd:harmonization(string)} {cmd:va(string)} {cmd:vm(string)} {cmd:WRK} {cmd:DEBUG} {cmd:data} {cmd:doc} {cmd:programs} {cmd:NOMerge} {cmd:cross(A B)} {cmd:NOWARNing} {cmd:clear}]{p_end}

{title:Description}
{pstd}{cmd:_dtlb_load} is designed to facilitate the loading, processing, and merging of survey data modules across different countries and years. The utility provides options to select specific surveys, modules, and collections, with default settings for common use cases. It allows for the navigation of folder structures in the datalib repository and supports handling of master and adaptation files.{p_end}
{pstd}{cmd:_dlw}, its old name, was removed in 2.2.0; call {cmd:_dtlb_load}, or {cmd:datalib load}.{p_end}

{title:Options}
{synoptset 27 tabbed}{...}
{synopthdr:Options}
{synoptline}
{synopt:{opt country(string)}}Specifies the country code for which the data is to be processed. This option is required.{p_end}
{synopt:{opt year(string)}}Specifies the survey year. If not specified, the latest available year is used by default.{p_end}
{synopt:{opt survey(string)}}Specifies the survey name. If not specified, the latest available survey for the selected country and year is used.{p_end}
{synopt:{opt MODule(string)}}Specifies the data modules to be loaded. If not specified, all available modules are selected -- for an adaptation of a registered collection (HLT, IPUMS) whose vintage has no {cmd:module_schema:} block, the collection registry's {bf:default} modules that the vintage has, in registry order -- every module for HLT, {cmd:hh} and {cmd:hl} for IPUMS. The absent ones are named in one note, for example {cmd:note: the IPUMS registry loads 2 modules by default; this vintage has 1 (hh). Not found: hl.}, and the vintage's other registry modules in a second, for example {cmd:note: the IPUMS default is hh hl; this vintage also has ch fs wm mn, loaded only when you name them.} IPUMS loads only {cmd:hh} and {cmd:hl} because its person modules side by side share variables -- {cmd:serial}, {cmd:psu}, the interview dates -- and a join keeps the first module's values; name {cmd:ch}, {cmd:fs}, {cmd:wm}, {cmd:mn} or {cmd:bh} in {opt module()} to load them. None present is error 601, and modules named in {opt module()} are never trimmed: a missing one is an error. A vintage deposited without a module holds one {it:stem}{cmd:.dta} and no {it:stem}{cmd:_}{it:module}{cmd:.dta}: with no {opt module()}, that file is loaded, and {cmd:r(modules)} is empty; a vintage holding neither is error 601. Each of these errors 601 goes on to list the {cmd:.dta} files the vintage's {cmd:Data/Stata} does hold, ten at most, and when one of them is neither {it:stem}{cmd:.dta} nor {it:stem}{cmd:_}{it:module}{cmd:.dta}, so that no {opt module()} opens it, names the call that does: {cmd:filename(}{it:file}{cmd:) data} (since 2.3.0). See {help _dtlb_load##join:How modules are joined}.{p_end}
{synopt:{opt filename(string)}}Specifies the filename to be used when loading data. If not specified, a filename is constructed based on other options. With {opt data}, opens the file of that name in the vintage's {cmd:Data/Stata}, as it is: the way to load a file filed under its producer's name ({cmd:AFHR70FL.DTA}), which no {opt module()} opens.{p_end}
{synopt:{opt MASter}}Require a master vintage, refusing the adaptation fallback. Master is the default, so this option's job is to make the absence of one an error rather than a silent substitution. Cannot be combined with {opt adaptation}, {opt collection()} or {opt harmonization()}.{p_end}
{synopt:{opt adaptation}}Indicates that the program should check for adaptation files. This option is optional.{p_end}
{synopt:{opt LATest}}Indicates that the program should use the latest available survey if the year is not specified.{p_end}
{synopt:{opt collection(string)}}Specifies the collection name. If not specified, a default collection is used based on the selected survey.{p_end}
{synopt:{opt harmonization(string)}}Specifies the harmonization method to be applied. This option is optional.{p_end}
{synopt:{opt va(string)}}Specifies the adaptation vintage. This option is optional and relevant only if {cmd:adaptation} is specified. Omitted, the latest adaptation of the chosen master in the chosen collection loads; see {help _dtlb_load##vintres:Vintage resolution}.{p_end}
{synopt:{opt vm(string)}}Specifies the master vintage. Optional on every load: omitted, the latest master present is chosen and announced. On an adaptation it names the master the adaptation hangs off. See {help _dtlb_load##vintage:Vintage resolution}.{p_end}
{synopt:{opt DEBUG}}Enables noisy output for debugging purposes. This option is optional.{p_end}
{synopt:{opt data}}Specifies that the data should be loaded from the specified file.{p_end}
{synopt:{opt doc}}Without {opt filename()}, lists the vintage's {cmd:Doc} folder, the files of its sub-folders included as paths relative to it ({cmd:Reports/report.pdf}; since 2.3.0), and loads nothing: the count, then each file as a link that opens it ({cmd:describe using} for a {cmd:.dta}, the Viewer for text, the operating system for a PDF and the rest), as {helpb datalib_api##files:datalib files} lists a section. A file that has a provenance sidecar ({it:file}{cmd:.provenance.json}) is followed by a {cmd:[provenance]} link that opens it in the Viewer; the sidecars themselves are not listed or counted. Returns {cmd:r(n)}, {cmd:r(dir)} and {cmd:r(section)} ({cmd:Doc}). With {opt filename()}, opens that file.{p_end}
{synopt:{opt programs}}As {opt doc}, for the {cmd:Programs} folder.{p_end}
{synopt:{opt NOMerge}}Loads the base module alone instead of joining the modules selected -- the finest declared module, or on the registry join the first person module requested (else the birth module, else the first household one) -- and names the others in a note.{p_end}
{synopt:{opt cross(A B)}}Loads exactly two declared modules and pairs each record of one with each record of the other that shares its parent, instead of merging them. Use it where {opt module()} would merge: the two modules describe different characteristics of the same parent unit, and the question needs one row per pair. Refused with {opt filename()} (which skips module resolution, so there are no declared modules to pair), and refused when the two named modules are the same, are undeclared, or stand in an ancestor-descendant relationship. Sets {cmd:_dta[datalib_cross]}.{p_end}
{synopt:{opt NOWARNing}}Suppresses the join report. The report is printed by default and this turns it off, not the other way round: a join the user cannot see is a join they cannot check, and a silent merge that quietly returned the wrong shape is the failure this command exists to prevent.{p_end}
{synopt:{opt clear}}Clears existing data from memory before loading new data. This option is optional.{p_end}
{synoptline}

{title:Examples}

{p 6 16 2}Loads the latest vintage of the Arcadia 2015 household survey:{p_end}
{p 8 12}{stata "_dtlb_load , country(XAA) survey(XHS)"}{p_end}

{p 6 16 2}Loads one module of that survey and opens its documentation:{p_end}
{p 8 12}{stata "_dtlb_load , country(XAA) year(2015) survey(XHS) module(roster) doc"}{p_end}

{p 6 16 2}Loads and processes data with debugging output enabled:{p_end}
{p 8 12}{stata "_dtlb_load , country(XAA) year(2015) survey(XHS) DEBUG"}{p_end}

{title:Saved Results}
{pstd}{cmd:_dtlb_load} saves the following in {cmd:r()}:{p_end}
{synoptset 20 tabbed}
{synopthdr:Results}
{synoptline}
{synopt:{cmd:r(filename}{it:i}{cmd:)}}filename of the {it:i}th module loaded ({cmd:r(filename1)}, {cmd:r(filename2)}, ...){p_end}
{synopt:{cmd:r(data}{it:i}{cmd:)}}path of the {it:i}th data file loaded{p_end}
{synopt:{cmd:r(doc}{it:i}{cmd:)}}path of the {it:i}th documentation file{p_end}
{synopt:{cmd:r(programs}{it:i}{cmd:)}}path of the {it:i}th program file{p_end}
{synopt:{cmd:r(harmonization)}}harmonization file name{p_end}
{synopt:{cmd:r(modules)}}the modules resolved{p_end}
{synopt:{cmd:r(mergeplan)}}the join performed; {cmd:r(mergespec_source)} how the declarations were found{p_end}
{synopt:{cmd:r(base)}}the finest module; {cmd:r(unit)} its unit ({cmd:pair} under {opt cross()}){p_end}
{synopt:{cmd:r(kind)}}{cmd:master} or {cmd:adaptation}; {cmd:r(collection)} the family on an adaptation{p_end}
{synopt:{cmd:r(n_modules)}}modules joined; {cmd:r(rows_}{it:module}{cmd:)} rows in each{p_end}
{synopt:{cmd:r(harmonization)}}Harmonization file name{p_end}
{synoptline}

{title:Authors}
{p 4 4 2}Joao Pedro Azevedo, UNICEF (jpazevedo@unicef.org){p_end}
{p 4 4 2}Minh Cong Nguyen, World Bank{p_end}

{title:Version}
{p 4 4 2}1.4.0{p_end}

{title:Date}
{p 4 4 2}2024-08-18{p_end}


{marker join}{...}
{title:How modules are joined}

{pstd}Each module's structure comes from the first of these that answers, the
same order in the Stata, R and Python legs:{p_end}

{phang2}1. {cmd:module_schema:} in the vintage's {cmd:datalib.yaml};{p_end}
{phang2}2. {cmd:datalib_*} characteristics on the module's {cmd:.dta};{p_end}
{phang2}3. the {bf:collection registry} ({cmd:collections.yml}, see
{helpb _dtlb_modspec}), for an adaptation of a registered collection -- HLT or
IPUMS -- none of whose requested modules declares anything by 1 or 2;{p_end}
{phang2}4. the legacy household/person key families, for masters and
unregistered collections.{p_end}

{pstd}1, 2 and 4 are joined by {helpb _dtlb_mergeplan}'s planner: the finest
module is the base, each ancestor attaches {cmd:m:1}, base rows are kept. 3 is
the contract join of the collection registry ({helpb _dtlb_mergeplan}{cmd:, collection()}):
for HLT, {cmd:hhmembers}' {cmd:hh_line_number} is read as {cmd:line_number},
person modules chain {cmd:1:1} on {cmd:svy_id cluster_id household_id line_number},
then {cmd:household} attaches {cmd:m:1} on {cmd:svy_id cluster_id household_id};
both joins are outer, so a household with no interviewed person is a row. For
IPUMS the keys are {cmd:sample cluster hhno [line_number]}, each person module's
own line variable read as {cmd:line_number} ({cmd:hl} {cmd:lineno}, {cmd:ch} and
{cmd:fs} {cmd:linech}, {cmd:wm} {cmd:linewm}, {cmd:mn} {cmd:linemn}); the birth
history {cmd:bh} is one row per birth, keyed by {cmd:linenobh} as well, loads
alone or with {cmd:hh} attached {cmd:m:1}, and is refused next to a person
module (error 198). Keys are checked per module before anything is joined. {cmd:r(mergespec_source)} is
{cmd:registry} on that path, and {opt cross()} is refused there: the registry
declares no parent to pair on.{p_end}

{pstd}Every module load adds {cmd:ctrycode} and {cmd:year} when the data does not
carry them already; values are never altered by the planner or the registry
join.{p_end}

{pstd}{bf:IPUMS serial is a record counter.} The IPUMS syntax sets {cmd:serial}
to {cmd:_n-1} in each file separately, so it numbers rows and identifies
nothing: joined on {cmd:sample serial}, the children of BLR 2019 MICS land on
other households, 3,544 of 3,544. Its values are left as they are, and an IPUMS
load says so in one line:{p_end}

{phang2}{cmd:note: serial is a record counter (each IPUMS file numbers its own rows), not an identifier: never join on it. IPUMS households are identified by sample cluster hhno.}{p_end}

{marker vintres}{...}
{title:Vintage resolution}

{pstd}{opt vm()} and {opt va()} name the master and adaptation vintage. For {opt vm()},
all of {cmd:1}, {cmd:01}, {cmd:v01} and {cmd:V01} mean the same thing, as do {cmd:wrk},
{cmd:WRK}, {cmd:vwrk} and {cmd:vWRK} for the working vintage.{p_end}

{pstd}With {opt vm()} omitted the {bf:latest} vintage loads and is announced, so a log
records which delivery produced the numbers. A folder named {cmd:{it:..}_vWRK_M} is the
{bf:working vintage} — the delivery before a public release. It wins the default, but
never overrides an explicit {opt vm()}; pass {opt wrk} to override deliberately. See
{helpb datalib##vintages:datalib}.{p_end}

{pstd}With {opt va()} omitted the latest adaptation vintage {bf:of the chosen master in the chosen collection} loads. A survey folder can hold several collections (HLT and IPUMS, say), each numbering its own vintages, and adaptations of several masters; the vintages of the others are never considered. When no master is named, the survey folder holds adaptations of more than one master or collection, and a master loads, one line names each: {cmd:Adaptation vintages available: HLT v01 (master v02), IPUMS v01 (master v02).}{p_end}

{title:Saved results (vintage)}

{synoptset 26 tabbed}{...}
{synopt:{cmd:r(vintage)}}the vintage actually loaded{p_end}
{synopt:{cmd:r(vintage_source)}}how it was chosen: {cmd:explicit}, {cmd:latest}, {cmd:wrk-default} or {cmd:wrk-forced}{p_end}
{synopt:{cmd:r(mastervintages)}}every master vintage in the survey folder, published and working{p_end}
{synopt:{cmd:r(adaptationvintages)}}the adaptation vintages of the chosen master in the chosen collection, sorted and without repeats; on a master load, every adaptation vintage in the survey folder{p_end}
{synoptline}

{pstd}The two lists are populated whenever the corresponding vintage was left to the
command, so a script can branch on what exists rather than guess.{p_end}

{title:Also see}

{psee}
Supplementary functions: {helpb datalib} {helpb _dtlb_load} {helpb _dtlb_mkdir} {helpb _dtlb_ctrycheck} {helpb _dtlb_svycheck} {helpb _dtlb_vcheck} {helpb _dtlb_adaptcheck}
{p_end}