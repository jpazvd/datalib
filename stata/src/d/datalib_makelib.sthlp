{smcl}
{hline}
{help datalib}{right:Version 2.2.0}
{cmd:help datalib_makelib}{right:Author: Joao Pedro Azevedo}
{right:Date: 2026-08-15}
{hline}

{title:Title}
{p2colset 9 24 22 2}{...}
{p2col :datalib_makelib}{hline 1} Build a synthetic microdata library.{p_end}
{p2colreset}{...}

{title:Syntax}
{p 6 16 2}{cmd:datalib makelib} [{cmd:,} {opt path(dir)} {opt fam:ilies(list)}
{opt count:ries(list)} {opt seed(#)} {opt replace} {opt quiet:ly}]{p_end}

{title:Description}
{pstd}{cmd:datalib makelib} writes a complete datalib library at a path you
choose: the IHSN folder grammar, master and adaptation vintages, labelled Stata
datasets, the original delivery, documentation, programs, and a
{cmd:datalib.yaml} per vintage. Every value in it is synthetic — drawn from
fixed distributions with a pinned seed — so two builds agree and no value
describes a real person or household.{p_end}

{pstd}It exists so this package can ship {it:no} microdata. A library cannot
travel through {cmd:datalib.pkg} in any case: {cmd:net install} places package
files in the PLUS tree by basename without preserving directories, so a nested
tree would arrive flattened, with most of its files overwriting one another. The
recipe ships instead of the result — which also means the library lands
somewhere writable, and belongs to you.{p_end}

{pstd}The generated library carries a {cmd:.datalib/marker} marker recording that it is
synthetic. It is {it:not} marked read-only: it is your copy, in your directory,
and depositing into it is the point.{p_end}

{pstd}The marker also carries the library's {cmd:id:}, a UUID written on the first build and kept by {opt replace}. It identifies the library wherever it is mounted: the per-user catalogue cache is keyed by it, so two spellings of one path share one cache. The id is returned in {cmd:r(id)}. An existing library gets one with {helpb datalib_config:datalib config, libraryid}.{p_end}

{title:Options} {synoptset 24 tabbed}{...}
{synopthdr:Options} {synoptline}
{synopt:{opt path(dir)}}Where to build. Default {cmd:datalib} in the working directory — which is also the first place {helpb datalib_root:datalib root} looks when nothing is configured.{p_end}
{synopt:{opt families(list)}}{it:qa} builds the complete factorial — 3 countries x 2 years x 2 surveys, each with 2 master and 2 adaptation vintages (48 vintages). Every dimension has two members, so "latest" has a wrong answer available and a checker that always returns the only item present fails instead of coinciding. Used by qa/test_det.do.{p_end}
{synopt:}Which survey shapes to generate. Default {cmd:generic}. {cmd:demo} builds a fictional library with linked module hierarchies: four countries from the ISO 3166-1 user-assigned ranges -- {cmd:QMA} Ruritania, {cmd:XAA} Arcadia, {cmd:XBB} Borduria, {cmd:ZZA} Syldavia -- across five surveys and eight vintages. {cmd:XHS} is a household survey (household + roster); {cmd:XSA} is a school assessment four levels deep (school + classroom + teacher + student, teacher and student being siblings, so asking for both is many-to-many); {cmd:XLF} is a labour force survey. Each module declares its own keys in {cmd:module_schema:} in {cmd:datalib.yaml} and in the {cmd:_dta} characteristics, so {cmd:datalib} plans the merge from the data rather than from a table. The four countries are registered in {cmd:stata/src/registry/countries.yaml} with region, income group and UNICEF region, so a demo library fills those columns and {helpb datalib_list:datalib list}'s {opt region()}, {opt income()} and {opt unicefregion()} filters can be exercised on it.{p_end}
{synopt:{opt countries(list)}}ISO3 codes. Its first entry is also the country used by every named family ({cmd:pnad}, {cmd:mics}, ...); the full list is used by the {cmd:generic} family. Default
{cmd:ZZA ZZB} — the ISO 3166-1 user-assigned range, so a generated library
cannot be mistaken for a real archive and a request for a real survey fails as
it should.{p_end}
{synopt:{opt seed(#)}}Random-number seed. Default 20260805.{p_end}
{synopt:{opt replace}}Rebuild over an existing library. Without it, the command
refuses to write into a directory it did not create.{p_end}
{synopt:{opt quietly}}Suppress the progress report.{p_end}
{synoptline}

{title:Families}
{pstd}The module names are not invented. Each family reproduces what this
repository documents:{p_end}

{p2colset 5 18 20 2}{...}
{p2col :{cmd:pnad}}{cmd:dom}, {cmd:pes}, {cmd:both}, plus a DTZ92 adaptation{p_end}
{p2col :{cmd:pnadc}}{cmd:tri}, {cmd:anual}, plus a PANEL adaptation
({cmd:idbas}, {cmd:idrs}){p_end}
{p2col :{cmd:saeb}}{cmd:student}{p_end}
{p2col :{cmd:mics}}{cmd:hh}, {cmd:hl}, {cmd:wm}, {cmd:mn}, {cmd:bh}, {cmd:ch},
{cmd:fs} ({cmd:mn} is optional and {cmd:fs} is MICS6 onwards){p_end}
{p2col :{cmd:dhs}}{cmd:household}, {cmd:women}, {cmd:children}{p_end}
{p2col :{cmd:generic}}the default: two countries, a household and a person module per vintage, plus one adaptation{p_end}
{p2col :{cmd:demo}}{cmd:household}+{cmd:roster}, and {cmd:school}+{cmd:classroom}+{cmd:teacher}+{cmd:student} -- fictional countries and surveys, built to exercise linked hierarchies{p_end}
{p2col :{cmd:qa}}{cmd:household}, {cmd:person}, plus an {cmd:HLT} adaptation -- the complete factorial, 48 vintages{p_end}

{pstd}The first five families reproduce module names this repository documents. {cmd:demo} and {cmd:qa} deliberately do not: their countries and survey acronyms are invented so a generated tree can never be mistaken for a real archive.{p_end}
{p2colreset}{...}

{pstd}The MICS and DHS families also generate an {cmd:HLT} adaptation whose
modules carry {cmd:svy_id}, {cmd:household_id} and {cmd:line_number}, and no
{cmd:cluster_id}. Which keys join such modules is decided when they are
loaded, in this order: the structure the vintage declares itself
({cmd:module_schema:} in its {cmd:datalib.yaml}, then {cmd:datalib_*}
characteristics on the files); for an adaptation of a registered collection
(HLT, IPUMS) that declares nothing, the collection registry's keys --
{cmd:svy_id cluster_id household_id} and
{cmd:svy_id cluster_id household_id line_number} for HLT; otherwise the legacy
keys {cmd:svy_id household_id} and {cmd:svy_id household_id line_number}. See
{help _dtlb_load##join:how modules are joined}.{p_end}

{pstd}PISA and PIRLS are deliberately absent. Nothing in this repository refers
to them, to plausible values, or to replicate weights, so generating them would
invent a shape rather than reproduce one; and assessment data is
student-within-school rather than person-within-household, so supporting it is a
change to the folder grammar and the registry, not an option on a demo
builder.{p_end}

{title:Examples}
{p 6 16 2}Build a library to try the package against:{p_end}
{p 8 12}{stata "datalib makelib"}{p_end}

{p 6 16 2}Build the fictional demo library, with the linked module hierarchies and the four registered demo countries:{p_end}
{p 8 12}{stata "datalib makelib, families(demo) path(mydemo)"}{p_end}

{p 6 16 2}Generate several documented survey shapes at once:{p_end}
{p 8 12}{stata "datalib makelib, families(\"pnad mics dhs\") path(mydemo) replace"}{p_end}

{title:Saved Results}
{synoptset 20 tabbed}
{synopthdr:Results}
{synoptline}
{synopt:{cmd:r(path)}}the library root{p_end}
{synopt:{cmd:r(vintages)}}number of vintages created{p_end}
{synopt:{cmd:r(id)}}the library's id, from its marker{p_end}
{synoptline}

{pstd}A generated library is synthetic in every value, as the description
above says: no observation in it describes a real person or household. Real
microdata deposited into one is a different matter -- see
{help datalib##legal:data responsibility and legal notices}.{p_end}

{title:Authors}
{p 4 4 2}Joao Pedro Azevedo, UNICEF (jpazevedo@unicef.org){p_end}
{p 4 4 2}Minh Cong Nguyen, World Bank{p_end}

{title:Also see}

{psee}
{helpb datalib} {helpb datalib_root:datalib root} {helpb _dtlb_put:datalib put} {helpb _dtlb_check:datalib check} {helpb _dtlb_catalog}
{p_end}
