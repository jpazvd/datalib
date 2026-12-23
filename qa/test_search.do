*===============================================================================
* qa/test_search.do
* -------------------------------------------------------------------------------
* The implicit-verb dispatch table (subcommand_redesign_plan.md 3.12) and the
* consumed-options invariant, one case per row.
*
*   SRCH-1  bare datalib LISTS; nav navigates from the top
*   SRCH-2  a partial specification searches, and says so in r(verb)
*   SRCH-3  a full specification still loads
*   SRCH-4  nav asks for the browser on a scoped call
*   SRCH-5  the kind flags scope the view rather than selecting a load
*   SRCH-6  a search never touches the data in memory
*   SRCH-7  nothing found says so, and does not error
*   SRCH-8  the invariant: a load-only option on an incomplete spec errors
*   SRCH-9  the invariant fires OUTSIDE the search branch too
*   SRCH-10 axis selectors are not load-only and must not fire it
*   SRCH-11 nav obeys the invariant too
*
* SRCH-9 is the one to read twice. The invariant was first checked inside the
* search branch, where `datalib, vm(01)' never arrives -- it names no country,
* year or survey, so it fell to bare navigation and opened the browser with
* rc 0, silently dropping the option. An invariant checked on one path is not
* an invariant, and this case is what would catch that regression.
*
* Read-only by construction: every case uses the COMMITTED fixture library and
* nothing here creates a folder. qa/test_dispatch.do once left a demo library
* at the repo root and turned the CONFIG suite red three suites away.
*
* Run: stata-mp -b do qa/test_search.do  (or interactively)
* Exit code: non-zero on any test failure.
*===============================================================================

clear all
set more off
version 16

capture log close _all
capture mkdir "qa/logs"
log using "qa/logs/test_search.log", replace text

*-- environment ----------------------------------------------------------------
local repo "`c(pwd)'"

* This run's scratch folder; the per-user catalogue copies go there too, so a
* suite run on its own writes nothing into the operator's ~/.datalib (#229).
include "`repo'/qa/_qa_scratch.do"
adopath ++ "`repo'/stata/src/_"
adopath ++ "`repo'/stata/src/d"
adopath ++ "`repo'/stata/src/g"
adopath ++ "`repo'/stata/src/y"

global datalib "`repo'/qa/fixtures/library"
global datalib_checked "${datalib}"
capture local _probe : dir "${datalib}/XAA" dirs "*"
if _rc {
    display as error "fixture library missing at ${datalib}"
    exit 601
}

local nfail 0

capture program drop schk
program define schk
    syntax , cond(string asis) msg(string)
    if !(`cond') {
        display as error `"FAIL: `msg'"'
        display as error `"      condition: `cond'"'
        global dtlb_s_fail = ${dtlb_s_fail} + 1
    }
    else display as result `"PASS: `msg'"'
end
global dtlb_s_fail = 0

*===============================================================================
display _newline as text _dup(80) "="
display as text "SRCH-1..3 -- the three verbs a specification can resolve to"
display as text _dup(80) "="
*===============================================================================
* No specification at all is not a partial one: there is nothing to SEARCH for.
* Until 2026-08-20 the answer was the folder navigator -- a column of ISO codes
* and a click needed for every question after the first. It is now
* `datalib list, survey', which answers the same question with names, counts
* and years. The navigator is still there and now has a word: -nav-.
capture datalib
schk, cond(_rc==0 & "`r(verb)'"=="list") ///
    msg("SRCH-1 bare datalib lists (rc `=_rc', verb `r(verb)')")

capture datalib, nav
schk, cond(_rc==0 & "`r(verb)'"=="navigate") ///
    msg("SRCH-1b nav still navigates from the top (rc `=_rc', verb `r(verb)')")

capture datalib, country(XAA)
local n_search = r(n)
schk, cond(_rc==0 & "`r(verb)'"=="search") ///
    msg("SRCH-2 a partial specification searches (verb `r(verb)', `n_search' rows)")

sysuse auto, clear
capture datalib, country(XAA) year(2015) survey(XHS) clear
schk, cond(_rc==0 & _N>0) ///
    msg("SRCH-3 a full specification loads (rc `=_rc', `=_N' obs)")

*===============================================================================
display _newline as text _dup(80) "="
display as text "SRCH-4..5 -- nav, and the kind flags as view scopes"
display as text _dup(80) "="
*===============================================================================
* -datalib, country(XAA)- searches by default; nav asks for what it used to do.
capture datalib, country(XAA) nav
schk, cond(_rc==0 & "`r(verb)'"=="navigate") ///
    msg("SRCH-4 nav returns the browser on a scoped call (verb `r(verb)')")

* An incomplete specification has nothing to load, so master/adaptation scope
* the view instead of selecting a vintage.
capture datalib, country(XAA) master
local n_master = r(n)
capture datalib, country(XAA)
local n_all = r(n)
schk, cond(`n_master' < `n_all' & `n_master' > 0) ///
    msg("SRCH-5 master scopes the view (`n_master' of `n_all' rows)")

capture datalib, adaptation
schk, cond(_rc==0 & "`r(verb)'"=="search") ///
    msg("SRCH-5b adaptation alone is an axis view, not the browser (verb `r(verb)')")

*===============================================================================
display _newline as text _dup(80) "="
display as text "SRCH-6..7 -- a question must be free to ask"
display as text _dup(80) "="
*===============================================================================
* Asking what is available must not cost the caller their dataset. The search
* reads a frame; datalib_catalog by contract replaces memory, and this is not
* that.
sysuse auto, clear
local before = _N
capture datalib, country(XAA)
schk, cond(_N==`before') ///
    msg("SRCH-6 a search leaves the data in memory alone (`before' -> `=_N')")

capture datalib, country(ZZZ)
schk, cond(_rc==0) ///
    msg("SRCH-7 nothing found is an answer, not an error (rc `=_rc')")

*===============================================================================
display _newline as text _dup(80) "="
display as text "SRCH-8..10 -- the consumed-options invariant"
display as text _dup(80) "="
*===============================================================================
* The case that matters most: without it the caller sees a table, gets rc 0,
* and believes their data was replaced.
sysuse auto, clear
local before = _N
capture datalib, country(XAA) clear
local rc_clear = _rc
schk, cond(`rc_clear'==198 & _N==`before') ///
    msg("SRCH-8 clear on an incomplete spec errors and spares memory (rc `rc_clear', `=_N' obs)")

* OUTSIDE the search branch. vm() names no country/year/survey, so it reaches
* the bare-navigation branch, not the search -- and must still be refused.
capture datalib, vm(01)
schk, cond(_rc==198) msg("SRCH-9 vm() alone errors rather than opening the browser (rc `=_rc')")

capture datalib, filename(foo.dta)
schk, cond(_rc==198) msg("SRCH-9b filename() alone errors too (rc `=_rc')")

capture datalib, master nomerge
schk, cond(_rc==198) msg("SRCH-9c an axis flag does not license a load option (rc `=_rc')")

* And the two that must NOT fire it. `latest' is an axis selector; path()
* carries navigation click-state and is consumed everywhere.
capture datalib, country(XAA) latest
schk, cond(_rc==0 & "`r(verb)'"=="search") ///
    msg("SRCH-10 latest is an axis selector, not a load option (rc `=_rc')")

*===============================================================================
display _newline as text _dup(80) "="
display as text "SRCH-11 -- nav obeys the invariant too"
display as text _dup(80) "="
*===============================================================================
* The first version of the invariant exempted nav by forgetting it, and Copilot
* caught it on #108: -datalib, year(2015) nav- dropped nav and searched, and
* -country(XAA) year(2015) nav- navigated at country scope and dropped the year.
* Both are the discard this whole section exists to refuse.
*
* Navigation scopes by country and nothing finer -- _foldernav takes country()
* and no year or survey -- so nav is meaningful with a country and nothing
* beyond it.
capture datalib, year(2015) nav
schk, cond(_rc==198) msg("SRCH-11 nav without country() is refused (rc `=_rc')")

capture datalib, country(XAA) year(2015) nav
schk, cond(_rc==198) msg("SRCH-11b nav will not silently drop year() (rc `=_rc')")

capture datalib, country(XAA) nav
schk, cond(_rc==0 & "`r(verb)'"=="navigate") ///
    msg("SRCH-11c nav with a country alone still browses (verb `r(verb)')")

*===============================================================================
display as text _dup(80) "="
display as text "SRCH-12 -- doc/ programs list the section instead of loading data"
display as text _dup(80) "="
*
* `datalib, country() year() survey() vm() doc' used to return MICRODATA. The
* three section flags are read only inside the filename() block
* (_dtlb_load.ado:1077/:1092/:1107); the sibling block never referenced them, so
* control fell through to the module merge and doc/ programs/ data returned
* byte-identical output at rc 0. datalib.sthlp ships that exact call captioned
* "Opens the documentation held beside a survey-version", so the promise
* existed and the behaviour did not.
*
* The assertion names the FILE, not just "did it print something": the
* datalib call runs -noisily _dtlb_load-, so a merge report prints on the
* broken path too and a did-it-print check would pass for the wrong reason.

local _ls0 = c(linesize)
set linesize 240
tempfile s12cap
quietly log using "`s12cap'", replace text name(s12)
sysuse auto, clear
capture noisily datalib, country(XAA) year(2015) survey(XHS) vm(v01) doc clear
local s12rc = _rc
local s12N  = _N
* Harvested BEFORE -log close-, which clears r().
local s12rn  = "`r(n)'"
local s12rsec = "`r(section)'"
local s12rdir = "`r(dir)'"
quietly log close s12
set linesize `_ls0'

local saw_file 0
local saw_join 0
local nlines   0
tempname fh12
file open `fh12' using "`s12cap'", read text
file read `fh12' l12
while r(eof)==0 {
    if trim(`"`macval(l12)'"') != "" local nlines = `nlines' + 1
    if strpos(lower(`"`macval(l12)'"'), "readme")        local saw_file = `saw_file' + 1
    if strpos(`"`macval(l12)'"', "joining modules")      local saw_join = `saw_join' + 1
    file read `fh12' l12
}
file close `fh12'

* NON-VACUITY FIRST: an empty capture would make every check below pass by
* iterating zero times.
if (`nlines' == 0) {
    display as error "FAIL: SRCH-12 captured nothing"
    global dtlb_s_fail = ${dtlb_s_fail} + 1
}
else if (`s12rc' != 0) {
    display as error "FAIL: SRCH-12 expected rc 0, got `s12rc'"
    global dtlb_s_fail = ${dtlb_s_fail} + 1
}
else if (`s12N' != 74) {
    display as error "FAIL: SRCH-12 loaded microdata (_N=`s12N', expected the caller's 74 untouched)"
    global dtlb_s_fail = ${dtlb_s_fail} + 1
}
else if (`saw_join' != 0) {
    display as error "FAIL: SRCH-12 ran the module merge (found `saw_join' join reports)"
    global dtlb_s_fail = ${dtlb_s_fail} + 1
}
else if (`saw_file' == 0) {
    display as error "FAIL: SRCH-12 did not name the document in Doc/"
    global dtlb_s_fail = ${dtlb_s_fail} + 1
}
else if ("`s12rn'"=="") | ("`s12rsec'"!="Doc") {
    display as error "FAIL: SRCH-12 returned no section results (r(n)=`s12rn', r(section)=`s12rsec')"
    global dtlb_s_fail = ${dtlb_s_fail} + 1
}
else display as result "PASS: SRCH-12 doc lists the section, loads nothing, returns r(n)=`s12rn'"

*===============================================================================
display as text _dup(80) "="
display as text "SRCH-13 -- two sections at once are refused"
display as text _dup(80) "="
*
* Nothing checked data/doc/programs against each other, so `... doc programs'
* parsed and quietly did neither.

capture datalib, country(XAA) year(2015) survey(XHS) vm(v01) doc programs clear
if (_rc != 198) {
    display as error "FAIL: SRCH-13 expected rc 198 for two sections, got `=_rc'"
    global dtlb_s_fail = ${dtlb_s_fail} + 1
}
else display as result "PASS: SRCH-13 doc + programs together is refused (rc 198)"

*===============================================================================
* DONE
*===============================================================================
local nfail = ${dtlb_s_fail}
* Undo qa/_qa_scratch.do if this suite made the folder, run on its own (#229).
local qa_failed = (`nfail' > 0)
include "`repo'/qa/_qa_scratch_end.do"

display _newline as text _dup(80) "="
if (`nfail' > 0) {
    display as error "`nfail' CHECK(S) FAILED"
    display as text _dup(80) "="
    log close
    exit 9
}
display as result "ALL TESTS PASSED"
display as text _dup(80) "="

log close
