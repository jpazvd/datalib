{smcl}
{* *! version 2.1.0  12Dec2026
{cmd:help _dtlb_modspec}{right:Version 2.1.0}
{hline}

{title:Title}

{p2colset 5 22 24 2}{...}
{p2col :{cmd:_dtlb_modspec} {hline 2}}Resolve a module's declared structure{p_end}
{p2colreset}{...}

{title:Syntax}

{p 8 17 2}
{cmd:_dtlb_modspec}{cmd:,} {opt dir(path)} {opt mod:ule(name)} [{opt stem(string)}]

{p 8 17 2}
{cmd:_dtlb_modspec}{cmd:,} {opt coll:ection(name)}

{title:Description}

{pstd}
{cmd:_dtlb_modspec} answers, for one module of one vintage: what is its unit of
observation, which variables identify a row, and what does it hang off. It is
an internal helper used by {helpb _dtlb_mergeplan} and {helpb datalib}.

{title:Resolution order}

{phang}1. {cmd:datalib.yaml} {cmd:module_schema:} — the {bf:authority}. It is
language-neutral, so the R and Python clients read the same declaration and the
golden conformance cases stay comparable.{p_end}

{phang}2. {cmd:_dta} characteristics — the {bf:mirror}, for a {cmd:.dta} that
has left its folder. Characteristics are Stata-only, so they can never be the
authority without making the three implementations disagree by construction.{p_end}

{phang}3. The legacy hardcoded table, for archives predating any declaration:
masters and unregistered collections.{p_end}

{pstd}
An adaptation of a {bf:registered collection} (HLT, IPUMS) none of whose
requested modules declares anything by 1 or 2 is joined on the collection
registry instead of 3 -- a decision about the whole vintage, so it is taken by
{helpb datalib} and executed by {helpb _dtlb_mergeplan}{cmd:, collection()}.
This command only reads the registry; see below.{p_end}

{pstd}
{cmd:r(source)} reports which stage answered: a resolver that will not say how
it decided cannot be audited.

{pstd}
A declaration needs {bf:both} a level and keys. A level alone is not a
declaration: the planner would fail later on the missing key with an error
pointing at the data rather than at the incomplete metadata.

{title:The collection registry}

{pstd}
With {opt collection()} and no {opt module()}, {cmd:_dtlb_modspec} reads
{cmd:collections.yml}: the modules a collection ships, the level of each
({cmd:hh}, {cmd:person} or {cmd:birth}), the person-line variable to rename to
{cmd:line_number} where it is called something else (HLT {cmd:hhmembers}:
{cmd:hh_line_number}; IPUMS {cmd:hl} {cmd:lineno}, {cmd:ch} and {cmd:fs}
{cmd:linech}, {cmd:wm} {cmd:linewm}, {cmd:mn} {cmd:linemn}), the merge keys,
the modules a load with no {opt module()} asks for, and the variables that
number records and identify nothing. For HLT the keys are
{cmd:svy_id cluster_id household_id} at household level and
{cmd:svy_id cluster_id household_id line_number} at person level. The file is
the same bytes the R and Python legs read, ported from
unicef-drp/datalib-unicef-dev v0.9.33 ({cmd:config/collections.yml}).{p_end}

{pstd}
{bf:Contract 2} (v1.17.0). The IPUMS keys were verified on the IPUMS MICS
deposits (BLR and BGD 2019, v04_A_IPUMS): {cmd:sample cluster hhno} at household
level, plus {cmd:line_number} at person level, plus {cmd:linenobh} for the
birth history {cmd:bh}, a {cmd:birth}-level module (several rows per woman,
{cmd:linewm} read as {cmd:line_number}). IPUMS's default modules are {cmd:hh}
and {cmd:hl}, and {cmd:serial} is a {bf:record counter} -- the IPUMS syntax sets
it to {cmd:_n-1} in each file, so it pairs unrelated records and is never a key.
A file declaring any other contract version is error 198.{p_end}

{pstd}
It is looked for beside this command -- {cmd:stata/src/registry/} in a source
tree, the {cmd:c/} directory of the installation otherwise, where
{cmd:net install} puts it -- and only then on the ado-path. Not found is
error 601: falling back to other keys would load a different dataset
silently.{p_end}

{title:What it does not do}

{pstd}
It reports what is {bf:declared}. It does not verify that the named variables
exist or that the keys are unique — that is {helpb _dtlb_mergeplan}'s job,
against the data in hand, because a declaration is a claim rather than a fact.

{title:Stored results}

{synoptset 20 tabbed}{...}
{p2col 5 20 24 2: Macros}{p_end}
{synopt:{cmd:r(level)}}unit of observation; empty when nothing is declared{p_end}
{synopt:{cmd:r(keys)}}variables that uniquely identify a row{p_end}
{synopt:{cmd:r(parent)}}module one level up; empty at a root{p_end}
{synopt:{cmd:r(parentkeys)}}the parent's keys, which this module also carries{p_end}
{synopt:{cmd:r(source)}}{cmd:yaml} | {cmd:char} | {cmd:legacy} | {cmd:none}{p_end}

{p2col 5 20 24 2: Macros, with collection()}{p_end}
{synopt:{cmd:r(registered)}}1 when the registry carries the collection, else 0{p_end}
{synopt:{cmd:r(collection)}}the collection, uppercased{p_end}
{synopt:{cmd:r(modules)}}the modules it ships, in registry order{p_end}
{synopt:{cmd:r(hh_modules)}}those at household level{p_end}
{synopt:{cmd:r(person_modules)}}those at person level{p_end}
{synopt:{cmd:r(birth_modules)}}those at birth level{p_end}
{synopt:{cmd:r(keys_hh)}}household-level merge keys{p_end}
{synopt:{cmd:r(keys_person)}}person-level merge keys{p_end}
{synopt:{cmd:r(keys_birth)}}birth-level merge keys, where the collection has any{p_end}
{synopt:{cmd:r(default_modules)}}what a load with no {opt module()} asks for; every module unless the registry names some{p_end}
{synopt:{cmd:r(record_counters)}}variables that number records and identify nothing (IPUMS {cmd:serial}){p_end}
{synopt:{cmd:r(level_}{it:m}{cmd:)}}{cmd:hh} | {cmd:person} | {cmd:birth}{p_end}
{synopt:{cmd:r(linevar_}{it:m}{cmd:)}}the person-line variable, where it is not {cmd:line_number}{p_end}
{synopt:{cmd:r(contract_version)}}the registry's contract version (2){p_end}
{synopt:{cmd:r(registry)}}the file read{p_end}

{title:Also see}

{psee}
{helpb datalib}, {helpb _dtlb_mergeplan}, {helpb datalib_whence:datalib whence}
