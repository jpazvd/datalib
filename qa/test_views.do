*===============================================================================
* qa/test_views.do
* -------------------------------------------------------------------------------
* The display verbs -- the screens a user reads, as opposed to the r() a script
* reads. Home for datalib study now, and for datalib list when it lands.
*
*   VIEW-1   study renders a vintage and names it
*   VIEW-2   an omitted vm() takes the LATEST master, not the first listed
*   VIEW-3   declared metadata reaches the screen
*   VIEW-4   an undeclared field is printed EMPTY, not dropped
*   VIEW-5   modules are named, and their source is stated
*   VIEW-6   an adaptation is addressable and says so
*   VIEW-7   a missing vintage is refused with something to click
*   VIEW-8   an adaptation named by halves is refused, not guessed at
*   VIEW-9   study opens no data
*   VIEW-10  the r() contract
*   VIEW-11  library() and root() name the same thing
*   VIEW-61  provenance sidecars are neither listed nor counted
*   VIEW-63  an undeclared IPUMS adaptation: registry keys, links that render,
*            and a note when the vintage has no datalib.yaml; each module's
*            own keys (birth for bh) and the raw line variable; HLT likewise
*   VIEW-64  every file a view counts is a link to that file: datalib files,
*            datalib, ... doc, the DATA / DOC / PROGRAMS clicks, study's counts
*   VIEW-65  datalib vintages: a row per vintage linked to study, its file
*            links, the latest marks, the 780 ceiling; study without Data/Stata
*   VIEW-66  a file with a provenance sidecar is followed by a [provenance]
*            link to it; names, counts and r() unchanged; orphans unlisted
*   VIEW-67  datalib study and datalib list on long roots: a link whose
*            command passes 253 characters becomes its bare label
*   VIEW-68  an empty answer is not kept; a frame says which library it
*            holds; a partial specification reads the saved catalogue (#231)
*   VIEW-69  "just scanned" only on the call that scanned (#237)
*   VIEW-70  every Load link datalib study offers opens its data, producer
*            files and a lone <idno>.dta included (#241)
*   VIEW-71  Doc and Programs are listed with their sub-folders (#242)
*
* WHY A SUITE OF ITS OWN
*
* PR #136 fixed a receipt that computed the right answer and printed nothing,
* and could do so for a year because every assertion in the package read r().
* r() was right. Display defects are invisible to r()-based checks by
* construction, so they need checks that read the SCREEN -- and scattering
* those through DET, whose subject is vintage arithmetic, is how they get lost.
*
* Run: stata-mp -b do qa/test_views.do  (or interactively)
* Exit code: non-zero on any test failure.
*===============================================================================

clear all
set more off
version 16

capture log close _all
capture mkdir "qa/logs"
log using "qa/logs/test_views.log", replace text

*-- environment ----------------------------------------------------------------
local repo "`c(pwd)'"

* This run's scratch folder; the per-user catalogue copies go there too, so a
* suite run on its own writes nothing into the operator's ~/.datalib (#229).
include "`repo'/qa/_qa_scratch.do"
adopath ++ "`repo'/stata/src/_"
adopath ++ "`repo'/stata/src/d"
adopath ++ "`repo'/stata/src/g"
adopath ++ "`repo'/stata/src/y"
* THE REGISTRY DIRECTORY IS NOT OPTIONAL HERE, and leaving it out was a real
* defect rather than an oversight of no consequence. __dtlb_regname resolves
* countries.yaml with -findfile-, which walks the adopath. Without this line the
* repo copy is not on that path at all, so on any machine where datalib has been
* installed -- which includes this one, and includes the machine that runs the
* acceptance test immediately before this suite -- findfile returns the copy in
* PLUS instead. Measured 2026-09-02: it resolved
* C:/Users/.../ado/plus/c/countries.yaml, 19594 bytes from 20 August, while the
* repo copy was 71469 bytes with 250 entries.
*
* VIEW-50 then shrinks the REPO copy and asks the resolver what changed. Nothing
* had, because it was never reading that file. The suite passed anyway for as
* long as some earlier do-file in the same Stata session happened to leave the
* registry directory on the adopath -- which is to say it passed on residue.
adopath ++ "`repo'/stata/src/registry"

global datalib "`repo'/qa/fixtures/library"
global datalib_checked "${datalib}"
capture local _probe : dir "${datalib}/XAA" dirs "*"
if _rc {
    display as error "fixture library missing at ${datalib}"
    exit 601
}

local nfail 0

* A screen is read back off a log. The default linesize WRAPS these rows, and a
* substring check against a wrapped line fails on correct output -- the LD-8
* lesson. Widened for the whole suite and restored at the end.
local _ls0 = c(linesize)
set linesize 240

* One capture file for the whole suite, declared here so it outlives each vcap
* call. Overwritten per call, which is all any check needs.
tempfile vcapfile
global v_file "`vcapfile'"

*-- capture helper --------------------------------------------------------------
* Runs a command with the console captured to a file, and leaves behind:
*   ${v_rc}      the return code
*   ${v_lines}   non-blank lines captured -- the non-vacuity guard
*   ${v_file}    the capture, for -strpos- checks
* A program rather than repeated inline code because eleven cases need it, and
* because -capture- inside a program cannot leak a half-open log to the suite.
capture program drop vcap
program define vcap
    * The whole line via `0', NOT -syntax anything(everything)-: a wrapped
    * command carries its own comma, and -syntax- reads everything after it as
    * options of the WRAPPER and stops with rc 101. Measured on the first run.
    local cmd `"`0'"'
    * The capture file is declared by the SUITE, not here: a -tempfile- is
    * erased when the program that declared it exits, so vhas found nothing to
    * read and stopped with rc 601 -- measured on the first run.
    quietly log using "${v_file}", replace text name(vcap)
    capture noisily `cmd'
    global v_rc = _rc
    quietly log close vcap

    local n 0
    tempname fh
    file open `fh' using "${v_file}", read text
    file read `fh' l
    while r(eof)==0 {
        if trim(`"`macval(l)'"') != "" local n = `n' + 1
        file read `fh' l
    }
    file close `fh'
    global v_lines = `n'
end

* Does the capture contain this text?
capture program drop vhas
program define vhas, rclass
    * Same reason as vcap: a needle may hold commas and colons.
    local needle `"`0'"'
    local hit 0
    tempname fh
    file open `fh' using "${v_file}", read text
    file read `fh' l
    while r(eof)==0 {
        if strpos(`"`macval(l)'"', `"`needle'"') local hit 1
        file read `fh' l
    }
    file close `fh'
    return local hit = `hit'
end

capture program drop chk
program define chk
    * cond(string asis), as qa/test_det.do declares it: cond(integer) takes a
    * literal integer token and rejects an EXPRESSION, so `cond(`n' > 0)' is
    * rc 198 -- measured. asis keeps the expression intact to be evaluated here.
    syntax , cond(string asis) [ msg(string) ]
    if !(`cond') {
        display as error `"FAIL: `msg'"'
        display as error `"      condition: `cond'"'
        global v_fail = ${v_fail} + 1
        exit
    }
    global v_n = ${v_n} + 1
    display as result `"PASS: `msg'"'
end
global v_fail = 0
global v_n = 0

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-1..2 -- study renders, and picks the latest master"
display as text _dup(80) "="
*===============================================================================
* The XAA_2015_XHS fixture carries v01_M and v02_M. An omitted vm() must take
* v02: "latest" is the numeric maximum and not whichever the filesystem lists
* first. Asserting on v02 means a wrong answer is available to be wrong with.

vcap datalib study, country(XAA) year(2015) survey(XHS)

chk, cond(${v_lines} > 0) msg("VIEW-1a study printed something (${v_lines} lines)")
chk, cond(${v_rc} == 0)   msg("VIEW-1b study returned rc 0 (got ${v_rc})")

vhas Study: XAA_2015_XHS_v02_M
chk, cond(`r(hit)') msg("VIEW-2 an omitted vm() took the latest master, v02")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-3..5 -- what the vintage declares, and where it came from"
display as text _dup(80) "="
*===============================================================================
* v01_M carries a datalib.yaml; v02_M does not. So the same command against the
* two vintages exercises both halves of the metadata story, and the fixture
* needs no new files to do it.

vcap datalib study, country(XAA) year(2015) survey(XHS) vm(v01)

vhas datalib_makelib
chk, cond(`r(hit)') msg("VIEW-3a the declared producer reaches the screen")
vhas synthetic data - no restrictions
chk, cond(`r(hit)') msg("VIEW-3b the declared license reaches the screen")

* VIEW-4 is the doctrine check: nada study HIDES a field the source did not
* send; this one prints it empty, because a local library is being built and an
* empty Producer: is a prompt to fill it in. Title is declared by nothing in
* the fixture, so the label must be present with no value after it.
vhas Title
chk, cond(`r(hit)') msg("VIEW-4 an undeclared field is printed empty, not dropped")

vhas Modules (declared)
chk, cond(`r(hit)') msg("VIEW-5a module names come from the yaml when it has them")
vhas household
chk, cond(`r(hit)') msg("VIEW-5b the module is named")

* ...and without a yaml the same screen says where it fell back to, rather than
* presenting an inference as a declaration.
vcap datalib study, country(XAA) year(2015) survey(XHS) vm(v02)
vhas inferred from Data/Stata
chk, cond(`r(hit)') msg("VIEW-5c with no yaml, the screen states the fallback")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-6 -- an adaptation is addressable"
display as text _dup(80) "="
*===============================================================================

vcap datalib study, country(XAA) year(2015) survey(XHS) vm(v01) va(v01) collection(HCL)
chk, cond(${v_rc} == 0) msg("VIEW-6a the adaptation renders (rc ${v_rc})")
vhas XAA_2015_XHS_v01_M_v01_A_HCL
chk, cond(`r(hit)') msg("VIEW-6b it is identified by its own folder name")
vhas adaptation
chk, cond(`r(hit)') msg("VIEW-6c the screen says which kind it is")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-7..8 -- refusals say what to do next"
display as text _dup(80) "="
*===============================================================================
* A refusal that only says 198 leaves the reader to guess which of four
* coordinates was wrong. Both of these name the problem and offer a next step.

vcap datalib study, country(XAA) year(2015) survey(XHS) vm(v09)
chk, cond(${v_rc} == 198) msg("VIEW-7a a missing vintage is refused (rc ${v_rc})")
vhas XAA_2015_XHS_v09_M
chk, cond(`r(hit)') msg("VIEW-7b the refusal names the vintage it looked for")
vhas See which vintages exist
chk, cond(`r(hit)') msg("VIEW-7c the refusal offers somewhere to go")

* An adaptation is identified by collection AND va. Naming one without the
* other is ambiguous, and guessing would silently show a different vintage
* than the one asked for.
vcap datalib study, country(XAA) year(2015) survey(XHS) vm(v01) va(v01)
chk, cond(${v_rc} == 198) msg("VIEW-8 va() without collection() is refused (rc ${v_rc})")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-9 -- a fact sheet is not a load"
display as text _dup(80) "="
*===============================================================================
* study describes a vintage you have NOT opened. If it opened one, it would
* answer a question the user did not ask and destroy the data in memory doing
* it -- which is the defect PR #135 fixed on the doc/programs path.

sysuse auto, clear
quietly datalib study, country(XAA) year(2015) survey(XHS) vm(v01)
chk, cond(_N == 74) msg("VIEW-9 study left the caller's data alone (_N=`=_N', expected 74)")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-10 -- the r() contract"
display as text _dup(80) "="
*===============================================================================

quietly datalib study, country(XAA) year(2015) survey(XHS) vm(v01)
local r_idno "`r(idno)'"
local r_kind "`r(kind)'"
local r_nmod "`r(n_modules)'"
local r_yaml "`r(has_yaml)'"
local r_ndoc "`r(n_doc)'"

chk, cond("`r_idno'"=="XAA_2015_XHS_v01_M") msg("VIEW-10a r(idno) identifies the vintage (`r_idno')")
chk, cond("`r_kind'"=="master")              msg("VIEW-10b r(kind) is master (`r_kind')")
chk, cond(`r_nmod'==2)                       msg("VIEW-10c r(n_modules) counts both modules (`r_nmod')")
chk, cond("`r_yaml'"=="1")                   msg("VIEW-10d r(has_yaml) records that metadata existed")
chk, cond(`r_ndoc'==1)                       msg("VIEW-10e r(n_doc) counts the Doc folder (`r_ndoc')")

* The counts must READ THE FOLDER, not report a constant. The master's
* Data/Original holds two .csv deliveries and the adaptation's holds only
* .provenance, so the same field must come back 2 and 1. The first draft of
* this check asserted `n != 0 | n == 0', which is true of every number -- a
* vacuous check, the thing NADAV-9 was criticised for.
*
* It also pins a measured detail: `: dir ... files "*"' COUNTS the dotfile
* .provenance on Windows. If that ever changes, this says so rather than the
* count quietly sliding by one.
quietly datalib study, country(XAA) year(2015) survey(XHS) vm(v01)
local m_norig = r(n_original)
quietly datalib study, country(XAA) year(2015) survey(XHS) vm(v01) va(v01) collection(HCL)
local a_norig = r(n_original)
chk, cond(`m_norig' == 2) msg("VIEW-10f the master's Data/Original is counted (`m_norig', expected 2)")
chk, cond(`a_norig' == 1) msg("VIEW-10g the adaptation counts its lone .provenance (`a_norig', expected 1)")
chk, cond(`m_norig' != `a_norig') msg("VIEW-10h the count reads the folder rather than reporting a constant")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-11 -- library() and root() name the same thing"
display as text _dup(80) "="
*===============================================================================
* Every sibling verb spells it root(); the front door spells it library().
* Accepting only one would make a habit learned elsewhere in the package wrong
* here, which is the inconsistency this verb was asked not to repeat.

quietly datalib study, country(XAA) year(2015) survey(XHS) vm(v01) root("${datalib}")
local by_root "`r(dir)'"
quietly datalib study, country(XAA) year(2015) survey(XHS) vm(v01) library("${datalib}")
local by_lib "`r(dir)'"
chk, cond("`by_root'"=="`by_lib'" & "`by_root'"!="") ///
    msg("VIEW-11 root() and library() resolve identically")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-12..13 -- the offered links are commands that RUN"
display as text _dup(80) "="
*===============================================================================
* A link is only text until someone presses it, so nothing caught that the
* [Data files] link passed vm() to -datalib files-, which spells that option
* master_version(). It answered rc 198 on click. Found by reading, in the
* neighbourhood of a Copilot comment about a different defect on the same line.
*
* These run what the links fire. Not by scraping the SMCL -- that would test
* the scraper -- but by issuing the same commands the emitting code builds,
* against the same fixture.

quietly datalib study, country(XAA) year(2015) survey(XHS) vm(v01)
local L_root "`r(root)'"

* kind(master) is part of the link for a reason: datalib_resolve defaults to
* kind(adaptation) collection(HLT), so omitting it hunts for an adaptation
* that is not there. Dropping it from this line is the negative control.
capture datalib files, country(XAA) year(2015) survey(XHS) root("`L_root'") ///
    master_version(v01) kind(master) section(data)
chk, cond(_rc == 0) msg("VIEW-12a the [Data files] link is a command that parses (rc `=_rc')")

capture datalib vintages, country(XAA) year(2015) survey(XHS) root("`L_root'")
chk, cond(_rc == 0) msg("VIEW-12b the [Other vintages] link parses (rc `=_rc')")

sysuse auto, clear
capture datalib, country(XAA) year(2015) survey(XHS) vm(v01) library("`L_root'") doc
chk, cond(_rc == 0) msg("VIEW-12c the [Documentation] link parses (rc `=_rc')")

* VIEW-13: the root must TRAVEL. A study run against an explicit library that
* offered links without it would send the reader to whatever ${datalib} holds
* -- a different archive, silently. Proved by unsetting ${datalib} entirely:
* if the links carry the root, they still work; if they lean on the global,
* they cannot.
local _keep "${datalib}"
global datalib ""
capture datalib vintages, country(XAA) year(2015) survey(XHS) root("`_keep'")
local rc13 = _rc
global datalib "`_keep'"
chk, cond(`rc13' == 0) msg("VIEW-13 a link carrying root() works with the global unset (rc `rc13')")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-20..27 -- datalib list"
display as text _dup(80) "="
*===============================================================================

* --- the two views ---------------------------------------------------------
sysuse auto, clear
vcap datalib list
chk, cond(${v_rc} == 0)  msg("VIEW-20a the country table renders (rc ${v_rc})")
chk, cond(_N == 74)      msg("VIEW-20b list left the caller's data alone (_N=`=_N')")
vhas ctry
chk, cond(`r(hit)') msg("VIEW-20c the country table has a header")

vcap datalib list, vintages
chk, cond(${v_rc} == 0) msg("VIEW-21a the survey view renders (rc ${v_rc})")
* The idno must carry the VERSION. The first draft ran an already-formatted
* "v01" back through real() and printed "v._M" for every row, which collapsed
* the two masters of XAA_2015_XHS onto one identifier -- a table that cannot
* tell two vintages apart is worse than no table.
vhas XAA_2015_XHS_v02_M
chk, cond(`r(hit)') msg("VIEW-21b the idno carries the vintage (v02 is distinguishable)")

* --- paging, as nada pages -------------------------------------------------
quietly datalib list, vintages limit(3) page(1)
local p1_n     = r(n)
local p1_shown = r(n_shown)
local p1_pages = r(n_pages)
chk, cond(`p1_shown' == 3)  msg("VIEW-22a limit(3) shows three rows (`p1_shown')")
chk, cond(`p1_pages' == 3)  msg("VIEW-22b eight rows at three per page is three pages (`p1_pages')")

* r() here holds LOCALS, not scalars, so `r(n_shown)' in an expression is a
* string and `r(n_shown) == 3' is a type mismatch -- measured. Harvest first;
* -chk- is a program and calling it would clear r() anyway.
quietly datalib list, vintages all
local all_shown = r(n_shown)
chk, cond(`all_shown' == `p1_n') msg("VIEW-22c all shows every row (`all_shown' of `p1_n')")

* A page beyond the end clamps rather than showing an empty table: the reader
* clicked [Next] one time too many, which is not an error.
quietly datalib list, vintages limit(3) page(99)
local clamped = r(page)
chk, cond(`clamped' == 3) msg("VIEW-22d a page past the end clamps to the last (`clamped')")

capture datalib list, limit(0)
chk, cond(_rc == 198) msg("VIEW-22e limit(0) is refused (rc `=_rc')")

* --- filters state what they hid -------------------------------------------
vcap datalib list, vintages countrycode(XAA)
chk, cond(${v_rc} == 0) msg("VIEW-23a a countrycode filter runs (rc ${v_rc})")
vhas Filtered by:
chk, cond(`r(hit)') msg("VIEW-23b the filter is named above the table")
quietly datalib list, vintages countrycode(XAA)
local n_xaa = r(n)
chk, cond(`n_xaa' == 4) msg("VIEW-23c XAA has four vintages (`n_xaa')")

vcap datalib list, countrycode(ZZZ)
vhas Nothing matches
chk, cond(`r(hit)') msg("VIEW-24 an empty result says so, and offers the way back")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-25..27 -- registry enrichment, on a library of its own"
display as text _dup(80) "="
*===============================================================================
* The shipped fixture uses reserved codes (XAA, QMA, ZZA) that no registry
* lists -- deliberately, so they can never collide with a real country. That
* makes it useless for testing enrichment, so this builds a throwaway library
* using REAL ISO codes. Without it the headline columns of the country table
* would ship untested.
*
* ARG and KEN are in countries.yaml; ZZZ is not and cannot be, which is the
* point of choosing it. So this fixture exercises both halves -- enriched and
* unregistered -- and pins the coverage message.
*
* THE UNREGISTERED CODE HAD TO BE A RESERVED ONE. It was AFG, absent from the
* 24-entry registry of 2026-08-20. The API refresh took the registry to 222
* entries covering every real ISO3 code, so AFG became known and this block
* would have asserted nothing. ZZ* is reserved by ISO 3166 for private use and
* will never be assigned, so no upstream refresh can classify it.

* A FRESH DIRECTORY EVERY RUN. The first version used a fixed name and
* -capture mkdir-, which never removes anything: folders built by earlier runs
* survived, so a library meant to hold three countries held four and VIEW-26c
* counted two unregistered instead of one. Stata has no portable recursive
* delete, so the name is made unique instead -- the better fix regardless,
* since it cannot be poisoned by whatever a previous run left behind.
tempfile _estem
local elib "`_estem'_lib"
capture mkdir "`elib'"
foreach spec in ARG_2019_MICS KEN_2014_DHS ZZZ_2018_MICS {
    local cc = substr("`spec'", 1, 3)
    capture mkdir "`elib'/`cc'"
    capture mkdir "`elib'/`cc'/`spec'"
    capture mkdir "`elib'/`cc'/`spec'/`spec'_v01_M"
}

vcap datalib list, library("`elib'")
chk, cond(${v_rc} == 0) msg("VIEW-25a the throwaway library lists (rc ${v_rc})")
vhas Argentina
chk, cond(`r(hit)') msg("VIEW-25b a registered country gets its name")
vhas LAC
chk, cond(`r(hit)') msg("VIEW-25c ...its region")
vhas UMC
chk, cond(`r(hit)') msg("VIEW-25d ...and its income group")

* An unregistered country LISTS. The filesystem decides what exists.
vhas ZZZ
chk, cond(`r(hit)') msg("VIEW-26a an unregistered country still appears")
vhas region/income known for
chk, cond(`r(hit)') msg("VIEW-26b the table states its own registry coverage")
quietly datalib list, library("`elib'")
local n_unreg = r(n_unregistered)
chk, cond(`n_unreg' == 1) msg("VIEW-26c r(n_unregistered) counts it (`n_unreg')")

* ...but a filter on a registry field cannot classify it, and says so rather
* than dropping it silently.
quietly datalib list, library("`elib'") region(LAC)
local n_lac  = r(n)
local n_unc  = r(unclassified)
chk, cond(`n_lac' == 1) msg("VIEW-27a region(LAC) keeps Argentina alone (`n_lac')")
chk, cond(`n_unc' == 1) msg("VIEW-27b and reports the row it could not classify (`n_unc')")

quietly datalib list, library("`elib'") region(SSA)
local n_ssa = r(n)
chk, cond(`n_ssa' == 1) msg("VIEW-27c region(SSA) finds Kenya (`n_ssa')")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-30..34 -- list is the front door, and browse is signposted"
display as text _dup(80) "="
*===============================================================================
* Bare -datalib- used to open the folder navigator. It now lists, and the
* navigator has a word. Both halves are asserted: a change that took the
* navigator away rather than renaming it would pass a check on the first half
* alone.

sysuse auto, clear
quietly datalib
local bare_verb "`r(verb)'"
chk, cond("`bare_verb'"=="list") msg("VIEW-30a bare datalib lists (verb `bare_verb')")
chk, cond(_N == 74)              msg("VIEW-30b and leaves the caller's data alone (_N=`=_N')")

quietly datalib, nav
local nav_verb "`r(verb)'"
chk, cond("`nav_verb'"=="navigate") msg("VIEW-30c nav navigates from the top (verb `nav_verb')")

* The guard that used to refuse bare nav pointed at a behaviour that has been
* taken away -- "Bare datalib already navigates from the top" -- so leaving it
* would have made the top-level navigator unreachable. Measured: rc 198.
capture datalib, nav
chk, cond(_rc == 0) msg("VIEW-30d bare nav is not refused (rc `=_rc')")

* nav still scopes by country and nothing finer: year() would be dropped.
capture datalib, nav country(XAA) year(2015)
chk, cond(_rc == 198) msg("VIEW-30e nav with year() is still refused (rc `=_rc')")

* --- the new filters -------------------------------------------------------
quietly datalib list, vintages surveycode(XHS) master
local n_xhs = r(n)
chk, cond(`n_xhs' == 4) msg("VIEW-31a surveycode()+master narrows to four (`n_xhs')")

quietly datalib list, vintages year(2015) vintage(v02)
local n_v02 = r(n)
chk, cond(`n_v02' == 1) msg("VIEW-31b year()+vintage() narrows to one (`n_v02')")

quietly datalib list, vintages adaptation
local n_ad = r(n)
chk, cond(`n_ad' == 2) msg("VIEW-31c adaptation alone finds both adaptations (`n_ad')")

* Both kind flags together is every row, not a contradiction and not nothing.
quietly datalib list, vintages master adaptation
local n_both = r(n)
chk, cond(`n_both' == 8) msg("VIEW-31d master and adaptation together is everything (`n_both')")

* --- the survey name column ------------------------------------------------
* surveys.yaml conditions a name on the COUNTRY -- LFS is not one survey -- so
* this also proves the country is being passed through the lookup.
vcap datalib list, vintages
vhas Arcadia Household Survey
chk, cond(`r(hit)') msg("VIEW-32a the survey view carries the survey name")
vhas Ruritania Labour Force Survey
chk, cond(`r(hit)') msg("VIEW-32b ...conditioned by country, not by code alone")

* --- browse is deprecated, not removed --------------------------------------
global dtlb_browse_warned ""
vcap datalib browse
chk, cond(${v_rc} == 0) msg("VIEW-33a browse still works (rc ${v_rc})")
vhas deprecated
chk, cond(`r(hit)') msg("VIEW-33b ...and says so")

* Once per session, or a loop becomes a wall of text.
vcap datalib browse
vhas deprecated
chk, cond(`r(hit)'==0) msg("VIEW-33c the notice does not repeat")

global dtlb_browse_warned ""
vcap datalib browse, nowarning
vhas deprecated
chk, cond(`r(hit)'==0) msg("VIEW-34 nowarning silences it for scripts")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-40..42 -- the country view, spelled and delegated"
display as text _dup(80) "="
*===============================================================================
* ONE RULE: the bare word is the view, the ...code() form is the filter.
* Stata cannot declare `country' and `country()' in one syntax, so the filter
* moved. Both halves are checked -- a rename that took the view away, or one
* that left the filter unreachable, would each pass a check on one half.

quietly datalib list, country
local v_country "`r(view)'"
chk, cond("`v_country'"=="country") msg("VIEW-40a country draws the country table (view `v_country')")

quietly datalib list
local v_default "`r(view)'"
chk, cond("`v_default'"=="country") msg("VIEW-40b ...which is still the default (view `v_default')")

quietly datalib list, vintages countrycode(XAA)
local n_cc = r(n)
chk, cond(`n_cc' == 4) msg("VIEW-40c countrycode() still filters (`n_cc' rows)")

* Two views at once is a question with two answers, so it is refused rather
* than one of them being picked silently.
capture datalib list, country survey
chk, cond(_rc == 198) msg("VIEW-41 country and survey together is refused (rc `=_rc')")

* --- datalib countries draws the table ------------------------------------
* It used to print "N countries in <root>" and a pointer, which answers "how
* many" and leaves "which, and how much of each" to another command. Its r()
* is unchanged, so a script reading r(countries) sees what it always saw.
sysuse auto, clear
vcap datalib countries
chk, cond(${v_rc} == 0) msg("VIEW-42a datalib countries runs (rc ${v_rc})")
vhas ctry
chk, cond(`r(hit)') msg("VIEW-42b ...and draws the table, not a tally")
vhas vintages
chk, cond(`r(hit)') msg("VIEW-42c ...with the counts on it")

quietly datalib countries
local c_n "`r(n)'"
local c_root "`r(root)'"
local c_list "`r(countries)'"
chk, cond(`c_n' == 4)        msg("VIEW-42d r(n) is unchanged (`c_n')")
chk, cond("`c_root'"!="")    msg("VIEW-42e r(root) is unchanged")

* r(countries) IS THE CHECK THAT MATTERS, and 42d/42e were passing for a
* coincidental reason: datalib_list is itself rclass and returns r(n) and
* r(root) too, and on this fixture its r(n) is also 4. So both would have
* survived a delegation that lost the enumerator's own results. r(countries)
* is returned by NO other command in the chain, so only the enumerator can
* have put it there. (Copilot, #141.)
*
* Measured: it does survive. A nested rclass call replaces r() but not the
* caller's PENDING return list, which is posted when the program ends.
chk, cond("`c_list'"=="QMA XAA XBB ZZA") ///
    msg("VIEW-42g r(countries) survives the delegated table draw (`c_list')")
chk, cond(_N == 74)          msg("VIEW-42f and the caller's data is untouched (_N=`=_N')")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-50 -- a registry replaced under a running session is noticed"
display as text _dup(80) "="
*===============================================================================
* THE BUG THIS PINS, from a real session on 2026-08-20:
*
*   . net install datalib, replace     <- countries.yaml went 24 -> 222 entries
*   . datalib countries                <- still printed names for exactly the 24
*
* Nothing was broken except that the answer was stale, which is the hardest
* kind of wrong to notice: the file on disk was right, the display was not, and
* no error appeared anywhere. __dtlb_regname caches its table in a session
* global, and the table had been built before the install.
*
* It now caches the file's SIZE beside the table and rebuilds when that changes.
* This swaps the file under a running session -- which is precisely what
* -net install, replace- does -- and asserts the answer follows.

tempfile realreg
quietly copy "`repo'/stata/src/registry/countries.yaml" "`realreg'", replace

__dtlb_regname, reset
quietly __dtlb_regname, kind(country) code(AFG)
local before "`r(name)'"
chk, cond("`before'"!="") msg("VIEW-50a the shipped registry resolves AFG (`before')")

* Shrink it to a registry that does NOT contain AFG.
tempname rfh
file open `rfh' using "`repo'/stata/src/registry/countries.yaml", write text replace
file write `rfh' "ARG:" _n "  name: Argentina" _n "  region: LAC" _n
file close `rfh'

quietly __dtlb_regname, kind(country) code(AFG)
local gone "`r(name)'"
quietly __dtlb_regname, kind(country) code(ARG)
local newone "`r(name)'"

* Put it back BEFORE asserting, so a failure cannot leave the tree damaged.
quietly copy "`realreg'" "`repo'/stata/src/registry/countries.yaml", replace
quietly __dtlb_regname, kind(country) code(AFG)
local after "`r(name)'"

chk, cond("`gone'"=="")            msg("VIEW-50b a shrunk registry stops resolving what it lost")
chk, cond("`newone'"=="Argentina") msg("VIEW-50c ...and resolves what it gained (`newone')")
chk, cond("`after'"=="`before'")   msg("VIEW-50d restoring the file restores the answer, with no reset (`after')")

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-52 -- a country name carrying an apostrophe"
display as text _dup(80) "="
*===============================================================================
* THE BUG THIS PINS, from a real session on 2026-09-02:
*
*   . datalib list
*     ... rows printed alphabetically down to CAF ...
*     too few quotes
*     CIV    1 too many ')' or ']'
*     r(132)
*
* Three names in the shipped registry carry an apostrophe -- Cote d'Ivoire, Lao
* People's Democratic Republic, Democratic People's Republic of Korea. The
* 24-entry registry had none, so the API refresh to 250 entries is what exposed
* it. TWO sites broke, and the first hid the second:
*
*   __dtlb_regname returned the name via -return local name `=substr(...)'-.
*   Inline evaluation stops at the first closing quote, so it returned the
*   LEFTOVER EXPRESSION TEXT and set rc 0 -- a silent wrong answer.
*
*   datalib_list then truncated it for the column the same way, with plain
*   quotes nested inside, and died r(132) mid-table.
*
* Both now assign first and display the local. rc and CONTENT are both checked:
* the original defect returned rc 0, so a check that reads only rc passes on it.

__dtlb_regname, reset
quietly __dtlb_regname, kind(country) code(CIV)
local civname "`r(name)'"
chk, cond(strpos(`"`civname'"', "Ivoire") > 0) ///
    msg("VIEW-52a an apostrophe name resolves whole (`civname')")
chk, cond(strpos(`"`civname'"', "substr") == 0) ///
    msg("VIEW-52b ...and is not leftover expression text")

quietly __dtlb_regname, kind(country) code(LAO)
local laoname "`r(name)'"
chk, cond(strpos(`"`laoname'"', "Democratic") > 0) ///
    msg("VIEW-52c the second such name resolves too (`laoname')")

* And the whole way through the display, which is where it actually died.
tempfile _apostem
local alib "`_apostem'_lib"
capture mkdir "`alib'"
foreach spec in CIV_2016_MICS KEN_2014_DHS {
    local cc = substr("`spec'", 1, 3)
    capture mkdir "`alib'/`cc'"
    capture mkdir "`alib'/`cc'/`spec'"
    capture mkdir "`alib'/`cc'/`spec'/`spec'_v01_M"
}
vcap datalib list, library("`alib'")
chk, cond(_rc==0) msg("VIEW-52d the country table renders with CIV on it (rc `=_rc')")
vhas Ivoire

*===============================================================================
display as text _dup(80) "="
display as text "VIEW-51 -- no subcommand means list, in every spelling"
display as text _dup(80) "="
*===============================================================================
* From a real session on 2026-08-20:
*
*   . datalib, country      option country incorrectly specified   r(198)
*   . datalib, countries    option countries not allowed           r(198)
*
* Bare -datalib- already listed; the other half of that promise was missing.
* This program declares country(string) -- it is how a load is specified -- and
* Stata cannot have `country' and `country()' in one syntax, so the routing
* happens before -syntax- by inspecting the option tokens.
*
* The three checks that matter are not the four that pass, but the two below
* them: the load path and the search path must be untouched. A router that
* swallowed `country(XAA) year() survey()' would break loading entirely.

sysuse auto, clear
foreach spelling in country countries survey surveys {
    quietly datalib, `spelling'
    local v_`spelling' "`r(view)'"
}
chk, cond("`v_country'"=="country")     msg("VIEW-51a datalib, country lists countries (`v_country')")
chk, cond("`v_countries'"=="country")   msg("VIEW-51b the plural works too (`v_countries')")
chk, cond("`v_survey'"=="survey")       msg("VIEW-51c datalib, survey lists vintages (`v_survey')")
chk, cond("`v_surveys'"=="survey")      msg("VIEW-51d the plural works too (`v_surveys')")

* A filter alone is enough to mean list -- countrycode() exists on no other path.
quietly datalib, countrycode(XAA) vintages
local n_fd = r(n)
chk, cond(`n_fd' == 4) msg("VIEW-51e a list-only filter routes on its own (`n_fd' rows)")

* THE TWO THAT GUARD THE ROUTER. country(XAA) year() survey() is a LOAD, and
* country(XAA) alone is a SEARCH. Neither may be captured by the routing above.
sysuse auto, clear
capture datalib, country(XAA) year(2015) survey(XHS) vm(v01) clear
local rc_load = _rc
chk, cond(`rc_load'==0 & _N==400) msg("VIEW-51f a full specification still LOADS (rc `rc_load', _N=`=_N')")

quietly datalib, country(XAA)
local v_search "`r(verb)'"
chk, cond("`v_search'"=="search") msg("VIEW-51g a partial specification still SEARCHES (verb `v_search')")

*===============================================================================
* DONE
*===============================================================================

*===============================================================================
* VIEW-53 -- the filters nest, and the page links carry the whole nest
*===============================================================================
* Every filter is a union WITHIN itself and an intersection WITH the others.
* That was already true of countrycode/surveycode/year/vintage/region/income/
* unicefregion; kind() joins them here, so master and adaptation are reachable
* as a VALUE rather than only as two flags.
*
* The link check is the one that matters. A footer link that carries only part
* of the specification silently WIDENS the result on the way to page 2 -- a
* year(2015) view paging into every year, which looks like data rather than
* like a lost option. nada names the same defect for its own links.
*===============================================================================
display _newline as text _dup(80) "="
display as text "VIEW-53 -- nested filters and the navigation bar"
display as text _dup(80) "="

quietly datalib list, vintages kind(master)
local n_master = r(n)
quietly datalib list, vintages kind(adaptation)
local n_adapt = r(n)
quietly datalib list, vintages
local n_all = r(n)
chk, cond(`n_master' > 0 & `n_adapt' > 0) ///
    msg("VIEW-53a kind() filters as a value (`n_master' master, `n_adapt' adaptation)")
chk, cond(`n_master' + `n_adapt' == `n_all') ///
    msg("VIEW-53b the two kinds partition the catalogue (`n_master'+`n_adapt'=`n_all')")

* kind() and the -master- flag are two spellings of one filter, so they must
* agree. If they ever diverge, one of them is lying about the same rows.
*
* r(n) is a return LOCAL, not a scalar, so it must be captured before it is
* compared -- "cond(r(n) == 6)" is a string against a number and stops with
* rc 109, type mismatch.
quietly datalib list, vintages master
local n_flag = r(n)
chk, cond(`n_flag' == `n_master') ///
    msg("VIEW-53c kind(master) and the master flag agree (`n_flag' vs `n_master')")

* Nesting: adding a filter can only narrow, never widen.
quietly datalib list, vintages kind(master) countrycode(XAA)
local n_nest = r(n)
chk, cond(`n_nest' <= `n_master') ///
    msg("VIEW-53d a second filter narrows rather than widens (`n_nest' <= `n_master')")

* The header states the size of the thing being filtered, so a filtered view
* says what it was drawn FROM and not only what it matched.
vcap datalib list, vintages kind(master)
vhas Catalogue:
chk, cond(`r(hit)') msg("VIEW-53e the header states the catalogue size")

* THE LINK CARRIES THE NEST. Drawn with limit(1) so the fixture is guaranteed
* to paginate, then the emitted [Next] link is read back off the screen.
vcap datalib list, vintages kind(master) limit(1)
vhas kind(MASTER)
chk, cond(`r(hit)') msg("VIEW-53f the page links carry kind() to the next page")
vhas [Next]
chk, cond(`r(hit)') msg("VIEW-53g ...and there is a Next to carry it")

* The page window, ported from nada: numbered jumps, not only Prev/Next.
vhas [1]
chk, cond(`r(hit)') msg("VIEW-53h the footer offers numbered page jumps")

* WORDING. A rescan always walks the library from scratch and rewrites the
* catalogue, so the hint names the artefact it rebuilds.
vcap datalib list, vintages
vhas rebuild the catalogue
chk, cond(`r(hit)') msg("VIEW-53i the rescan hint names what it rebuilds")


*===============================================================================
* VIEW-54 -- two counts, and every filter cell is a link that composes
*===============================================================================
* A vintage is a deposit; a survey is the thing that was run. Ten vintages of
* one survey and ten separate surveys are both "10" if only rows are counted,
* and they say opposite things about what a library holds. Both are reported,
* on the same tag(country year survey) definition the country table already
* collapses on -- so the totals and the per-country column cannot disagree.
*
* The link checks are the ones that matter. A cell link is built by removing
* its OWN axis from the current specification and adding the clicked value, so
* clicking a region while a year is applied narrows rather than resetting. Get
* that wrong by appending instead of swapping and it is rc 198, duplicate
* option, on every second click.
*===============================================================================
display _newline as text _dup(80) "="
display as text "VIEW-54 -- survey counts and composable filter links"
display as text _dup(80) "="

* The fixture: 8 vintages across ZZA/XAA/XBB/QMA. Count the surveys the same
* way the command does, independently of it, and require agreement.
quietly _dtlb_catalog, scan
frame dtlb_catalog {
    quietly egen byte _t54 = tag(country year survey)
    quietly count if _t54
    local truesvy = r(N)
    quietly count
    local truevin = r(N)
    quietly drop _t54
}

vcap datalib list, vintages
vhas `truevin' vintages in `truesvy' surveys
chk, cond(`r(hit)') ///
    msg("VIEW-54a the header states both counts (`truevin' vintages, `truesvy' surveys)")

* The two must differ on this fixture, or the check above would pass on a bug
* that reported the same number twice.
chk, cond(`truevin' != `truesvy') ///
    msg("VIEW-54b the fixture distinguishes them (`truevin' != `truesvy')")

* The country table's own surveys column must sum to the same total. It is
* collapsed per country from the same tag, so a mismatch means one of the two
* is counting something else.
quietly datalib list, country
frame dtlb_list {
    quietly summarize surveys, meanonly
    local sumsvy = r(sum)
    quietly summarize vintages, meanonly
    local sumvin = r(sum)
}
chk, cond(`sumsvy' == `truesvy') ///
    msg("VIEW-54c the country table surveys column sums to the total (`sumsvy')")
chk, cond(`sumvin' == `truevin') ///
    msg("VIEW-54d ...and so does its vintages column (`sumvin')")

global v_file54 "`repo'/qa/logs/_v54cap.smcl"

*-- the links -------------------------------------------------------------
* Emitted into an SMCL log, because a text log strips the markup being tested.
capture log close v54
quietly log using "${v_file54}", replace smcl name(v54)
* -noisily-, not -quietly-. A quiet command emits nothing, so the log being
* opened to capture the markup would capture an empty file -- and every needle
* would then "not match", which reads as a passing negative check.
capture noisily datalib list, vintages year(2015)
quietly log close v54

capture program drop has54
program define has54, rclass
    local needle `"`0'"'
    local hit 0
    tempname fh
    file open `fh' using "${v_file54}", read text
    file read `fh' l
    while r(eof)==0 {
        if strpos(`"`macval(l)'"', `"`needle'"') local hit 1
        file read `fh' l
    }
    file close `fh'
    return local hit = `hit'
end

* THE ACTIVE FILTER IS CARRIED. Every cell link on a year(2015) table must
* still say year(2015) -- except the year cell itself, which swaps it.
has54 year(2015) surveycode(
chk, cond(`r(hit)') msg("VIEW-54e the survey cell link keeps the active year")
has54 year(2015) kind(
chk, cond(`r(hit)') msg("VIEW-54f the kind cell link keeps the active year")
has54 year(2015) countrycode(
chk, cond(`r(hit)') msg("VIEW-54g the country cell link keeps the active year")

* NO AXIS APPEARS TWICE. "year(2015) year(2015)" is rc 198 on click, and is
* exactly what appending instead of swapping produces.
has54 year(2015) year(
local dup = `r(hit)'
* Guarded against a vacuous pass: if the capture found no links at all, the
* absence of a duplicate proves nothing.
has54 {stata "datalib list, vintages
chk, cond(`r(hit)'==1 & `dup'==0) ///
    msg("VIEW-54h links are present and none names the same axis twice")

capture erase "${v_file54}"


*===============================================================================
* VIEW-55 -- the country view is the starting point, and what the header says
*===============================================================================
* -datalib list- has defaulted to the country view since VIEW-40b was written.
* The FRONT DOOR did not: bare -datalib- passed survey explicitly, so the same
* question asked two ways gave two different tables, and the bare word -- the
* one a newcomer types first -- gave the long one. Nothing pinned either
* behaviour, which is why the divergence survived.
*===============================================================================
display _newline as text _dup(80) "="
display as text "VIEW-55 -- default view, matching counts, unicef column"
display as text _dup(80) "="

quietly datalib
local v_bare "`r(view)'"
chk, cond("`v_bare'"=="country") ///
    msg("VIEW-55a bare datalib opens the country view (view `v_bare')")

quietly datalib list
local v_list "`r(view)'"
chk, cond("`v_bare'"=="`v_list'") ///
    msg("VIEW-55b ...the same table datalib list opens (`v_bare' = `v_list')")

* EVERY VIEW IS REACHABLE BY ITS OWN NAME, through the front door as well as
* through -datalib list-. The front door keeps its own list of view words, so a
* view added to datalib_list and not to that list is unreachable by the spelling
* the help documents -- which is a defect nothing else here would catch.
foreach _vw in country survey products vintages {
    quietly datalib, `_vw'
    chk, cond("`r(view)'"=="`_vw'") ///
        msg("VIEW-55c `_vw' is reachable by name through the front door (view `=r(view)')")
}

*-- the Matching line -----------------------------------------------------
* The totals answer "how big is the library"; Matching answers "did my filter
* do what I meant". Both, or the reader has to run a second command to find
* out what a filter cost them.
vcap datalib list, vintages
vhas Matching:
chk, cond(`r(hit)'==0) msg("VIEW-55d an unfiltered table states no Matching line")

vcap datalib list, vintages kind(master)
vhas Matching:
chk, cond(`r(hit)') msg("VIEW-55e a filtered table states one")
vhas Catalogue:
chk, cond(`r(hit)') msg("VIEW-55f ...and still states the untouched total")

* The two must actually differ, or the pair says nothing. kind(master) drops
* the adaptations, so Matching must be smaller than the catalogue.
quietly datalib list, vintages
local all_v = r(n)
quietly datalib list, vintages kind(master)
local fil_v = r(n)
chk, cond(`fil_v' < `all_v') ///
    msg("VIEW-55g the filtered count is genuinely smaller (`fil_v' < `all_v')")

*-- the unicef column -----------------------------------------------------
* The survey table carried the World Bank region but not the UNICEF one, so a
* reader working to a UNICEF region had to switch to the country table to see
* it and then switch back to read the vintages.
vcap datalib list, vintages
vhas unicef
chk, cond(`r(hit)') msg("VIEW-55h the survey table carries a unicef column")

* And it filters, in the survey view, like every other column that names a
* value. Reachable by option and by clicking the cell.
*
* AGAINST elib, NOT THE MAIN FIXTURE. The committed fixture uses fictional ISO
* codes that are deliberately absent from countries.yaml, so every enrichment
* column on it is empty -- which is what VIEW-25/26 exist to exploit, and what
* makes it the wrong library for this. elib holds ARG and KEN, which carry a
* real unicef_region, so a unicef check run there tests the feature instead of
* testing the registry gap.
quietly datalib list, vintages library("`elib'")
local n_before = r(n)
quietly datalib list, vintages library("`elib'") unicefregion(LACRO)
local n_after = r(n)
chk, cond(`n_after' == 1 & `n_before' == 3) ///
    msg("VIEW-55i unicefregion() filters the survey view (`n_after' of `n_before')")

* The CELL is a link only where the row has room for one -- see VIEW-60 for
* the 825-character ceiling that decides it, and elib is reached by a ~59
* character temp path, which does not. What is guaranteed everywhere is that
* the column carries the value and the row keeps its ACTION link.
capture log close v55
quietly log using "${v_file54}", replace smcl name(v55)
capture noisily datalib list, vintages library("`elib'")
quietly log close v55
has54 LACRO
chk, cond(`r(hit)') msg("VIEW-55j the unicef column carries its value")
has54 datalib study, country(ARG)
chk, cond(`r(hit)') msg("VIEW-55k ...and the row keeps the link that opens the study")
capture erase "${v_file54}"


*===============================================================================
* VIEW-56 -- taking a filter back off
*===============================================================================
* Filters accumulate by clicking, so there has to be a way back that is not
* "retype the whole command". One button, [remove last filter].
*
* THE LABEL IS GENERIC, WHICH PUTS THE WHOLE WEIGHT ON THE ORDERING. The
* button says "last" without naming an axis, so the filter line must be
* ordered by when each filter was ADDED -- otherwise it points at one filter
* and removes another.
*
* That ordering is not free. Filters are APPLIED in a fixed order (countrycode,
* then surveycode/year/vintage/kind, then region/income/unicefregion) and the
* line used to be assembled as they were applied, so "region(SSA) year(2015)"
* typed came out as "year(2015) region(SSA)". The order is instead read from
* the options as typed, captured before -syntax- sorts them into named macros
* and throws the sequence away.
*
* So these checks are mostly one check said several ways: THE FILTER SHOWN
* LAST IS THE FILTER THAT GOES.
*===============================================================================
display _newline as text _dup(80) "="
display as text "VIEW-56 -- the remove-last-filter button"
display as text _dup(80) "="

capture program drop cap56
program define cap56
    local cmd `"`0'"'
    capture log close v56
    quietly log using "${v_file54}", replace smcl name(v56)
    capture noisily `cmd'
    quietly log close v56
end

* An unfiltered table has nothing to take back.
cap56 datalib list, survey
has54 [remove last filter]
chk, cond(`r(hit)'==0) msg("VIEW-56a an unfiltered table shows no button")

* One filter: a button, but no clear-all, which would do the same thing.
cap56 datalib list, survey kind(master)
has54 [remove last filter]
chk, cond(`r(hit)') msg("VIEW-56b one filter gets the button")
has54 [clear all]
chk, cond(`r(hit)'==0) msg("VIEW-56c ...and no clear-all beside it")

*-- the ordering invariant, both ways round -------------------------------
* kind typed FIRST: the line must show it first, and the button must keep it
* while dropping the countrycode shown after it.
cap56 datalib list, survey kind(master) countrycode(XAA)
has54 Filtered by:{res} kind(MASTER) countrycode(XAA)
chk, cond(`r(hit)') msg("VIEW-56d the line follows the order typed")
has54 kind(master)":[remove last filter]
chk, cond(`r(hit)') msg("VIEW-56e the button keeps the filter shown first")
has54 countrycode(XAA)":[remove last filter]
chk, cond(`r(hit)'==0) msg("VIEW-56f ...and drops the one shown last")
has54 [clear all]
chk, cond(`r(hit)') msg("VIEW-56g two filters bring a clear-all")

* THE SAME TWO FILTERS, TYPED THE OTHER WAY. Everything must invert. This is
* the check that fails if the order is ever taken from the parsed locals: the
* applied order is identical in both runs, so only reading the typed string
* can tell these two apart.
cap56 datalib list, survey countrycode(XAA) kind(master)
has54 Filtered by:{res} countrycode(XAA) kind(MASTER)
chk, cond(`r(hit)') msg("VIEW-56h reversing the order reverses the line")
has54 countrycode(XAA)":[remove last filter]
chk, cond(`r(hit)') msg("VIEW-56i ...and now countrycode is the one kept")
has54 kind(master)":[remove last filter]
chk, cond(`r(hit)'==0) msg("VIEW-56j ...and kind is the one dropped")

*-- the two spellings that broke it ---------------------------------------
* A FLAG. Stata sets a flag local to its own name, so a value test sees
* "master" and an earlier draft labelled the button [undo master(master)].
* The label no longer names anything, but the flag must still be recognised as
* the last item, or the button would silently remove year() instead.
cap56 datalib list, survey year(2015) master
has54 Filtered by:{res} year(2015) master
chk, cond(`r(hit)') msg("VIEW-56k a bare flag is placed in the line by position")
has54 year(2015)":[remove last filter]
chk, cond(`r(hit)') msg("VIEW-56l ...and the button removes the flag, not the year")

* AN ABBREVIATED OPTION. The reader may type kin() for kind(); it still has to
* be found in the typed string and rendered in full on the line.
cap56 datalib list, survey year(2015) kin(master)
has54 Filtered by:{res} year(2015) kind(MASTER)
chk, cond(`r(hit)') msg("VIEW-56m an abbreviation is found and shown in full")
has54 year(2015)":[remove last filter]
chk, cond(`r(hit)') msg("VIEW-56n ...and is what the button removes")

* THE COLLISION. "region(" occurs inside "unicefregion(", so an unguarded
* search finds the UNICEF region while looking for a plain one, and both the
* line order and the button follow the wrong axis. elib carries both.
cap56 datalib list, survey library("`elib'") region(LAC) unicefregion(LACRO)
has54 Filtered by:{res} region(LAC) unicefregion(LACRO)
chk, cond(`r(hit)') msg("VIEW-56o unicefregion is not mistaken for region")
has54 region(LAC)":[remove last filter]
chk, cond(`r(hit)') msg("VIEW-56p ...and the plain region is the one kept")

capture erase "${v_file54}"

*===============================================================================
* VIEW-57 -- the survey table names the country, not only its code
*===============================================================================
* The code alone made the table unreadable for anyone who does not hold ISO3
* in their head, and the name was already on the frame -- the country table
* has shown it all along. It is NOT a link: the code beside it already is, and
* two links one space apart doing the same thing is two ways to misclick.
*
* The truncation is the part worth testing. Country names carry apostrophes --
* Cote d'Ivoire, Lao People's Democratic Republic -- and an inline `=substr()'
* stops at the first closing quote it meets, which is how the country table
* printed "CIV   Ivoire" and died r(132). This is the same column read a
* different way, so it is the same hazard.
*===============================================================================
display _newline as text _dup(80) "="
display as text "VIEW-57 -- country names in the survey table"
display as text _dup(80) "="

vcap datalib list, survey library("`elib'")
vhas Argentina
chk, cond(`r(hit)') msg("VIEW-57a the survey table shows the country name")
vhas ctry country
chk, cond(`r(hit)') msg("VIEW-57b ...under a heading, clear of the ctry column")

* NOT A LINK. The name must not appear inside a {stata ...} target or label.
cap56 datalib list, survey library("`elib'")
has54 :Argentina}
chk, cond(`r(hit)'==0) msg("VIEW-57c the name is not itself a link")
* The code is a link WHERE THERE IS ROOM; on elib there is not -- see VIEW-60
* for the ceiling that decides it. What is checked here is the guarantee: a row
* keeps the links that ACT, whatever else is dropped. In the survey table those
* are the two counts, which open the tables below it.
has54 datalib list, products
chk, cond(`r(hit)') msg("VIEW-57d ...while the counts beside it still open the level below")

* The vintage table's action is the study identifier, and it survives too.
cap56 datalib list, vintages library("`elib'")
has54 :ARG_2019_MICS_v01_M}
chk, cond(`r(hit)') msg("VIEW-57d2 the vintage row keeps the link that opens the study")

* THE APOSTROPHE PATH. ZZZ is unregistered so its name is empty, which is the
* other end of the same column: an empty name must render as blank rather than
* breaking the row.
vcap datalib list, survey library("`elib'")
vhas ZZZ
chk, cond(`r(hit)') msg("VIEW-57e an unregistered country still lists, unnamed")
capture erase "${v_file54}"


*===============================================================================
* VIEW-58 -- a catalogue carrying a stray column does not break the table
*===============================================================================
* THE FAILURE THIS PINS, which cost a full diagnosis before it was understood:
*
*   datalib countries printed "4 countries in <root>" and "(the table could not
*   be drawn: rc 198)" instead of the table.
*
* Every frame downstream is COPIED from dtlb_catalog, and the country table
* builds _tagsvy and _one BY FIXED NAME. So a catalogue carrying a column of
* either name stops it with "variable already defined" -- and datalib_countries
* catches that and answers with a tally, which is why the real error never
* reached anyone.
*
* The catalogue can carry one because it is READ BACK FROM A CSV. Whatever
* columns that file holds become variables in the frame.
*
* Two defences, and this exercises the outer one end to end: the loader keeps
* only the catalogue's own columns, so a stray column never enters the frame.
* The inner one -- the table dropping its working columns before making them --
* is what catches a frame built some other way.
*
* The mirror is made STALE rather than deleted, because deleting it would mean
* deriving its filename here, and duplicating that derivation in a test is how
* a test starts passing for the wrong reason. A newer library stamp makes the
* loader prefer the library copy, which is the one this plants into.
*===============================================================================
display _newline as text _dup(80) "="
display as text "VIEW-58 -- a stray column in the cached catalogue"
display as text _dup(80) "="

quietly _dtlb_catalog, scan path("`elib'")
capture confirm file "`elib'/.datalib/catalog.csv"
chk, cond(_rc==0) msg("VIEW-58a the throwaway library cached a catalogue")

* Plant a _tagsvy column: header gains the name, every row gains a value.
tempname rh wh
tempfile planted
file open `rh' using "`elib'/.datalib/catalog.csv", read text
file open `wh' using "`planted'", write text replace
file read `rh' l58
file write `wh' `"`macval(l58)',_tagsvy"' _n
file read `rh' l58
while (r(eof)==0) {
    if (trim(`"`macval(l58)'"')!="") file write `wh' `"`macval(l58)',1"' _n
    file read `rh' l58
}
file close `rh'
file close `wh'
copy "`planted'" "`elib'/.datalib/catalog.csv", replace

* Make the library stamp newer than the mirror's, so the loader prefers the
* copy just planted into rather than the clean local one.
tempname sh
file open `sh' using "`elib'/.datalib/scans.csv", read text
file read `sh' hdr58
file read `sh' row58
file close `sh'
local rest58 = substr(`"`macval(row58)'"', strpos(`"`macval(row58)'"', ",")+1, .)
tempname sw
file open `sw' using "`planted'", write text replace
file write `sw' `"`macval(hdr58)'"' _n
file write `sw' "2099-01-01T00:00:00,`rest58'" _n
file close `sw'
copy "`planted'" "`elib'/.datalib/scans.csv", replace

capture frame drop dtlb_catalog
global dtlb_list_root ""
_dtlb_catalog, load path("`elib'")
chk, cond(r(loaded)==1) msg("VIEW-58b the planted catalogue is the one served")

frame dtlb_catalog: ds
local v58 "`r(varlist)'"
chk, cond(strpos("`v58'", "_tagsvy")==0) ///
    msg("VIEW-58c the stray column is kept out of the frame")
chk, cond(strpos("`v58'", "country")>0 & strpos("`v58'", "path")>0) ///
    msg("VIEW-58d ...while the catalogue's own columns survive")

* And the table draws, which is the failure that was actually visible.
capture frame drop dtlb_catalog
global dtlb_list_root ""
capture noisily datalib_list, country library("`elib'")
chk, cond(_rc==0) msg("VIEW-58e the country table draws (rc `=_rc')")

* datalib countries is where it surfaced, so check it there too: it swallows
* the error, so a broken table shows up as a tally rather than as a failure.
global datalib "`elib'"
vcap datalib countries
vhas could not be drawn
chk, cond(`r(hit)'==0) msg("VIEW-58f datalib countries draws the table, not a tally")

capture erase "`elib'/.datalib/catalog.csv"
capture erase "`elib'/.datalib/scans.csv"
capture rmdir "`elib'/.datalib"

*===============================================================================
* VIEW-59 -- the four levels nest, and each is strictly coarser than the next
*===============================================================================
* country <= survey <= products <= vintages, always. Any other ordering means a
* level is counting something that is not a grouping of the level below it, and
* the drill-down would then take a reader somewhere the count did not promise.
*
* Checked as an INEQUALITY CHAIN rather than against fixed numbers, so it holds
* on the fixture, on elib, and on a real archive without being rewritten.
*===============================================================================
display _newline as text _dup(80) "="
display as text "VIEW-59 -- the four levels nest"
display as text _dup(80) "="

* NAMED EXPLICITLY, not through ${datalib}: an earlier block repoints that at
* elib, and the first draft of this check therefore measured the same library
* twice and got 3 = 3 = 3 = 3 -- a chain of equalities that would hold however
* badly the levels were computed.
local _fixlib "`repo'/qa/fixtures/library"
foreach _lib in "`elib'" "`_fixlib'" {
    quietly datalib list, country library("`_lib'")
    local L1 = r(n)
    quietly datalib list, survey library("`_lib'")
    local L2 = r(n)
    quietly datalib list, products library("`_lib'")
    local L3 = r(n)
    quietly datalib list, vintages library("`_lib'")
    local L4 = r(n)
    chk, cond(`L1' <= `L2' & `L2' <= `L3' & `L3' <= `L4') ///
        msg("VIEW-59a levels nest: `L1' countries <= `L2' surveys <= `L3' products <= `L4' vintages")
}

* AND THE CHAIN MUST ACTUALLY SEPARATE on the fixture, or every check above is
* satisfied by four numbers that happen to be equal.
quietly datalib list, country library("`_fixlib'")
local F1 = r(n)
quietly datalib list, vintages library("`_fixlib'")
local F4 = r(n)
chk, cond(`F1' < `F4') ///
    msg("VIEW-59a2 the fixture separates the ends (`F1' countries < `F4' vintages)")

* AND THE DRILL ARRIVES WHERE THE COUNT SAID IT WOULD. The product count on a
* survey row is a promise about what the product table shows for that survey;
* if the two disagree, the number is decoration.
quietly datalib list, vintages library("`elib'") countrycode(ARG)
local d4 = r(n)
quietly datalib list, products library("`elib'") countrycode(ARG)
local d3 = r(n)
quietly datalib list, survey library("`elib'") countrycode(ARG)
local d2 = r(n)
chk, cond(`d2' <= `d3' & `d3' <= `d4') ///
    msg("VIEW-59b one country drills consistently (`d2' -> `d3' -> `d4')")

* A product is a survey plus its kind, so collapsing versions can never take
* the product count BELOW the number of surveys it was built from.
chk, cond(`d3' >= `d2') msg("VIEW-59c collapsing versions never loses a survey")

* Four tables, and at most one per call.
capture datalib list, survey products
chk, cond(_rc==198) msg("VIEW-59d two views at once is refused (rc `=_rc')")
capture datalib list, country vintages
chk, cond(_rc==198) msg("VIEW-59e ...whichever two they are (rc `=_rc')")

*===============================================================================
* VIEW-60 -- no table ever prints its own markup
*===============================================================================
* THE BUG THIS PINS, reported from a real archive:
*
*   CAF  Central African Repu ... adaptation {stata "datalib study, country(CAF)
*   > year(2006) ...":CAF_2006_MICS_v01_M_v03_A_IPUMS}
*
* -display- stops interpreting SMCL once ONE LINE of source passes 825
* characters and prints the remainder literally. Measured exactly, by walking
* the length a character at a time: 825 renders, 826 does not.
*
* A filtered product row reached 1,089, because every cell carries a link and
* every link repeats the library and the other active filters. Seven or eight
* links at ~110 characters each is the entire budget.
*
* Checked against a RENDERED text log, not an SMCL one: an SMCL log records
* what was emitted, which was always well formed. Only the rendered output
* shows Stata giving up on it -- which is why this went unnoticed while the
* link contents were being checked in .smcl captures.
*===============================================================================
display _newline as text _dup(80) "="
display as text "VIEW-60 -- the 825-character SMCL ceiling"
display as text _dup(80) "="

capture program drop raw60
program define raw60, rclass
    * Counts lines of RENDERED output that still contain markup.
    local n 0
    tempname fh
    file open `fh' using "${v_file}", read text
    file read `fh' l
    while r(eof)==0 {
        if strpos(`"`macval(l)'"', "{stata") local ++n
        file read `fh' l
    }
    file close `fh'
    return scalar raw = `n'
end

* Both a short library path and a long one, because the budget is spent on the
* path: elib is reached by a ~59-character temp path and the fixture is not.
foreach _l in "${datalib}" "`elib'" {
    foreach _v in country survey products vintages {
        vcap datalib list, `_v' library("`_l'")
        raw60
        chk, cond(r(raw)==0) ///
            msg("VIEW-60a `_v' prints no markup (`=r(raw)' line(s) with it)")
    }
}

* AND THE SAME UNDER FILTERS, which is where it actually broke: each active
* filter is repeated in every cell link, so a drilled-down row is the longest
* row the command ever draws.
foreach _v in products vintages {
    vcap datalib list, `_v' library("`elib'") countrycode(ARG) year(2019) surveycode(MICS)
    raw60
    chk, cond(r(raw)==0) ///
        msg("VIEW-60b `_v' prints no markup when filtered three deep (`=r(raw)')")
}

* THE ACTIONS SURVIVE THE TRIM. Dropping filter links to fit is acceptable;
* dropping the link that opens the study is not, because then the row names
* something the reader cannot reach.
cap56 datalib list, vintages library("`elib'") countrycode(ARG) year(2019) surveycode(MICS)
has54 datalib study, country(ARG)
chk, cond(`r(hit)') msg("VIEW-60c the study link survives the trim")
capture erase "${v_file54}"

*===============================================================================
* VIEW-61 -- provenance sidecars are neither listed nor counted
*-------------------------------------------------------------------------------
* The NAS library keeps a <file>.provenance.json beside every file (the
* integrity plan in the nas-tools work). Five listings read a folder with
* `: dir ... files "*"' and showed the user what came back: the section listing
* behind `datalib, ... doc' (_dtlb_load_section), the DOC and PROGRAMS clicks
* (_foldernav), the per-section counts of -datalib study-, and -datalib files-.
* Each would have shown every document twice and doubled every count.
*
* Two fixtures. The committed one carries a sidecar beside XAA v01's README.md
* and beside its household .dta, so VIEW-10e (n_doc 1) already fails if the
* Doc filter goes. The throwaway one below adds what the committed fixture
* cannot carry cleanly: names WITH SPACES, which `: dir' returns quoted and a
* careless filter splits into words, and an UPPER-CASE sidecar, which a
* case-sensitive `: dir "*.provenance.json"' would miss off Windows. The
* adaptation's lone `.provenance' dotfile (VIEW-10g) is a different file and is
* still counted -- only the .provenance.json suffix is machinery.
*
* Since 1.16.1 (#159) the throwaway names are MIXED case, and VIEW-61o/p/q and
* the stricter 61m/61n check that the listings show them as stored: without
* -respectcase- Stata's -: dir- lowercases every name on Windows.
*===============================================================================
display as text _dup(80) "="
display as text "VIEW-61 -- provenance sidecars are neither listed nor counted"
display as text _dup(80) "="

local _dl_saved "${datalib}"
local _nf_saved "${dtlb_navfoldr}"
local _nr_saved "${dtlb_navroot}"

* -- the committed fixture ------------------------------------------------------
* Named explicitly: the blocks above leave ${datalib} pointing at elib.
local qlib "`repo'/qa/fixtures/library"
quietly datalib study, country(XAA) year(2015) survey(XHS) vm(v01) library("`qlib'")
chk, cond("`r(n_doc)'"=="1") ///
    msg("VIEW-61a study does not count Doc/README.md.provenance.json (n_doc `r(n_doc)')")
chk, cond("`r(n_data)'"=="2") ///
    msg("VIEW-61b study does not count the .dta's sidecar in Data/Stata (n_data `r(n_data)')")

quietly datalib files, country(XAA) year(2015) survey(XHS) root("`qlib'") ///
    master_version(v01) kind(master) section(doc)
local _fl `"`r(files)'"'
chk, cond("`r(n)'"=="1" & strpos(lower(`"`_fl'"'), "provenance.json")==0) ///
    msg(`"VIEW-61c datalib files lists README.md alone (n `r(n)': `_fl')"')

* -- a throwaway library with spaces and an upper-case sidecar -----------------
tempfile _sstem
local slib "`_sstem'_sc"
local sv "ZZQ/ZZQ_2020_XHS/ZZQ_2020_XHS_v01_M"
foreach d in "" "/ZZQ" "/ZZQ/ZZQ_2020_XHS" "/`sv'" "/`sv'/Data" "/`sv'/Data/Stata" ///
             "/`sv'/Doc" "/`sv'/Programs" {
    capture mkdir "`slib'`d'"
}
preserve
sysuse auto, clear
keep in 1/3
quietly save "`slib'/`sv'/Data/Stata/ZZQ_2020_XHS_v01_M_household.dta", replace
restore
* Mixed-case real names (#159): the listings must show a name as stored. Until
* 1.16.1 -: dir- lowercased every name on Windows, and these names were all
* lower case so that the checks read the same on every filesystem.
foreach f in "Doc/final report 2020.pdf" "Doc/final report 2020.pdf.provenance.json" ///
             "Doc/ReadMe.txt" "Doc/README.TXT.PROVENANCE.JSON" ///
             "Programs/Clean Data.do" "Programs/Clean Data.do.provenance.json" ///
             "Data/Stata/ZZQ_2020_XHS_v01_M_household.dta.provenance.json" {
    tempname _wh
    file open `_wh' using "`slib'/`sv'/`f'", write text replace
    file write `_wh' "{}" _n
    file close `_wh'
}

* study: the counts
quietly datalib study, country(ZZQ) year(2020) survey(XHS) vm(v01) library("`slib'")
local s_doc  "`r(n_doc)'"
local s_prg  "`r(n_programs)'"
local s_dat  "`r(n_data)'"
chk, cond("`s_doc'"=="2") msg("VIEW-61d study counts 2 Doc files, not 4 (`s_doc')")
chk, cond("`s_prg'"=="1") msg("VIEW-61e study counts 1 Programs file, not 2 (`s_prg')")
chk, cond("`s_dat'"=="1") msg("VIEW-61f study counts 1 Data/Stata file, not 2 (`s_dat')")

* datalib, ... doc: the section listing with clickable links
global datalib "`slib'"
quietly datalib, country(ZZQ) year(2020) survey(XHS) vm(v01) library("`slib'") doc
local l_n "`r(n)'"
vcap datalib, country(ZZQ) year(2020) survey(XHS) vm(v01) library("`slib'") doc
local l_rc ${v_rc}
vhas provenance.json
local l_pj = r(hit)
vhas PROVENANCE.JSON
local l_PJ = r(hit)
vhas final report 2020.pdf
local l_sp = r(hit)
vhas 2 files in Doc
local l_cnt = r(hit)
chk, cond(`l_rc'==0 & "`l_n'"=="2") ///
    msg("VIEW-61g datalib ... doc lists 2 files (rc `l_rc', r(n) `l_n')")
chk, cond(`l_pj'==0 & `l_PJ'==0) ///
    msg("VIEW-61h no sidecar reaches the Doc listing, in either case")
chk, cond(`l_sp'==1 & `l_cnt'==1) ///
    msg("VIEW-61i a name with spaces is listed whole, and the count says 2")
vhas ReadMe.txt
local l_rm = r(hit)
chk, cond(`l_rm'==1) msg("VIEW-61o the Doc listing shows ReadMe.txt as stored, not lowercased (#159)")

* datalib files: the r() lister. r(n) counted with wordcount(), which splits
* on blanks, so the spaced name made it 4 -- found by this check.
quietly datalib files, country(ZZQ) year(2020) survey(XHS) root("`slib'") ///
    master_version(v01) kind(master) section(doc)
local f_n "`r(n)'"
local f_l `"`r(files)'"'
local f_w : word count `f_l'
chk, cond("`f_n'"=="2" & `f_w'==2 & strpos(lower(`"`f_l'"'), "provenance.json")==0) ///
    msg(`"VIEW-61j datalib files section(doc) returns the 2 files, quoted whole (`f_l')"')
local _has_sp : list posof "final report 2020.pdf" in f_l
chk, cond(`_has_sp' > 0) msg("VIEW-61k r(files) carries the spaced name as one element")
local _has_rm : list posof "ReadMe.txt" in f_l
chk, cond(`_has_rm' > 0) msg(`"VIEW-61p r(files) carries ReadMe.txt as stored, not lowercased (#159) (`f_l')"')

* _foldernav: the DOC and PROGRAMS clicks
global datalib "`slib'"
global dtlb_navfoldr ""
global dtlb_navroot ""
quietly _foldernav, subfoldr(ZZQ_2020_XHS_v01_M)
vcap _foldernav, subfoldr(DOC)
local n_rc ${v_rc}
vhas provenance.json
local n_pj = r(hit)
vhas PROVENANCE.JSON
local n_PJ = r(hit)
vhas final report 2020.pdf
local n_sp = r(hit)
vhas ReadMe.txt
local n_rm = r(hit)
chk, cond(`n_rc'==0 & `n_pj'==0 & `n_PJ'==0) ///
    msg("VIEW-61l the DOC click lists no sidecar (rc `n_rc')")
chk, cond(`n_sp'==1 & `n_rm'==1) ///
    msg("VIEW-61m the DOC click still lists both documents, the spaced one whole")

quietly _foldernav, subfoldr(ZZQ_2020_XHS_v01_M)
vcap _foldernav, subfoldr(PROGRAMS)
local p_rc ${v_rc}
vhas provenance.json
local p_pj = r(hit)
vhas Clean Data.do
local p_sp = r(hit)
chk, cond(`p_rc'==0 & `p_pj'==0 & `p_sp'==1) ///
    msg("VIEW-61n the PROGRAMS click lists Clean Data.do as stored and not its sidecar (rc `p_rc')")

* the DATA click: lists .dta files whatever the case of the extension, as stored
quietly _foldernav, subfoldr(ZZQ_2020_XHS_v01_M)
vcap _foldernav, subfoldr(DATA)
local q_rc ${v_rc}
vhas ZZQ_2020_XHS_v01_M_household.dta
local q_hh = r(hit)
vhas provenance.json
local q_pj = r(hit)
chk, cond(`q_rc'==0 & `q_hh'==1 & `q_pj'==0) ///
    msg("VIEW-61q the DATA click lists ZZQ_2020_XHS_v01_M_household.dta as stored, no sidecar (#159) (rc `q_rc')")

*===============================================================================
* VIEW-62 -- the data-dat section: Data/dat holds original data a producer
* supplied as fixed-width .dat files (IPUMS MICS extracts). It is listed like
* any other section, its sidecars hidden, and resolve names the folder.
*===============================================================================
display as text _dup(80) "="
display as text "VIEW-62 -- datalib files section(data-dat) lists Data/dat"
display as text _dup(80) "="
capture mkdir "`slib'/`sv'/Data/dat"
foreach f in "Data/dat/zq2020a_hh.dat" "Data/dat/zq2020a_hh.dat.provenance.json" ///
             "Data/dat/zq2020b_hh.dat" {
    tempname _wd
    file open `_wd' using "`slib'/`sv'/`f'", write text replace
    file write `_wd' "P0001" _n
    file close `_wd'
}
quietly datalib_resolve, country(ZZQ) year(2020) survey(XHS) root("`slib'") ///
    master_version(v01) kind(master)
local d_dir "`r(data_dat)'"
chk, cond(substr("`d_dir'", -9, .)=="/Data/dat") ///
    msg("VIEW-62a resolve returns r(data_dat) ending in /Data/dat (`d_dir')")
quietly datalib files, country(ZZQ) year(2020) survey(XHS) root("`slib'") ///
    master_version(v01) kind(master) section(data-dat)
local d_n "`r(n)'"
local d_l `"`r(files)'"'
chk, cond("`d_n'"=="2" & strpos(lower(`"`d_l'"'), "provenance.json")==0) ///
    msg(`"VIEW-62b section(data-dat) lists the 2 .dat files and no sidecar (n `d_n': `d_l')"')
capture datalib files, country(ZZQ) year(2020) survey(XHS) root("`slib'") ///
    master_version(v01) kind(master) section(dat)
chk, cond(_rc==198) msg("VIEW-62c the folder name is not a section name: section(dat) is rc 198 (rc `=_rc')")
foreach f in "zq2020a_hh.dat" "zq2020a_hh.dat.provenance.json" "zq2020b_hh.dat" {
    capture erase "`slib'/`sv'/Data/dat/`f'"
}
capture rmdir "`slib'/`sv'/Data/dat"
capture noisily datalib files, country(ZZQ) year(2020) survey(XHS) root("`slib'") ///
    master_version(v01) kind(master) section(data-dat)
local d_rc = _rc
chk, cond(`d_rc'==0 & "`r(n)'"=="0") ///
    msg("VIEW-62d a master with no Data/dat is an empty listing, not an error (rc `d_rc', n `r(n)')")

*===============================================================================
* VIEW-63 -- the study screen of an undeclared IPUMS adaptation
*-------------------------------------------------------------------------------
* Reported from Z: on 10 Dec 2026, BLR_2019_MICS_v01_M_v04_A_IPUMS: (1) every
* module showed "level" and "keys" with nothing after them, although the loader
* joins such an adaptation on the collection registry's keys; (2) the Load line
* carried six links in 876 characters and the sixth printed as raw markup (the
* 825-character ceiling of VIEW-60); (3) Title, Producer and License were empty
* with nothing saying the vintage has no datalib.yaml. A throwaway library with
* an IPUMS adaptation of seven modules, reached by a long temp path, reproduces
* all three. On 1.16.0, 63a-d and 63g fail (63e passes there too: the raw
* markup still contains "[wm]"; it guards against a link being dropped).
*
* EACH MODULE'S OWN KEYS (study 1.16.4). 1.16.3 printed the collection's
* keys_hh or keys_person for every module: bh, at birth level, showed the
* person keys without linenobh, and no row said that line_number is the
* loader's name for a raw column (lineno, linech, linewm, linemn). 63c checks
* hh, 63h the person modules with their line variable, 63i bh, 63j the rows
* at linesize 80 (wrapped with the 12-space indent, never by Stata), 63k an
* HLT adaptation (hhmembers <- hh_line_number). On 1.16.3, 63h-63k fail.
*===============================================================================
display as text _dup(80) "="
display as text "VIEW-63 -- an undeclared IPUMS adaptation: registry keys, links, no-yaml note"
display as text _dup(80) "="

* One rendered Modules row: the line that starts with six spaces and the
* module's name. r(line) is the row; r(next) the line after it, which is
* where a wrapped row continues.
capture program drop row63
program define row63, rclass
    args mod
    local row ""
    local nxt ""
    local take 0
    tempname fh
    file open `fh' using "${v_file}", read text
    file read `fh' l
    while r(eof)==0 {
        if (`take') {
            local nxt `"`macval(l)'"'
            local take 0
        }
        if (substr(`"`macval(l)'"', 1, 7 + strlen("`mod'"))=="      `mod' ") {
            local row `"`macval(l)'"'
            local take 1
        }
        file read `fh' l
    }
    file close `fh'
    return local line `"`macval(row)'"'
    return local next `"`macval(nxt)'"'
end

tempfile _istem
local ilib "`_istem'_ipums"
local iva "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M_v01_A_IPUMS"
local ima "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
foreach d in "" "/XAA" "/XAA/XAA_2015_XHS" "/`ima'" "/`ima'/Data" "/`ima'/Data/Stata" ///
             "/`iva'" "/`iva'/Data" "/`iva'/Data/Stata" {
    capture mkdir "`ilib'`d'"
}
local imods "hh bh ch fs hl mn wm"
preserve
sysuse auto, clear
keep in 1/2
quietly save "`ilib'/`ima'/Data/Stata/XAA_2015_XHS_v01_M_hh.dta", replace
foreach m of local imods {
    quietly save "`ilib'/`iva'/Data/Stata/XAA_2015_XHS_v01_M_v01_A_IPUMS_`m'.dta", replace
}
restore

vcap datalib study, country(XAA) year(2015) survey(XHS) vm(v01) va(v01) collection(IPUMS) library("`ilib'")
chk, cond(${v_rc}==0) msg("VIEW-63 the IPUMS adaptation renders (rc ${v_rc})")
vhas no datalib.yaml in this vintage
chk, cond(`r(hit)') msg("VIEW-63a with no datalib.yaml the Title row says so")
vhas level and keys from the IPUMS registry
chk, cond(`r(hit)') msg("VIEW-63b the heading says where level and keys came from")
* Registry contract 2 (2026-12-10): the IPUMS keys verified on the real
* deposits, sample cluster hhno [line_number] -- svy_id/household_id exist in
* no IPUMS file.
row63 hh
local _r `"`r(line)'"'
chk, cond(strpos(`"`_r'"', "level hh") & strpos(`"`_r'"', "keys sample cluster hhno") ///
    & !strpos(`"`_r'"', "line_number")) ///
    msg("VIEW-63c hh is household level, keyed sample cluster hhno and nothing more")
* Each person module: the person keys, then the raw column line_number is
* read from -- the registry's linevar for that module.
foreach _p in hl:lineno ch:linech fs:linech wm:linewm mn:linemn {
    gettoken _m _x : _p, parse(":")
    local _x = substr("`_x'", 2, .)
    row63 `_m'
    local _r `"`r(line)'"'
    chk, cond(strpos(`"`_r'"', "level person") ///
        & strpos(`"`_r'"', "keys sample cluster hhno line_number (line_number from `_x')")) ///
        msg("VIEW-63h `_m' carries the person keys and says line_number is `_x'")
}
row63 bh
local _r `"`r(line)'"'
chk, cond(strpos(`"`_r'"', "level birth") ///
    & strpos(`"`_r'"', "keys sample cluster hhno line_number linenobh (line_number from linewm)")) ///
    msg("VIEW-63i bh carries the birth keys with linenobh, and line_number is the mother's linewm")

raw60
chk, cond(r(raw)==0) msg("VIEW-63d no link prints as raw markup (`=r(raw)' line(s) with it)")
local _all 1
foreach m of local imods {
    vhas [`m']
    if (!`r(hit)') local _all 0
}
chk, cond(`_all') msg("VIEW-63e every module keeps its [Load] link")

* At linesize 80 a person row does not fit. It is closed before the edge and
* continues on a 12-space indent; Stata's own wrap ("> ") never cuts it.
set linesize 80
vcap datalib study, country(XAA) year(2015) survey(XHS) vm(v01) va(v01) collection(IPUMS) library("`ilib'")
set linesize 240
local j_in 0
local j_bad 0
tempname _jh
file open `_jh' using "${v_file}", read text
file read `_jh' l
while r(eof)==0 {
    if strpos(`"`macval(l)'"', "  Modules (") local j_in 1
    else if strpos(`"`macval(l)'"', "  Contents") local j_in 0
    else if (`j_in') & ((substr(`"`macval(l)'"', 1, 2)=="> ") | (strlen(`"`macval(l)'"') > 79)) local ++j_bad
    file read `_jh' l
}
file close `_jh'
row63 bh
local j_nx `"`r(next)'"'
chk, cond(${v_rc}==0 & `j_bad'==0 & substr(`"`j_nx'"', 1, 13)==(12*" " + "l") ///
    & strpos(`"`j_nx'"', "linenobh (line_number from linewm)")) ///
    msg("VIEW-63j at linesize 80 the rows wrap on the 12-space indent, none by Stata (`j_bad' bad line(s))")

* HLT, the other registered collection: hhmembers reads hh_line_number as
* line_number; adult and children carry it already; household has none.
local hva "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M_v01_A_HLT"
foreach d in "/`hva'" "/`hva'/Data" "/`hva'/Data/Stata" {
    capture mkdir "`ilib'`d'"
}
local hmods "household hhmembers adult children"
preserve
sysuse auto, clear
keep in 1/2
foreach m of local hmods {
    quietly save "`ilib'/`hva'/Data/Stata/XAA_2015_XHS_v01_M_v01_A_HLT_`m'.dta", replace
}
restore
vcap datalib study, country(XAA) year(2015) survey(XHS) vm(v01) va(v01) collection(HLT) library("`ilib'")
local k_rc ${v_rc}
local _hk "keys svy_id cluster_id household_id"
row63 household
local _r `"`r(line)'"'
local k_hh = strpos(`"`_r'"', "level hh") & strpos(`"`_r'"', "`_hk'") & !strpos(`"`_r'"', "line_number")
row63 hhmembers
local _r `"`r(line)'"'
local k_hm = strpos(`"`_r'"', "level person") & strpos(`"`_r'"', "`_hk' line_number (line_number from hh_line_number)")
row63 adult
local _r `"`r(line)'"'
local k_ad = strpos(`"`_r'"', "`_hk' line_number") & !strpos(`"`_r'"', "(line_number from")
chk, cond(`k_rc'==0 & `k_hh' & `k_hm' & `k_ad') ///
    msg("VIEW-63k HLT: household keys, hhmembers from hh_line_number, adult as is (rc `k_rc'; `k_hh' `k_hm' `k_ad')")
foreach m of local hmods {
    capture erase "`ilib'/`hva'/Data/Stata/XAA_2015_XHS_v01_M_v01_A_HLT_`m'.dta"
}
foreach d in "/`hva'/Data/Stata" "/`hva'/Data" "/`hva'" {
    capture rmdir "`ilib'`d'"
}

* The note is for a vintage WITHOUT a yaml only: v01 of the fixture has one.
* library() named: VIEW-61/62 leave ${datalib} pointing at their throwaway.
local flib "`repo'/qa/fixtures/library"
vcap datalib study, country(XAA) year(2015) survey(XHS) vm(v01) library("`flib'")
local _rc63 ${v_rc}
vhas no datalib.yaml in this vintage
chk, cond(`_rc63'==0 & !`r(hit)') msg("VIEW-63f a vintage with a datalib.yaml gets no such note (rc `_rc63')")

* An unregistered collection's module that declares nothing says so, rather
* than printing two bare labels. HCL is not in the registry; roster declares
* nothing and is not in the legacy table.
vcap datalib study, country(XAA) year(2015) survey(XHS) vm(v01) va(v01) collection(HCL) library("`flib'")
vhas no level or keys declared
chk, cond(`r(hit)') msg("VIEW-63g a module with nothing declared says so")

foreach m of local imods {
    capture erase "`ilib'/`iva'/Data/Stata/XAA_2015_XHS_v01_M_v01_A_IPUMS_`m'.dta"
}
capture erase "`ilib'/`ima'/Data/Stata/XAA_2015_XHS_v01_M_hh.dta"
foreach d in "/`iva'/Data/Stata" "/`iva'/Data" "/`iva'" "/`ima'/Data/Stata" "/`ima'/Data" "/`ima'" ///
             "/XAA/XAA_2015_XHS" "/XAA" "" {
    capture rmdir "`ilib'`d'"
}

*===============================================================================
* VIEW-64 -- every file a view counts is a link to that file
*-------------------------------------------------------------------------------
* Reported from Z: on 10 Dec 2026: `datalib files, ... section(data)' printed
* "6 files in data" and nothing else -- a count with no way to open what it
* counted. The owner's rule: whenever the number of files is above zero, show
* them, each a link, as `datalib, ... programs' already did. Since 1.16.2 one
* listing serves every view (printed by _dl_fileaction): a count, a rule, one
* name per line linked to the file's own action, a rule. The action is by type:
* describe using for .dta (never use, clear), the Viewer for text, the OS for
* .pdf and .dat (a large IPUMS .dat froze Stata in the Viewer).
*
* A throwaway library, two vintages of ZZF_2020_XHS:
*   v01  Data/Stata (1 .dta), Data/Original (53 .zip, for the 50-name cap),
*        Doc (a spaced .pdf and ReadMe.txt), Programs (Clean Data.do),
*        Data/dat (1 .dat); every folder also holds a provenance sidecar
*   v02  Data/Stata (1 .dta), an EMPTY Doc, no Programs, no Data/dat
* The links are read from SMCL captures (a text log strips them); the raw-markup
* check reads a rendered capture, as VIEW-60 does. On the code before 1.16.2,
* 64a, 64c, 64f, 64g, 64h and 64j fail.
*===============================================================================
display as text _dup(80) "="
display as text "VIEW-64 -- every file a view counts is a link to that file"
display as text _dup(80) "="

* Which action does the SMCL capture link a name to? Read per LINK, not per
* line: since 1.16.3 a row can hold two links, the file's and a [provenance]
* link that is always -view-, so "the line has a view link and the name" no
* longer says the NAME opens in the Viewer (it made 64c2 see the .dat as
* viewed). The link carrying `:name}' is cut out in Mata, where the row's
* compound quotes need not balance.
capture mata: mata drop _act64()
mata:
real scalar _act64(string scalar fn, string scalar name, string scalar verb)
{
    string colvector L
    string scalar l, open, head
    real scalar i, e, b, p, hit
    L = cat(fn)
    open = "{stata " + char(96) + char(34)
    hit = 0
    for (i = 1; i <= rows(L); i++) {
        l = L[i]
        e = strpos(l, ":" + name + "}")
        if (e == 0) continue
        head = substr(l, 1, e - 1)
        b = 0
        p = strpos(head, open)
        while (p > 0) {
            b = b + p
            p = strpos(substr(head, b + 1, .), open)
        }
        if (b > 0 & substr(head, b + strlen(open), strlen(verb) + 1) == verb + " ") hit = 1
    }
    return(hit)
}
end
capture program drop act64
program define act64, rclass
    args name verb
    mata: st_local("hit", strofreal(_act64(st_global("v_file54"), st_local("name"), st_local("verb"))))
    return local hit = `hit'
end

* How many lines of the rendered capture contain this text?
capture program drop cnt64
program define cnt64, rclass
    local needle `"`0'"'
    local n 0
    tempname fh
    file open `fh' using "${v_file}", read text
    file read `fh' l
    while r(eof)==0 {
        if strpos(`"`macval(l)'"', `"`needle'"') local ++n
        file read `fh' l
    }
    file close `fh'
    return local n = `n'
end

tempfile _fstem
local flib "`_fstem'_files"
local fv1 "ZZF/ZZF_2020_XHS/ZZF_2020_XHS_v01_M"
local fv2 "ZZF/ZZF_2020_XHS/ZZF_2020_XHS_v02_M"
foreach d in "" "/ZZF" "/ZZF/ZZF_2020_XHS" "/`fv1'" "/`fv1'/Data" "/`fv1'/Data/Stata" ///
             "/`fv1'/Data/Original" "/`fv1'/Data/dat" "/`fv1'/Doc" "/`fv1'/Programs" ///
             "/`fv2'" "/`fv2'/Data" "/`fv2'/Data/Stata" "/`fv2'/Doc" {
    capture mkdir "`flib'`d'"
}
preserve
sysuse auto, clear
keep in 1/3
quietly save "`flib'/`fv1'/Data/Stata/ZZF_2020_XHS_v01_M_household.dta", replace
quietly save "`flib'/`fv2'/Data/Stata/ZZF_2020_XHS_v02_M_household.dta", replace
restore
local f64 `""Doc/final report 2020.pdf" "Doc/ReadMe.txt" "Doc/ReadMe.txt.provenance.json""'
local f64 `"`f64' "Programs/Clean Data.do" "Programs/Clean Data.do.provenance.json""'
local f64 `"`f64' "Data/dat/zf2020a_hh.dat" "Data/dat/zf2020a_hh.dat.provenance.json""'
local f64 `"`f64' "Data/Stata/ZZF_2020_XHS_v01_M_household.dta.provenance.json""'
local f64 `"`f64' "Data/Original/o01.zip.provenance.json""'
forvalues i = 1/53 {
    local f64 `"`f64' "Data/Original/o`: display %02.0f `i''.zip""'
}
foreach f of local f64 {
    tempname _fh
    file open `_fh' using "`flib'/`fv1'/`f'", write text replace
    file write `_fh' "{}" _n
    file close `_fh'
}
local fc "country(ZZF) year(2020) survey(XHS) root("`flib'") master_version(v01) kind(master)"

* -- 64a/b: datalib files lists the names, as stored, no sidecar, no raw markup
vcap datalib files, `fc' section(doc)
local a_rc ${v_rc}
vhas final report 2020.pdf
local a_sp = r(hit)
vhas ReadMe.txt
local a_rm = r(hit)
vhas provenance.json
local a_pj = r(hit)
vhas 2 files in doc
local a_cn = r(hit)
chk, cond(`a_rc'==0 & `a_sp' & `a_rm' & !`a_pj' & `a_cn') ///
    msg("VIEW-64a datalib files section(doc) lists both names, spaced and mixed-case, no sidecar (rc `a_rc')")
raw60
chk, cond(r(raw)==0) msg("VIEW-64b the listing prints no raw markup (`=r(raw)' line(s))")
quietly datalib files, `fc' section(doc)
local a_n "`r(n)'"
local a_f `"`r(files)'"'
local a_w : word count `a_f'
chk, cond("`a_n'"=="2" & `a_w'==2 & "`r(section)'"=="doc") ///
    msg(`"VIEW-64a2 r() is unchanged by the listing (n `a_n', files `a_f')"')

* -- 64c: the action per type, as linked -------------------------------------
cap56 datalib files, `fc' section(doc)
act64 "ReadMe.txt" view
local c_txt = r(hit)
act64 "final report 2020.pdf" shell
local c_pdf = r(hit)
cap56 datalib files, `fc' section(programs)
act64 "Clean Data.do" view
local c_do = r(hit)
cap56 datalib files, `fc' section(data-dat)
act64 "zf2020a_hh.dat" shell
local c_dat = r(hit)
act64 "zf2020a_hh.dat" view
local c_datv = r(hit)
cap56 datalib files, `fc' section(data)
act64 "ZZF_2020_XHS_v01_M_household.dta" "describe using"
local c_dta = r(hit)
chk, cond(`c_txt' & `c_do') msg("VIEW-64c1 .txt and .do open in the Viewer (txt `c_txt', do `c_do')")
chk, cond(`c_pdf' & `c_dat' & !`c_datv') ///
    msg("VIEW-64c2 .pdf and .dat go to the OS, .dat never to the Viewer (pdf `c_pdf', dat `c_dat', dat-view `c_datv')")
chk, cond(`c_dta') msg("VIEW-64c3 a .dta is described, not loaded (`c_dta')")

* -- 64d: the .dta action runs, and leaves the data in memory alone ------------
sysuse auto, clear
_dl_fileaction `"`flib'/`fv1'/Data/Stata/ZZF_2020_XHS_v01_M_household.dta"'
local d_act `"`r(action)'"'
capture `d_act'
local d_rc = _rc
chk, cond(`d_rc'==0 & _N==74 & substr(`"`d_act'"', 1, 15)=="describe using ") ///
    msg("VIEW-64d the .dta action runs rc `d_rc' and leaves the caller's data (_N `=_N')")

* -- 64e/f: quietly is silent; nolist is the count alone -------------------------
vcap quietly datalib files, `fc' section(doc)
chk, cond(${v_rc}==0 & ${v_lines}==0) ///
    msg("VIEW-64e quietly datalib files prints nothing (rc ${v_rc}, ${v_lines} lines)")
vcap datalib files, `fc' section(doc) nolist
local f_rc ${v_rc}
vhas 2 files in doc
local f_cn = r(hit)
vhas ReadMe.txt
local f_rm = r(hit)
chk, cond(`f_rc'==0 & `f_cn' & !`f_rm') ///
    msg("VIEW-64f nolist prints the count alone (rc `f_rc', count `f_cn', names `f_rm')")
* Captured, so that a build without nolist fails this check and the suite
* carries on to the rest rather than stopping at rc 198.
capture quietly datalib files, `fc' section(doc) nolist
chk, cond(_rc==0 & "`r(n)'"=="2") msg("VIEW-64f2 nolist keeps r() (rc `=_rc', n `r(n)')")

* -- 64g: study links each count above zero; Explore only where there are files
local sc "country(ZZF) year(2020) survey(XHS) library("`flib'")"
cap56 datalib study, `sc' vm(v01)
has54 section(doc)":2 file(s)}
local g_doc = r(hit)
has54 section(data-dat)":1 file(s)}
local g_dat = r(hit)
has54 section(data-original)":53 file(s)}
local g_org = r(hit)
has54 [Programs]}
local g_prg = r(hit)
chk, cond(`g_doc' & `g_dat' & `g_org') ///
    msg("VIEW-64g1 study links Doc, Data/dat and Data/Original to their files (`g_doc' `g_dat' `g_org')")
chk, cond(`g_prg') msg("VIEW-64g2 [Programs] is offered where Programs holds a file")
vcap datalib study, `sc' vm(v01)
vhas Data/dat
local g_row = r(hit)
raw60
local g_raw = r(raw)
chk, cond(`g_row' & `g_raw'==0) ///
    msg("VIEW-64g3 study shows a Data/dat row and no raw markup (row `g_row', raw `g_raw')")
cap56 datalib study, `sc' vm(v02)
has54 [Documentation]
local g_ndoc = r(hit)
has54 [Programs]
local g_nprg = r(hit)
has54 [Data files]
local g_ndat = r(hit)
has54 [Other vintages]
local g_nov = r(hit)
has54 :0 file(s)}
local g_zero = r(hit)
chk, cond(!`g_ndoc' & !`g_nprg' & `g_ndat' & `g_nov') ///
    msg("VIEW-64g4 an empty Doc and a missing Programs offer no Explore link; data and vintages do")
chk, cond(!`g_zero') msg("VIEW-64g5 a count of zero is not a link")
vcap datalib study, `sc' vm(v02)
vhas Data/dat
chk, cond(!`r(hit)') msg("VIEW-64g6 no Data/dat row where the vintage has none")

* -- 64h: fifty names, then a count -----------------------------------------------
vcap datalib files, `fc' section(data-original)
cnt64 .zip
local h_z = r(n)
vhas ... 3 more
local h_m = r(hit)
vhas 53 files in data-original
local h_c = r(hit)
chk, cond(`h_z'==50 & `h_m' & `h_c') ///
    msg("VIEW-64h 53 files show 50 names and '... 3 more' (`h_z' names, more `h_m', count `h_c')")
quietly datalib files, `fc' section(data-original)
local h_w : word count `r(files)'
chk, cond("`r(n)'"=="53" & `h_w'==53) msg("VIEW-64h2 r(files) still holds all 53 (`h_w')")

* -- 64i: POSIX only -- a name holding a single quote is not linked --------------
* On POSIX the OS action single-quotes the path, so a single quote in the name
* would end the quoting; _dl_fileaction refuses it, and since 1.16.2 the refusal
* sticks. Windows double-quotes instead and its filenames cannot hold a double
* quote, so there is nothing to refuse there and the check is skipped.
if ("`c(os)'"!="Windows") {
    capture mkdir "`flib'/`fv1'/Data/Other"
    tempname _qh
    file open `_qh' using "`flib'/`fv1'/Data/Other/it's.pdf", write text replace
    file write `_qh' "x" _n
    file close `_qh'
    cap56 datalib files, `fc' section(data-other)
    act64 "it's.pdf" shell
    local i_sh = r(hit)
    has54 it's.pdf
    local i_nm = r(hit)
    chk, cond(`i_nm' & !`i_sh') msg("VIEW-64i a name with a single quote is listed, not linked")
    capture erase "`flib'/`fv1'/Data/Other/it's.pdf"
    capture rmdir "`flib'/`fv1'/Data/Other"
}
else display as text "VIEW-64i skipped on Windows: no filename can break its quoting"

* -- 64j: the listing behind datalib, ... doc and the DOC / DATA clicks -----------
sysuse auto, clear
cap56 datalib, country(ZZF) year(2020) survey(XHS) vm(v01) library("`flib'") doc
act64 "ReadMe.txt" view
local j_txt = r(hit)
act64 "final report 2020.pdf" shell
local j_pdf = r(hit)
has54 filename(
local j_fn = r(hit)
* The SMCL form of "2 files in Doc": the count and the section are {res}.
has54 {res}2{txt} files in {res}Doc
local j_cn = r(hit)
chk, cond(`j_txt' & `j_pdf' & !`j_fn' & `j_cn' & _N==74) ///
    msg("VIEW-64j1 datalib, ... doc links each file to its own action, not to filename() (`j_txt' `j_pdf' `j_fn' `j_cn' _N `=_N')")
quietly datalib, country(ZZF) year(2020) survey(XHS) vm(v01) library("`flib'") doc
chk, cond("`r(section)'"=="Doc" & "`r(n)'"=="2") ///
    msg("VIEW-64j2 datalib, ... doc still returns r(section) Doc and r(n) 2 (`r(section)', `r(n)')")
global datalib "`flib'"
global dtlb_navfoldr ""
global dtlb_navroot ""
quietly _foldernav, subfoldr(ZZF_2020_XHS_v01_M)
cap56 _foldernav, subfoldr(DATA)
act64 "ZZF_2020_XHS_v01_M_household.dta" "describe using"
local j_dta = r(hit)
has54 filename(
local j_dfn = r(hit)
chk, cond(`j_dta' & !`j_dfn' & _N==74) ///
    msg("VIEW-64j3 the DATA click describes a .dta rather than loading it (`j_dta', filename `j_dfn')")
quietly _foldernav, subfoldr(ZZF_2020_XHS_v01_M)
cap56 _foldernav, subfoldr(DOC)
act64 "ReadMe.txt" view
local j_dtx = r(hit)
cap56 _foldernav, subfoldr(PROGRAMS)
act64 "Clean Data.do" view
local j_pdo = r(hit)
chk, cond(`j_dtx' & `j_pdo') ///
    msg("VIEW-64j4 the DOC and PROGRAMS clicks chain and link to the Viewer (doc `j_dtx', programs `j_pdo')")
capture erase "${v_file54}"

foreach f of local f64 {
    capture erase "`flib'/`fv1'/`f'"
}
capture erase "`flib'/`fv1'/Data/Stata/ZZF_2020_XHS_v01_M_household.dta"
capture erase "`flib'/`fv2'/Data/Stata/ZZF_2020_XHS_v02_M_household.dta"
foreach d in "/`fv1'/Data/Stata" "/`fv1'/Data/Original" "/`fv1'/Data/dat" "/`fv1'/Data" ///
             "/`fv1'/Doc" "/`fv1'/Programs" "/`fv1'" "/`fv2'/Data/Stata" "/`fv2'/Data" ///
             "/`fv2'/Doc" "/`fv2'" "/ZZF/ZZF_2020_XHS" "/ZZF" "" {
    capture rmdir "`flib'`d'"
}

global datalib "`_dl_saved'"
global dtlb_navfoldr "`_nf_saved'"
global dtlb_navroot "`_nr_saved'"

*===============================================================================
* VIEW-65 -- datalib vintages lists every vintage, each a way in
*-------------------------------------------------------------------------------
* `datalib vintages' printed one line -- "3 masters (latest v03), 5
* adaptations" -- and no way to open any of them. Since 1.16.3 a row per
* vintage follows: the name is a link to -datalib study-, then [files] [doc]
* [programs] to -datalib files- on Data/Stata, Doc and Programs, each only
* where that section holds a file, and "latest" on the highest master and, per
* collection, the adaptation with the highest vM and then vA. A row stays under
* 780 characters of SMCL (VIEW-60) and within c(linesize), and each link under
* the 253 characters one {stata} directive renders, by dropping [programs],
* then [doc], then [files]; the name link stays while it fits.
*
* Also here (65a): -datalib study- on a vintage with no Data/Stata folder and
* no declared modules stopped with r(601) -- `: dir' on a missing directory --
* found on #164 and older than it.
*
* A throwaway library, ZZV_2020_XHS, one file per section listed:
*   v01_M  Data/Stata Doc Programs     v01_M_v01_A_HLT    Data/Stata
*   v02_M  Data/Stata, an EMPTY Doc    v01_M_v02_A_HLT    Data/Stata Programs
*   v03_M  Doc only (no Data/Stata)    v02_M_v01_A_HLT    Data/Stata
*                                      v01_M_v01_A_IPUMS  Data/Stata
*                                      v01_M_v02_A_IPUMS  Doc
* Latest: v03_M; HLT v02_M_v01_A (a higher master beats a higher vA, so
* v01_M_v02_A_HLT is NOT latest); IPUMS v01_M_v02_A. The same tree is built
* again under roots of 100 to 190 characters for the drop order. Links are
* read from SMCL captures; the raw-markup checks read that capture translated
* with smcl2log (measured: a line past 825 shows its markup there too).
*===============================================================================
display as text _dup(80) "="
display as text "VIEW-65 -- datalib vintages: a row per vintage, each a link"
display as text _dup(80) "="

capture program drop mk65
program define mk65
    * mk65 <root> [clean]: build the fixture under <root>, or take it down.
    args L clean
    local S "ZZV/ZZV_2020_XHS"
    local P "ZZV_2020_XHS"
    local specs `""v01_M:Data/Stata Doc Programs" "v02_M:Data/Stata Doc0" "v03_M:Doc""'
    local specs `"`specs' "v01_M_v01_A_HLT:Data/Stata" "v01_M_v02_A_HLT:Data/Stata Programs""'
    local specs `"`specs' "v02_M_v01_A_HLT:Data/Stata" "v01_M_v01_A_IPUMS:Data/Stata" "v01_M_v02_A_IPUMS:Doc""'
    if ("`clean'"=="") {
        foreach d in "" "/ZZV" "/`S'" {
            capture mkdir "`L'`d'"
        }
    }
    foreach spec of local specs {
        gettoken v secs : spec, parse(":")
        local secs = substr("`secs'", 2, .)
        local vd "`L'/`S'/`P'_`v'"
        if ("`clean'"=="") capture mkdir "`vd'"
        foreach sec of local secs {
            if ("`sec'"=="Doc0") {
                if ("`clean'"=="") capture mkdir "`vd'/Doc"
                else capture rmdir "`vd'/Doc"
                continue
            }
            if ("`clean'"=="") {
                if ("`sec'"=="Data/Stata") capture mkdir "`vd'/Data"
                capture mkdir "`vd'/`sec'"
                tempname fh
                quietly file open `fh' using "`vd'/`sec'/f.txt", write text replace
                file write `fh' "x" _n
                file close `fh'
            }
            else {
                capture erase "`vd'/`sec'/f.txt"
                capture rmdir "`vd'/`sec'"
                if ("`sec'"=="Data/Stata") capture rmdir "`vd'/Data"
            }
        }
        if ("`clean'"!="") capture rmdir "`vd'"
    }
    if ("`clean'"!="") {
        foreach d in "/`S'" "/ZZV" "" {
            capture rmdir "`L'`d'"
        }
    }
end

* The SMCL row of one vintage: which links it carries, and its length. The
* needle is the end of the name link, ":<name>}", which no other row contains.
capture program drop row65
program define row65, rclass
    args name
    local found 0
    local files 0
    local doc 0
    local prg 0
    local lat 0
    local len 0
    tempname fh
    file open `fh' using "${v_file54}", read text
    file read `fh' l
    while r(eof)==0 {
        if strpos(`"`macval(l)'"', `":`name'}"') {
            local found 1
            local files = strpos(`"`macval(l)'"', `"section(data)":[files]}"') > 0
            local doc   = strpos(`"`macval(l)'"', `"section(doc)":[doc]}"') > 0
            local prg   = strpos(`"`macval(l)'"', `"section(programs)":[programs]}"') > 0
            local lat   = strpos(`"`macval(l)'"', "{res}latest{txt}") > 0
            local len   = strlen(`"`macval(l)'"')
        }
        file read `fh' l
    }
    file close `fh'
    return local found = `found'
    return local files = `files'
    return local doc   = `doc'
    return local prg   = `prg'
    return local lat   = `lat'
    return local len   = `len'
end

* Longest line of the SMCL capture that carries a link.
capture program drop max65
program define max65, rclass
    local m 0
    tempname fh
    file open `fh' using "${v_file54}", read text
    file read `fh' l
    while r(eof)==0 {
        if strpos(`"`macval(l)'"', "{stata") local m = max(`m', strlen(`"`macval(l)'"'))
        file read `fh' l
    }
    file close `fh'
    return local max = `m'
end

local _dl_saved "${datalib}"
tempfile _vstem
local vlib "`_vstem'_vint"
mk65 "`vlib'"
local vc "country(ZZV) year(2020) survey(XHS)"
local P "ZZV_2020_XHS"

* -- 65a: study on a vintage with no Data/Stata folder -------------------------
vcap datalib study, `vc' vm(v03) library("`vlib'")
local a_rc ${v_rc}
vhas no Data/Stata folder
local a_ns = r(hit)
vhas Study: ZZV_2020_XHS_v03_M
local a_id = r(hit)
chk, cond(`a_rc'==0 & `a_ns' & `a_id') ///
    msg("VIEW-65a study shows a vintage with no Data/Stata folder, no r(601) (rc `a_rc')")
capture quietly datalib study, `vc' vm(v03) library("`vlib'")
chk, cond(_rc==0 & "`r(n_data)'"=="-1" & "`r(n_modules)'"=="0" & "`r(n_doc)'"=="1") ///
    msg("VIEW-65a2 ...and returns no data folder, no modules, 1 Doc file (rc `=_rc', `r(n_data)' `r(n_modules)' `r(n_doc)')")

* -- 65b: library() is an alias of root(), and wins over ${datalib} -----------
global datalib ""
capture quietly datalib vintages, `vc' library("`vlib'")
local b_rc = _rc
local b_m "`r(masters)'"
local b_r "`r(root)'"
capture quietly datalib vintages, `vc' root("`vlib'")
local b_r2 "`r(root)'"
global datalib "`_dl_saved'"
chk, cond(`b_rc'==0 & "`b_m'"=="1 2 3" & `"`b_r'"'==`"`b_r2'"' & `"`b_r'"'!="") ///
    msg("VIEW-65b library() names the root as root() does (rc `b_rc', masters `b_m')")

* -- 65c-e: the rows, from an SMCL capture ---------------------------------------
cap56 datalib vintages, `vc' library("`vlib'")
local rows "v01_M v02_M v03_M v01_M_v01_A_HLT v01_M_v02_A_HLT v02_M_v01_A_HLT v01_M_v01_A_IPUMS v01_M_v02_A_IPUMS"
* expected [files] [doc] [programs] latest, per row in that order
local want "1110 1000 0101 1000 1010 1001 1000 0101"
local c_all 1
local c_nm 1
local c_bad ""
local i 0
foreach v of local rows {
    local ++i
    row65 `P'_`v'
    if (!`r(found)') local c_all 0
    local got "`r(files)'`r(doc)'`r(prg)'`r(lat)'"
    if ("`got'"!=word("`want'", `i')) local c_bad "`c_bad' `v'=`got'"
}
* The name links point at study, with the vintage's own coordinates.
has54 {stata "datalib study, `vc' vm(v01) library(
local c_s1 = r(hit)
has54 {stata "datalib study, `vc' vm(v01) va(v02) collection(HLT) library(
local c_s2 = r(hit)
chk, cond(`c_all' & `c_s1' & `c_s2') ///
    msg("VIEW-65c every vintage is a row whose name links to datalib study (rows `c_all', master `c_s1', adaptation `c_s2')")
chk, cond("`c_bad'"=="") ///
    msg("VIEW-65d [files] [doc] [programs] appear exactly where the section holds a file, latest marks v03_M, HLT v02/v01, IPUMS v01/v02 (wrong:`c_bad')")
* The section links are the ones study builds, and they run.
has54 {stata "datalib files, `vc' root(
local e_f = r(hit)
capture quietly datalib files, `vc' root("`vlib'") master_version(v01) kind(adaptation) ///
    adaptation_version(v02) collection(HLT) section(programs)
local e_rc = _rc
local e_n "`r(n)'"
capture quietly datalib study, `vc' vm(v02) va(v01) collection(HLT) library("`vlib'")
local e_src = _rc
chk, cond(`e_f' & `e_rc'==0 & "`e_n'"=="1" & `e_src'==0) ///
    msg("VIEW-65e a [programs] and a study link run (files rc `e_rc' n `e_n', study rc `e_src')")
translate "${v_file54}" "${v_file}", translator(smcl2log) replace
raw60
* Non-vacuous: the capture must hold the links whose rendering is checked.
chk, cond(r(raw)==0 & `c_s1') msg("VIEW-65f the rows print no raw markup (`=r(raw)' line(s), links `c_s1')")

* -- 65g: nolist keeps the receipt alone; adaptations is unchanged --------------
vcap datalib vintages, `vc' library("`vlib'") nolist
local g_rc ${v_rc}
local g_n ${v_lines}
vhas 3 masters (latest v03), 5 adaptations
local g_h = r(hit)
chk, cond(`g_rc'==0 & `g_n'==1 & `g_h') ///
    msg("VIEW-65g nolist prints the receipt line alone (rc `g_rc', `g_n' line(s))")
vcap datalib adaptations, `vc' root("`vlib'")
vhas `P'_v01_M
chk, cond(${v_rc}==0 & !`r(hit)') msg("VIEW-65g2 datalib adaptations prints no vintage rows (rc ${v_rc})")
vcap quietly datalib vintages, `vc' library("`vlib'")
chk, cond(${v_rc}==0 & ${v_lines}==0) msg("VIEW-65g3 quietly datalib vintages prints nothing (${v_lines} lines)")

* -- 65h: c(linesize) -- at 60 the widest row drops [programs] and none wraps ----
set linesize 60
vcap datalib vintages, `vc' library("`vlib'")
set linesize 240
local h_wrap 0
tempname _wh
file open `_wh' using "${v_file}", read text
file read `_wh' l
while r(eof)==0 {
    if (substr(`"`macval(l)'"', 1, 2)=="> ") local h_wrap 1
    file read `_wh' l
}
file close `_wh'
local h_row 0
file open `_wh' using "${v_file}", read text
file read `_wh' l
while r(eof)==0 {
    if strpos(`"`macval(l)'"', "`P'_v01_M ") & strpos(`"`macval(l)'"', "[files] [doc]") ///
        & !strpos(`"`macval(l)'"', "[programs]") local h_row 1
    file read `_wh' l
}
file close `_wh'
chk, cond(${v_rc}==0 & !`h_wrap' & `h_row') ///
    msg("VIEW-65h at linesize 60 no row wraps and v01_M keeps [files] [doc] (wrap `h_wrap', row `h_row')")

* -- 65i-k: long roots ---------------------------------------------------------
* Roots of exactly 100, 145, 150 and 165 characters, padded from this machine's
* temp stem so the outcome does not depend on the user name in the path. Two
* ceilings decide what v01_M (files, doc and programs) keeps:
*   100  1110  the row would pass 780 with [programs]: it goes
*   145  1100  ...and with [doc]: it goes too; [files] stays
*   150  1000  [files] is a 254-character command, past the 253 at which one
*              {stata} link still renders: it goes, and [doc], which would fit
*              alone, goes with it so the order holds
*   165  1000  and an adaptation's study command passes 253 (it carries va()
*              and collection()): that name is printed as plain text
* (found, files, doc, programs). 190 would take a master's name too, but the
* deepest file of the fixture would then pass Windows' 260-character path.

local i_ok 1
foreach R in 100 145 150 165 {
    local _n = `R' - strlen("`_vstem'_v`R'/")
    local llib "`_vstem'_v`R'"
    capture mkdir "`llib'"
    * Built into a plain local first: quotes nested in an inline expression
    * inside a quoted string do not survive.
    local _pp = `_n' * "p"
    local llib "`llib'/`_pp'"
    mk65 "`llib'"
    cap56 datalib vintages, `vc' library("`llib'")
    max65
    local i_max_`R' = r(max)
    row65 `P'_v01_M
    local i_r_`R' "`r(found)'`r(files)'`r(doc)'`r(prg)'"
    local i_all_`R' 1
    foreach v of local rows {
        row65 `P'_`v'
        if (!`r(found)') local i_all_`R' 0
        * The order invariant on every row: [programs] only beside [doc] or
        * [files] where those have files; [doc] only beside [files].
        local _pos : list posof "`v'" in rows
        local w = word("`want'", `_pos')
        local wf = substr("`w'",1,1)
        local wd = substr("`w'",2,1)
        if (`r(prg)' & (("`wd'"=="1" & !`r(doc)') | ("`wf'"=="1" & !`r(files)'))) local i_ok 0
        if (`r(doc)' & ("`wf'"=="1" & !`r(files)')) local i_ok 0
    }
    translate "${v_file54}" "${v_file}", translator(smcl2log) replace
    raw60
    local i_raw_`R' = r(raw)
    row65 `P'_v01_M_v02_A_IPUMS
    local i_a_`R' "`r(found)'"
    vhas `P'_v01_M_v02_A_IPUMS
    local i_nm_`R' = r(hit)
    mk65 "`llib'" clean
    capture rmdir "`llib'"
    capture rmdir "`_vstem'_v`R'"
}
chk, cond(`i_max_100' < 780 & `i_max_145' < 780 & `i_max_150' < 780 & `i_max_165' < 780 ///
    & `i_raw_100'==0 & `i_raw_145'==0 & `i_raw_150'==0 & `i_raw_165'==0 ///
    & `i_all_100' & `i_all_145' & `i_all_150') ///
    msg("VIEW-65i on long roots every row is linked, under 780, and renders (max `i_max_100' `i_max_145' `i_max_150' `i_max_165'; raw `i_raw_100' `i_raw_145' `i_raw_150' `i_raw_165')")
chk, cond("`i_r_100'"=="1110" & "`i_r_145'"=="1100" & "`i_r_150'"=="1000" & `i_ok') ///
    msg("VIEW-65j [programs] goes first, then [doc], then [files]; the name stays (v01_M at 100/145/150: `i_r_100' `i_r_145' `i_r_150'; order `i_ok')")
chk, cond("`i_r_165'"=="1000" & "`i_a_165'"=="0" & "`i_a_150'"=="1" & `i_nm_165' & `i_raw_165'==0) ///
    msg("VIEW-65k a name whose study command passes 253 is printed plain, not as markup (master `i_r_165', IPUMS linked at 150/165: `i_a_150' `i_a_165', shown `i_nm_165')")

*===============================================================================
* VIEW-67 -- datalib study and datalib list on long roots (2.0.1)
*
* datalib vintages learned the 253-character ceiling in 2.0.0 (65i-k); study
* and list did not, and printed {stata "...":[Data files]} as raw markup once
* the root pushed a command past 253. Both now go through a private _dl_slink: a link
* that cannot render becomes its bare label. At a 100-character root every
* command fits and the links stay; at 165 a -datalib files- link (it carries
* root(), master_version(), kind() and section()) and an adaptation's study
* link from -datalib list- (vm(), va(), collection(), library()) pass 253.
*===============================================================================
local s_ok 1
* The needles open with a brace, built with char(123): a literal { inside a
* loop body is read as the start of a block, and the loop never closes.
local n67a = char(123) + `"stata "datalib files,"'
local n67b = char(123) + `"stata "datalib study, country(ZZV) year(2020) survey(XHS) vm(v01) va(v02) collection(IPUMS)"'
foreach R in 100 165 {
    local _n = `R' - strlen("`_vstem'_s`R'/")
    local llib "`_vstem'_s`R'"
    capture mkdir "`llib'"
    local _pp = `_n' * "p"
    local llib "`llib'/`_pp'"
    mk65 "`llib'"
    local s_raw_`R' 0
    foreach k in "vm(v01)" "vm(v01) va(v01) collection(HLT)" {
        cap56 datalib study, `vc' `k' library("`llib'")
        if (strpos("`k'", "va(")==0) {
            has54 `n67a'
            local s_lnk_`R' = r(hit)
        }
        translate "${v_file54}" "${v_file}", translator(smcl2log) replace
        raw60
        local s_raw_`R' = `s_raw_`R'' + r(raw)
        vhas [Other vintages]
        if (!`r(hit)') local s_ok 0
        vhas [Data files]
        if (!`r(hit)') local s_ok 0
    }
    cap56 datalib list, vintages library("`llib'")
    has54 `n67b'
    local l_lnk_`R' = r(hit)
    translate "${v_file54}" "${v_file}", translator(smcl2log) replace
    raw60
    local l_raw_`R' = r(raw)
    vhas `P'_v01_M_v02_A_IPUMS
    local l_id_`R' = r(hit)
    mk65 "`llib'" clean
    capture rmdir "`llib'/.datalib"
    capture rmdir "`llib'"
    capture rmdir "`_vstem'_s`R'"
}
chk, cond(`s_raw_100'==0 & `s_raw_165'==0 & `s_ok' & `s_lnk_100' & !`s_lnk_165') ///
    msg("VIEW-67a study: no raw markup on long roots; [Data files] linked at 100, plain at 165 (raw `s_raw_100' `s_raw_165', linked `s_lnk_100' `s_lnk_165', labels `s_ok')")
chk, cond(`l_raw_100'==0 & `l_raw_165'==0 & `l_id_100' & `l_id_165' & `l_lnk_100' & !`l_lnk_165') ///
    msg("VIEW-67b list: an adaptation's identifier is linked at 100 and plain at 165, never markup (raw `l_raw_100' `l_raw_165', shown `l_id_100' `l_id_165', linked `l_lnk_100' `l_lnk_165')")
capture erase "${v_file54}"

mk65 "`vlib'" clean
global datalib "`_dl_saved'"

*===============================================================================
* VIEW-66 -- a file with a provenance sidecar links to it, and counts hold
*-------------------------------------------------------------------------------
* Since 1.14.2 every listing drops <file>.provenance.json so that a count is a
* count of files (VIEW-61), and that left the owner no way to reach a sidecar.
* Since 1.16.3 the shared listing (_dl_fileaction's _dl_filelist) puts a
* [provenance] link after each listed file that has one, from the sidecars
* the caller already read off the folder: no per-file probe of the share. The
* names, the counts and every r() stay as they were.
*
* A throwaway library, ZZP_2020_XHS_v01_M:
*   Doc         Final Report 2020.pdf (+ sidecar, exact case), ReadMe.txt
*               (+ README.TXT.PROVENANCE.JSON, upper case), Notes.md (none),
*               Gone.pdf.provenance.json (an ORPHAN: no Gone.pdf)
*   Programs    Clean Data Final Version.do (+ sidecar), b.do (+ sidecar)
*   Data/Stata  ..._household.dta (+ sidecar), ..._Person.dta (none)
*   Data/Other  one .txt whose path makes its own link a 245-character
*               command and its sidecar's 261: past the 253 at which a {stata}
*               link renders (VIEW-65), so [provenance] goes and the name stays
* Rows are read from a rendered capture, the link targets from an SMCL one.
* On the code before 1.16.3, 66a, 66b2, 66c, 66c2, 66d, 66f, 66g, 66h and 66i
* fail (66f at rc 198: no sidecars() option); the rest pass there too.
*===============================================================================
display as text _dup(80) "="
display as text "VIEW-66 -- a file with a provenance sidecar links to it, and counts hold"
display as text _dup(80) "="

* Is the rendered row of this file there, and does it carry [provenance]?
capture program drop row66
program define row66, rclass
    local needle `"  `0'"'
    local found 0
    local prov 0
    tempname fh
    file open `fh' using "${v_file}", read text
    file read `fh' l
    while r(eof)==0 {
        if strpos(`"`macval(l)'"', `"`needle'"') {
            local found 1
            if strpos(`"`macval(l)'"', "[provenance]") local prov 1
        }
        file read `fh' l
    }
    file close `fh'
    return local found = `found'
    return local prov = `prov'
end

* The command of the [provenance] link on this file's SMCL row. Cut out in
* Mata: the row's compound quotes are balanced only as a whole, and any
* prefix of it handled as a Stata macro would end the string early.
capture mata: mata drop _pc66()
mata:
string scalar _pc66(string scalar fn, string scalar name)
{
    string colvector L
    string scalar l, open, close, head, cmd
    real scalar i, e, b, p
    L = cat(fn)
    open = "{stata " + char(96) + char(34)
    close = char(34) + char(39) + ":[provenance]}"
    cmd = ""
    for (i = 1; i <= rows(L); i++) {
        l = L[i]
        e = strpos(l, close)
        if (e > 0 & strpos(l, ":" + name + "}") > 0) {
            head = substr(l, 1, e - 1)
            b = 0
            p = strpos(head, open)
            while (p > 0) {
                b = b + p
                p = strpos(substr(head, b + 1, .), open)
            }
            cmd = substr(head, b + strlen(open), .)
        }
    }
    return(cmd)
}
end
capture program drop pc66
program define pc66, rclass
    local name `"`0'"'
    mata: st_local("cmd", _pc66(st_global("v_file54"), st_local("name")))
    return local cmd `"`cmd'"'
end

tempfile _pstem
local plib "`_pstem'_prov"
local pv "ZZP/ZZP_2020_XHS/ZZP_2020_XHS_v01_M"
foreach d in "" "/ZZP" "/ZZP/ZZP_2020_XHS" "/`pv'" "/`pv'/Data" "/`pv'/Data/Stata" ///
             "/`pv'/Data/Other" "/`pv'/Doc" "/`pv'/Programs" {
    capture mkdir "`plib'`d'"
}
preserve
sysuse auto, clear
keep in 1/3
quietly save "`plib'/`pv'/Data/Stata/ZZP_2020_XHS_v01_M_household.dta", replace
quietly save "`plib'/`pv'/Data/Stata/ZZP_2020_XHS_v01_M_Person.dta", replace
restore
local f66 `""Doc/Final Report 2020.pdf" "Doc/Final Report 2020.pdf.provenance.json""'
local f66 `"`f66' "Doc/ReadMe.txt" "Doc/README.TXT.PROVENANCE.JSON" "Doc/Notes.md""'
local f66 `"`f66' "Doc/Gone.pdf.provenance.json""'
local f66 `"`f66' "Programs/Clean Data Final Version.do" "Programs/Clean Data Final Version.do.provenance.json""'
local f66 `"`f66' "Programs/b.do" "Programs/b.do.provenance.json""'
local f66 `"`f66' "Data/Stata/ZZP_2020_XHS_v01_M_household.dta.provenance.json""'
foreach f of local f66 {
    tempname _ph
    file open `_ph' using "`plib'/`pv'/`f'", write text replace
    file write `_ph' "{}" _n
    file close `_ph'
}
local pc "country(ZZP) year(2020) survey(XHS) root("`plib'") master_version(v01) kind(master)"

* -- 66a/b: datalib files: [provenance] exactly where a sidecar is ------------
vcap datalib files, `pc' section(doc)
local a_rc ${v_rc}
row66 Final Report 2020.pdf
local a_fr "`r(found)'`r(prov)'"
row66 ReadMe.txt
local a_rm "`r(found)'`r(prov)'"
row66 Notes.md
local a_nt "`r(found)'`r(prov)'"
cnt64 [provenance]
local a_np = r(n)
vhas 3 files in doc
local a_cn = r(hit)
vhas Gone.pdf
local a_gone = r(hit)
vhas provenance.json
local a_pj = r(hit)
vhas PROVENANCE.JSON
local a_PJ = r(hit)
chk, cond(`a_rc'==0 & "`a_fr'"=="11" & "`a_rm'"=="11" & "`a_nt'"=="10" & `a_np'==2) ///
    msg("VIEW-66a [provenance] follows exactly the files with a sidecar, either case (report `a_fr', readme `a_rm', notes `a_nt', `a_np' links)")
chk, cond(`a_cn' & !`a_gone' & !`a_pj' & !`a_PJ') ///
    msg("VIEW-66b the count is 3, the orphan sidecar is not listed, no sidecar is a row (count `a_cn', orphan `a_gone')")
raw60
chk, cond(r(raw)==0) msg("VIEW-66b1 the listing prints no raw markup (`=r(raw)' line(s))")

* pattern() narrows the names, not the sidecars: x.pdf.provenance.json does
* not match *.pdf, and the link must survive the filter.
vcap datalib files, `pc' section(doc) pattern(*.pdf)
row66 Final Report 2020.pdf
local b_fr "`r(found)'`r(prov)'"
vhas 1 file in doc
chk, cond(${v_rc}==0 & "`b_fr'"=="11" & `r(hit)') ///
    msg("VIEW-66b2 under pattern(*.pdf) the one PDF keeps its [provenance] link (`b_fr')")

* -- 66c/d: the link opens the sidecar, as stored, in the Viewer ---------------
cap56 datalib files, `pc' section(doc)
pc66 ReadMe.txt
local c_cmd `"`r(cmd)'"'
local c_verb = substr(`"`c_cmd'"', 1, 5)
local c_path = substr(`"`c_cmd'"', 8, strlen(`"`c_cmd'"') - 9)
capture confirm file `"`c_path'"'
local c_ex = _rc
_dl_fileaction `"`c_path'"'
local c_kind "`r(kind)'"
capture `c_cmd'
local c_rc = _rc
local c_tail = substr(`"`c_path'"', -26, .)
chk, cond("`c_verb'"=="view " & `c_ex'==0 & "`c_kind'"=="view" & `c_rc'==0) ///
    msg(`"VIEW-66c ReadMe.txt's [provenance] runs a Viewer command on a file that exists (verb `c_verb', exists rc `c_ex', kind `c_kind', rc `c_rc')"')
chk, cond(`"`c_tail'"'=="README.TXT.PROVENANCE.JSON") ///
    msg(`"VIEW-66c2 the link names the sidecar as stored, not the name lowercased or rebuilt (`c_tail')"')
pc66 Final Report 2020.pdf
local d_cmd `"`r(cmd)'"'
local d_path = substr(`"`d_cmd'"', 8, strlen(`"`d_cmd'"') - 9)
capture confirm file `"`d_path'"'
local d_ex = _rc
local d_tail = substr(`"`d_path'"', -37, .)
act64 "Final Report 2020.pdf" shell
local d_pdf = r(hit)
chk, cond(`d_ex'==0 & `"`d_tail'"'=="Final Report 2020.pdf.provenance.json" & `d_pdf') ///
    msg(`"VIEW-66d a spaced name's sidecar link is whole, and the file's own link still goes to the OS (`d_tail', pdf `d_pdf')"')
pc66 Notes.md
chk, cond(`"`r(cmd)'"'=="") msg("VIEW-66d2 no [provenance] link is built for a file without a sidecar")

* -- 66e/f: r() and the counts are unchanged ------------------------------------
quietly datalib files, `pc' section(doc)
local e_n "`r(n)'"
local e_f `"`r(files)'"'
quietly datalib files, `pc' section(doc) nolist
local e_n2 "`r(n)'"
local e_f2 `"`r(files)'"'
local e_w : word count `e_f'
chk, cond("`e_n'"=="3" & `e_w'==3 & "`e_n'"=="`e_n2'" & `"`e_f'"'==`"`e_f2'"' ///
    & strpos(lower(`"`e_f'"'), "provenance")==0) ///
    msg(`"VIEW-66e r(n) and r(files) are the listing-free ones (n `e_n', files `e_f')"')
quietly datalib study, country(ZZP) year(2020) survey(XHS) vm(v01) library("`plib'")
chk, cond("`r(n_doc)'"=="3" & "`r(n_programs)'"=="2" & "`r(n_data)'"=="2") ///
    msg("VIEW-66e2 study counts 3 Doc, 2 Programs, 2 Data/Stata: no sidecar, orphan included, is counted (`r(n_doc)' `r(n_programs)' `r(n_data)')")
quietly datalib files, `pc' section(doc)
local f_dir "`r(dir)'"
local f_names `"`r(files)'"'
quietly _dl_fileaction `"`f_dir'"', section(doc) names(`f_names')
local f_r0 "`r(n)' `r(shown)' `r(linked)'"
local f_r1 "rc"
capture quietly _dl_fileaction `"`f_dir'"', section(doc) names(`f_names') ///
    sidecars("Final Report 2020.pdf.provenance.json" "README.TXT.PROVENANCE.JSON" "Gone.pdf.provenance.json")
if (_rc==0) local f_r1 "`r(n)' `r(shown)' `r(linked)'"
chk, cond("`f_r0'"=="3 3 3" & "`f_r1'"=="`f_r0'") ///
    msg("VIEW-66f sidecars() leaves the listing's r(n) r(shown) r(linked) as they were (`f_r0' / `f_r1')")

* -- 66g/h: the DOC, PROGRAMS and DATA clicks, and datalib, ... doc -------------
global datalib "`plib'"
global dtlb_navfoldr ""
global dtlb_navroot ""
quietly _foldernav, subfoldr(ZZP_2020_XHS_v01_M)
vcap _foldernav, subfoldr(DOC)
cnt64 [provenance]
local g_doc = r(n)
quietly _foldernav, subfoldr(ZZP_2020_XHS_v01_M)
vcap _foldernav, subfoldr(PROGRAMS)
row66 Clean Data Final Version.do
local g_cd "`r(found)'`r(prov)'"
row66 b.do
local g_b "`r(found)'`r(prov)'"
quietly _foldernav, subfoldr(ZZP_2020_XHS_v01_M)
vcap _foldernav, subfoldr(DATA)
row66 ZZP_2020_XHS_v01_M_household.dta
local g_hh "`r(found)'`r(prov)'"
row66 ZZP_2020_XHS_v01_M_Person.dta
local g_ps "`r(found)'`r(prov)'"
chk, cond(`g_doc'==2 & "`g_cd'"=="11" & "`g_b'"=="11" & "`g_hh'"=="11" & "`g_ps'"=="10") ///
    msg("VIEW-66g the DOC, PROGRAMS and DATA clicks link each sidecar and only those (doc `g_doc'; programs `g_cd' `g_b'; data `g_hh' `g_ps')")
vcap datalib, country(ZZP) year(2020) survey(XHS) vm(v01) library("`plib'") doc
cnt64 [provenance]
local h_np = r(n)
vhas 3 files in Doc
local h_cn = r(hit)
quietly datalib, country(ZZP) year(2020) survey(XHS) vm(v01) library("`plib'") doc
chk, cond(`h_np'==2 & `h_cn' & "`r(n)'"=="3" & "`r(section)'"=="Doc") ///
    msg("VIEW-66h datalib, ... doc links 2 sidecars and still returns r(n) 3 (`h_np' links, count `h_cn', r(n) `r(n)')")

* -- 66i: c(linesize): a row that would not fit drops [provenance] -------------
* At 40 (Stata's minimum) "Clean Data Final Version.do  [provenance]" is 43
* columns and loses the link; "b.do  [provenance]" keeps it.
set linesize 40
vcap datalib files, `pc' section(programs)
set linesize 240
row66 Clean Data Final Version.do
local i_cd "`r(found)'`r(prov)'"
row66 b.do
local i_b "`r(found)'`r(prov)'"
chk, cond("`i_cd'"=="10" & "`i_b'"=="11") ///
    msg("VIEW-66i at linesize 40 the long row drops [provenance], the short one keeps it (`i_cd' `i_b')")

* -- 66j/k: a path whose sidecar link would pass 253 characters ----------------
quietly datalib files, `pc' section(data-other)
local odir "`r(dir)'"
* The file's own path 236 characters: its link a 245-character command, the
* sidecar's 261. The sidecar path is 252, inside Windows' 260.
local k = 236 - strlen(`"`odir'"') - 1
if (`k' >= 12) {
    local _x = (`k' - 9) * "x"
    local lname "Long_`_x'.txt"
    foreach f in "`lname'" "`lname'.provenance.json" {
        tempname _lh
        file open `_lh' using "`odir'/`f'", write text replace
        file write `_lh' "{}" _n
        file close `_lh'
    }
    _dl_fileaction `"`odir'/`lname'"'
    local j_fa = strlen(`"`r(action)'"')
    _dl_fileaction `"`odir'/`lname'.provenance.json"'
    local j_pa = strlen(`"`r(action)'"')
    capture confirm file `"`odir'/`lname'.provenance.json"'
    local j_ex = _rc
    chk, cond(`j_fa' <= 253 & `j_pa' > 253 & `j_ex'==0) ///
        msg("VIEW-66j the long case is real: file link `j_fa', sidecar link `j_pa' characters, sidecar on disk (rc `j_ex')")
    vcap datalib files, `pc' section(data-other)
    row66 `lname'
    local k_row "`r(found)'`r(prov)'"
    raw60
    local k_raw = r(raw)
    cap56 datalib files, `pc' section(data-other)
    act64 "`lname'" view
    local k_lk = r(hit)
    chk, cond("`k_row'"=="10" & `k_raw'==0 & `k_lk') ///
        msg("VIEW-66k past 253 the [provenance] link goes and the file link stays, no raw markup (row `k_row', raw `k_raw', file link `k_lk')")
    capture erase "`odir'/`lname'"
    capture erase "`odir'/`lname'.provenance.json"
}
else display as text "VIEW-66j/k skipped: the temp path leaves no room for the long name"
capture erase "${v_file54}"

foreach f of local f66 {
    capture erase "`plib'/`pv'/`f'"
}
capture erase "`plib'/`pv'/Data/Stata/ZZP_2020_XHS_v01_M_household.dta"
capture erase "`plib'/`pv'/Data/Stata/ZZP_2020_XHS_v01_M_Person.dta"
foreach d in "/`pv'/Data/Stata" "/`pv'/Data/Other" "/`pv'/Data" "/`pv'/Doc" ///
             "/`pv'/Programs" "/`pv'" "/ZZP/ZZP_2020_XHS" "/ZZP" "" {
    capture rmdir "`plib'`d'"
}
global datalib "`_dl_saved'"
global dtlb_navfoldr "`_nf_saved'"
global dtlb_navroot "`_nr_saved'"

*===============================================================================
* VIEW-68 -- an empty answer is not kept, a frame says which library it holds,
*            and a partial specification reads the saved catalogue (#231)
*===============================================================================
* REGRESSIONS, each reproduced on dev 54e156c before it was fixed:
*   a  the survey view stopped with r(111), "_tagp not found", whenever the
*      filters matched nothing; the other three views said "Nothing matches"
*   b  once a call found no vintages, every later call in the session reused
*      the empty frame: "No vintages found under L:/datalib" in one session,
*      1,080 vintages loaded by a fresh one (15 Dec 2026)
*   c  a frame another command had filled with ANOTHER library was taken for
*      this one, because only the global $dtlb_list_root named the library:
*      datalib list showed the other library's 1 vintage for this one's 8
*   d  -datalib, country(XAA)- walked the library on every call, and each walk
*      rewrote the shared catalogue and added a row to its scan log
* On a scratch copy of the fixture, so the committed one is never written.
*===============================================================================
local v68 "`QATMP'/dlv68"
capture python: import shutil; shutil.rmtree(r"`v68'", ignore_errors=True)
capture mkdir "`v68'"
local v68a "`v68'/datalib"
local v68b "`v68'/other"
python: import shutil; shutil.copytree(r"`repo'/qa/fixtures/library", r"`v68a'")
foreach d in "" "/XZZ" "/XZZ/XZZ_2015_XHS" "/XZZ/XZZ_2015_XHS/XZZ_2015_XHS_v01_M" {
    capture mkdir "`v68b'`d'"
}
local _dl68 `"${datalib}"'

* a -- every view, filters that match nothing
foreach v in country survey products vintages {
    vcap datalib list, `v' countrycode(QQQ) library("`v68a'")
    local rc68 = ${v_rc}
    vhas Nothing matches
    chk, cond(`rc68'==0 & `r(hit)'==1) msg("VIEW-68a the `v' view with no match says Nothing matches (rc `rc68')")
}

* b -- the session's frame went empty; the saved catalogue is sound
capture frame drop dtlb_catalog
global dtlb_list_root ""
quietly datalib list, library("`v68a'")
local n68 = r(n)
chk, cond(`n68'>0) msg("VIEW-68b0 the first read lists the library (`n68' rows)")
frame dtlb_catalog: drop _all
capture noisily datalib list, library("`v68a'")
local rc68 = _rc
local m68 = r(n)
chk, cond(`rc68'==0 & `m68'==`n68') msg("VIEW-68b an emptied frame is read again, not shown as no vintages (`m68' of `n68')")

* b' -- an empty result is not kept for the next call
capture mkdir "`v68'/empty"
capture noisily datalib list, library("`v68'/empty")
chk, cond(`"${dtlb_list_root}"'=="") msg("VIEW-68b' a result with no vintages leaves no session key (`=_rc')")

* c -- another command filled the frame with another library
quietly datalib list, library("`v68a'")
quietly _dtlb_catalog, scan path("`v68b'")
frame dtlb_catalog: quietly count
local o68 = r(N)
capture noisily datalib list, library("`v68a'")
local m68 = r(n)
chk, cond(`o68'==1 & `m68'==`n68') msg("VIEW-68c a frame holding another library is not taken for this one (`m68', want `n68')")

* d -- the partial specification reads the saved catalogue
global datalib "`v68a'"
capture frame drop _v68s
frame create _v68s
frame _v68s: quietly import delimited using "`v68a'/.datalib/scans.csv", clear varnames(1) stringcols(_all)
frame _v68s: local s68 = _N
vcap datalib, country(XAA)
local rc68 = ${v_rc}
vhas Inventory:
local inv68 = r(hit)
vcap datalib, country(XAA)
frame _v68s: quietly import delimited using "`v68a'/.datalib/scans.csv", clear varnames(1) stringcols(_all)
frame _v68s: local t68 = _N
frame drop _v68s
chk, cond(`rc68'==0 & `t68'==`s68' & `inv68'==1) ///
    msg("VIEW-68d datalib, country(XAA) reads the saved catalogue, says its age, writes no scan (log `s68' -> `t68')")
global datalib `"`_dl68'"'

capture frame drop dtlb_catalog
global dtlb_list_root ""
capture python: import shutil; shutil.rmtree(r"`v68'", ignore_errors=True)

*===============================================================================
* VIEW-69 -- "just scanned" only on the call that scanned (#237)
*===============================================================================
* REGRESSION, reproduced on dev 261d27f before it was fixed: once a call had
* scanned, every later listing in the session printed "Inventory: just
* scanned", because the label was read from the session's $dtlb_list_src. It
* never aged, and the rescan link was never shown. -datalib browse- sets the
* same global when it scans.
*   a  the call that scans says "just scanned"
*   b  the next call reuses the frame, and gives its age with the rescan link
*   c  a catalogue three days old says so
*   d  -rescan- says "just scanned" again, and the clock goes back to today
*   e  after -datalib browse- has scanned, -datalib list- gives the age
* The scan log's row count shows which calls read the library.
* On a scratch copy of the fixture, so the committed one is never written.
*===============================================================================
capture program drop _v69n
program define _v69n, rclass
    args f
    local n 0
    capture confirm file `"`f'"'
    if (_rc==0) {
        capture frame drop _v69s
        frame create _v69s
        frame _v69s: quietly import delimited using `"`f'"', clear varnames(1) stringcols(_all)
        frame _v69s: local n = _N
        frame drop _v69s
    }
    return scalar n = `n'
end

local v69 "`QATMP'/dlv69"
capture python: import shutil; shutil.rmtree(r"`v69'", ignore_errors=True)
python: import shutil; shutil.copytree(r"`repo'/qa/fixtures/library", r"`v69'")
local s69 "`v69'/.datalib/scans.csv"
local _dl69 `"${datalib}"'
capture frame drop dtlb_catalog
global dtlb_list_root ""

* a -- the call that scans
_v69n "`s69'"
local k0 = r(n)
vcap datalib list, library("`v69'") rescan
local rc69 = ${v_rc}
vhas Inventory: just scanned
local js69 = r(hit)
_v69n "`s69'"
local k1 = r(n)
chk, cond(`rc69'==0 & `js69'==1 & `k1'>`k0') ///
    msg("VIEW-69a the call that scans says just scanned (rc `rc69', scan log `k0' -> `k1')")

* b -- the next call reuses the frame
vcap datalib list, library("`v69'")
local rc69 = ${v_rc}
vhas just scanned
local js69 = r(hit)
vhas Inventory: scanned today
local td69 = r(hit)
vhas to rebuild the catalogue
local rb69 = r(hit)
_v69n "`s69'"
local k2 = r(n)
chk, cond(`rc69'==0 & `js69'==0 & `td69'==1 & `rb69'==1 & `k2'==`k1') ///
    msg("VIEW-69b a reused frame gives its age and the rescan link (just scanned `js69', today `td69', link `rb69', scan log `k1' -> `k2')")

* c -- a session left open: the catalogue is three days old
local _old = string(date("`c(current_date)'", "DMY") - 3, "%tdCCYY-NN-DD")
global dtlb_list_stamp "`_old'T09:00:00"
vcap datalib list, library("`v69'")
vhas just scanned
local js69 = r(hit)
vhas Inventory: 3 days old
local d369 = r(hit)
chk, cond(`js69'==0 & `d369'==1) ///
    msg("VIEW-69c a catalogue three days old says so (just scanned `js69', 3 days `d369')")

* d -- rescan
vcap datalib list, library("`v69'") rescan
vhas Inventory: just scanned
local js69 = r(hit)
local sd69 = date(substr("${dtlb_list_stamp}", 1, 10), "YMD")
local td = date("`c(current_date)'", "DMY")
chk, cond(`js69'==1 & `sd69'==`td') ///
    msg("VIEW-69d rescan says just scanned again, and the clock is today's (`sd69' vs `td')")

* e -- browse scanned, list reuses
capture noisily quietly datalib browse, library("`v69'")
local rc69 = _rc
_v69n "`s69'"
local k3 = r(n)
vcap datalib list, library("`v69'")
vhas just scanned
local js69 = r(hit)
vhas Inventory: scanned today
local td69 = r(hit)
_v69n "`s69'"
local k4 = r(n)
chk, cond(`rc69'==0 & `js69'==0 & `td69'==1 & `k4'==`k3') ///
    msg("VIEW-69e after datalib browse scanned, datalib list gives the age (rc `rc69', just scanned `js69', today `td69', scan log `k3' -> `k4')")

global datalib `"`_dl69'"'
capture frame drop dtlb_catalog
global dtlb_list_root ""
global dtlb_list_stamp ""
global dtlb_list_src ""
capture program drop _v69n
capture python: import shutil; shutil.rmtree(r"`v69'", ignore_errors=True)

*===============================================================================
* VIEW-70 -- every Load link datalib study offers opens its data (#241)
*===============================================================================
* REGRESSION, reproduced on dev cd7de9e before it was fixed: study made a module
* of every .dta in Data/Stata, but -datalib, module(m)- opens <idno>_<m>.dta
* only, so these Load links stopped with r(601):
*   a  a master filed as received, holding only producer_file.dta
*   b  a vintage deposited as one <idno>.dta (#201), shown as a module named
*      after its own idno
*   c  producer_file.dta beside <idno>_hh.dta: [hh] worked, [producer_file] not
* Each case runs every Load link the screen offers, read from the SMCL capture
* rather than rebuilt here, and checks r(modules) and r(other_files).
* On scratch libraries made by -datalib create-, so no fixture is written.
*===============================================================================
capture mata: mata drop _v70links()
mata:
// The command of every {stata "datalib, ... clear":label} link in a capture:
// the Load links, which all end in clear. Explore links do not.
string colvector _v70links(string scalar fn)
{
    real scalar fh, p, q
    string scalar s, c
    string matrix line
    string colvector out
    out = J(0, 1, "")
    fh = fopen(fn, "r")
    while ((line = fget(fh)) != J(0, 0, "")) {
        s = line
        while ((p = strpos(s, `"{stata ""')) > 0) {
            s = substr(s, p + 8, .)
            q = strpos(s, `"":"')
            if (q == 0) break
            c = substr(s, 1, q - 1)
            if (substr(c, 1, 9) == "datalib, " & substr(c, -6, .) == " clear") out = out \ c
            s = substr(s, q + 2, .)
        }
    }
    fclose(fh)
    return(out)
}
end

local v70 "`QATMP'/dlv70"
capture python: import shutil; shutil.rmtree(r"`v70'", ignore_errors=True)
capture mkdir "`v70'"
local _dl70 `"${datalib}"'
local id70 "XAA_2015_XHS_v01_M"
foreach case in a b c {
    local root "`v70'/lib`case'"
    capture mkdir "`root'"
    quietly datalib create, country(XAA) year(2015) survey(XHS) vm(1) root("`root'") create
    local dd "`root'/XAA/XAA_2015_XHS/`id70'/Data/Stata"
    quietly sysuse auto, clear
    if ("`case'"=="a") quietly save "`dd'/producer_file.dta", replace
    if ("`case'"=="b") quietly save "`dd'/`id70'.dta", replace
    if ("`case'"=="c") {
        quietly save "`dd'/`id70'_hh.dta", replace
        quietly save "`dd'/producer_file.dta", replace
    }
    capture log close v70
    quietly log using "${v_file54}", replace smcl name(v70)
    capture noisily datalib study, country(XAA) year(2015) survey(XHS) vm(v01) library("`root'")
    local rcs = _rc
    local mods70 `"`r(modules)'"'
    local oth70 = lower(`"`r(other_files)'"')
    quietly log close v70
    mata: _L70 = _v70links(st_global("v_file54"))
    mata: st_local("nl", strofreal(rows(_L70)))
    local bad 0
    local fn 0
    forvalues i = 1/`nl' {
        mata: st_local("c", _L70[`i'])
        if (strpos(`"`c'"', "filename(")) local ++fn
        clear
        capture noisily `c'
        if (_rc | _N==0) local ++bad
    }
    * r(other_files) quotes each name; compared lowered, as -: dir- lowers
    * names on Windows and keeps them elsewhere.
    local want70 `""producer_file.dta""'
    if ("`case'"=="b") local want70 = lower(`""`id70'.dta""')
    local okoth = (`"`oth70'"'==`"`want70'"')
    if ("`case'"=="a") chk, cond(`rcs'==0 & "`mods70'"=="" & `okoth' & `nl'==1 & `fn'==1 & `bad'==0) ///
        msg("VIEW-70a a producer file is no module, and its one Load link opens it by name (modules [`mods70'], other ok `okoth', links `nl', failed `bad')")
    if ("`case'"=="b") chk, cond(`rcs'==0 & "`mods70'"=="" & `okoth' & `nl'==1 & `fn'==0 & `bad'==0) ///
        msg("VIEW-70b a lone <idno>.dta is no module, and its Load link is the call with no module() (modules [`mods70'], other ok `okoth', links `nl', filename `fn', failed `bad')")
    if ("`case'"=="c") chk, cond(`rcs'==0 & "`mods70'"=="hh" & `okoth' & `nl'==2 & `fn'==1 & `bad'==0) ///
        msg("VIEW-70c beside a module, a producer file is listed by name, and both Load links open their data (modules [`mods70'], other ok `okoth', links `nl', failed `bad')")
}
capture mata: mata drop _v70links()
capture mata: mata drop _L70
capture erase "${v_file54}"
global datalib `"`_dl70'"'
capture frame drop dtlb_catalog
global dtlb_list_root ""
clear
capture python: import shutil; shutil.rmtree(r"`v70'", ignore_errors=True)

*===============================================================================
* VIEW-71 -- Doc and Programs are listed with their sub-folders (#242)
*===============================================================================
* REGRESSION, reproduced on dev de1ce21 before it was fixed: -datalib create-
* makes Doc/Questionnaires, Doc/Reports and Doc/Technical, as the folder
* convention files documents, but every listing of Doc and Programs read the
* top level only. With files in Doc/Reports and Programs/clean, study said
* Doc 0 and Programs 0, -datalib, doc- and -datalib files, section(doc)-
* listed nothing, and -datalib vintages- offered no [programs] link.
* A throwaway library, XAA_2015_XHS_v01_M:
*   Doc        top.txt; Reports/report.txt (+ sidecar); Technical/codes.csv;
*              .hidden/secret.txt (a dot-folder: machinery, not walked)
*   Programs   clean/make.do only, so the top level is empty
*   Data/Stata <idno>_hh.dta; old/<idno>_x.dta (Data stays flat)
* Then a link to a folder in Doc (71j), and a 22-level tree for the walk's
* depth limit (71i).
* On dev de1ce21, 71a, 71b, 71c, 71e, 71f, 71g, 71h, 71i and 71j fail (71i at
* rc 199: there is no _dl_lstree); 71b2 and 71d pass there too.
*===============================================================================
local v71 "`QATMP'/dlv71"
capture python: import shutil; shutil.rmtree(r"`v71'", ignore_errors=True)
capture mkdir "`v71'"
local _dl71 `"${datalib}"'
local id71 "XAA_2015_XHS_v01_M"
local r71 "`v71'/lib"
capture mkdir "`r71'"
quietly datalib create, country(XAA) year(2015) survey(XHS) vm(1) root("`r71'") create
local vd71 "`r71'/XAA/XAA_2015_XHS/`id71'"
capture mkdir "`vd71'/Doc/.hidden"
capture mkdir "`vd71'/Programs/clean"
capture mkdir "`vd71'/Data/Stata/old"
foreach f in "Doc/top.txt" "Doc/Reports/report.txt" "Doc/Reports/report.txt.provenance.json" ///
    "Doc/Technical/codes.csv" "Doc/.hidden/secret.txt" "Programs/clean/make.do" {
    tempname fh71
    file open `fh71' using "`vd71'/`f'", write text replace
    file write `fh71' "x" _char(10)
    file close `fh71'
}
sysuse auto, clear
quietly save "`vd71'/Data/Stata/`id71'_hh.dta", replace
quietly save "`vd71'/Data/Stata/old/`id71'_x.dta", replace
clear
local fc71 `"country(XAA) year(2015) survey(XHS) root("`r71'") master_version(v01) kind(master)"'

capture quietly datalib files, `fc71' section(doc)
local rc71 = _rc
local f71 `"`r(files)'"'
local n71 "`r(n)'"
chk, cond(`rc71'==0 & `"`f71'"'==`""top.txt" "Reports/report.txt" "Technical/codes.csv""' & "`n71'"=="3") ///
    msg(`"VIEW-71a datalib files, section(doc) lists the sub-folders, top level first, sidecar and dot-folder left out (rc `rc71', n `n71': `f71')"')

capture quietly datalib files, `fc71' section(doc) pattern(*.CSV)
local f71 `"`r(files)'"'
chk, cond(_rc==0 & `"`f71'"'==`""Technical/codes.csv""') ///
    msg(`"VIEW-71b pattern() finds a file one folder down, without regard to case (`f71')"')
capture quietly datalib files, `fc71' section(doc) pattern(Reports*)
chk, cond(_rc==0 & "`r(n)'"=="0") ///
    msg("VIEW-71b2 pattern() is matched on the file's name, not its folder's (n `r(n)')")

capture quietly datalib files, `fc71' section(programs)
local f71 `"`r(files)'"'
chk, cond(_rc==0 & `"`f71'"'==`""clean/make.do""') ///
    msg(`"VIEW-71c datalib files, section(programs) lists Programs/clean (`f71')"')

capture quietly datalib files, `fc71' section(data)
local f71 `"`r(files)'"'
chk, cond(_rc==0 & lower(`"`f71'"')==lower(`""`id71'_hh.dta""')) ///
    msg(`"VIEW-71d Data/Stata stays flat: old/ is not listed (`f71')"')

capture quietly datalib study, country(XAA) year(2015) survey(XHS) vm(v01) library("`r71'")
chk, cond(_rc==0 & "`r(n_doc)'"=="3" & "`r(n_programs)'"=="1") ///
    msg("VIEW-71e study counts Doc and Programs with their sub-folders (n_doc `r(n_doc)', n_programs `r(n_programs)')")

vcap datalib, country(XAA) year(2015) survey(XHS) vm(v01) library("`r71'") doc
local rc71 ${v_rc}
vhas Reports/report.txt
local h1 = r(hit)
vhas Technical/codes.csv
local h2 = r(hit)
vhas [provenance]
local h3 = r(hit)
vhas secret.txt
local h4 = r(hit)
chk, cond(`rc71'==0 & `h1' & `h2' & `h3' & !`h4') ///
    msg("VIEW-71f datalib, doc lists the files of Doc's sub-folders, the report with its [provenance] link (rc `rc71', `h1' `h2' `h3', dot-folder `h4')")

global datalib "`r71'"
global dtlb_navfoldr ""
global dtlb_navroot ""
capture quietly _foldernav, subfoldr(`id71')
vcap _foldernav, subfoldr(PROGRAMS)
local rc71 ${v_rc}
vhas clean/make.do
local h1 = r(hit)
chk, cond(`rc71'==0 & `h1'==1) ///
    msg("VIEW-71g the PROGRAMS click lists Programs/clean (rc `rc71', listed `h1')")
global datalib `"`_dl71'"'

vcap datalib vintages, country(XAA) year(2015) survey(XHS) root("`r71'")
local rc71 ${v_rc}
vhas [programs]
local h1 = r(hit)
vhas [doc]
local h2 = r(hit)
chk, cond(`rc71'==0 & `h1' & `h2') ///
    msg("VIEW-71h datalib vintages offers [programs] for a Programs whose files are all in a sub-folder (rc `rc71', [programs] `h1', [doc] `h2')")

* A LINK TO A FOLDER is walked like the folder: -: dir ... dirs- lists one as a
* folder and cannot tell the two apart, and R and Python follow links too.
* Made with Stata's Python: a junction on Windows (no privilege needed), a
* symbolic link elsewhere. Where neither can be made the check is skipped,
* and says so.
local sh71 "`v71'/shared"
capture mkdir "`sh71'"
capture mkdir "`sh71'/sub"
tempname fh71
file open `fh71' using "`sh71'/sub/a.txt", write text replace
file write `fh71' "x" _char(10)
file close `fh71'
capture python: import os; (os.symlink(r"`sh71'", r"`vd71'/Doc/jn", target_is_directory=True) if os.name != "nt" else __import__("_winapi").CreateJunction(r"`sh71'", r"`vd71'/Doc/jn"))
mata: st_local("jn71", strofreal(direxists(st_local("vd71") + "/Doc/jn")))
if ("`jn71'"=="1") {
    capture quietly datalib files, `fc71' section(doc)
    local rc71 = _rc
    local f71 `"`r(files)'"'
    local n71 "`r(n)'"
    local p71 : list posof "jn/sub/a.txt" in f71
    chk, cond(`rc71'==0 & `p71'>0 & "`n71'"=="4") ///
        msg(`"VIEW-71j a link to a folder in Doc is walked like the folder (rc `rc71', n `n71': `f71')"')
}
else display as text "SKIP: VIEW-71j this machine cannot make a link to a folder"

local deep "`v71'/deep"
capture mkdir "`deep'"
local d71 "`deep'"
forvalues k = 0/22 {
    tempname fh71
    file open `fh71' using "`d71'/f`k'.txt", write text replace
    file write `fh71' "x" _char(10)
    file close `fh71'
    local d71 "`d71'/l`k'"
    capture mkdir "`d71'"
}
capture _dl_lstree "`deep'"
chk, cond(_rc==0 & "`r(n)'"=="21" & "`r(capped)'"=="1") ///
    msg("VIEW-71i the walk stops 20 levels down and says so (rc `=_rc', n `r(n)', capped `r(capped)')")

global datalib `"`_dl71'"'
global dtlb_navfoldr ""
global dtlb_navroot ""
capture frame drop dtlb_catalog
global dtlb_list_root ""
clear
capture python: import shutil; shutil.rmtree(r"`v71'", ignore_errors=True)

set linesize `_ls0'
* Undo qa/_qa_scratch.do if this suite made the folder, run on its own (#229).
local qa_failed = (${v_fail} > 0)
include "`repo'/qa/_qa_scratch_end.do"

display _newline as text _dup(80) "="
if (${v_fail} > 0) {
    display as error "${v_fail} CHECK(S) FAILED"
    display as text _dup(80) "="
    log close
    exit 9
}
display as result "VIEWS: ALL CHECKS PASSED (${v_n} checks)"
display as text _dup(80) "="

log close
