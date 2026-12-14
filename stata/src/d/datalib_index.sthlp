{smcl}
{* *! version 2.2.1  14Dec2026
{vieweralsosee "datalib" "help datalib"}{...}
{vieweralsosee "datalib_explorer" "help datalib_explorer"}{...}
{vieweralsosee "datalib_api" "help datalib_api"}{...}
{viewerjumpto "Syntax" "datalib_index##syntax"}{...}
{viewerjumpto "Description" "datalib_index##description"}{...}
{viewerjumpto "Where it is saved" "datalib_index##saved"}{...}
{viewerjumpto "Reading it back" "datalib_index##use"}{...}
{viewerjumpto "The cost" "datalib_index##cost"}{...}
{viewerjumpto "Options" "datalib_index##options"}{...}
{viewerjumpto "Examples" "datalib_index##examples"}{...}
{viewerjumpto "Variables created" "datalib_index##vars"}{...}
{viewerjumpto "Stored results" "datalib_index##results"}{...}
{cmd:help datalib_index}{right:Version 2.2.1}
{hline}

{marker syntax}{...}
{title:Syntax}

{p 8 17 2}
{cmd:datalib} {cmd:,} {opt index} [{it:options}]

{p 8 17 2}
{cmd:datalib_index}
{cmd:,}
[{it:options}]

{p 8 17 2}
{cmd:datalib} {cmd:,} {opt index} {opt use} [{opt library(root)} {opt path(subtree)} {opt using(file.csv)}] {opt clear}

{pstd}{cmd:datalib, index} is the spelling to learn; {cmd:datalib_index} is the command
underneath and stays callable. Through {cmd:datalib}, {opt root()} is spelled
{opt library()}, as everywhere else on the front door.{p_end}

{synoptset 24 tabbed}{...}
{synopthdr}
{synoptline}
{synopt:{opt root(string)}}tree to walk; defaults to {cmd:${datalib}}{p_end}
{synopt:{opt path(string)}}subtree to start from, relative to {opt root()}{p_end}
{synopt:{opt maxn:odes(#)}}stop after this many folders; default 400{p_end}
{synopt:{opt maxd:epth(#)}}stop at this depth; 0 (default) means no limit{p_end}
{synopt:{opt dirs}}also emit one row per folder, not only per file{p_end}
{synopt:{opt sizes}}measure each file (slow: about 1.4 s per file over SMB){p_end}
{synopt:{opt pat:tern(string)}}only files matching this; default {cmd:*}{p_end}
{synopt:{opt clear}}permit replacing the data in memory{p_end}
{synopt:{opt sav:ing(filename)}}also save the index there: a {cmd:.csv} with its sidecar, anything else as a {cmd:.dta}{p_end}
{synopt:{opt replace}}overwrite {opt saving()}{p_end}
{synopt:{opt use}}read the saved index of {opt path()} back instead of walking; see {help datalib_index##use:Reading it back}{p_end}
{synopt:{opt using(filename)}}with {opt use}: read this saved index, from any machine{p_end}
{synoptline}
{p2colreset}{...}

{marker description}{...}
{title:Description}

{pstd} {cmd:datalib, index} walks a subtree recursively and returns it as a {bf:dataset}
-- one row per file, and with {opt dirs} one per folder as well. {cmd:datalib_index}
is the same command under its own name.

{pstd} {bf:Why this is not} {helpb datalib_explorer:datalib, explorer}{bf:.} {cmd:explorer} answers "what
is in {it:this} folder" and returns it in {cmd:r()}. That is the right shape for
browsing and the wrong shape for work. Reaching one file five levels down takes five
separate calls, and what you have at the end is a display rather than something you can
{helpb tabulate}, {helpb merge} or {helpb export}. {cmd:r()} could not hold the answer
anyway: a macro cannot carry 2,548 rows. So {cmd:index} pays the walk once and hands
back data.

{pstd} It shares {cmd:explorer}'s three rules -- paths are used exactly as given, casing
is preserved, and there is no library test, so it works on trees that were never named
to the grammar. It does {bf:not} compute checksums; see
{help datalib_index##cost:The cost} for where that belongs.

{marker saved}{...}
{title:Where it is saved}

{pstd}
A walk can take hours, so it is never kept only in memory (since 2.2.0). When the
tree is a datalib library, the index is saved beside it, in
{cmd:<root>/.datalib/index/}, where everyone who reads the library finds it; a
per-user copy is saved as well, in an {cmd:index/} subfolder of the folder that holds
the per-user catalogue copies. A tree that is not a library is never written into --
an index does not make one -- and its walk is kept in the per-user copy only. The
command says where each copy went, and why one did not.

{pstd}
Each copy is a CSV, so R and Python read it as readily as Stata, with a sidecar
beside it ({cmd:index.yml}) recording the walk: when, on which machine, by which
version, the path, {opt maxdepth()}, {opt maxnodes()}, {opt pattern()}, whether it
covered the whole tree ({cmd:complete}: false for a walk stopped early or narrowed by
{opt pattern()} or {opt maxdepth()}) and what stopped it, the counts and the seconds, and the file's rows, bytes
and columns. Every row carries the walk's {cmd:walk_id}, and the walk is added to the
{cmd:scans.csv} beside the index, newest first. Each file is written, read back, and
only then put in place, so a copy cut short on a network drive is never left where a
reader would take it as whole.

{pstd}
A walk of the whole tree is {cmd:index.csv}; a walk of {opt path()} is
{cmd:index__}{it:slug}{cmd:.csv}, named by that path. A walk that did {bf:not} cover
its tree -- stopped by {opt maxnodes()} or Break, or narrowed by {opt pattern()} or
{opt maxdepth()} -- is saved as {cmd:index.partial.csv} (or
{cmd:index__}{it:slug}{cmd:.partial.csv}) and never replaces a complete index of the
same folder. The next complete walk removes the partial it supersedes, once its own
copy is in place.

{marker use}{...}
{title:Reading it back}

{pstd}
{cmd:datalib, index use} puts the saved index of {opt path()} into memory without
walking (since 2.2.0). Of the copies -- beside the library and per user, complete and
partial -- it reads the newest complete one whose sidecar describes it, and a partial
one only when no complete walk can be read, saying it is {bf:PARTIAL}, what stopped
that walk, and the command that makes a complete one. A copy its sidecar does not
describe -- its rows, bytes or walk id, or, where Stata has Python, its SHA-256 -- is
passed over and named, also when another copy is read; when every copy is refused it
stops with error r(459). With nothing saved it stops with error r(601) and names the
walk; it never starts one. It says when the library's catalogue was scanned after the
walk, since folders may have changed since.

{pstd}
{opt using()} reads an index saved anywhere, also on another machine, and finds the
library here as {helpb datalib_api:datalib catalog} does (see {helpb _dtlb_catalog}):
{opt library()} first, when it holds the same library, then the root the index
records, by its id, its network address or the {cmd:libraries:} block of the
configuration; when none places it, error r(601) names the machine, root and address
the index records. {opt using()} names the file, so it cannot be combined with
{opt path()} (error r(198)). The data in memory are the walk's columns plus
{cmd:abspath}, the path on this machine. {cmd:char _dta[datalib_*]} records the walk,
its path, whether it was complete, the machine, the library and the root used.
{opt use} cannot be combined with {opt dirs}, {opt sizes}, {opt pattern()} or
{opt saving()}, which describe a walk.

{marker cost}{...}
{title:The cost}

{pstd}
{bf:Measured, not estimated.} On {cmd:Z:/_staging_datalib-nut} the walk costs about
{bf:0.35 seconds per folder}, and that figure is near-constant across subtrees of very
different size:

{p2colset 8 34 36 2}{...}
{p2col:{it:Spain}}1,511 folders, 2,548 files{space 4}530 s{p_end}
{p2col:{it:Brazil}}258 folders, 380 files{space 6}90 s{p_end}
{p2col:{it:Afghanistan}}119 folders, 300 files{space 6}42 s{p_end}
{p2colreset}{...}

{pstd}
That is SMB round-trip latency on each directory open, not overhead in this command. A
single bulk enumeration is no faster: PowerShell's {cmd:Get-ChildItem -Recurse}, which
walks the whole subtree in one process, took {bf:538 s} on {it:Spain} and found the same
1,510 folders and 2,548 files. {bf:There is no fast path from one thread.}

{pstd}
Two consequences worth knowing before you start something long:

{phang2}
1. The whole staging tree -- 193 countries -- is a {bf:6-to-8 hour} walk. That is why
{opt maxnodes()} defaults to 400 rather than infinity, and why hitting the cap is
{bf:announced} rather than silent. For whole-archive work use the scheduled catalogue
under {cmd:Z:/_inventory}: it pays the same per-folder cost, but in parallel,
off-hours, and it stores the checksums this command deliberately does not
compute.{p_end}

{phang2}
2. {opt sizes} is a second, larger cost on top. Stata cannot read a file's size without
{it:opening} the file, about 1.4 s each over SMB, so {it:Spain} with {opt sizes} is
roughly an hour beyond the walk itself.{p_end}

{pstd}
{bf:Progress is on a clock.} The walk opens with an estimate from the last walk of the
same folder -- this computer's, else the one recorded beside the library -- or, when
there is none, the 0.35 s per folder above; and every 60 seconds it prints the time
so far, the folders, files and queue, the measured rate, and how long the rest may take.
That is a range, not a promise: a breadth-first walk does not know how many folders it
has not yet listed, so it says how long the folders already queued will take, and how
long until the {opt maxnodes()} cap.

{pstd}
{helpb break:Break} stops the walk, and {bf:what was walked is still saved}, as a
partial index. The command then ends with r(1), the folders walked in memory.

{marker options}{...}
{title:Options}

{phang} {opt root(string)} is the tree to walk, defaulting to the {cmd:${datalib}}
global. As with {helpb datalib_explorer:datalib, explorer} it applies no library test and does not fold
case.

{phang} {opt path(string)} is the subtree to start from, relative to {opt root()}, used
exactly as given. Omit it to walk from the root -- but read
{help datalib_index##cost:The cost} first.

{phang} {opt maxnodes(#)} stops the walk after this many folders. Default 400, which is
about two and a half minutes. When it bites, {cmd:r(truncated)} is 1 and the dataset is
a {bf:prefix} of the subtree, saved as a partial index; the message says so and suggests
a larger value with the time it implies.

{phang} {opt maxdepth(#)} stops descending past this depth. The children of the starting
node are depth 1. {cmd:0}, the default, means no limit. Useful for a cheap survey of
shape before committing to a full walk.

{phang}
{opt dirs} emits a row for every folder as well as every file. Without it, folders are
still traversed and counted in {cmd:r(n_dirs)} -- they are simply not stored as rows.

{phang} {opt sizes} measures every file, filling the {cmd:bytes} variable. Without it
{cmd:bytes} is {bf:missing} rather than zero, because zero is a real size and a caller
must be able to tell {it:empty} from {it:not measured}.

{phang}
{opt pattern(string)} restricts which {it:files} are indexed, e.g. {cmd:pattern(*.dta)}.
Folders are always traversed regardless, or the walk could not reach anything.

{phang}
{opt clear} permits replacing the data in memory. Without it, and with data loaded, the
command refuses rather than discarding your work.

{phang}
{opt saving(filename)} also writes the index to a file of your choosing. A name ending
in {cmd:.csv} is written as the saved copies are, with its sidecar beside it; any other
name is saved as a Stata dataset, as before 2.2.0. Add {opt replace} to overwrite: a
{cmd:.csv}, or the {cmd:.yml} beside it, that already exists is error 602 without it,
and a {cmd:.csv} that cannot be written is an error too, as for a dataset. The index
stays in memory, and the copies beside the library and per user are written either
way.

{marker examples}{...}
{title:Examples}

{pstd}One survey, folders and files, measured -- small enough to be quick:{p_end}
{phang2}{cmd:. datalib, index library(Z:/_staging_datalib-nut) path("Spain/1975 Vital Statistics") dirs sizes clear}{p_end}

{pstd}What kinds of file does a country hold?{p_end}
{phang2}{cmd:. datalib, index library(Z:/_staging_datalib-nut) path(Afghanistan) clear}{p_end}
{phang2}{cmd:. tabulate ext , sort}{p_end}

{pstd}Only the Stata datasets, saved for later:{p_end}
{phang2}{cmd:. datalib, index path(Brazil) pattern(*.dta) clear saving(brazil_dta) replace}{p_end}

{pstd}Shape before commitment -- two levels only, to see what you are in for:{p_end}
{phang2}{cmd:. datalib, index path(India) maxdepth(2) dirs clear}{p_end}

{pstd}Which branches have already been renamed to the grammar?{p_end}
{phang2}{cmd:. datalib, index path(Brazil) dirs clear}{p_end}
{phang2}{cmd:. tabulate looks_grammar if is_dir}{p_end}

{pstd}The walk of Brazil again, read back in a second instead of walked:{p_end}
{phang2}{cmd:. datalib, index use path(Brazil) clear}{p_end}

{marker vars}{...}
{title:Variables created}

{synoptset 20 tabbed}{...}
{synopt:{cmd:relpath}}path relative to {opt root()}, forward-slashed, original casing{p_end}
{synopt:{cmd:parent}}{cmd:relpath} of the containing folder; {cmd:.} at the top of the walk{p_end}
{synopt:{cmd:name}}final component{p_end}
{synopt:{cmd:ext}}lowercased, no dot; empty for a folder, {cmd:none} for a file with no extension{p_end}
{synopt:{cmd:depth}}1 for the children of the starting node{p_end}
{synopt:{cmd:is_dir}}1 folder, 0 file{p_end}
{synopt:{cmd:bytes}}size, or {bf:missing} when {opt sizes} was not given{p_end}
{synopt:{cmd:looks_grammar}}1 when this row's own name parses as {it:CCC}{cmd:_}{it:YYYY}{cmd:_}{it:SURVEY}{p_end}
{p2colreset}{...}

{pstd}
{bf:There are deliberately no country or survey columns.} The reason this command and
{helpb datalib_explorer:datalib, explorer} exist at all is that these trees do {it:not} follow the naming
grammar, so a built-in "component 1 is a country" would smuggle back exactly the
assumption they were written to avoid. Where a tree {it:does} follow it,
{cmd:split relpath , parse("/")} is one line and is yours to name.

{marker results}{...}
{title:Stored results}

{synoptset 20 tabbed}{...}
{p2col 5 20 24 2: Macros}{p_end}
{synopt:{cmd:r(root)}}the tree root, as given{p_end}
{synopt:{cmd:r(path)}}the subtree walked, relative to the root{p_end}
{synopt:{cmd:r(walk_id)}}the walk, as recorded in every saved row and in the history{p_end}
{synopt:{cmd:r(libcsv)}}the copy beside the library, or empty when none was due{p_end}
{synopt:{cmd:r(loccsv)}}the per-user copy{p_end}
{p2colreset}{...}

{synoptset 20 tabbed}{...}
{p2col 5 20 24 2: Scalars}{p_end}
{synopt:{cmd:r(nodes)}}folders actually visited{p_end}
{synopt:{cmd:r(n_files)}}files indexed{p_end}
{synopt:{cmd:r(n_dirs)}}folders found, whether or not {opt dirs} stored them{p_end}
{synopt:{cmd:r(bytes)}}total measured size, or {cmd:-1} when {opt sizes} was not given{p_end}
{synopt:{cmd:r(truncated)}}1 when {opt maxnodes()} stopped the walk early{p_end}
{synopt:{cmd:r(seconds)}}wall-clock time of the walk{p_end}
{synopt:{cmd:r(saved_lib)}}1 when the copy beside the library was put in place{p_end}
{synopt:{cmd:r(saved_local)}}1 when the per-user copy was put in place{p_end}
{synopt:{cmd:r(partial)}}1 when the walk was saved as a partial index{p_end}
{synopt:{cmd:r(save_rc)}}0, or the error that stopped the save; the index is in memory either way{p_end}
{p2colreset}{...}

{pstd}With {opt use}: {cmd:r(found)}, {cmd:r(n)}, {cmd:r(partial)}, {cmd:r(source)},
{cmd:r(csv)}, {cmd:r(yml)}, {cmd:r(root)} (the root used), {cmd:r(by)} (how it was
found), {cmd:r(walk_id)}, {cmd:r(walk_path)}, {cmd:r(created)}, {cmd:r(host)},
{cmd:r(age_days)}, {cmd:r(stopped_by)}, {cmd:r(nodes)}, {cmd:r(catalog_newer)},
{cmd:r(reachable)}, {cmd:r(nmiss)}, and {cmd:r(nrefused)} with
{cmd:r(refused_csv}{it:#}{cmd:)}, {cmd:r(refused_why}{it:#}{cmd:)}; see
{helpb _dtlb_catalog}.{p_end}

{pstd} {bf:Check} {cmd:r(truncated)} {bf:before trusting a total.} When it is 1 the walk
stopped, so the dataset describes a prefix of the subtree. The message reports how many
folders were {it:already queued}, and is explicit that the true remainder is larger: the
walk is breadth-first, so the children of folders never visited were never enumerated
and cannot be counted.

{pstd}See {help datalib##legal:data responsibility and legal notices}.{p_end}


{marker also}{...}
{title:Also see}

{psee}
Online:  {helpb datalib}, {helpb datalib_explorer:datalib, explorer}, {helpb datalib_api##files:datalib files},
{helpb datalib_root:datalib root}
{p_end}
