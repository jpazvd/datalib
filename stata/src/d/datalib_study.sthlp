{smcl}
{* *! version 2.3.0  17Dec2026
{vieweralsosee "datalib" "help datalib"}{...}
{vieweralsosee "datalib_browse" "help datalib_browse"}{...}
{vieweralsosee "datalib_whence" "help datalib_whence"}{...}
{vieweralsosee "datalib_api" "help datalib_api"}{...}
{vieweralsosee "nada" "help nada"}{...}
{viewerjumpto "Syntax" "datalib_study##syntax"}{...}
{viewerjumpto "Description" "datalib_study##description"}{...}
{viewerjumpto "Options" "datalib_study##options"}{...}
{viewerjumpto "Empty fields" "datalib_study##empty"}{...}
{viewerjumpto "Examples" "datalib_study##examples"}{...}
{viewerjumpto "Stored results" "datalib_study##results"}{...}
{cmd:help datalib_study}{right:Version 2.3.0}
{hline}

{title:Title}

{p2colset 5 22 24 2}{...}
{p2col :{cmd:datalib study} {hline 2}}What one vintage is, and what you can do with it{p_end}
{p2colreset}{...}

{marker syntax}{...}
{title:Syntax}

{p 8 17 2}
{cmd:datalib study}{cmd:,}
{opt country(ccc)}
{opt year(yyyy)}
{opt survey(name)}
[{it:options}]

{synoptset 26 tabbed}{...}
{synopthdr}
{synoptline}
{syntab:Which vintage}
{synopt:{opt vm(vNN)}}master vintage; defaults to the latest one present{p_end}
{synopt:{opt va(vNN)}}adaptation vintage{p_end}
{synopt:{opt collection(name)}}adaptation collection, e.g. {cmd:IPUMS}{p_end}
{synopt:{opt master}}show the master even when an adaptation was named{p_end}
{synopt:{opt adaptation}}show the adaptation{p_end}

{syntab:Which library}
{synopt:{opt root(path)}}library root; defaults to {cmd:${datalib}}{p_end}
{synopt:{opt library(path)}}the same thing, spelled as the front door spells it{p_end}
{synoptline}
{p2colreset}{...}

{marker description}{...}
{title:Description}

{pstd}
{cmd:datalib study} is a fact sheet for a single vintage: what it is, who
produced it, what modules it declares, what sits beside the data, and what you
can do next. It reads the folder grammar, the vintage's {cmd:datalib.yaml} and
the module declarations. It opens no data and changes nothing in memory.

{pstd}
It is the local mirror of {helpb nada##study:nada study} -- the same screen,
a different source. That is deliberate: one archive is remote and catalogued,
the other is on a drive you can see, and the questions you ask of them are the
same ones.

{pstd}
Three commands answer three different questions and none substitutes for
another. {helpb datalib_browse:datalib browse} shows {it:which vintages exist}.
{cmd:datalib study} describes {it:one of them, before you open it}.
{helpb datalib_whence:datalib whence} reports where the data
{it:already in memory} came from.

{marker options}{...}
{title:Options}

{phang}{opt vm(vNN)} names the master vintage. {cmd:01}, {cmd:v01} and {cmd:1}
are all accepted, as {cmd:_dtlb_idno} accepts them. Omitted, it is the latest
master present -- the numeric maximum, not whichever the filesystem lists
first.

{phang}{opt va(vNN)} and {opt collection(name)} name an adaptation. They go
together: an adaptation folder is identified by both, so naming one without
the other is refused rather than guessed at.

{phang}{opt master} and {opt adaptation} say which of the two you meant.
Naming {opt va()} or {opt collection()} already implies an adaptation;
{opt master} overrides that, which is the only case where the two flags
disagree.

{phang}{opt root(path)} and {opt library(path)} both name the library root.
Every sibling verb spells it {opt root()} and the front door spells it
{opt library()}; both work here so that neither habit is wrong.

{marker empty}{...}
{title:Empty fields are printed, not hidden}

{pstd}
A field the vintage does not declare is shown with nothing after it, rather
than dropped from the display. This is the opposite of what
{helpb nada##study:nada study} does, and it is a deliberate difference.

{pstd}
A remote catalogue is finished: what it did not send, it does not have, and a
blank row would be noise. A local library is being built, often by the person
reading this screen. An empty {cmd:Producer:} is a standing prompt to fill it
in at deposit time; a hidden one is a silent gap. It is the same argument this
package makes for stating what a filter hid rather than quietly showing less.

{pstd}
{cmd:r(has_yaml)} distinguishes "the vintage declares nothing" from "the
vintage has no {cmd:datalib.yaml} at all", which are different problems with
different fixes. The screen says the second once, on the {cmd:Title} row:
{it:no datalib.yaml in this vintage}.

{pstd}
{bf:Module level and keys.} Each module shows the level and keys it declares,
in {cmd:datalib.yaml} or in the {cmd:.dta}'s characteristics. A module of an
adaptation of a registered collection (HLT, IPUMS) that declares nothing takes
the level and keys from the collection registry -- the same ones the loader
joins on -- and the heading says {it:level and keys from the <collection>
registry}. A module with nothing at all says {it:no level or keys declared}.

{pstd}
A registry row shows that module's own keys: {cmd:keys_hh} for a household
module, {cmd:keys_person} for a person module and {cmd:keys_birth} for a birth
module (IPUMS {cmd:bh}, whose keys end in {cmd:linenobh}). Where the registry
names the raw column the loader renames to {cmd:line_number}, the row ends
with it, as in

{phang2}{cmd:ch}{space 4}level {res:person}{space 4}keys {res:sample cluster hhno line_number} (line_number from {res:linech}){p_end}

{pstd}
The key list is the registry's own, so it can be copied into a merge; the
note follows it rather than sitting inside it, because on {cmd:bh}
{cmd:line_number} (the mother's {cmd:linewm}) is not the last key. HLT's
{cmd:hhmembers} reads {cmd:line_number} from {cmd:hh_line_number}. A row that
does not fit the screen continues on the next line, indented.

{pstd}
{bf:Modules, and the other data files.} With no modules declared in
{cmd:datalib.yaml}, the modules are the files in {cmd:Data/Stata} named
{it:idno}{cmd:_}{it:module}{cmd:.dta}: the files that
{cmd:datalib, module()} opens. Any other {cmd:.dta} there, such as a master
filed with its producer's file names, is not a module. It is listed under
{cmd:Other data files}, and its {cmd:Load:} link opens it by name, with
{cmd:filename()} and {cmd:data}. {it:idno}{cmd:.dta} with no module file
beside it is the vintage's data: {cmd:datalib} opens it when no
{cmd:module()} is given, and its link is that call. Until 2.3.0 every
{cmd:.dta} was shown as a module, and the links of these files stopped with
r(601).

{pstd}
{bf:Contents.} Each folder beside the data is counted, provenance sidecars
({it:file}{cmd:.provenance.json}) excluded: {cmd:Data/Stata},
{cmd:Data/Original}, {cmd:Doc}, {cmd:Programs}, and {cmd:Data/dat} (the
fixed-width originals of an IPUMS MICS extract) when the vintage has one.
{cmd:Doc} and {cmd:Programs} are counted with their sub-folders, where the
folder convention files documents ({cmd:Doc/Questionnaires},
{cmd:Doc/Reports}, {cmd:Doc/Technical}, which {helpb datalib_create:datalib create}
makes); the data folders are flat. A
count above zero is a link to {helpb datalib_api##files:datalib files} on that
section, which lists the files, each a link that opens the file. A zero or a
missing folder is plain text. A vintage with no {cmd:Data/Stata} folder is
still shown (it stopped with r(601) before 1.16.3): its modules come only from
{cmd:datalib.yaml}, and with none declared the screen says so. Under
{cmd:Explore:}, {cmd:[Data files]},
{cmd:[Documentation]} and {cmd:[Programs]} are offered only when that section
holds files; {cmd:[Other vintages]} always.

{pstd}
{bf:The links} under {cmd:Explore:} and {cmd:Load:} run over as many lines as
they need. Each replays the full command, and Stata stops reading SMCL once one
line of output passes 825 characters, so a few links go on each line rather
than all of them on one.

{pstd}
{bf:A link longer than Stata can run prints as its label.} A {cmd:{c -(}stata{c )-}}
link works only while the command it replays is at most 253 characters, and a
long library path can push one past that. Such a link shows its label as
plain text, rather than raw markup, and the command can still be typed.

{pstd}
{bf:One field is exempt, and the exception is the rule stated precisely.} The
doctrine covers fields whose absence means {it:unknown} -- and a blank row is
how the gap gets filled. {cmd:synthetic:} is not one: it is a marker whose
absence {it:is} the answer, because a vintage without it holds real data. That
is a complete fact, not a missing one, so the row appears only when the marker
does. Printing it empty would prompt a depositor to declare something they
should never declare.

{marker examples}{...}
{title:Examples}

{pstd}The latest master of a survey:{p_end}
{phang2}{cmd:. datalib study, country(XAA) year(2015) survey(XHS)}{p_end}

{pstd}A particular master vintage:{p_end}
{phang2}{cmd:. datalib study, country(XAA) year(2015) survey(XHS) vm(v01)}{p_end}

{pstd}An adaptation:{p_end}
{phang2}{cmd:. datalib study, country(XAA) year(2015) survey(XHS) vm(v01) va(v01) collection(HCL)}{p_end}

{pstd}Against a library other than the configured one:{p_end}
{phang2}{cmd:. datalib study, country(XAA) year(2015) survey(XHS) library(S:/datalib)}{p_end}

{marker results}{...}
{title:Stored results}

{pstd}{cmd:datalib study} stores the following in {cmd:r()}:{p_end}

{synoptset 20 tabbed}{...}
{p2col 5 20 24 2: Macros}{p_end}
{synopt:{cmd:r(idno)}}the vintage folder name, which identifies it{p_end}
{synopt:{cmd:r(dir)}}its absolute path{p_end}
{synopt:{cmd:r(root)}}the library root it was found under{p_end}
{synopt:{cmd:r(country)}}{cmd:r(year)}, {cmd:r(survey)} -- the coordinates{p_end}
{synopt:{cmd:r(kind)}}{cmd:master} or {cmd:adaptation}{p_end}
{synopt:{cmd:r(vm)}}master vintage; {cmd:r(va)} and {cmd:r(collection)} on an adaptation{p_end}
{synopt:{cmd:r(title)}}{cmd:r(producer)}, {cmd:r(license)} -- as declared, empty when not{p_end}
{synopt:{cmd:r(modules)}}module names: those {cmd:datalib.yaml} declares, else the files named {it:idno}{cmd:_}{it:module}{cmd:.dta}; {cmd:r(n_modules)} counts them{p_end}
{synopt:{cmd:r(other_files)}}the other {cmd:.dta} files in {cmd:Data/Stata}, each in double quotes, {it:idno}{cmd:.dta} first; {cmd:r(n_other_files)} counts them{p_end}
{synopt:{cmd:r(has_yaml)}}1 if the vintage carries a {cmd:datalib.yaml}{p_end}
{synopt:{cmd:r(n_data)}}{cmd:r(n_original)}, {cmd:r(n_doc)}, {cmd:r(n_programs)} -- file counts ({cmd:Doc} and {cmd:Programs} with their sub-folders), {cmd:-1} when the folder is absent{p_end}
{p2colreset}{...}

{pstd}
The {cmd:-1} matters: "Doc holds no files" and "there is no Doc folder" are
different facts and are acted on differently.

{title:Also see}

{psee}
Online: {helpb datalib}, {helpb datalib_browse:datalib browse}, {helpb datalib_whence:datalib whence},
{helpb datalib_api}, {helpb nada}
{p_end}
