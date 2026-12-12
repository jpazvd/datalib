{smcl}
{* *! version 1.15.0  25Nov2026}{...}
{cmd:help datalib_clone}{right:Version 1.15.0}
{hline}

{title:Title}

{p2colset 5 22 24 2}{...}
{p2col :{cmd:datalib clone} {hline 2}}Copy library files to a local root, each checked against the library's manifest{p_end}
{p2colreset}{...}

{title:Syntax}

{p 8 17 2}{cmd:datalib clone}{cmd:,} {opt paths(pathlist)} {opt to(path)}
[{opt root(path)} {opt manifest(path)} {opt verify(sha256|size)} {opt unrecorded}]{p_end}

{p 8 17 2}{cmd:datalib_clone}{cmd:,} {it:options}{p_end}

{title:Description}

{pstd}
A research project keeps a {it:local} copy of the library files it reads. The
protocol is: use the local copy if it is there; otherwise copy it from the
library; either way, the file must match the checksum the library records for
it before it is used. {cmd:datalib clone} is that protocol. It is the same verb
in Python ({cmd:datalib.clone()}) and R ({cmd:datalib_clone()}, also spelled
{cmd:dl_clone()}), with the same option names and values.{p_end}

{pstd}
For each file selected:{p_end}

{phang2}o a local copy that matches its record is {bf:kept};{p_end}
{phang2}o otherwise the library copy is copied to
{it:file}{cmd:.}{it:pid}{cmd:.part} (a name no other Stata session uses), the
{cmd:.part} is hashed (SHA-256) and compared with the record, and only a match
is renamed into place: {bf:copied}. A fresh copy is always hashed, whatever
{opt verify()} says;{p_end}
{phang2}o anything else {bf:failed}, with the reason. A {cmd:.part} never
survives, and a local copy that did not match and could not be refreshed is
moved aside to {it:file}{cmd:.mismatch}, so the local path never holds a file
that fails its record; if even that move fails, the report says so.{p_end}

{pstd}
Every file is attempted and reported. Then, if any failed, the command exits
with return code 459.{p_end}

{title:Where the reference checksum comes from}

{pstd}
The library's {bf:manifest}: one tab-separated file per library root,
{it:library}{cmd:.tsv}, with columns {cmd:path}, {cmd:size_bytes},
{cmd:sha256} and {cmd:status}, kept by the library's integrity tooling. A row's
{cmd:path} is {it:library}{cmd:/}{it:path inside the library}, where
{it:library} is the name of the library root's folder: {cmd:datalib-edu} for a
root at {cmd:L:/datalib-edu}.{p_end}

{pstd}
The manifest, not the {it:file}{cmd:.provenance.json} sidecar beside each file,
is what a copy is checked against. The manifest is kept outside the files'
failure domain; a file rewritten together with its sidecar would still pass a
sidecar check.{p_end}

{pstd}
A file the manifest has no row for is refused unless you give
{opt unrecorded}. A row whose status is {cmd:damaged} carries no hash and is
refused whatever you give; a local copy of it is left where it is, since it may
be the only good copy.{p_end}

{pstd}
The manifest's paths are not trusted to be paths. A row whose path is
absolute, carries a drive letter, or has a {cmd:.}, {cmd:..} or empty part is
ignored, with a note: it could name a file outside the library, or a
destination outside {opt to()}. A manifest that lists one path twice is
refused. A path you give that matches a row only when case is ignored is
refused, even with {opt unrecorded}: on a case-insensitive file system it is
the recorded file, and copying it unverified would bypass its record.{p_end}

{title:Options}

{phang}{opt paths(pathlist)} names what to clone, relative to the library root.
Quote each path: {cmd:paths("WLD/a b.zip" "WLD/c.zip")}. A path may be a file,
or a folder, which selects every file beneath it, at the source and in the
manifest; {cmd:.provenance.json} sidecars, {cmd:.part} files and dot-folders
are machinery and are never selected. A path may start at a survey or vintage
folder, and the country and survey folders are then filled in from its name:
{cmd:WLD_2023_TIMSS_v01_M/Data/Original} means
{cmd:WLD/WLD_2023_TIMSS/WLD_2023_TIMSS_v01_M/Data/Original}, and
{cmd:WLD_2017_PISA-D_v01_M} works the same way. A folder's files are listed
in byte order. An absolute path,
or one that climbs out of the root with {cmd:..}, is refused.{p_end}

{phang}{opt to(path)} is the local root. {it:root}{cmd:/}{it:path} is cloned
to {it:to}{cmd:/}{it:path}; missing folders are created. It must lie outside
the library root: not the root itself, not inside it, and not a folder that
contains it, so a clone never writes or renames a library file.{p_end}

{phang}{opt root(path)} is the library root to copy from. The default is the
configured library root ({helpb datalib_root}: the {cmd:datalib} global,
{cmd:DATALIB_ROOT}, then the configuration files; never discovery). Its folder
name names its manifest file.{p_end}

{phang}{opt manifest(path)} is the folder holding {it:library}{cmd:.tsv}, or
that {cmd:.tsv} itself. The default is the {cmd:DATALIB_MANIFEST} environment
variable. With neither, the command refuses to run unless you give
{opt unrecorded}.{p_end}

{phang}{opt verify(sha256|size)} says how an {it:existing} local copy is
checked: {cmd:sha256}, the default, hashes it in full; {cmd:size} compares its
size with the recorded size, which is cheap and blind to a same-size
corruption. A row that records no size is hashed. Case is ignored.{p_end}

{phang}{opt unrecorded} clones files the manifest has no row for, unverified
(their {cmd:check} is {cmd:none}). Off by default.{p_end}

{title:Requirements}

{pstd}
Stata 16 or newer with Python configured ({cmd:python query}). Stata has no
SHA-256, no recursive folder walk and no file rename, so {cmd:datalib clone}
runs those few file operations through Stata's Python integration, using only
Python's standard library. Without Python, or with a Python that Stata cannot
load, it refuses to run (rc 198) and says why.{p_end}

{title:Examples}

{pstd}Clone one archive from the education library into a project's data
folder, checking it against the manifest:{p_end}

{phang}{cmd:. datalib clone, paths("WLD_2023_TIMSS_v01_M/Data/Original/T23_Data_SPSS_G4.zip") to("data/_datalib/datalib-edu") root("L:/datalib-edu") manifest("C:/GitHub/datalib-manifest/manifest")}{p_end}

{pstd}Every file of a vintage's {cmd:Data/Original} folder, checking existing
local copies by size only:{p_end}

{phang}{cmd:. datalib clone, paths("WLD_2023_TIMSS_v01_M/Data/Original") to("data/_datalib/datalib-edu") root("L:/datalib-edu") verify(size)}{p_end}

{title:Stored results}

{synoptset 20 tabbed}{...}
{p2col 5 20 24 2: Scalars}{p_end}
{synopt:{cmd:r(n)}}files selected{p_end}
{synopt:{cmd:r(n_kept)}}local copies kept{p_end}
{synopt:{cmd:r(n_copied)}}files copied{p_end}
{synopt:{cmd:r(n_failed)}}files that failed{p_end}
{p2col 5 20 24 2: Macros}{p_end}
{synopt:{cmd:r(to)}}the local root{p_end}
{synopt:{cmd:r(root)}}the library root copied from{p_end}
{synopt:{cmd:r(library)}}its folder name{p_end}
{synopt:{cmd:r(manifest)}}the manifest file used{p_end}

{pstd}
{cmd:r()} is returned when every file succeeded. The per-file report is left
in frame {cmd:dtlb_clone} whether or not any failed, one row per file:
{cmd:path}, {cmd:status} ({cmd:kept}, {cmd:copied}, {cmd:failed}),
{cmd:check} ({cmd:sha256}, {cmd:size}, {cmd:none}), {cmd:reason},
{cmd:local} and {cmd:bytes} (the recorded size). The data in memory are not
touched.{p_end}

{title:Also see}

{psee}
{helpb datalib}, {helpb datalib_root}, {helpb datalib_api##files:datalib files}
{p_end}
