{smcl}
{* *! version 2.3.0  17Dec2026
{cmd:help _dtlb_mergeplan}{right:Version 2.3.0}
{hline}

{title:Title}

{p2colset 5 22 24 2}{...}
{p2col :{cmd:_dtlb_mergeplan} {hline 2}}Plan and execute a multi-module load{p_end}
{p2colreset}{...}

{title:Syntax}

{p 8 17 2}
{cmd:_dtlb_mergeplan}{cmd:,} {opt dir(path)} {opt stem(string)} {opt mod:ules(namelist)}
[{opt strict} {opt nowarn:ing}]

{p 8 17 2}
{cmd:_dtlb_mergeplan}{cmd:,} {opt dir(path)} {opt stem(string)} {opt mod:ules(namelist)}
{opt coll:ection(name)} [{opt strict} {opt nowarn:ing} {opt base:only}]

{title:Description}

{pstd}
{cmd:_dtlb_mergeplan} loads one or more modules of a vintage, joined along the
hierarchy they declare about themselves (see {helpb _dtlb_modspec}), and leaves
the result in memory. It is the internal helper behind {helpb datalib}'s
{opt module()} option.

{title:What it refuses, and why that is the point}

{pstd}
{cmd:teacher} and {cmd:student} are both children of {cmd:classroom}. Asking
for the two together is many-to-many, and merging it blindly returns one row
per {bf:pair} — 3 teachers by 30 students is 90 rows that look exactly like
data. This command errors instead, naming both modules and their common
parent.

{pstd}
Every other failure mode here announces itself; a cartesian product does not.

{title:Validation}

{pstd}
Keys are checked {bf:against the data in hand}: the variables must exist, and
they must actually identify rows, before anything is merged on them. A wrong
declaration that is trusted produces a wrong answer silently, which is worse
than no declaration at all.

{pstd}
One module on the {bf:legacy} table is not checked: with nothing to join, its
keys -- this package's guess about data that never declared itself -- are not
used, so they cannot be wrong. Declared keys ({cmd:yaml}, {cmd:char}) are
checked even on one module.{p_end}

{title:The registry join: collection()}

{pstd}
For an adaptation of a registered collection (HLT, IPUMS) whose requested
modules declare nothing, {helpb datalib} passes {opt collection()} and the join
is the collection registry's ({helpb _dtlb_modspec}{cmd:, collection()}), the
contract join the R and Python legs perform:{p_end}

{phang2}- every module must be one the collection ships, and its file must be
there: a missing one is error 601, and the message lists the {cmd:.dta}
files {cmd:Data/Stata} does hold (since 2.3.0);{p_end}
{phang2}- a person or birth module whose person-line variable is not
{cmd:line_number} has it renamed to {cmd:line_number} (HLT {cmd:hhmembers}:
{cmd:hh_line_number}; IPUMS {cmd:hl}: {cmd:lineno}, {cmd:wm} and {cmd:bh}:
{cmd:linewm});{p_end}
{phang2}- with two or more modules, each module's registry keys are checked
first -- present (else error 111), never missing and unique (else 459);{p_end}
{phang2}- person modules chain {cmd:1:1} on the person keys, in the order
requested, then household modules attach {cmd:m:1} on the household keys
({cmd:1:1} when no person or birth module was asked for). For HLT the keys are
{cmd:svy_id cluster_id household_id [line_number]}, for IPUMS
{cmd:sample cluster hhno [line_number]};{p_end}
{phang2}- a {bf:birth} module (IPUMS {cmd:bh}: one row per birth, several per
woman, keyed {cmd:sample cluster hhno line_number linenobh}) is the base of its
own join, and household modules attach {cmd:m:1}. Asked for with any person
module it is refused, error 198, before anything is read: the person chain is
{cmd:1:1}, so every person row would repeat once per birth. Load {cmd:bh}
alone or with {cmd:hh}, and join the mother's module yourself, many-to-one on
the person keys.{p_end}

{pstd}
Both joins are {bf:outer}: a household with no interviewed person is a row, and
so is a person missing from the household file. That is the difference from the
planner, which keeps the finest module's rows only. Where a variable is in both
files, the data already joined keeps its value. {cmd:r(unmatched)} counts rows
that found no household row; {opt strict} makes them an error.{p_end}

{pstd}
{opt baseonly} loads the base module alone -- the first person module requested,
else the birth module, else the first household one -- renamed but not joined. It is {helpb datalib}'s
{opt nomerge} on this path.{p_end}

{title:The report}

{pstd}
The join is reported by default. A join the user cannot see is a join they
cannot check.

{pstd}
The diagnostic number is the {bf:fan-out} — how many distinct parent keys the
finer module carries — not each module's own unique count, which validation has
already proved equal to its row count. 400 persons over 120 households is
one-to-many; 400 over 400 would be one-to-one and would mean the join did the
wrong thing.

{title:Options}

{phang}{opt strict} promotes unmatched rows from a warning to an error.{p_end}
{phang}{opt nowarning} suppresses the report.{p_end}

{title:Stored results}

{synoptset 24 tabbed}{...}
{p2col 5 24 28 2: Macros}{p_end}
{synopt:{cmd:r(plan)}}the join performed, e.g. {cmd:student <- classroom}{p_end}
{synopt:{cmd:r(spec_source)}}{cmd:yaml} | {cmd:char} | {cmd:legacy} | {cmd:mixed} | {cmd:registry}{p_end}
{synopt:{cmd:r(base)}}the finest module; the result is one row per unit of it (registry join: the first module joined){p_end}
{synopt:{cmd:r(collection)}}registry join only: the collection{p_end}
{synopt:{cmd:r(keys)}}registry join only: the keys joined on{p_end}
{p2col 5 24 28 2: Scalars}{p_end}
{synopt:{cmd:r(n_modules)}}how many modules were joined{p_end}
{synopt:{cmd:r(unmatched)}}rows that failed to match a parent{p_end}
{synopt:{cmd:r(rows_}{it:module}{cmd:)}}rows in each module{p_end}
{synopt:{cmd:r(distinct_}{it:module}{cmd:)}}distinct join keys carried{p_end}

{title:Also see}

{psee}
{helpb datalib}, {helpb _dtlb_modspec}, {helpb datalib_whence:datalib whence}
