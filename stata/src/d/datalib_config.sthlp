{smcl}
{hline}
{help datalib}{right:Version 2.1.0}
{cmd:help datalib_config}{right:Author: Joao Pedro Azevedo}
{right:Date: 2026-09-08}
{hline}

{title:Title}
{p2colset 9 24 22 2}{...}
{p2col :datalib_config}{hline 1} Read the operator's datalib configuration.{p_end}
{p2colreset}{...}

{title:Syntax}
{p 6 16 2}{cmd:datalib config} [{cmd:,} {opt user(name)} {opt config(file)} {opt configdir(dir)} {opt quiet:ly}]{p_end}

{p 6 16 2}{cmd:datalib config}{cmd:,} {opt create} [{opt root(path)} {opt user(name)} {opt configdir(dir)} {opt quiet:ly}]{p_end}
{p 6 16 2}{cmd:datalib config}{cmd:,} {opt edit} [{opt user(name)} {opt config(file)} {opt configdir(dir)}]{p_end} {p 6 16 2}{cmd:datalib config}{cmd:,} {opt list}{p_end} {p 6 16 2}{cmd:datalib config}{cmd:,} {opt lib:raries} [{opt config(file)} {opt user(name)}]{p_end} {p 6 16 2}{cmd:datalib config}{cmd:,} {opt open(path)}{p_end} {p 6 16 2}{cmd:datalib config}{cmd:,} {opt clearc:ache}{p_end} {p 6 16 2}{cmd:datalib config}{cmd:,} {opt retryv:olumes}{p_end}
{title:Description}
{pstd}{cmd:datalib config} is mostly an alias for {helpb getuserconfig}, under the name R ({cmd:datalib_config()}) and Python ({cmd:datalib.config()}) use for the same operation; {cmd:datalib_config} stays callable. For every option below except {opt list}, {opt libraries}, {opt open()}, {opt clearcache} and {opt retryvolumes}, the option is passed through unchanged and every saved result is the one {cmd:getuserconfig} returned.{p_end}
{pstd}{opt list}, {opt libraries}, {opt open()}, {opt clearcache} and {opt retryvolumes} are handled here and do not reach {cmd:getuserconfig}: they report, act on, and repair state that belongs to this package rather than to the configuration file.{p_end}

{title:Reporting and repair}
{pstd}{opt list} reports what this installation is and every library it knows about:{p_end} {p2colset 8 26 28 2}{...}
{p2col:{it:package}}the version answering here, read from the {cmd:datalib.ado} the adopath resolves — two installed packages can both provide {cmd:datalib} and whichever is first wins silently{p_end}
{p2col:{it:session}}user and machine, both of which are configuration: a shared library behaves differently per user, and a cache is per machine{p_end}
{p2col:{it:configuration}}both configuration files, present or not, with {cmd:*} on the one that supplied the root in force. A file that exists carries an {cmd:edit} link; one that does not is marked {cmd:not present} and carries a {cmd:create} link, because the file you are missing is usually the one you need -- {cmd:datalib_config.yml} is the only place a {cmd:libraries:} block is read from. Two
files can supply it -- {cmd:user_config.yml} is read first,
{cmd:datalib_config.yml} second -- and {opt edit} on its own opens the first
that EXISTS, which need not be the one answering. Each link names its file with
{opt config()} instead, so it opens the one you pointed at{p_end}
{p2col:{it:libraries}}the libraries you have DECLARED, then any others this
machine has scanned. The one in force is marked {cmd:*}. Two links per row,
because there are two questions: the {it:alias} runs {helpb datalib list} on
that library, and the {it:path} opens its folder. A declared library is listed
whether or not it has been scanned -- its counts read {cmd:never} until it
has{p_end}
{p2col:{it:cache}}where the local catalogue copies live and how many there are{p_end}
{p2col:{it:integrations}}{helpb nada}, {helpb ibge} and IPUMS, each reported
{cmd:ready} only when the code is present {it:and} what it needs to run is set{p_end}
{p2colreset}{...}

{pstd}Nothing in the report touches the network. Ages and counts are read from
the local mirrors, and reachability consults the unreachable-volume record
rather than probing — a status command that hung while explaining why datalib
hangs would be a poor joke, and this one is reached precisely when something is
already wrong.{p_end}

{pstd}The library list is not a file anyone maintains. Every scan leaves a
local mirror recording the library it describes, so the set of mirrors is the
set of libraries. Libraries under Stata's temp directory are counted but not
listed: they are fixtures and demos built to be thrown away, and they
accumulate.{p_end}

{pstd}Declare libraries by adding a {cmd:libraries:} block to
{cmd:datalib_config.yml}, under your username, one {it:alias}{cmd::}
{it:path} per line:{p_end}

{phang2}{cmd:jpazevedo:}{p_end}
{phang2}{space 2}{cmd:libraries:}{p_end}
{phang2}{space 4}{cmd:main: "S:/datalib"}{p_end}
{phang2}{space 4}{cmd:edu:  "S:/datalib-edu"}{p_end}

{pstd}That block is read by {cmd:datalib}, not by {helpb getuserconfig}, which
sees only five flat keys. The split is deliberate: {cmd:user_config.yml} is
shared with other tooling, and teaching the shared reader to nest would put
those tools behind a parser change they did not ask for.{p_end}

{pstd}{opt libraries} returns the declared block as data rather than as a
table -- {cmd:r(n)} entries in frame {cmd:dtlb_cfglibs}, with {opt config()}
and {opt user()} to point it at a file other than your own.{p_end}

{pstd}{opt open()} opens a folder in the system file browser. It is what the
path links call.{p_end}

{pstd}{opt clearcache} empties the local catalogue cache and says how many
files it removed. It is scoped to that one directory: the catalogues written
beside the libraries are shared, and are not this machine's to discard.
Everything it removes is rebuilt by one rescan, which is what makes it safe to
offer as a single click.{p_end}

{pstd}{opt retryvolumes} forgets which drives were recorded unreachable. When
a mapped drive does not respond, datalib records it and skips it thereafter
{it:without probing it again}, because probing a disconnected share costs the
operating system's own timeout — measured at over six minutes. That record
has to be forgettable, or a drive that comes back would stay invisible. Run
this after reconnecting one.{p_end}

{pstd}Two names for one command is deliberate. The command it wraps is not
datalib-specific — one configuration file is meant to serve sibling tools, and
only the {cmd:datalib:} key belongs to this package — while the alias lets the
three languages name the same operation identically.{p_end}

{pstd}That includes {opt create} and {opt edit}, which write the configuration
file and open it. Both are additive and neither rewrites an existing block; see
{helpb getuserconfig##create:getuserconfig}. The write side has no counterpart in
the R and Python legs, which read the same two files but leave authoring them to
whoever set the machine up.{p_end}

{title:Saved Results}
{pstd}For the pass-through options, see {helpb getuserconfig}. The locally handled options return their own:{p_end}
{synopt:{opt list}}{cmd:r(n_libs)} (= {cmd:r(n_sources)}), {cmd:r(n_declared)}, {cmd:r(n_missing)}, {cmd:r(n_scratch)}, {cmd:r(n_demo)}, {cmd:r(n_hidden)}, {cmd:r(winner)}, {cmd:r(cachedir)}, {cmd:r(version)}{p_end}
{synopt:{opt libraries}}{cmd:r(n)}, {cmd:r(file)}, and frame {cmd:dtlb_cfglibs}{p_end}
{synopt:{opt clearcache}}{cmd:r(n_erased)}, {cmd:r(dir)}{p_end}
{synopt:{opt open()}, {opt retryvolumes}}nothing{p_end}

{title:Authors}
{p 4 4 2}Joao Pedro Azevedo, UNICEF (jpazevedo@unicef.org){p_end}
{p 4 4 2}Minh Cong Nguyen, World Bank{p_end}

{title:Also see}

{psee}
{helpb getuserconfig} {helpb datalib_root:datalib root} {helpb datalib_makelib:datalib makelib} {helpb datalib}
{p_end}
