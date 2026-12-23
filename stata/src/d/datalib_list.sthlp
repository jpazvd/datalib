{smcl}
{* *! version 2.3.0  16Dec2026
{vieweralsosee "datalib" "help datalib"}{...}
{vieweralsosee "datalib_study" "help datalib_study"}{...}
{vieweralsosee "datalib_browse" "help datalib_browse"}{...}
{vieweralsosee "datalib_api" "help datalib_api"}{...}
{vieweralsosee "nada" "help nada"}{...}
{viewerjumpto "Syntax" "datalib_list##syntax"}{...}
{viewerjumpto "Description" "datalib_list##description"}{...}
{viewerjumpto "Options" "datalib_list##options"}{...}
{viewerjumpto "Navigating" "datalib_list##nav"}{...}
{viewerjumpto "The registry, and what it does not cover" "datalib_list##registry"}{...}
{viewerjumpto "Examples" "datalib_list##examples"}{...}
{viewerjumpto "Stored results" "datalib_list##results"}{...}
{cmd:help datalib_list}{right:Version 2.3.0}
{hline}

{title:Title}

{p2colset 5 22 24 2}{...}
{p2col :{cmd:datalib list} {hline 2}}The library as a table{p_end}
{p2colreset}{...}

{marker syntax}{...}
{title:Syntax}

{p 8 17 2}
{cmd:datalib list}
[{cmd:,} {it:options}]

{synoptset 26 tabbed}{...}
{synopthdr}
{synoptline}
{syntab:Which view}
{synopt:{opt country}}one row per country: how many surveys, how many vintages, most recent year{p_end}
{synopt:{opt survey}}one row per survey: how many products, how many vintages{p_end}
{synopt:{opt prod:ucts}}one row per product -- a master, or one named adaptation{p_end}
{synopt:{opt vintages}}one row per vintage, laid out as {helpb nada} lays out a catalogue{p_end}
{synopt: }naming none gives the country view, which is the default -- and is
what bare {cmd:datalib} opens{p_end}

{syntab:Which rows}
{synopt:{opt countryc:ode(ccc)}}one or more ISO3 codes{p_end}
{synopt:{opt surveyc:ode(name)}}one or more survey codes, e.g. {cmd:MICS DHS}{p_end}
{synopt:{opt year(yyyy)}}one or more years{p_end}
{synopt:{opt vint:age(vNN)}}one or more master vintages{p_end}
{synopt:{opt kin:d(name)}}{cmd:master}, {cmd:adaptation}, or both{p_end}
{synopt:{opt mas:ter}}master vintages only -- the same filter as {cmd:kind(master)}{p_end}
{synopt:{opt adaptation}}adaptations only -- the same filter as {cmd:kind(adaptation)}{p_end}
{synopt:{opt region(code)}}World Bank region: {cmd:EAP ECA LAC MNA NAR SAR SSA WLD}{p_end}
{synopt:{opt income(code)}}World Bank income group: {cmd:LIC LMC UMC HIC NCL}{p_end}
{synopt:{opt unicef:region(code)}}UNICEF region: {cmd:LACRO ECARO MENARO EAPRO ESARO WCARO ROSA}{p_end}
{synopt: }{cmd:ALL} is also present, on aggregate rows such as {cmd:WLD} rather than on a country{p_end}

{syntab:Navigating}
{synopt:{opt lim:it(#)}}rows per page; default 20{p_end}
{synopt:{opt page(#)}}which page; default 1{p_end}
{synopt:{opt all}}every row at once, no paging{p_end}

{syntab:Which library}
{synopt:{opt root(path)}}library root; defaults to {cmd:${datalib}}{p_end}
{synopt:{opt library(path)}}the same thing, spelled as the front door spells it{p_end}
{synopt:{opt re:scan}}re-read the library from disk instead of reusing the catalogue{p_end}
{synoptline}
{p2colreset}{...}

{marker rescan}{...}
{title:When to rescan}

{pstd}
The table states how old its inventory is -- {cmd:just scanned} on the call
that read the library, and {cmd:scanned today} or {cmd:12 days old} on every
other call, later calls in the same session included -- so a reused answer is
never a silently stale one. The clock is the age of the last actual read of the library, and it
returns to zero when you rescan.
{p_end}
{pstd} Reading a library is expensive: 749 vintages on a network share took 155 seconds to scan and 0.01 seconds to reuse. So a scan is WRITTEN DOWN rather than repeated. It is kept in two places, and the first one that answers wins: beside the library itself, and mirrored in your own folder, {cmd:~/.datalib/catalog_cache} (or the folder that {cmd:$datalib_catalog_cache} or a {cmd:catalog_cache:} line in {cmd:datalib_config.yml} names; {helpb datalib_config:datalib config, list} shows which). The library copy is the authoritative one -- it describes the archive, so one person scanning it spares everyone else who reads that archive, across sessions and across machines. The mirror is served when it matches the library copy exactly, and also when the library carries no catalogue of its own -- because it was never scanned by anyone who could write to it, or because it is not reachable right now. In that second case the table says which, on its own line under the inventory age. Either way the mirror is checked against the paths inside it, so a catalogue can never answer about the wrong archive.
{p_end}

{pstd}
Naming {opt library()} does NOT force a re-read -- it did once, which meant
every call paid the full scan -- so pass {opt rescan} when the library has
changed underneath you, typically because a vintage was deposited since the
last scan. A rescan rewrites both copies and resets the clock to zero.
{p_end}

{pstd}
{bf:What a rescan will not do} (since 2.3.0). A rescan that finds no vintages
does not replace a saved catalogue that lists some: a network share that reads
as empty while it reconnects, or a folder moved out for a moment, looks exactly
like an empty library, and saving that emptied the catalogue for every reader.
Both copies are left as they were, and a warning names them; to record a
library that really was emptied, delete them and rescan. An answer with no
vintages is not kept for the session either, so the next call reads again. If
one copy cannot be written, a warning names it and the other copy is used; only
when neither can be saved does the command stop, with r(603), after saying how
to keep the catalogue it read.
{p_end}

{pstd}
The library copy lives in {cmd:.datalib/} at the root of the library -- the
library's own dot-directory, beside its marker file {cmd:marker}:
{cmd:catalog.csv}, the inventory, and {cmd:scans.csv}, a log of who scanned
it, from which machine, with which software, and when -- newest first. Its
{cmd:datalib} column is the version of the datalib package that scanned,
as {cmd:datalib config, list} reports it (since 2.3.0; earlier rows carry the
version stamp of one internal file, which can run ahead of the release). The
{cmd:library} column of {cmd:catalog.csv} is the library's folder name,
whatever name your configuration gives it. Both
are CSV so that R and Python read them as readily as Stata does, and the
timestamps are ISO 8601 for the same reason. The two files are written on the
first scan and rewritten if they are deleted. They are machinery, not content:
removing them costs one rescan and nothing else. Remove the files rather than
the directory, which also holds the marker.
{p_end}

{pstd}
Filters combine, and each accepts a list: {cmd:region(LAC SSA)} is a union,
{cmd:region(SSA) income(LIC)} an intersection. They nest to any depth --
{cmd:region(SSA) year(2015) kind(master)} narrows three times -- they apply to
both tables, and what was applied is printed above the table. The page links
carry the whole set, so moving to page 2 never widens what you are looking at.
{p_end}

{pstd}
{bf:You rarely need to type them.} Every cell that names a filter value is a
link to that filter: click {cmd:SSA} in the region column, {cmd:2015} in the
year column, {cmd:MICS} in the survey column, {cmd:master} in the kind column.
A cell link keeps whatever is already applied and replaces only its own axis,
so clicking a region while a year is set narrows to both rather than starting
over. In the country table the country code drills into that country's
vintages, carrying the filters with it.
{p_end}

{pstd}
{bf:And back off again.} The filter line carries a
{cmd:[remove last filter]} button, and a {cmd:[clear all]} once more than one
filter is applied. The line lists filters in the order you added them, so the
one the button removes is the one shown at the end of it.
{p_end}

{pstd}
{bf:Two counts, not one.} A vintage is a deposit; a survey is the thing that
was run. Three vintages of one survey and three separate surveys are both
"3" if only rows are counted, and they say opposite things about what a
library holds. {cmd:Catalogue:} gives both for the whole library and
{cmd:Matching:} gives both for what the filters left, on the same
{cmd:country}-{cmd:year}-{cmd:survey} definition the country table collapses
on -- so the totals and the {cmd:surveys} column cannot disagree.{p_end}

{pstd}
{bf:Where to start.} Bare {cmd:datalib} opens the country view: one row per
country, with how many surveys, how many vintages and how recent. That is the
"what is in here" table. The survey view answers "which vintages exactly" and
is one click away on any country code, or one word away as {cmd:datalib,}
{opt survey}. It names the country as well as coding it, and carries both the World Bank
region and the UNICEF region -- both of which filter.

{pstd}
{bf:One rule covers the naming:} the bare word is the {it:view},
the {cmd:...code()} form is the {it:filter}. {opt country} and {opt survey}
say which table to draw; {opt countrycode()} and {opt surveycode()} say which
rows to keep. Stata cannot declare {cmd:country} and {cmd:country()} in one
syntax, so one of them had to give -- and a rule that states in a sentence and applies to both axes is worth more than matching a habit from the other verbs in this one place.
{pstd} {cmd:datalib} with no subcommand runs {cmd:datalib list}, which is the country view. {helpb datalib_api##countries:datalib countries} draws the country table.
{marker description}{...}
{title:Description}
{pstd} {cmd:datalib list} shows what a library holds. It reads the same scan {helpb datalib_browse:datalib browse} reads and never touches the data in memory.
{pstd} Four views, because "what is in this library" has four honest answers at four grains. The {bf:country table} -- the default -- answers "which countries, and how much of each". The {bf:survey view} answers "which surveys, and how much of each". The {bf:products view} answers "what can I load" -- a survey plus a deliverable line, its master or one named adaptation. The {bf:vintages view} answers "which exact versions exist", and is laid out as {helpb nada} lays out a remote catalogue, because that is the same question asked of a different archive.
{pstd} In the country table the {cmd:ctry} code is a link to that country's surveys. In the survey view the product and vintage counts are links into the products and vintages tables for that survey. In the products and vintages views the {cmd:idno} is a link to {helpb datalib_study:datalib study} for that vintage. Both links carry the library they came from, so a click cannot silently land in a different archive.
{marker options}{...}
{title:Options}
{phang}{opt survey} switches to one row per survey -- year, survey code, and how many products and vintages it holds. {opt vintages} is the row-per-vintage view: masters and adaptations both appear there, and the {cmd:kind} column and the {cmd:idno} distinguish them.

{phang}{opt surveycode(name)} filters on the survey code. It is not spelled
{cmd:survey()} because {opt survey} is already the view switch, and one word
cannot be both a flag and an option.

{phang}{opt master} and {opt adaptation} filter on kind. Giving both is not a
contradiction and not an error: it is every row, which is the default, so it is
not reported as a filter.

{phang}{opt countrycode(ccc)}, {opt surveycode(name)}, {opt year(yyyy)},
{opt vintage(vNN)}, {opt region(code)}, {opt income(code)} and
{opt unicefregion(code)} narrow the table. What was applied is printed above
it: a table that quietly shows less than the library holds is worse than no
table.

{phang}{opt limit(#)}, {opt page(#)} and {opt all} page the output. They are
spelled as {helpb nada}'s are, deliberately.

{phang}{opt root(path)} and {opt library(path)} both name the library root.
Every sibling verb spells it {opt root()} and the front door spells it
{opt library()}; both work here so that neither habit is wrong.

{marker nav}{...}
{title:Navigating}

{pstd}
The bar under the table reports the window and offers the moves:

{phang2}{cmd:1-20 of 104 countries   [Prev] Page 1/6 [Next]}{p_end}

{pstd}
{cmd:[Prev]} and {cmd:[Next]} are links that re-run the command with
{opt page()} moved and every filter preserved. {opt all} drops the window.

{pstd}
A {cmd:{c -(}stata{c )-}} link works only while the command it replays is at
most 253 characters. A long library path and several filters can push one past
that; such a link shows its label as plain text, rather than raw markup.

{marker registry}{...}
{title:The registry, and what it does not cover}

{pstd}
{cmd:region}, {cmd:income} and {cmd:unicef} come from {cmd:stata/src/registry/countries.yaml}, which ships with the package. A country the registry does not list still appears in the table -- the {bf:filesystem decides what exists, not the registry} -- but with those three columns empty, and a filter on them cannot include it. The footer says how many rows that affects rather than letting them vanish.
{pstd} {bf:Coverage is now broad.} Measured 2026-09-07, {cmd:countries.yaml} carries {bf:254 entries}, refreshed from the UNICEF Country and Region Metadata API, so on a real archive these columns are populated for all but reserved and provisional codes. The footer still reports any rows the registry does not know, because a library holding such a code needs the gap explained rather than hidden. That is a prompt: the fix is entries in
the registry, and the command displays them the moment they are there.

{pstd}
{bf:There is no lending category.} {cmd:IDA}/{cmd:IBRD}/{cmd:Blend} is a
different classification from {cmd:LIC}/{cmd:LMC}/{cmd:UMC}/{cmd:HIC} and the
two disagree for a good number of countries, so it cannot be derived from what
is here. Adding a {cmd:lending:} field to {cmd:countries.yaml} is what it would
take.

{marker examples}{...}
{title:Examples}

{pstd}Everything, by country -- the default, and spellable:{p_end}
{phang2}{cmd:. datalib list}{p_end}
{phang2}{cmd:. datalib list, country}{p_end}

{pstd}Every survey, twenty at a time, with how many products and vintages each holds:{p_end}
{phang2}{cmd:. datalib list, survey}{p_end}

{pstd}Every vintage, twenty at a time:{p_end}
{phang2}{cmd:. datalib list, vintages}{p_end}

{pstd}One country's surveys:{p_end}
{phang2}{cmd:. datalib list, survey countrycode(ARG)}{p_end}

{pstd}Low-income countries in Sub-Saharan Africa:{p_end}
{phang2}{cmd:. datalib list, region(SSA) income(LIC)}{p_end}

{pstd}Every MICS master vintage from 2015:{p_end}
{phang2}{cmd:. datalib list, vintages surveycode(MICS) year(2015) master}{p_end}

{pstd}Every adaptation of a MICS survey:{p_end}
{phang2}{cmd:. datalib list, vintages surveycode(MICS) adaptation}{p_end}

{pstd}A whole page at a time, or none:{p_end}
{phang2}{cmd:. datalib list, survey limit(50) page(2)}{p_end}
{phang2}{cmd:. datalib list, survey all}{p_end}

{pstd}Against a library other than the configured one:{p_end}
{phang2}{cmd:. datalib list, library(S:/datalib)}{p_end}

{marker results}{...}
{title:Stored results}

{pstd}{cmd:datalib list} stores the following in {cmd:r()}:{p_end}

{synoptset 22 tabbed}{...}
{p2col 5 22 26 2: Macros}{p_end}
{synopt:{cmd:r(n)}}rows after filtering{p_end}
{synopt:{cmd:r(n_shown)}}rows on this page{p_end}
{synopt:{cmd:r(page)}}{cmd:r(n_pages)} -- where you are{p_end}
{synopt:{cmd:r(view)}}{cmd:country}, {cmd:survey}, {cmd:products} or {cmd:vintages}{p_end}
{synopt:{cmd:r(root)}}the library listed{p_end}
{synopt:{cmd:r(filtered)}}the filters applied, as written{p_end}
{synopt:{cmd:r(unclassified)}}rows a registry filter could not classify{p_end}
{synopt:{cmd:r(n_unregistered)}}countries with no registry entry{p_end}
{p2colreset}{...}

{title:Also see}

{psee}
Online: {helpb datalib}, {helpb datalib_study:datalib study}, {helpb datalib_browse:datalib browse},
{helpb datalib_api}, {helpb nada}
{p_end}
