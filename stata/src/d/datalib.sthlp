{smcl}
{hline}
{cmd:help datalib}{right:Version 2.2.3}
{right:Author: Joao Pedro Azevedo}
{right:Date: 2026-12-14}
{hline}

{title:Title}
{p2colset 5 27 32 2}{...}
{p2col :datalib}{hline 1} Data Loading and Processing Utility.{p_end}
{p2colreset}{...}

{title:Syntax}

{pstd}{it:Subcommand form} -- run an archive verb:{p_end}
{p 6 19 2}{cmd:datalib} {it:subcommand} [{it:...}]{p_end}

{pstd}{it:Option form} -- query and retrieval:{p_end}
{p 6 19 2}{cmd:datalib} [{cmd:,} {opt library(string)} {opt country(string)}
{opt year(string)} {opt survey(string)} {opt module(string)}
{opt filename(string)} {opt collection(string)} {opt harmonization(string)}
{opt adaptation} {opt master} {opt latest} {opt vm(string)} {opt va(string)}
{opt wrk} {opt data} {opt doc} {opt programs} {opt nomerge}
{opt cross(modA modB)} {opt nowarning} {opt clear} {opt debug}
{opt subfoldr(string)} {opt path(string)} {opt nav}]{p_end}

{pstd}{it:Option-modes} -- walk any folder tree, library grammar not imposed:{p_end}
{p 6 19 2}{cmd:datalib}{cmd:,} {opt explorer} [{opt library(string)} {opt path(string)}
{opt files} {opt nofiles} {opt sizes} {opt maxitems(#)} {opt perpage(#)} {opt page(#)}]{p_end}
{p 6 19 2}{cmd:datalib}{cmd:,} {opt index} [{opt library(string)} {opt path(string)}
{opt dirs} {opt sizes} {opt clear} {opt maxdepth(#)} {opt maxnodes(#)}
{opt pattern(string)} {opt saving(string)} {opt replace}]{p_end}
{p 6 19 2}{cmd:datalib}{cmd:,} {opt index} {opt use} [{opt library(string)} {opt path(string)}
{opt using(file.csv)}] {opt clear}{p_end}

{pstd}Called with no options at all, {cmd:datalib} lists the library -- it runs
{helpb datalib_list:datalib list} and shows the country view. Add {opt nav} to
start interactive navigation from the top instead.{p_end}

{marker subcommands}{...}
{title:Subcommands}

{pstd}{cmd:datalib} {it:subcommand} is the spelling to learn. Each verb is also
callable directly as {cmd:datalib_}{it:subcommand} -- the two do the same thing --
but the verb form is the one this help uses throughout, because it keeps the
surface reading as one command rather than twenty-one. The three verbs
{cmd:get}, {cmd:put} and {cmd:check} are the exception: they are spelled only
through {cmd:datalib} (see {help datalib##verbs:the three verbs}).{p_end}

{pstd}The verbs below are ordered the way you meet them, not alphabetically.
You orient once, then ask the library narrower and narrower questions until you
have named one vintage, then you load it. Each verb in the middle group answers
the question the one above it leaves open.{p_end}

{synoptset 27 tabbed}{...}
{synopthdr:subcommand}
{synoptline}
{syntab:Getting oriented -- once per machine}
{synopt:{helpb datalib_root:root}}find the library, and say which one{p_end}
{synopt:{helpb datalib_config:config}}remember it, so you stop repeating yourself{p_end}
{synopt:{helpb datalib_makelib:makelib}}no library yet? build one to practise on{p_end}

{syntab:Finding what is there -- widest question first}
{synopt:{helpb datalib_browse:browse}}walk the whole library by clicking (deprecated: use {cmd:list}){p_end}
{synopt:{helpb datalib_list:list}}the library as a table: countries, or every vintage{p_end}
{synopt:{helpb datalib_study:study}}what one vintage is, before you open it{p_end}
{synopt:{helpb datalib_api##countries:countries}}which countries it holds{p_end}
{synopt:{helpb datalib_api##surveys:surveys}}...and which surveys, for one country{p_end}
{synopt:{helpb datalib_api##vintages:vintages}}...and which vintages, of one survey{p_end}
{synopt:{helpb datalib_api##adaptations:adaptations}}...and which adaptations, of one vintage{p_end}
{synopt:{helpb datalib_api##files:files}}...and which files, inside one vintage{p_end}
{synopt:{helpb datalib_api##catalog:catalog}}or all of it at once, as a dataset{p_end}

{syntab:Loading}
{synopt:{helpb datalib_api##resolve:resolve}}which folder a specification names, before you commit{p_end}
{synopt:{help datalib##verbs:get}}load it: the same as {cmd:datalib} with its options{p_end}
{synopt:{helpb datalib_api##load:load}}load it by the contract names shared with R and Python{p_end}

{syntab:Afterwards}
{synopt:{helpb datalib_whence:whence}}where the data in memory came from{p_end}

{syntab:Adding to the library}
{synopt:{helpb datalib_create:create}}create the vintage folders to deposit into{p_end}
{synopt:{helpb _dtlb_put:put}}deposit the data in memory into a vintage{p_end}
{synopt:{helpb _dtlb_check:check}}check the library against the naming grammar{p_end}

{syntab:Working copies}
{synopt:{helpb datalib_clone:clone}}copy library files to a local root, each checked against the manifest{p_end}
{synoptline}

{pstd}Eight of these -- {cmd:resolve}, {cmd:countries}, {cmd:surveys},
{cmd:vintages}, {cmd:adaptations}, {cmd:files}, {cmd:catalog} and {cmd:load} --
share one help page, {helpb datalib_api}, because they share one contract. The
links above land on each verb's entry there.{p_end}

{pstd}An unrecognised first token is refused by name rather than reported as an
unknown variable.{p_end}

{marker verbs}{...}
{title:The three verbs: get, put, check}

{pstd}The package reads, deposits and validates, and the three verbs say so in
every language:{p_end}

{p2colset 9 22 24 2}{...}
{p2col :Stata}{cmd:datalib get}, {cmd:datalib put}, {cmd:datalib check}{p_end}
{p2col :R}{cmd:datalib_get()}, {cmd:datalib_put()}, {cmd:datalib_check()}{p_end}
{p2col :Python}{cmd:datalib.get()}, {cmd:datalib.put()}, {cmd:datalib.check()}{p_end}
{p2colreset}{...}

{pstd}{cmd:datalib get} {it:is} the front door: {cmd:datalib get, country(XAA) year(2015) survey(XHS)}
does exactly what {cmd:datalib, country(XAA) year(2015) survey(XHS)} does -- the same
options, defaults, answers and {cmd:r()}, and with no options it lists the library,
as bare {cmd:datalib} does. In R the same is true of {cmd:datalib_get()} and
{cmd:datalib()}, and in Python of {cmd:datalib.get()} and {cmd:datalib()}. It is not
{cmd:datalib load}, which takes the contract names shared with R and Python
({opt kind()}, {opt master_version()}, {opt adaptation_version()}, {opt modules()});
it too loads the latest master unless you name a {opt collection()} or
{opt kind(adaptation)} (see
{help datalib##loaddefaults:what a full specification loads}). Nor is it
{cmd:datalib resolve}, which returns paths and defaults to the HLT
adaptation.{p_end}

{pstd}{cmd:datalib put} runs {helpb _dtlb_put} and {cmd:datalib check} runs
{helpb _dtlb_check}, with the same options and the same {cmd:r()}; both names stay
callable, so scripts written against them keep working.{p_end}

{pstd}The same holds for every subcommand: {cmd:datalib root} runs {cmd:datalib_root},
{cmd:datalib browse} runs {cmd:datalib_browse}, and so on. {cmd:datalib} {it:verb} is
the spelling the help pages teach; the {cmd:datalib_}{it:verb} name is the command
underneath and stays callable. The exceptions are {cmd:index} and {cmd:explorer},
which are options of {cmd:datalib} ({cmd:datalib, index}, {cmd:datalib, explorer})
because they walk folders outside the library grammar.{p_end}

{marker loaddefaults}{...}
{title:What a full specification loads}

{pstd}With {opt country()}, {opt year()} and {opt survey()} given and no kind
named, {cmd:datalib} loads the {bf:latest master vintage} and says which one, so
a do-file's meaning cannot change silently the day someone deposits a newer
delivery.{p_end}

{pstd}{bf:If the survey holds no master at all}, the archive may have received
only the harmonized product. Rather than fail, {cmd:datalib} falls back to the
adaptation -- under three rules, because a master and an adaptation are
different objects and substituting one for the other must never be quiet:{p_end}

{phang}1. {bf:Exactly one} adaptation collection: it is loaded, and the switch
is announced.{p_end}
{phang}2. {bf:More than one}: nothing is loaded. HCL and HLT are different
harmonizations, not versions of one thing, so there is no latest among them --
name the one you want with {opt collection()}.{p_end}
{phang}3. {opt master} {bf:given explicitly}: the fallback is an error. An
explicit request that cannot be honoured is not answered with something
else.{p_end}

{pstd}{bf:What arrived travels in} {cmd:r()}{bf:, not only in the notice.} The
announcement is a message, and a message does not survive {cmd:quietly} or
reach a script. {cmd:r(kind)} is {cmd:master} or {cmd:adaptation};
{cmd:r(collection)} names the harmonization and is empty for a master. Assert on
those.{p_end}

{marker search}{...}
{title:A partial specification is a question}

{pstd}Name only part of a survey -- a country, a year, a survey code, or any
combination short of all three -- and {cmd:datalib} answers with what is
available rather than doing nothing or refusing:{p_end}

{p 8 12}{cmd:. datalib, country(XAA)}{p_end}

{pstd}shows one row per vintage, each carrying a {bf:load} link that runs that
row's exact command. Narrow with {opt year()} or {opt survey()}, or name a
vintage with {opt vm()}.{p_end}

{pstd}{opt master} and {opt adaptation} scope the view rather than selecting a
load, since an incomplete specification has nothing to load: {cmd:datalib,}
{opt adaptation} shows only adaptations.{p_end}

{pstd}The search reads a frame and never the data in memory. Asking what is
available does not cost you your dataset.{p_end}

{pstd}{opt nav} asks for interactive navigation instead, which is what a
scoped call did before this became a search:{p_end}

{p 8 12}{cmd:. datalib, country(XAA) nav}{p_end}

{pstd}Bare {cmd:datalib} lists the library rather than searching it -- that is
not a partial specification but no specification, and there is nothing to
search for. {cmd:datalib, nav} is how you navigate from the top.{p_end}

{marker regimes}{...}
{title:Two navigation regimes}

{pstd}{cmd:datalib} and its subcommands are {it:grammar-bound}: the IHSN folder
convention is imposed, and a folder that does not parse does not exist to them.
That is the guardrail, and it is what makes a vintage citable.{p_end}

{pstd}{opt explorer} and {opt index} are {it:grammar-free}: they walk any tree,
of any shape, and index files of any format. They are spelled as options rather
than subcommands for a concrete reason -- they run {it:before} the library root
is resolved, because resolution applies the very check they exist to bypass. A
subcommand performs an archive verb inside the guardrail; an option-mode runs
{cmd:datalib} itself under different rules.{p_end}

{pstd}{helpb datalib_explorer:explorer} is interactive and loads nothing.
{helpb datalib_index:index} is its batch twin: one row per file, replacing the
data in memory, which is why it takes {opt clear}. A walk is saved; {opt index use}
reads the saved one back without walking, and {opt using()} names an index saved
anywhere, also on another machine (see {help datalib_index##use:Reading it back}).{p_end}

{title:Description}

{pstd}
{cmd:datalib} with no subcommand shows the library as a table -- it runs
{helpb datalib_list:datalib list}, which opens on the {bf:country} view: one row
per country, with how many surveys, how many vintages and how recent. Until 2026-08-20 it opened the
folder navigator, which answered the same question with a column of ISO codes
and a click needed for every question after the first. The navigator is still
there and now has a word: {cmd:datalib, nav}.{p_end}

{pstd}{cmd:datalib} loads, processes and merges survey data modules across
countries and years, and answers questions about what an archive holds.{p_end}

{pstd}What an incomplete call does depends on how incomplete it is, and none of
the three answers is interactive navigation any more:{p_end}

{pstd}- {bf:No specification at all} -- {cmd:datalib} -- lists the library:
{helpb datalib_list:datalib list}, on its default {bf:country} view.{p_end}
{pstd}- {bf:A view or a list filter and nothing else} -- {cmd:datalib, country},
{cmd:datalib, survey}, {cmd:datalib, products}, {cmd:datalib, vintages}, or any
of {cmd:countrycode()}, {cmd:surveycode()}, {cmd:vintage()}, {cmd:kind()},
{cmd:region()}, {cmd:income()}, {cmd:unicefregion()} -- is handed to
{helpb datalib_list:datalib list} unchanged. No subcommand means {cmd:list}.
The plurals {cmd:countries} and {cmd:surveys} work too.{p_end}
{pstd}- {bf:A partial specification} -- {cmd:datalib, country(XAA)} -- searches,
returning a table whose every row loads on click.{p_end}
{pstd}- {bf:A full specification} -- country, year and survey -- loads.{p_end}

{pstd}Interactive folder navigation is still available and is now asked for by
name: {cmd:datalib, nav} from the top, or {cmd:datalib, nav country(CCC)} scoped
to one country.{p_end}
{pstd}The program leverages several subroutines to handle different
tasks:{p_end}
{pstd}- {cmd:_foldernav} handles interactive folder navigation.{p_end}
{pstd}- {cmd:_dtlb_load} loads, processes, and merges survey data modules
based on
the selected parameters.{p_end}
{pstd}- {cmd:_dtlb_mkdir} creates directory structures and manages data
folders
based on specified parameters.{p_end}

{marker root}{...}
{title:Library root}

{pstd}Name the library for a single call with {opt library()}:{p_end}
{p 8 12}{stata "datalib, library(F:/datalib) country(XAA) year(2015) survey(XHS) clear"}{p_end}

{pstd}Or set it once for the session with {helpb datalib_root:datalib root}:{p_end}
{p 8 12}{stata "datalib root, root(F:/datalib) set"}{p_end}

{pstd}{opt library()} resolves through {helpb datalib_root:datalib root} in {opt find}
mode, so a
path that is not a library is refused with an actionable message rather than
failing
later as a bare {it:directory not found}. The resolved root is then published
to
{cmd:${datalib}} — deliberately, not as an oversight: the clickable navigation
links
this command writes carry no {opt library()} option, so the root has to
persist or the
next click would resolve somewhere else. Once a library has been validated in
a
session it is not probed again, which keeps a slow network share off the
critical path
of every call.{p_end}

{pstd}With nothing given at all, {cmd:datalib} resolves the root itself
through the
chain below. It is no longer an error to call {cmd:datalib} before setting
{cmd:${datalib}}. One step comes first: when {cmd:${datalib}} is empty,
{cmd:datalib} runs {helpb getuserconfig}, which fills it from the
{cmd:datalib:} key of your configuration file. So on this command a root in
the configuration file is used ahead of {cmd:DATALIB_ROOT}, and
{cmd:r(source_stage)} reports it as {cmd:global}; {cmd:datalib root} on its
own follows the order below.{p_end}

{pstd}{helpb datalib_root:datalib root} resolves the root from, in order: its own
{opt root()} option, {cmd:${datalib}}, the {cmd:DATALIB_ROOT} environment
variable, then the {cmd:datalib:} key of {cmd:user_config.yml} and of
{cmd:datalib_config.yml} (see {helpb getuserconfig}). It is {opt set} that
copies the answer into the global this command reads. None of these is
required: a configuration file is a convenience, not a prerequisite, and
{cmd:datalib config, create root(}{it:path}{cmd:)} writes one if you want
it.{p_end}

{pstd}With no archive to hand, build a synthetic one and point at it:{p_end}
{p 8 12}{stata "datalib makelib, families(demo) path(mydemo)"}{p_end}
{p 8 12}{stata "datalib root, root(mydemo) set"}{p_end}


{marker vintages}{...}
{title:Vintages, and the working vintage}

{pstd}A survey folder holds one folder per {it:vintage} — one per delivery.
Published
deliveries are numbered {cmd:v01}, {cmd:v02}, … and are immutable once
released. Name
one with {opt vm()}; all of {cmd:1}, {cmd:01}, {cmd:v01} and {cmd:V01} are
accepted.{p_end}

{pstd}{bf:With no} {opt vm()}{bf:, the LATEST published vintage is loaded},
and which one
it was is printed. That matters more than it looks: without the notice, a
do-file's
meaning would change silently the day someone deposits {cmd:v03}, and whoever
reads
the log later could not tell which delivery produced the numbers.{p_end}

{marker adaptvintages}{...}
{title:Adaptation vintages}

{pstd}An {it:adaptation} is a derived product built off a published master:
{cmd:{it:CCC_YYYY_SSSS}_vNN_M_vNN_A_{it:collection}}. It carries its own
vintage
number, named with {opt va()}.{p_end}

{pstd}{opt va()} behaves exactly as {opt vm()} does, and for the same reasons:
the
same four spellings are accepted ({cmd:1}, {cmd:01}, {cmd:v01}, {cmd:V01}),
the
{bf:latest adaptation vintage is loaded when it is omitted}, and the choice is
announced. The two options sit on the same command, so a caller who has
learned one
is entitled to expect the other to behave — until version 1.4.0 {opt va()} had
none of
this, and omitting it built a path with an empty vintage slot.{p_end}

{pstd}One asymmetry is worth knowing, because it follows from what an
adaptation
{it:is}. Adaptations are built off {bf:published} masters, so a working
vintage cannot
have one. If a survey has a {cmd:vWRK} and you ask for an adaptation without
naming a
master, {cmd:vWRK} wins the master default and the folder you are asking for
cannot
exist; {cmd:datalib} says so and lists the published masters, rather than
failing with
a bare "file not found".{p_end}

{title:The working vintage}

{pstd}A folder named {cmd:{it:CCC_YYYY_SSSS}_vWRK_M} is the
{bf:working vintage}: the
delivery {bf:before a public release}. It is a real stage of the archive's
lifecycle,
not a scratch directory — the copy being assembled, checked and corrected
until it is
numbered and published as {cmd:vNN}.{p_end}

{pstd}Its precedence is deliberately asymmetric:{p_end}

{p2colset 9 34 36 2}{...}
{p2col :{bf:no} {opt vm()}}the working vintage {bf:wins}. Asking for no
particular vintage while a working copy exists almost always means you want it
— that is why it was made.{p_end}
{p2col :{opt vm(01)} given}{cmd:v01} loads. A pinned vintage is a
reproducibility claim, and handing it a pre-release delivery instead would
break the one promise the archive exists to keep: that an analysis can name
the exact data it ran on.{p_end}
{p2col :{opt wrk} given}the working vintage loads {bf:even over an explicit}
{opt vm()}, and says that it is overriding it. This is the deliberate opt-in
for working against the pre-release copy.{p_end}
{p2colreset}{...}

{pstd}Loading it always prints a notice, and a louder one than the numbered
default:
results from a pre-release delivery are provisional, the folder may change
underneath
you, and numbers taken from it must never be mistaken for numbers from a
published
vintage. {opt wrk} without a working vintage present is an error ({cmd:601}),
not a
silent fall back to a published one.{p_end}

{title:Options}
{synoptset 27 tabbed}{...}
{synopthdr:Options}
{synoptline}
{synopt:{opt subfoldr(string)}}Navigate directly to a folder, named as an
underscore-joined stub (for example {cmd:ZZA_2022_XHS}). This is the option
the navigation links themselves emit, so it is what a click resolves
to.{p_end}
{synopt:{opt country(string)}}Specifies the country code. With none of
{opt country()}, {opt year()} and {opt survey()}, {cmd:datalib} lists the
library instead of loading; with some but not all three, it searches the
library for what was named (see
{help datalib##search:a partial specification is a question}), and {opt nav}
opens the folder navigator instead.{p_end}
{synopt:{opt year(string)}}Specifies the year of the survey data. Without it
nothing is loaded: the call searches the library for what was named.{p_end}
{synopt:{opt survey(string)}}Specifies the survey name to filter the data
search. Without it nothing is loaded: the call searches the library for what
was named.{p_end}
{synopt:{opt module(string)}}Specifies the module(s) to be loaded. If not
specified, all available modules are loaded -- except for an IPUMS adaptation,
which loads {cmd:hh} and {cmd:hl} and names its other modules in a note: name
{cmd:ch}, {cmd:fs}, {cmd:wm}, {cmd:mn} or {cmd:bh} to load them. See
{help _dtlb_load##join:How modules are joined}.{p_end}
{synopt:{opt filename(string)}}Specifies the filename of the data to be
loaded. Useful when targeting specific files within the data
repository.{p_end}
{synopt:{opt library(string)}}Name the archive for this call. Resolved through
{helpb datalib_root:datalib root} in {opt find} mode and published to {cmd:${datalib}}, so
navigation links keep working. Outranks {cmd:${datalib}}, {cmd:DATALIB_ROOT}
and the configuration files.{p_end}
{synopt:{opt path(string)}}Base path for navigation, in place of
{cmd:${datalib}}. Used with {opt subfoldr()}; the DATA, DOC and PROGRAMS
sections always build from {cmd:${datalib}}.{p_end}
{synopt:{opt master}}Require a master vintage. Master is already the default, so this
asks for something narrower: it {it:refuses the adaptation fallback} below. Use it when a
harmonized file would not do -- the call then fails rather than quietly loading a
different object. Cannot be combined with {opt adaptation} or {opt collection()}.{p_end}
{synopt:{opt adaptation}}Indicates that the program should check for
adaptation files.{p_end}
{synopt:{opt latest}}Indicates that the program should automatically select
the latest available survey year.{p_end}
{synopt:{opt collection(string)}}Names the adaptation collection to load, for
example {cmd:HLT}; naming one asks for an adaptation. With {opt adaptation}
and no {opt collection()}, {cmd:HLT} is used.{p_end}
{synopt:{opt harmonization(string)}}Specifies the harmonization file name if
applicable.{p_end}
{synopt:{opt vm(string)}}Master vintage to load. Accepts {cmd:1}, {cmd:01},
{cmd:v01} or {cmd:V01}. Default: the latest published vintage, or the working
vintage if one exists. See {help datalib##vintages:Vintages}.{p_end}
{synopt:{opt wrk}}Load the working vintage ({cmd:vWRK}) — the pre-release
delivery — even when {opt vm()} names a published one. Errors if no working
vintage exists.{p_end}
{synopt:{opt va(string)}}Adaptation vintage. Accepts {cmd:1}, {cmd:01},
{cmd:v01}, {cmd:V01}; defaults to the latest and says so. See
{help datalib##adaptvintages:Adaptation vintages}.{p_end}
{synopt:{opt debug}}Enables detailed, noisier output for debugging
purposes.{p_end}
{synopt:{opt data}}Loads the data files based on the specified options.{p_end}
{synopt:{opt doc}}Opens documentation files associated with the selected
survey.{p_end}
{synopt:{opt programs}}Opens program files associated with the selected
survey.{p_end}
{synopt:{opt cross(modA modB)}}Pairs two {it:sibling} modules on the key of
their shared
parent, deliberately. This is the one combination the default merge refuses
to guess at
-- see {help datalib##crossing:Crossing two branches} below.{p_end}
{synopt:{opt nomerge}}Loads the base module alone instead of joining the
selected modules
onto it, and names the modules it did not join. Note that it still has to
choose which
module lands in memory, because Stata holds one dataset at a time.{p_end}
{synopt:{opt clear}}Clears the current dataset before loading new data.{p_end}
{synopt:{opt nowarning}}Suppresses the join report that a multi-module load
prints by
default -- the {it:joining modules} table naming each module, its row count
and its
distinct key count. The report is on by default because a join nobody sees is
a join
nobody can check.{p_end}
{synopt:}Note that it also suppresses the per-module
{cmd:r(rows_}{it:module}{cmd:)} and
{cmd:r(distinct_}{it:module}{cmd:)} scalars, which are returned from inside
the same block;
{cmd:r(rows_}{it:base}{cmd:)} for the base module is returned either way.
Notes about
unmatched rows are NOT suppressed -- those report a result, not a progress
message.{p_end}
{synoptline}

{marker crossing}{...}
{title:Crossing two branches}

{pstd}Most modules of a survey {it:nest}: a household contains members, a
school contains
classrooms, a classroom contains students. Asking for several of those is
unambiguous, so
{cmd:datalib} joins them onto the finest one and reports what it did -- one
row
per student,
with the classroom and school columns attached.{p_end}

{pstd}Some modules do not nest. Where two modules are each the finest level of
their own
branch -- neither is an ancestor of the other -- there is no such thing as
{it:the} unit
the pair describes. They meet only at a shared parent, so joining them repeats
every row of
one once for each row of the other under that parent. That is a
{bf:multiplication} of the
data, not an extension of it, and every statistic computed on either side
afterwards is
inflated by a factor nobody asked for.{p_end}

{pstd}{cmd:datalib} refuses that merge rather than guessing, and names three
ways forward:
{opt module()} to take one branch with its ancestors attached, {opt nomerge}
to
take one
without them, or {opt cross()} to build the pairing on purpose.{p_end}

{pstd}{opt cross()} performs the join and then reports the multiplication
{bf:in both directions}, because either module may be the one you care
about and the factor differs for each. Pairing 240 teachers with 900
students under a shared classroom yields 1,800 rows: each teacher row
appears 7.50 times, each student row 2.00 times.{p_end}

{pstd}The result is a table whose unit of observation is the {it:pair}. It
carries the
columns of the two modules named and not those of their ancestors: use
{opt module()} when
what you want is a module with its ancestors attached.{p_end}

{pstd}{opt cross()} takes exactly two modules, both declared in the vintage,
both under the
same parent. Asking to cross a module with its own ancestor is not an error in
the data --
they nest, so the default merge already joins them without duplicating a row
--
and
{cmd:datalib} says so instead of refusing blankly.{p_end}

{title:Subroutines}

{pstd}{cmd:datalib} relies on the following subroutines for its
operation:{p_end}

{pstd}{cmd:_foldernav}: This utility assists with navigating through the
folder structure of the data repository. It allows users to interactively
browse available countries, years, surveys, and other subdirectories.{p_end}

{pstd}{help _dtlb_load}: This program handles the loading, processing, and
merging of survey data modules. It processes the selected survey data based on
the options provided by the user, ensuring appropriate sorting, variable
management, and file handling.{p_end}

{pstd}{help _dtlb_mkdir}: This utility is used to create directory structures
and manage data folders based on specified parameters such as country, year,
survey, and more. It ensures the appropriate organization of data files within
the repository.{p_end}


{title:Subroutines used by {cmd:_dtlb_mkdir}}

{pstd}{help _dtlb_ctrycheck}: This subroutine verifies whether the specified
country exists in the datalib directory. If the country folder is not found,
it prompts the user to create a new collection or select an existing one,
depending on the options specified.{p_end}

{pstd}{help _dtlb_svycheck}: This subroutine checks for the availability of
surveys in the specified directory. It extracts unique survey names based on
the folder structure and filename patterns. It can filter results based on
master and adaptation file types and returns flags indicating the presence of
multiple vintages, master and adaptation files, and the latest survey year
available.{p_end}

{pstd}{help _dtlb_vcheck}: This subroutine verifies the vintage numbers for
both master and adaptation files. It checks if the specified vintage numbers
exist and if the new vintage numbers are eligible for creation. It ensures
that vintage numbers increase incrementally and correctly reflect the most
recent versions available.{p_end}

{pstd}{help _dtlb_adaptcheck}: This subroutine checks for the availability of
adaptation files in the specified directory. It verifies the presence of
adaptation vintages and ensures that the selected adaptation matches the
existing files or allows for the creation of a new adaptation version.{p_end}

{title:Return Macros}
{pstd}{cmd:datalib} and its subroutines return the following macros in
{cmd:r()}:{p_end}

{pstd}{cmd:_dtlb_load}:{p_end}
{pstd}{cmd:r(data#)}: Full path to the loaded data files based on the
specified options (e.g., {cmd:r(data1)}, {cmd:r(data2)}).{p_end}
{pstd}{cmd:r(doc#)}: Full path to the documentation files associated with the
selected survey (e.g., {cmd:r(doc1)}, {cmd:r(doc2)}).{p_end}
{pstd}{cmd:r(programs#)}: Full path to the program files associated with the
selected survey (e.g., {cmd:r(programs1)}, {cmd:r(programs2)}).{p_end}
{pstd}{cmd:r(harmonization)}: The harmonization file name if
applicable.{p_end}

{pstd}{cmd:_dtlb_mkdir}:{p_end}
{pstd}{cmd:r(path)}: The root path where the country, survey, and year folders
are created.{p_end}
{pstd}{cmd:r(root)}: The root folder name for the country, year, and survey
data.{p_end}
{pstd}{cmd:r(mast)}: The folder name for the master collection data.{p_end}
{pstd}{cmd:r(data_M)}: Path to the data files for the master
collection.{p_end}
{pstd}{cmd:r(doc_M)}: Path to the documentation files for the master
collection.{p_end}
{pstd}{cmd:r(data_M_original)}: Path to the original data files for the master
collection.{p_end}
{pstd}{cmd:r(data_M_stata)}: Path to the Stata-formatted data files for the
master collection.{p_end}
{pstd}{cmd:r(adapt)}: The folder name for the adaptation collection
data.{p_end}
{pstd}{cmd:r(data_A)}: Path to the data files for the adaptation
collection.{p_end}
{pstd}{cmd:r(data_A_original)}: Path to the original data files for the
adaptation collection.{p_end}
{pstd}{cmd:r(data_A_stata)}: Path to the Stata-formatted data files for the
adaptation collection.{p_end}

{pstd}{cmd:_dtlb_ctrycheck}:{p_end}
{pstd}{cmd:r(ctrylist)}: List of countries found in the directory.{p_end}
{pstd}{cmd:r(ctrynumb)}: Number of countries found.{p_end}

{pstd}{cmd:_dtlb_svycheck}:{p_end}
{pstd}{cmd:r(svylist)}: List of unique survey names found in the
directory.{p_end}
{pstd}{cmd:r(svynumb)}: Number of unique surveys found.{p_end}
{pstd}{cmd:r(adptlist)}: List of unique adaptation collection names found in
the directory.{p_end}
{pstd}{cmd:r(adptnumb)}: Number of unique adaptation collections found.{p_end}
{pstd}{cmd:r(mastervintages)}: List of master vintages found.{p_end}
{pstd}{cmd:r(masteradaptvintages)}: List of vintages carrying both a master
and an adaptation.{p_end}
{pstd}{cmd:r(masteradaptcheck)}: Flag indicating if master-with-adaptation
files are found.{p_end}
{pstd}{cmd:r(adaptationvintages)}: List of adaptation vintages found.{p_end}
{pstd}{cmd:r(latestyear)}: The latest survey year found.{p_end}
{pstd}{cmd:r(latestsurvey)}: The latest survey name found.{p_end}
{pstd}{cmd:r(multiplevintages)}: Flag indicating if multiple vintages are
found.{p_end}
{pstd}{cmd:r(mastercheck)}: Flag indicating if master files are found.{p_end}
{pstd}{cmd:r(adaptationcheck)}: Flag indicating if adaptation files are
found.{p_end}

{pstd}{cmd:_dtlb_vcheck}:{p_end}
{pstd}{cmd:r(Mcheck)}: Flag indicating if the master files exist for the
specified vintage.{p_end}
{pstd}{cmd:r(Acheck)}: Flag indicating if the adaptation files exist for the
specified vintage.{p_end}
{pstd}{cmd:r(Mlatestvintage)}: The latest master vintage number found.{p_end}
{pstd}{cmd:r(Alatestvintage)}: The latest adaptation vintage number
found.{p_end}
{pstd}{cmd:r(Mvintagelist)}: List of master vintages found.{p_end}
{pstd}{cmd:r(Avintagelist)}: List of adaptation vintages found.{p_end}

{pstd}{cmd:_dtlb_adaptcheck}:{p_end}
{pstd}{cmd:r(adaptations)}: List of available adaptation collections in the
directory.{p_end}
{pstd}{cmd:r(adaptcount)}: Number of adaptation collections found.{p_end}

{title:Examples}

{pstd}{bf:The verb form, walked end to end.} Each answers the question the one
before it leaves open -- which is the shape the subcommand table above
describes.{p_end}

{p 6 16 2}Where is my library, and is it the one I meant?{p_end}
{p 8 12}{stata "datalib root" :. datalib root}{p_end}

{p 6 16 2}No library yet? {helpb datalib_makelib:datalib makelib} builds one to
practise on -- see {help datalib##root:Library root} above for the two lines.{p_end}

{p 6 16 2}Which countries does it hold, and which surveys for one of them?{p_end}
{p 8 12}{stata "datalib countries" :. datalib countries}{p_end}
{p 8 12}{stata "datalib surveys, country(XAA)" :. datalib surveys, country(XAA)}{p_end}

{p 6 16 2}Check what a specification names before committing to it.{p_end}
{p 8 12}{stata "datalib resolve, country(XAA) year(2015) survey(XHS) kind(master)" :. datalib resolve, country(XAA) year(2015) survey(XHS) kind(master)}{p_end}

{p 6 16 2}And where did the dataset now in memory come from?{p_end}
{p 8 12}{stata "datalib whence" :. datalib whence}{p_end}

{pstd}{bf:The option form}, for loading and navigating.{p_end}

{p 6 16 2}Lists the library: one row per country, with how many surveys, how
many vintages and how recent. {opt nav} asks for the folder navigator instead.{p_end}
{p 8 12}{stata "datalib" :. datalib}{p_end}
{p 8 12}{stata "datalib, nav" :. datalib, nav}{p_end}

{p 6 16 2}Lists the surveys held for one country as clickable links.{p_end}
{p 8 12}{stata "datalib , country(XAA)" :. datalib , country(XAA)}{p_end}

{p 6 16 2}Opens the documentation held beside a survey-version.{p_end}
{p 8 12}{stata "datalib , country(XAA) year(2015) survey(XHS) doc" :. datalib , country(XAA) year(2015) survey(XHS) doc}{p_end}

{p 6 16 2}Loads the base module alone, naming what it did not join.{p_end}
{p 8 12}{stata "datalib , country(XAA) year(2015) survey(XHS) nomerge" :. datalib , country(XAA) year(2015) survey(XHS) nomerge}{p_end}

{p 6 16 2}Takes one branch of a school assessment, with its ancestors
attached:
one row per student, carrying the classroom and school columns.{p_end}
{p 8 12}{stata "datalib , country(XAA) year(2021) survey(XSA) module(student) clear data" :. datalib , country(XAA) year(2021) survey(XSA) module(student) clear data}{p_end}

{p 6 16 2}Pairs the two sibling branches on their shared classroom, and
reports
the multiplication it performed in both directions.{p_end}
{p 8 12}{stata "datalib , country(XAA) year(2021) survey(XSA) cross(teacher student) clear data" :. datalib , country(XAA) year(2021) survey(XSA) cross(teacher student) clear data}{p_end}

{title:Saved Results}
{pstd}{cmd:datalib} does not save any specific results in {cmd:r()} by
default. However, subroutines like {cmd:_dtlb_load} may save results related
to the loaded and processed data, and {cmd:datalib} relays them
unchanged.{p_end}

{pstd}A {opt cross()} load returns its own set, because the object it builds
is not the object a merge builds:{p_end}

{p2colset 9 34 36 2}{...}
{p2col :{cmd:r(rows_pairs)}}rows in the paired table{p_end}
{p2col :{cmd:r(rows_}{it:module}{cmd:)}}rows in each of the two modules, so
the multiplication is recoverable from the stored results and not only from
the printed report{p_end}
{p2col :{cmd:r(mergeplan)}}the pairing, as {cmd:modA x modB}, where a merge
reports an ancestor chain such as {cmd:roster <- household}{p_end}
{p2col :{cmd:r(unit)}}{cmd:pair} -- the unit of observation of the
result{p_end}
{p2col :{cmd:r(filename1)}, {cmd:r(filename2)}}the two files paired{p_end}
{p2colreset}{...}

{pstd}The result also carries the usual {cmd:_dta} provenance characteristics,
plus {cmd:datalib_cross} naming the two modules, so {helpb datalib_whence:datalib whence} can
report that the rows are pairs rather than records of either module.{p_end}

{marker legal}{...}
{title:Data responsibility and legal notices}

INCLUDE help datalib_legal

{marker notyet}{...}
{title:Not yet available}

{pstd}
The following is planned but NOT part of this installation. It is listed so
that a reader who finds a reference to it -- in the changelog, in the source
tree, or in a name that {cmd:which} reports -- can tell that it is deliberate
rather than broken.
{p_end}

{phang}
{bf:An IPUMS extract lifecycle.} Submitting an extract request to IPUMS,
polling until it is built, downloading it and writing the vintage. The
transport that will carry it, {cmd:__dtlb_ipums_api_read}, IS installed and is
complete, but nothing calls it yet, so it does nothing on its own. The
orchestrator beside it is a design skeleton and is deliberately NOT installed:
see {cmd:not_shipped} in config/surface.yml, where the exclusion is declared
with its reason and enforced by a test.
{p_end}

{phang}
{bf:Remote archives in} {helpb datalib_list:datalib list}{bf:.} {cmd:list} is
the front door for a library on disk. A remote catalogue reached over an API is
still served by {helpb datalib_browse:datalib browse}, which is otherwise
deprecated, and which does not name the archive it is drawing from -- so it can
advertise a vintage the loader will then refuse. Until {cmd:list} learns about
remote archives, prefer it for local libraries and read a browse listing of a
remote one as a catalogue rather than as an inventory of what will load.
{p_end}

{title:Authors}
{p 4 4 2}Joao Pedro Azevedo, UNICEF (jpazevedo@unicef.org){p_end}
{p 4 4 2}Minh Cong Nguyen, World Bank{p_end}

{title:Also see}

{psee}
Library root and configuration: {helpb datalib_root:datalib root}
{helpb datalib_config:datalib config} {helpb getuserconfig}
{helpb datalib_makelib:datalib makelib}
{p_end}
{psee}
Deposit and validate: {helpb _dtlb_put:datalib put} {helpb _dtlb_check:datalib check}
{helpb _dtlb_mkdir}
{p_end}
{psee}
Internals: {helpb _dtlb_load} {helpb _foldernav} {helpb _dtlb_ctrycheck}
{helpb _dtlb_svycheck} {helpb _dtlb_vcheck} {helpb _dtlb_adaptcheck}
{helpb _dtlb_catalog}
{p_end}


