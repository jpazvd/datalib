{smcl}
{hline}
{help datalib}{right:Version 2.4.0}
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
{p 6 16 2}{cmd:datalib config}{cmd:,} {opt edit} [{opt user(name)} {opt config(file)} {opt configdir(dir)}]{p_end} {p 6 16 2}{cmd:datalib config}{cmd:,} {opt list}{p_end} {p 6 16 2}{cmd:datalib config}{cmd:,} {opt lib:raries} [{opt config(file)} {opt user(name)}]{p_end} {p 6 16 2}{cmd:datalib config}{cmd:,} {opt open(path)}{p_end} {p 6 16 2}{cmd:datalib config}{cmd:,} {opt clearc:ache}{p_end} {p 6 16 2}{cmd:datalib config}{cmd:,} {opt retryv:olumes}{p_end} {p 6 16 2}{cmd:datalib config}{cmd:,} {opt libraryid} [{opt new} {opt root(path)}]{p_end}
{title:Description}
{pstd}{cmd:datalib config} is mostly an alias for {helpb getuserconfig}, under the name R ({cmd:datalib_config()}) and Python ({cmd:datalib.config()}) use for the same operation; {cmd:datalib_config} stays callable. For every option below except {opt list}, {opt libraries}, {opt open()}, {opt clearcache}, {opt retryvolumes} and {opt libraryid}, the option is passed through unchanged and every saved result is the one {cmd:getuserconfig} returned.{p_end}
{pstd}{opt list}, {opt libraries}, {opt open()}, {opt clearcache}, {opt retryvolumes} and {opt libraryid} are handled here and do not reach {cmd:getuserconfig}: they report, act on, and repair state that belongs to this package rather than to the configuration file.{p_end}

{title:Reporting and repair}
{pstd}{opt list} reports what this installation is and every library it knows about:{p_end} {p2colset 8 26 28 2}{...}
{p2col:{it:package}}the PACKAGE version answering here, and where it came from. Which package answers is decided by the {cmd:datalib.ado} the adopath resolves — two installed packages can both provide {cmd:datalib} and whichever is first wins silently. If that file was put there by {cmd:net install} -- there is a {cmd:stata.trk} in the folder above its letter folder: PLUS, or any folder chosen with {cmd:net set ado} -- the version is the {cmd:d Version} line of the last {cmd:datalib.pkg} entry in that {cmd:stata.trk}, which is what {cmd:ado describe datalib} shows, with the {cmd:S} line as the source; several entries are flagged, because {cmd:ado uninstall datalib} then refuses. Otherwise, if a {cmd:VERSION} file with {cmd:datalib.pkg} beside it sits up to six folders above the file, it is a checkout, and that {cmd:VERSION} is the version. If neither holds -- the file was copied by hand, {cmd:stata.trk} has no datalib entry or cannot be read -- the row says {cmd:unknown} and why{p_end}
{p2col:{it:datalib.ado}}the {cmd:*!} stamp of that file, and its path. This is what {cmd:which datalib} prints. A stamp is the version of one file, not of the package: since 2.3.0 a file changed in a release is stamped once, with that release's number (a command that versions on its own, such as {cmd:ibge}, gets its own next number instead), and a file left alone keeps an older one; releases before 2.3.0 could ship a stamp above the package (2.2.1 shipped {cmd:datalib.ado} v2.2.3). To ask which release is installed, read the {it:package} row or {cmd:ado describe datalib}, not {cmd:which}{p_end}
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
has. A library whose file server did not answer reads {cmd:NO ANSWER} (with
its drive letter when it has one): it was not read, and the next report asks
again (since 2.3.0; see {it:Network drives} below){p_end}
{p2col:{it:cache}}where the local catalogue copies live and how many there are{p_end}
{p2col:{it:integrations}}{helpb nada}, {helpb ibge} and IPUMS, each reported
{cmd:ready} only when the code is present {it:and} what it needs to run is set.
A name is a link to its help only when its command is installed. Before 2.4.0
a {cmd:catalogs.yaml} left by an older install made {cmd:nada} a link without
it{p_end}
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

{pstd}{bf:Where your catalogue copies go.} Each library you open leaves a copy
of its catalogue on this computer, in {cmd:~/.datalib/catalog_cache} unless
you say otherwise. To keep them elsewhere -- a larger drive, a folder you can
write to -- add a {cmd:catalog_cache:} line to your block of
{cmd:datalib_config.yml}:{p_end}

{phang2}{cmd:jpazevedo:}{p_end}
{phang2}{space 2}{cmd:catalog_cache: "D:/datalib_cache"}{p_end}

{pstd}For one session only, {cmd:global datalib_catalog_cache} {it:folder}
outranks the file. {opt list} shows the folder in use and which setting chose
it, and above it datalib's own folder on this machine, {cmd:~/.datalib}. A
folder not made yet is marked so; the next scan makes it, parents and all
(datalib 2.2.0 did not, so the per-user copy was never kept). Until datalib 2.1 the copies went to {cmd:~/.config/datalib_cache}; copies
left there are still read, each moves to the new folder the next time its
library is scanned, and {opt clearcache} empties both. See
{helpb _dtlb_catalog} for the details.{p_end}

{pstd}{opt libraries} returns the declared block as data rather than as a
table -- {cmd:r(n)} entries in frame {cmd:dtlb_cfglibs}, with {opt config()}
and {opt user()} to point it at a file other than your own.{p_end}

{pstd}{opt open()} opens a folder in the system file browser. It is what the
path links call.{p_end}

{pstd}{opt clearcache} empties the local catalogue cache, and the folder
datalib 2.1 used, and says how many files it removed. It is scoped to those
folders, and to the files directly in them: the catalogues written
beside the libraries are shared, and are not this machine's to discard.
Everything it removes is rebuilt by one rescan, which is what makes it safe to
offer as a single click.{p_end}

{pstd}{opt retryvolumes} forgets which drives were recorded unreachable. When
a mapped drive does not respond, datalib records it and skips it thereafter
{it:without probing it again}, because probing a disconnected share costs the
operating system's own timeout — measured at over six minutes. That record
has to be forgettable, or a drive that comes back would stay invisible. Run
this after reconnecting one. A drive that Windows itself reports as
disconnected is not recorded: datalib asks Windows again on every call, and
reads the drive as soon as Windows says it is connected. Since 2.3.0 a
recorded drive whose file server answers is read, and its record dropped, without
this option. Since 2.4.0 a local disk (fixed, removable, optical or RAM) is
never recorded, because it answers at once, and a record an earlier version
left for one is dropped on the next lookup (Windows, Stata 16 or later).{p_end}

{pstd}{bf:Network drives} (since 2.3.0). Before it reads a library on a
network drive, a {cmd://server/share} path or a macOS or Linux network mount,
datalib asks the file server behind it: it tries to open a connection to the
server's file-sharing port (445, or 2049 for NFS), limited to 2 seconds. The
server is found with {cmd:net use} for a drive letter, in the path for
{cmd://server/share}, and in the mount table on macOS and Linux. If the server
does not answer, the library is not read, and datalib says so in one line:
{it:root} {cmd:was not read: its server} {it:server} {cmd:did not answer on port 445 within 2 s.}
If it answers, the library is read, even when Windows lists the drive as
{cmd:Disconnected}, as it does for an idle share: reading it reconnects the
drive. The server's answer is the one that counts because Windows' list of
mapped drives can be wrong both ways: it has listed a drive as {cmd:OK} while
the server behind it was down, and every read of it then waited out the
operating system's own timeout. The answer is reused for 10 seconds. The same
check runs in R and Python, with the same message.{p_end}

{pstd}The local disk, {cmd:C:}, is never asked, nor is a drive letter Windows
has not mapped. Without Stata's Python (Stata 15, or Python not set up), or with
the limit set to 0, datalib goes by Windows' list of drives, as before 2.3.0.
To change the limit, set {cmd:global datalib_probe_timeout} {it:seconds}, or
the environment variable {cmd:DATALIB_PROBE_TIMEOUT}, which R and Python read
too; it is a whole number of seconds, a fraction is rounded up, and 0 turns
the check off.{p_end}

{pstd}{opt libraryid} gives an existing library its id: a UUID written as an
{cmd:id:} line in its marker, {cmd:<root>/.datalib/marker}. The root as typed
cannot identify a library across machines -- one person's {cmd:L:/datalib} is
another's network path -- and the id travels with the data, so the per-user
catalogue cache is keyed by it and every spelling of the library shares one
cache. {helpb datalib_makelib:datalib makelib} writes one into every new
library; this is for a library built any other way, run once by someone with
write access, on {opt root()} or else {cmd:${datalib}}. An id that is already
there is reported and never replaced. A library you cannot write to is
refused (rc 603) with the line to add printed, for someone who can.{p_end}

{pstd}{opt new} replaces the id. {bf:Copying a library folder copies its id}:
the marker travels with the copy, so a subset taken for travel, or a test copy,
shares the original's id and with it the original's cached catalogue on each
computer. datalib still keeps the two apart -- a cached catalogue proved only
by an id is not served for one folder while the folder it was scanned as is
still a library -- but each scan of one replaces the other's copy, and a scan
says so. Run {cmd:datalib config, libraryid new root(}{it:copy}{cmd:)} on the
copy, never on the original: every cache keyed by the old id is orphaned, and
rebuilt by the next scan.{p_end}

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
{synopt:{opt list}}{cmd:r(n_libs)} (= {cmd:r(n_sources)}), {cmd:r(n_declared)}, {cmd:r(n_missing)}, {cmd:r(n_scratch)}, {cmd:r(n_demo)}, {cmd:r(n_hidden)}, {cmd:r(winner)}, {cmd:r(cachedir)}; {cmd:r(version)}, the package version ("unknown" when it cannot be read; before 2.3.0 this was the {cmd:datalib.ado} stamp), {cmd:r(ado_stamp)}, {cmd:r(pkg_origin)} ({cmd:installed}, {cmd:checkout} or {cmd:unknown}), {cmd:r(pkg_from)}, {cmd:r(n_pkg_entries)}{p_end}
{synopt:{opt libraries}}{cmd:r(n)}, {cmd:r(file)}, and frame {cmd:dtlb_cfglibs}{p_end}
{synopt:{opt clearcache}}{cmd:r(n_erased)}, {cmd:r(dir)}, {cmd:r(olddir)}{p_end}
{synopt:{opt libraryid}}{cmd:r(root)}, {cmd:r(written)}, and {cmd:r(id)} or, when refused, {cmd:r(newid)}; {cmd:r(marker)}; with {opt new}, {cmd:r(oldid)}{p_end}
{synopt:{opt open()}, {opt retryvolumes}}nothing{p_end}

{title:Authors}
{p 4 4 2}Joao Pedro Azevedo, UNICEF (jpazevedo@unicef.org){p_end}
{p 4 4 2}Minh Cong Nguyen, World Bank{p_end}

{title:Also see}

{psee}
{helpb getuserconfig} {helpb datalib_root:datalib root} {helpb datalib_makelib:datalib makelib} {helpb datalib}
{p_end}
