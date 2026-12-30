*===============================================================================
* qa/test_catalog.do
* -------------------------------------------------------------------------------
* Smoke tests for _dtlb_catalog. Builds the fixture tree and exercises:
*   1. scan returns expected counts
*   2. list returns full set
*   3. list filtered by country
*   4. list filtered by country+year+survey
*   5. clear drops frame
*   6. YAML parsing populates producer/license/modules where present
*   6b. fastread (yaml >= 3.0.0) returns what the default parser returns
*
* Run: stata-mp -b do qa/test_catalog.do  (or interactively)
* Exit code: non-zero on any test failure.
*===============================================================================

clear all
set more off
version 16

* Explicit log so we don't depend on /b vs /e default-log behaviour
capture log close _all
capture mkdir "qa/logs"
log using "qa/logs/test_catalog.log", replace text

*-- environment ----------------------------------------------------------------
local repo "`c(pwd)'"

* One scratch folder per run, so two runs at once do not share trees
* (qa/_qa_scratch.do says why).
include "`repo'/qa/_qa_scratch.do"
adopath ++ "`repo'/stata/src/_"
adopath ++ "`repo'/stata/src/d"
adopath ++ "`repo'/stata/src/i"
adopath ++ "`repo'/stata/src/y"

*-- fixtures -------------------------------------------------------------------
* The COMMITTED library, not the bash-built _tmp_datalib this suite used to
* read. That tree required `bash qa/fixtures/build.sh` to have been run, and
* Stata's -shell- cannot reach bash on Windows, so this suite skipped silently
* on the very platform the gate runs on. qa/fixtures/library needs no build
* step, which is half the reason it is committed.
global datalib "`repo'/qa/fixtures/library"
capture local _probe : dir "${datalib}/XAA" dirs "*"
if _rc {
    display as error "qa/fixtures/library is missing or not a directory."
    exit 9
}

*-- helper: assert ------------------------------------------------------------
program drop _all
global dtlb_cat_fail = 0

* RECORD AND CONTINUE, NOT ABORT ON FIRST FAILURE (15aug2026).
* This helper used to -exit 9- on a failing check, which aborts the do-file:
* one red check hid every check behind it, so a broken run had to be
* rediscovered one failure at a time. It now counts and returns, and the suite
* exits nonzero at the end if anything failed. Same verdicts, all of them.
*
* Bare -exit- returns from the PROGRAM; only -exit <nonzero>- stops the
* do-file. That distinction is the whole fix.
program define check
    syntax , cond(string) [msg(string)]
    quietly count if `cond'
    if r(N) != _N {
        display as error "FAIL: `msg' (cond: `cond')"
        global dtlb_cat_fail = ${dtlb_cat_fail} + 1
        exit
    }
    display as result "PASS: `msg'"
end

*===============================================================================
* TEST 1 — scan returns expected counts
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 1 — scan"
display as text _dup(80) "="

_dtlb_catalog, scan

assert r(n_versions) == 8
assert r(n_masters) == 6
assert r(n_adaptations) == 2
display as result "PASS: scan returned 8 versions = 6 masters + 2 adaptations"

*===============================================================================
* TEST 2 — list (unfiltered) returns all rows
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 2 — list unfiltered"
display as text _dup(80) "="

_dtlb_catalog, list
assert r(N) == 8
display as result "PASS: list returned all 8 rows"

*===============================================================================
* TEST 3 — list filtered by country(XAA)
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 3 — list country(XAA)"
display as text _dup(80) "="

_dtlb_catalog, list country(XAA)
assert r(N) == 4
display as result "PASS: XAA returned 4 rows (xhs v01_m, v02_m, v01_a_hcl; xsa v01_m)"

*===============================================================================
* TEST 4 — list filtered by country+year+survey
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 4 — list country(XAA) year(2015) survey(XHS)"
display as text _dup(80) "="

_dtlb_catalog, list country(XAA) year(2015) survey(XHS)
assert r(N) == 3
display as result "PASS: XAA 2015 XHS returned 3 rows (v01_m, v02_m, v01_m_v01_a_hcl)"

*===============================================================================
* TEST 5 — frame schema correctness
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 5 — frame schema"
display as text _dup(80) "="

frame change dtlb_catalog
describe
quietly count if has_yaml == 1
assert r(N) == 5
display as result "PASS: 5 rows have has_yaml=1 (the v01 masters; v02 and the adaptations carry none)"

*===============================================================================
* TEST 5b — the path column spells the folders as stored  (issue #159)
*===============================================================================
* The fixture's folders are XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M: upper case
* but for the lower-case v. Without -respectcase- the scan's -: dir- returned
* them lowercased on Windows, and every path read .../xaa/xaa_2015_xhs/..._v01_m.
quietly count if strpos(path, "/" + country + "/" + country + "_") > 0 & ///
    regexm(path, "_v[0-9]+_M(_v[0-9]+_A_[A-Z0-9]+)?$")
if r(N) != _N {
    display as error "FAIL: TEST 5b only " r(N) " of " _N " paths spell the folders as stored, e.g. " path[1]
    global dtlb_cat_fail = ${dtlb_cat_fail} + 1
}
else display as result "PASS: TEST 5b all " _N " paths spell the folders as stored (" path[1] ")"

*===============================================================================
* TEST 6 — YAML metadata extraction (if yaml_read available)
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 6 — YAML metadata extraction"
display as text _dup(80) "="

capture which yaml_read
if _rc == 0 {
    quietly count if !missing(producer) & producer != ""
    if r(N) >= 2 {
        display as result "PASS: YAML producer field populated for `r(N)' rows"
    }
    else {
        display as error "FAIL: expected >=2 rows with producer, got `r(N)'"
        exit 9
    }
}
else {
    display as text "SKIP: yaml_read not available (test 6 skipped)"
}

*===============================================================================
* TEST 6b — fastread gives what the default parser gives (yaml >= 3.0.0)
*===============================================================================
* The scan reads datalib.yaml with -yaml read, fastread- when yaml is 3.0.0 or
* later (2.x fastread has another layout, which -yaml get- and -yaml list-
* do not read), and says which in r(yaml_fastread). Scan the fixture twice:
* as shipped (must report fastread), and with $dtlb_test_yaml_nofast set
* (the default parser). Producer, license and modules must be identical on
* every row, and filled on every row that has a datalib.yaml.
* The reader itself cannot be called from here: a program defined inside an
* ado-file is private to that file, so the test goes through -scan-.
display _newline as text _dup(80) "="
display as text "TEST 6b — fastread and the default parser agree"
display as text _dup(80) "="

capture __dtlb_yamlver, floor("3.0.0")
if (_rc == 0 & r(usable) == 1) {
    frame change default
    capture frame drop _t6b_fast
    capture frame drop _t6b_def

    global dtlb_test_yaml_nofast ""
    quietly _dtlb_catalog, scan
    local _f1 = r(yaml_fastread)
    frame copy dtlb_catalog _t6b_fast

    global dtlb_test_yaml_nofast 1
    quietly _dtlb_catalog, scan
    local _f0 = r(yaml_fastread)
    macro drop dtlb_test_yaml_nofast
    frame copy dtlb_catalog _t6b_def

    if (`_f1' == 1 & `_f0' == 0) {
        display as result "PASS: the scan used fastread with yaml >= 3.0.0, and the default parser when told to"
    }
    else {
        display as error "FAIL: r(yaml_fastread) was `_f1' (expected 1) and `_f0' with the default parser forced (expected 0)"
        global dtlb_cat_fail = ${dtlb_cat_fail} + 1
    }

    frame _t6b_fast {
        keep path producer license modules
        rename (producer license modules) (f_producer f_license f_modules)
    }
    frame _t6b_def {
        frlink 1:1 path, frame(_t6b_fast)
        frget f_producer f_license f_modules, from(_t6b_fast)
        quietly count if missing(_t6b_fast)
        local _unl = r(N)
        quietly count if producer != f_producer | license != f_license | modules != f_modules
        local _diff = r(N)
        quietly count if has_yaml == 1 & (f_producer == "" | f_modules == "")
        local _empty = r(N)
        quietly count if has_yaml == 1
        local _ny = r(N)
    }
    if (`_unl' == 0 & `_diff' == 0 & `_empty' == 0 & `_ny' == 5) {
        display as result "PASS: fastread = default parser on every row (5 datalib.yaml, producer and modules filled)"
    }
    else {
        display as error "FAIL: rows unmatched `_unl', differing `_diff', empty with a datalib.yaml `_empty', datalib.yaml rows `_ny' (expected 0, 0, 0, 5)"
        global dtlb_cat_fail = ${dtlb_cat_fail} + 1
    }
    capture frame drop _t6b_fast
    capture frame drop _t6b_def
}
else {
    display as text "SKIP: yaml older than 3.0.0 on the path (test 6b needs the 3.0.0 fastread)"
}

frame change default

*===============================================================================
* TEST 7 — clear
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 7 — clear"
display as text _dup(80) "="

_dtlb_catalog, clear
capture frame change dtlb_catalog
assert _rc != 0
display as result "PASS: clear dropped the frame"

*===============================================================================
* TEST 8 — depth-3 links survive a colon in the command  (issue #121)
*===============================================================================
* WHY THIS FRAME IS INJECTED RATHER THAN SCANNED.
*
* {stata args:text} splits at the FIRST colon, so a colon anywhere in the
* generated command truncates it and spills the tail into the link's LABEL.
* Nothing in a scanned library can put one there -- adaptation is folder-derived
* and str10 -- so the defect is latent, and the only way to exercise it today is
* to hand the renderer a row that carries one. That is what this does. It is
* hardening, not a reproduction of a reported failure.
*
* It is still a real red-today test: on the unfixed renderer the DATA/CODE/DOC
* cells render as fragments of the command instead of as labels. A Windows
* drive letter is the realistic trigger the moment any path enters the command
* -- see internal/browse_fix_plan.md section C.
*
* The suite's own log cannot be used for the capture: qa/run_tests.do erases and
* scans qa/logs/<suite>.log to decide the verdict, so a second NAMED log to a
* tempfile is opened around the call instead. The call itself must NOT be
* -quietly-: that suppresses output to the log as well as the console and would
* leave an empty capture, which is how a "for every link ..." assertion passes
* while iterating zero times.
display _newline as text _dup(80) "="
display as text "TEST 8 — depth-3 link quoting"
display as text _dup(80) "="

* _dtlb_browse_targets is a SUB-program of datalib_browse.ado. Stata autoloads
* by filename, so it exists only once that file has been run -- and this suite
* calls -program drop _all- above.
*
* Dropped first because -run- on an already-defined program is r(110), so a
* second test doing the same thing would die rather than reload. Each test that
* needs these programs loads them itself, so neither depends on the other having
* run.
capture program drop datalib_browse
capture program drop _dtlb_browse_crumb
capture program drop _dtlb_browse_targets
* _dtlb_show and its three renderers live in datalib_browse.ado since v2.2.0.
foreach _p in _dtlb_show _dtlb_show_list _dtlb_show_grid _dtlb_show_matrix {
    capture program drop `_p'
}
quietly run "`repo'/stata/src/d/datalib_browse.ado"

capture frame drop dtlb_browse
frame create dtlb_browse                                        ///
    str3 country     int year      str10 survey                 ///
    str3 version     str10 kind    str10 adaptation             ///
    str3 aversion    str244 path   byte has_yaml                ///
    str80 producer   str10 license str120 modules               ///
    str32 library
frame post dtlb_browse ("XAA") (2015) ("XHS")                   ///
    ("v01") ("adaptation") ("H:CL")                             ///
    ("v01") ("") (0)                                            ///
    ("") ("") ("")                                              ///
    ("fixture")

tempfile capf
quietly log using "`capf'", replace text name(capgrab)
_dtlb_browse_targets, country(XAA) survey(XHS)
quietly log close capgrab

local nbody  = 0
local ngood  = 0
tempname fh
file open `fh' using "`capf'", read text
file read `fh' cline
while r(eof)==0 {
    * The body line is the one carrying the vintage tag. Header and rules do not.
    if strpos(`"`macval(cline)'"', "v01_M_v01_A_") {
        local nbody = `nbody' + 1
        if strpos(`"`macval(cline)'"', "DATA")  ///
         & strpos(`"`macval(cline)'"', "CODE")  ///
         & strpos(`"`macval(cline)'"', "DOC") {
            local ngood = `ngood' + 1
        }
    }
    file read `fh' cline
}
file close `fh'

* NON-VACUITY FIRST. Without this, a capture that recorded nothing -- an empty
* log, a renamed tag, a -quietly- creeping back in -- would make the assertion
* below iterate zero times and report success. That is the failure mode this
* repository has been bitten by; assert the row was seen before asserting
* anything about it.
*
* Bare -assert-, matching tests 1 to 7 above. NOT the -check- helper: it reports
* on `r(N) != _N` after `count if`, so with no dataset in memory -- which is the
* state here -- both sides are 0 and it passes whatever it was handed.
assert `nbody' == 1
display as result "PASS: T8a the injected vintage row was rendered and captured"

assert `ngood' == 1
display as result "PASS: T8b a colon in the command leaves DATA/CODE/DOC intact (issue #121)"

capture frame drop dtlb_browse

*===============================================================================
* TEST 9 — depth 3 renders every row it holds  (issue #120)
*===============================================================================
* NO INJECTED FRAME HERE, deliberately. This defect is reachable from an
* ordinary directory tree, and a test that reached it by hand-building a frame
* would hide that. The library is generated by the shipped generator, scanned by
* the shipped scanner, and rendered by the shipped renderer.
*
* -families(qa)- is the fixture that exposes it: it is the only family whose
* survey carries TWO adaptation vintages under one master
* (datalib_makelib.ado:217-236, adaptvintages("v01 v02")). The committed
* qa/fixtures/library has at most one adaptation per master, which is why seven
* suites and the acceptance test all passed over this for as long as it existed.
*
* Before the fix: 8 rows held, 6 rendered, r(nrows)=6, nothing said. The
* renderer grouped by (year, version, kind) and took `word 1' of the adaptation
* family and of the aversion, so every adaptation after the first vanished.
display _newline as text _dup(80) "="
display as text "TEST 9 — depth-3 renders every held row"
display as text _dup(80) "="

capture program drop datalib_browse
capture program drop _dtlb_browse_crumb
capture program drop _dtlb_browse_targets
* _dtlb_show and its three renderers live in datalib_browse.ado since v2.2.0.
foreach _p in _dtlb_show _dtlb_show_list _dtlb_show_grid _dtlb_show_matrix {
    capture program drop `_p'
}
quietly run "`repo'/stata/src/d/datalib_browse.ado"

local t9lib "`QATMP'/dltest9/datalib"
capture mkdir "`QATMP'/dltest9"
quietly datalib_makelib, path("`t9lib'") families(qa) seed(7) replace

local t9keep "${datalib}"
global datalib "`t9lib'"
quietly _dtlb_catalog, scan

capture frame drop dtlb_browse
frame copy dtlb_catalog dtlb_browse
frame dtlb_browse: quietly keep if country=="ZZA" & survey=="XHS"
frame dtlb_browse: quietly count
local t9held = r(N)

quietly _dtlb_browse_targets, country(ZZA) survey(XHS) nolinks
local t9shown = r(nrows)

* NON-VACUITY FIRST, again. `held' must be the eight-row shape this fixture is
* chosen for; if the generator or the scanner changes, this fails loudly instead
* of comparing 0 with 0 and reporting success.
assert `t9held' == 8
display as result "PASS: T9a the qa fixture holds 8 ZZA/XHS rows (2 years x [2 masters + 2 adaptations])"

assert `t9shown' == `t9held'
display as result "PASS: T9b depth 3 rendered all `t9held' rows it holds (issue #120)"

capture frame drop dtlb_browse
capture frame drop dtlb_catalog
global datalib "`t9keep'"

*===============================================================================
* TEST 10 — depth 3 says what it could not draw  (issue #122)
*===============================================================================
* THE FRAME IS INJECTED, and unlike TEST 9 that is not a shortcut: no shipped
* builder emits a row with a country and a survey but no version. Both fill the
* structural fields together or skip the row entirely (_dtlb_catalog.ado:213-214,
* :304-340, :597-614; _dtlb_idno.ado:57-79 is all-or-nothing). Three independent
* investigations failed to find a product path to it. An operator nevertheless
* reported the screen, and nobody has explained how -- so this is a guard for an
* observed-but-unexplained state, and saying so here stops a later reader
* treating the fixture as realistic.
*
* Both previous behaviours were silent. Grouping by -levelsof- dropped these rows
* AND everything beside them, printing a header and closing rule with nothing
* between. Removing the grouping (#126) stopped the collateral loss but drew
* them as "_M__A_" with links that cannot work -- a worse lie than an empty
* table, because it advertises vintages that do not exist.
*
* T10b is the arm with the discriminating control: a message that fires on
* healthy data is worse than no message, and only the absence assertion can
* catch that. Deleting the -if- wrapper around either display turns it red.
display _newline as text _dup(80) "="
display as text "TEST 10 — depth-3 reports what it skipped"
display as text _dup(80) "="

capture program drop datalib_browse
capture program drop _dtlb_browse_crumb
capture program drop _dtlb_browse_targets
* _dtlb_show and its three renderers live in datalib_browse.ado since v2.2.0.
foreach _p in _dtlb_show _dtlb_show_list _dtlb_show_grid _dtlb_show_matrix {
    capture program drop `_p'
}
quietly run "`repo'/stata/src/d/datalib_browse.ado"

* ---- the unrenderable frame -------------------------------------------------
capture frame drop dtlb_browse
frame create dtlb_browse                                        ///
    str3 country     int year      str10 survey                 ///
    str3 version     str10 kind    str10 adaptation             ///
    str3 aversion    str244 path   byte has_yaml                ///
    str80 producer   str10 license str120 modules               ///
    str32 library
frame post dtlb_browse ("BRA") (1991) ("PHC") ("") ("") ("") ("") ("") (0) ("") ("") ("") ("api:x")
frame post dtlb_browse ("BRA") (2000) ("PHC") ("") ("") ("") ("") ("") (0) ("") ("") ("") ("api:x")
frame post dtlb_browse ("BRA") (2010) ("PHC") ("") ("") ("") ("") ("") (0) ("") ("") ("") ("api:x")

tempfile cap10a
quietly log using "`cap10a'", replace text name(cap10)
_dtlb_browse_targets, country(BRA) survey(PHC) nolinks
* r() DOES NOT SURVIVE AN INTERVENING COMMAND. Reading this after -log close-
* returns missing, and the assertion then fails against a correct renderer --
* measured, not guessed.
local t10rows = r(nrows)
quietly log close cap10

local said10a = 0
local none10a = 0
local junk10  = 0
tempname f10a
file open `f10a' using "`cap10a'", read text
file read `f10a' l10
while r(eof)==0 {
    if strpos(`"`macval(l10)'"', "the year or vintage needed") local said10a = `said10a' + 1
    if strpos(`"`macval(l10)'"', "nothing here can be")         local none10a = `none10a' + 1
    if strpos(`"`macval(l10)'"', "_M__A_")                      local junk10  = `junk10' + 1
    file read `f10a' l10
}
file close `f10a'

assert `t10rows' == 0
display as result "PASS: T10a1 an unrenderable frame renders no rows (r(nrows)=0, exit 0)"

assert `junk10' == 0
display as result "PASS: T10a2 rows with no vintage are not drawn as _M__A_ with a dead link"

assert `said10a' == 1
display as result "PASS: T10a3 the count of skipped rows is stated exactly once (issue #122)"

* PIN THE WHOLE OUTPUT, not just the presence of one line. Asserting only that
* the skip message appears would let the renderer emit extra explanatory lines
* -- or several copies of the same one -- and still pass. Both messages are
* expected here (three rows skipped AND nothing left to draw), so both are
* counted, and each must appear exactly once. (Copilot, #127.)
assert `none10a' == 1
display as result "PASS: T10a4 the nothing-openable line is stated exactly once, and no other explanatory line appears"

* ---- the healthy frame: the message must NOT fire ---------------------------
* Green today and after. Its job is to make T10a3 mean something: a message
* printed unconditionally would satisfy T10a3 and be a defect.
global datalib "`repo'/qa/fixtures/library"
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan
capture frame drop dtlb_browse
frame copy dtlb_catalog dtlb_browse
frame dtlb_browse: quietly keep if country=="XAA" & survey=="XHS"

tempfile cap10b
quietly log using "`cap10b'", replace text name(cap10)
_dtlb_browse_targets, country(XAA) survey(XHS) nolinks
local t10good = r(nrows)
quietly log close cap10

local said10b = 0
tempname f10b
file open `f10b' using "`cap10b'", read text
file read `f10b' l10
while r(eof)==0 {
    if strpos(`"`macval(l10)'"', "the year or vintage needed") local said10b = `said10b' + 1
    if strpos(`"`macval(l10)'"', "nothing here can be")         local said10b = `said10b' + 1
    file read `f10b' l10
}
file close `f10b'

assert `t10good' == 3
display as result "PASS: T10b1 the healthy fixture still renders its 3 XAA/XHS rows"

assert `said10b' == 0
display as result "PASS: T10b2 neither message fires on healthy data"

capture frame drop dtlb_browse
capture frame drop dtlb_catalog

*===============================================================================
* DONE
*===============================================================================
*===============================================================================
* TESTS 11-16 — the persisted catalogue (1.15.0)
*===============================================================================
* The cache is what makes -datalib list- usable on a network library at all: a
* scan of 749 vintages over SMB took 155 seconds, and reusing a catalogue a
* previous scan left behind takes a fraction of that. None of that was covered,
* and the first cut of it shipped a silent defect that only these tests catch.
*===============================================================================

local libroot "`repo'/qa/fixtures/library"

* Start from nothing, so a leftover from an earlier run cannot make a broken
* writer look like a working one.
capture erase "`libroot'/.datalib/catalog.csv"
capture erase "`libroot'/.datalib/scans.csv"
capture erase "`libroot'/.datalib/catalog.yml"

*===============================================================================
* TEST 11 — a scan persists the catalogue beside the library
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 11 — scan writes the cache"
display as text _dup(80) "="

_dtlb_catalog, scan path("`libroot'")
local n_scan = r(n_versions)

capture confirm file "`libroot'/.datalib/catalog.csv"
assert _rc == 0
capture confirm file "`libroot'/.datalib/scans.csv"
assert _rc == 0
display as result "PASS: scan wrote .datalib/catalog.csv and scans.csv"

*===============================================================================
* TEST 12 — the cache does NOT squat on the library marker
*===============================================================================
* REGRESSION. _dl_islib recognises a library by -confirm file <root>/.datalib-,
* a marker file datalib_makelib writes. The first cut of the cache put its
* DIRECTORY at that same path. mkdir then fails on every library carrying the
* marker, so the catalogue was never persisted there -- and silently, because
* the save is captured. It looked like it worked because the two libraries it
* was tried on are recognised by being NAMED datalib and carry no marker.
*
* This check is why the fixture is the right place to test the cache: it has
* the marker, and the network libraries do not.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 12 — the marker survives, in whichever shape it has"
display as text _dup(80) "="

* .datalib is EITHER the marker file OR the folder that holds the marker and
* the library's own assets. A directory cannot coexist with a file of the same
* name, so a library has one shape or the other, and both must gate the same.
capture confirm file "`libroot'/.datalib"
local _mk1 = (_rc==0)
capture confirm file "`libroot'/.datalib/marker"
local _mk2 = (_rc==0)
assert `_mk1' | `_mk2'
* r(islib), not _rc. Every -capture- inside _dl_islib writes _rc, so after a
* bare call it reports whichever probe ran last -- it read 0 only while the
* marker test happened to be the final one, and went red the moment the marker
* became a folder and that probe started failing on the way to the right
* answer. The contract is the returned scalar.
_dl_islib "`libroot'"
assert r(islib) == 1
display as result "PASS: the marker is present and islib still gates on it"

* AND THE CACHE IS NOT MISTAKEN FOR CONTENT. A cache DIRECTORY at the root was
* enumerated as a country by five walkers that list the root with dirs "*" and
* filter none of them -- datalib countries reported .DATALIB_CACHE next to the
* real codes. Dot-files are invisible to all of them. This check is what makes
* the shape of the cache, not just its contents, a tested decision.
quietly datalib countries
assert "`r(countries)'" == "QMA XAA XBB ZZA"
display as result "PASS: the cache is not enumerated as a country (`r(countries)')"

*===============================================================================
* TEST 13 — the catalogue loads back identically
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 13 — load round trip"
display as text _dup(80) "="

* Capture the scanned values before dropping the frame, so the comparison is
* against what the scan actually produced rather than against a constant.
frame dtlb_catalog {
    quietly count
    local rows_scan = r(N)
    sort country year survey version aversion
    local c1 = country[1]
    local p1 = path[1]
    local m1 = modules[1]
    quietly summarize year
    local ysum = r(sum)
}

capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
assert r(loaded)   == 1
assert r(age_days) == 0
assert `"`r(stamp)'"' != ""

frame dtlb_catalog {
    quietly count
    assert r(N) == `rows_scan'
    sort country year survey version aversion
    assert country[1] == "`c1'"
    assert path[1]    == "`p1'"
    assert modules[1] == "`m1'"
    quietly summarize year
    assert r(sum) == `ysum'
}
display as result "PASS: `rows_scan' rows survived the CSV round trip, values and all"

*===============================================================================
* TEST 14 — the stamp is ISO 8601 and reads back as a date
*===============================================================================
* The point of the format. Through 1.14.x this was a Stata day number, which
* means one date to Stata and a date ten years later to R and Python -- their
* epochs differ by 3,653 days. Silent in every language.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 14 — ISO 8601 stamp"
display as text _dup(80) "="

tempname fh
file open `fh' using "`libroot'/.datalib/scans.csv", read text
file read `fh' hdr
file read `fh' row1
file close `fh'

assert `"`hdr'"' == "scanned_at,user,host,os,platform,datalib,format,root,n_vintages,seconds,root_unc,walk_id,library_id,replaces"
display as result "PASS: header names every column"

local _c = strpos(`"`row1'"', ",")
local iso = substr(`"`row1'"', 1, `_c'-1)
assert length("`iso'") == 19
assert substr("`iso'", 5, 1) == "-"
assert substr("`iso'", 11, 1) == "T"
assert date(substr("`iso'", 1, 10), "YMD") == date("`c(current_date)'", "DMY")
display as result "PASS: `iso' parses back to today"

*===============================================================================
* TEST 15 — the log is cumulative, newest first
*===============================================================================
* So the file answers "how often is this rescanned, by whom, from where"
* without anyone keeping a separate record, and the row describing the cache in
* force is the first data line rather than the last.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 15 — cumulative log, newest first"
display as text _dup(80) "="

_dtlb_catalog, scan path("`libroot'")

tempname fh2
file open `fh2' using "`libroot'/.datalib/scans.csv", read text
file read `fh2' hdr2
file read `fh2' new1
file read `fh2' new2
local eof2 = r(eof)
file close `fh2'

assert `"`hdr2'"' == `"`hdr'"'
assert `eof2' == 0
assert `"`new2'"' == `"`row1'"'
display as result "PASS: the previous scan moved down one row, header kept"

local _c2 = strpos(`"`new1'"', ",")
local iso2 = substr(`"`new1'"', 1, `_c2'-1)
assert "`iso2'" >= "`iso'"
display as result "PASS: newest row is on top (`iso2' >= `iso')"

* The row carries who and where, which is the whole reason for the header.
assert strpos(`"`new1'"', "`c(username)'") > 0
assert strpos(`"`new1'"', "`c(hostname)'") > 0
assert strpos(`"`new1'"', "Stata `c(stata_version)'") > 0
* Normalised, for the same reason the loader normalises: c(pwd) yields
* backslashes and the scan stores forward slashes, and neither
* difference means anything to Windows.
local _rowlc = lower(subinstr(`"`new1'"', "\", "/", .))
local _liblc = lower(subinstr("`libroot'", "\", "/", .))
assert strpos(`"`_rowlc'"', `"`_liblc'"') > 0
display as result "PASS: the row names the user, the machine, the platform and the library"

*===============================================================================
* TEST 15b — old rows are carried down by column name (#161)
*===============================================================================
* REGRESSION. Up to 1.16.1 a rescan dropped the old header and copied the old
* rows as they were. A log begun in format 1 (9 columns, "stata", no "root")
* then had its rows under the 10-column format-2 header: the vintage count in
* root, seconds empty. Seen on a shared library on 10 Dec 2026. Three logs are
* planted: a clean format-1 log; one an earlier build already damaged
* (format-2 header over format-1 rows), with a format-2 row and a row that
* fits no layout; and the version column is checked against VERSION (#226).
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 15b — old scan-log rows keep their columns"
display as text _dup(80) "="

local slog "`libroot'/.datalib/scans.csv"
local h2   "scanned_at,user,host,os,platform,datalib,format,root,n_vintages,seconds"
local h3   "scanned_at,user,host,os,platform,datalib,format,root,n_vintages,seconds,root_unc,walk_id,library_id,replaces"
local h1   "scanned_at,user,host,os,stata,datalib,format,n_vintages,seconds"
local r1a  "2026-09-03T12:00:19,u1,host-a,Windows,17,1.15.0,1,729,182.0"
local r1b  "2026-09-03T11:28:21,u1,host-a,Windows,17,1.15.0,1,729,177.0"
local m1a  "2026-09-03T12:00:19,u1,host-a,Windows,Stata 17,1.15.0,1,,729,182.0,,,,"
local m1b  "2026-09-03T11:28:21,u1,host-a,Windows,Stata 17,1.15.0,1,,729,177.0,,,,"
local r2   "2026-11-20T09:00:00,u2,host-b,Windows,Stata 17,1.16.0,2,L:/datalib,1074,240.5"
local m2   "2026-11-20T09:00:00,u2,host-b,Windows,Stata 17,1.16.0,2,L:/datalib,1074,240.5,,,,"

* Reads the whole log into lines `l0' (header) ... and counts them in `nl'.
capture program drop _t15b_read
program define _t15b_read, rclass
    args file
    tempname th
    file open `th' using `"`file'"', read text
    file read `th' line
    local n 0
    while (r(eof)==0) {
        return local l`n' `"`line'"'
        local n = `n' + 1
        file read `th' line
    }
    file close `th'
    return scalar n = `n'
end

*-- (1) a clean format-1 log ----------------------------------------------------
tempname pw
file open `pw' using "`slog'", write text replace
file write `pw' "`h1'" _n "`r1a'" _n "`r1b'" _n
file close `pw'
_dtlb_catalog, scan path("`libroot'")
_t15b_read "`slog'"
assert r(n) == 4
assert `"`r(l0)'"' == "`h3'"
assert `"`r(l2)'"' == "`m1a'"
assert `"`r(l3)'"' == "`m1b'"
forvalues i = 0/3 {
    local _l `"`r(l`i')'"'
    assert length(`"`_l'"') - length(subinstr(`"`_l'"', ",", "", .)) == 13
}
display as result "PASS: format-1 rows moved to the current columns by name"

*-- (2) a log an earlier build already damaged -----------------------------------
file open `pw' using "`slog'", write text replace
file write `pw' "`h2'" _n "`r2'" _n "`r1a'" _n "not,a,row" _n "`r1b'" _n
file close `pw'
_dtlb_catalog, scan path("`libroot'")
_t15b_read "`slog'"
assert r(n) == 5
assert `"`r(l0)'"' == "`h3'"
assert `"`r(l2)'"' == "`m2'"
assert `"`r(l3)'"' == "`m1a'"
assert `"`r(l4)'"' == "`m1b'"
display as result "PASS: a damaged log is repaired; the row that fits no layout is dropped"

*-- (3) the datalib column is the package version (#226) -------------------------
* It was _dtlb_catalog.ado's own stamp until #226 (TEST 19 says why it is not).
* This check kept comparing with the stamp, and passed only while the stamp and
* VERSION happened to agree: it failed on the first PR of 2.4.0, which moves
* VERSION and leaves the file alone. VERSION is what a checkout reports.
tempname vh
file open `vh' using "`repo'/VERSION", read text
file read `vh' vl
file close `vh'
local pkgv = strtrim(`"`vl'"')
assert "`pkgv'" != ""
_t15b_read "`slog'"
local _r1 `"`r(l1)'"'
assert length(`"`_r1'"') - length(subinstr(`"`_r1'"', ",", "", .)) == 13
assert ustrregexm(`"`_r1'"', "^(?:[^,]*,){5}([^,]*),")
assert "`=ustrregexs(1)'" == "`pkgv'"
display as result "PASS: the new row records datalib `pkgv', the package version"
program drop _t15b_read

*===============================================================================
* TEST 16 — a mirror describing a different library is refused
*===============================================================================
* The local filename is DERIVED from the root, and a derived name can collide.
* The catalogue carries fully qualified paths, so it can prove its own
* identity; a mismatch is discarded rather than shown. Without this the cache
* would happily answer about one archive when asked about another.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 16 — a catalogue cannot impersonate another library"
display as text _dup(80) "="

capture frame drop dtlb_catalog
capture _dtlb_catalog, load path("`repo'/qa/fixtures")
assert r(loaded) == 0
display as result "PASS: refused to serve the library catalogue for a different root"

*===============================================================================
* TEST 16b — the catalogue holds no absolute path, and reads under any root
*===============================================================================
* 2.1.2. Up to 2.1.1 every row carried the scanner's absolute path, and the
* loader refused a library copy whose first path did not start with the root
* it was asked about. So a shared library reached as L: by one person and as
* \\server\share by another served its catalogue to whoever scanned last and
* made everyone else do a full rescan, each time.
* Now rows carry relpath and walk_id, the library copy is trusted by WHERE it
* sits, and path is rebuilt from the root the reader gave. The per-user
* mirror, whose name is derived and can collide, must still prove its root
* through its own scan log. An older file with absolute paths is converted
* where its paths lie under this root, and refused where they do not.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 16b — relative catalogue: any root reads it, a stranger's mirror does not"
display as text _dup(80) "="

*-- (a) the file as written ------------------------------------------------------
tempname ch
file open `ch' using "`libroot'/.datalib/catalog.csv", read text
file read `ch' chdr
file close `ch'
local chdr = subinstr(`"`chdr'"', char(13), "", .)
assert strpos(",`chdr',", ",relpath,") > 0
assert strpos(",`chdr',", ",walk_id,") > 0
assert strpos(",`chdr',", ",path,")    == 0

tempname sh
file open `sh' using "`libroot'/.datalib/scans.csv", read text
file read `sh' shdr
file read `sh' srow
file close `sh'
* walk_id is found by its column, not by its place from the end: 2.2.0
* appends replaces after library_id, and the next column will move it again.
local _pre = substr(",`shdr',", 1, strpos(",`shdr',", ",walk_id,"))
local _wi = length("`_pre'") - length(subinstr("`_pre'", ",", "", .))
assert `_wi' > 0
assert ustrregexm(`"`srow'"', "^(?:[^,]*,){`=`_wi'-1'}([^,]*)")
local log_walk = ustrregexs(1)
assert "`log_walk'" != ""

capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
assert r(loaded) == 1
frame dtlb_catalog {
    quietly count
    local n16 = r(N)
    assert `n16' > 0
    assert strpos(relpath, ":") == 0 & substr(relpath, 1, 1) != "/"
    assert walk_id == "`log_walk'"
}
display as result "PASS: rows carry relpath and the walk_id of the scan that wrote them; no absolute path"

*-- (b) the library copy, read under another root ----------------------------------
local t16   "`QATMP'/dltest16b"
local moved "`t16'/moved"
capture mkdir "`t16'"
capture mkdir "`moved'"
capture mkdir "`moved'/.datalib"
copy "`libroot'/.datalib/catalog.csv" "`moved'/.datalib/catalog.csv", replace
copy "`libroot'/.datalib/scans.csv"   "`moved'/.datalib/scans.csv",   replace
local ms = subinstr("`moved'", "\", "/", .)

capture frame drop dtlb_catalog
_dtlb_catalog, load path("`moved'")
assert r(loaded) == 1
assert `"`r(source)'"' == "library"
frame dtlb_catalog {
    quietly count
    assert r(N) == `n16'
    assert path == "`ms'/" + relpath
}
display as result "PASS: a library copy written under another root loads here, paths rebuilt for this root"

*-- (c) an older file: absolute paths, no relpath -----------------------------------
* Written as 2.1.1 wrote it, but with backslashes: case and separators mean
* nothing to Windows, so they must not decide whether a file is ours.
capture frame drop t16old
frame copy dtlb_catalog t16old
frame t16old {
    drop relpath walk_id
    replace path = subinstr(path, "/", "\", .)
    quietly export delimited using "`moved'/.datalib/catalog.csv", replace
}
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`moved'")
assert r(loaded) == 1
frame dtlb_catalog {
    quietly count
    assert r(N) == `n16'
    assert relpath == substr(path, strlen("`ms'") + 2, .)
    assert strpos(relpath, ":") == 0 & substr(relpath, 1, 1) != "/"
    assert walk_id == ""
}
display as result "PASS: an older catalogue under this root is converted to relpath on the way in"

frame t16old {
    replace path = "Z:/elsewhere/library/" + substr(path, strlen("`ms'") + 2, .)
    quietly export delimited using "`moved'/.datalib/catalog.csv", replace
}
capture frame drop dtlb_catalog
capture _dtlb_catalog, load path("`moved'")
assert r(loaded) == 0
display as result "PASS: an older catalogue whose paths lie under another root is refused"
frame drop t16old

*-- (d) the per-user mirror must name this root in its own log ---------------------
* The library holds no catalogue, so the mirror is the only candidate, and its
* name is derived from the root. A mirror whose log names another root is the
* collision TEST 16 guards, now proved by the log because rows are relative.
* Done on the fixture library, whose mirror path a scan reports (the routine
* that derives it is private to the ado); the library is rescanned after.
capture erase "`moved'/.datalib/catalog.csv"
capture erase "`moved'/.datalib/scans.csv"
capture erase "`moved'/.datalib/catalog.yml"
quietly _dtlb_catalog, scan path("`libroot'")
local l_loccsv  `"`r(loccsv)'"'
assert `"`l_loccsv'"' != ""
local l_locinfo = substr(`"`l_loccsv'"', 1, strlen(`"`l_loccsv'"') - 4) + ".scans.csv"
confirm file `"`l_locinfo'"'
local lr = subinstr("`libroot'", "\", "/", .)
erase "`libroot'/.datalib/catalog.csv"
erase "`libroot'/.datalib/scans.csv"
capture erase "`libroot'/.datalib/catalog.yml"

tempname mh
file open `mh' using `"`l_locinfo'"', write text replace
file write `mh' "`h3'" _n "2026-12-13T10:00:00,u,h,Windows,Stata 17,2.1.2,3,Z:/another/library,`n16',1.0,,," _n
file close `mh'
capture frame drop dtlb_catalog
capture _dtlb_catalog, load path("`libroot'")
assert r(loaded) == 0
display as result "PASS: a mirror whose scan log names another root is refused"

file open `mh' using `"`l_locinfo'"', write text replace
file write `mh' "`h3'" _n "2026-12-13T10:00:00,u,h,Windows,Stata 17,2.1.2,3,`libroot',`n16',1.0,,," _n
file close `mh'
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
assert r(loaded) == 1
assert strpos(`"`r(source)'"', "local mirror") == 1
frame dtlb_catalog: assert path == "`lr'/" + relpath
display as result "PASS: the same mirror naming this root is served"

quietly _dtlb_catalog, scan path("`libroot'")
capture rmdir "`moved'/.datalib"
capture rmdir "`moved'"
capture rmdir "`t16'"
capture frame drop dtlb_catalog

*===============================================================================
* TEST 16c — a library is identified by its id, else by its network address
*===============================================================================
* 2.2.0, plan section 5. The root as typed cannot identify a library across
* machines, so the marker carries an id: datalib makelib writes one and keeps
* it on -replace-, and datalib config, libraryid gives an existing library one
* -- never replacing it, refusing where it cannot write and printing the line
* to add. The per-user cache is keyed by the id, else by the drive's network
* address, so two spellings of one library share one cache; a copy keyed by
* an id the reader cannot see (the library unreachable) is found by its log.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 16c — library identity: id in the marker, caches keyed by it"
display as text _dup(80) "="

local t16c "`QATMP'/dltest16c"
capture mkdir "`t16c'"
local uuidre "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$"

*-- (a) makelib writes an id, and -replace- keeps it ------------------------------
local mlib "`t16c'/mlib"
quietly datalib_makelib, path("`mlib'") families(demo) seed(7) replace
local mid `"`r(id)'"'
assert ustrregexm(`"`mid'"', "`uuidre'")
__dtlb_libdir, root("`mlib'")
assert `"`r(id)'"' == `"`mid'"'
quietly datalib_makelib, path("`mlib'") families(demo) seed(7) replace
assert `"`r(id)'"' == `"`mid'"'
display as result "PASS: makelib writes an id (`mid') and a rebuild keeps it"

* The id is drawn without moving the caller's random-number state.
set seed 16
local u1 = runiform()
set seed 16
quietly __dtlb_libdir, root("`t16c'/nolib") setid
local u2 = runiform()
assert `u1' == `u2'
global DTLB_NOPYTHON 1
capture mkdir "`t16c'/mata"
capture mkdir "`t16c'/mata/.datalib"
capture erase "`t16c'/mata/.datalib/marker"
set seed 16
quietly __dtlb_libdir, root("`t16c'/mata") setid
local mataid `"`r(id)'"'
local u3 = runiform()
global DTLB_NOPYTHON
assert `u1' == `u3'
assert ustrregexm(`"`mataid'"', "`uuidre'")
* A second Mata draw for the SAME folder, in the same second, differs. It did
* not before the session counter: a temporary file's name is reused once the
* program that made it exits, so the two sources were one (measured).
global DTLB_NOPYTHON 1
capture erase "`t16c'/mata/.datalib/marker"
quietly __dtlb_libdir, root("`t16c'/mata") setid
local mataid2 `"`r(id)'"'
global DTLB_NOPYTHON
assert ustrregexm(`"`mataid2'"', "`uuidre'")
assert `"`mataid2'"' != `"`mataid'"'
display as result "PASS: the id leaves the RNG state as it found it, with and without Python"

*-- (b) datalib config, libraryid ---------------------------------------------------
local ilib "`t16c'/ilib"
capture mkdir "`ilib'"
capture mkdir "`ilib'/.datalib"
tempname ih
file open `ih' using "`ilib'/.datalib/marker", write text replace
file write `ih' "readonly: 0" _n
file close `ih'
datalib_config, libraryid root("`ilib'")
assert r(written) == 1
local iid `"`r(id)'"'
assert ustrregexm(`"`iid'"', "`uuidre'")
datalib_config, libraryid root("`ilib'")
assert r(written) == 0
assert `"`r(id)'"' == `"`iid'"'
* the marker kept what it had
tempname ir
file open `ir' using "`ilib'/.datalib/marker", read text
file read `ir' l1
file close `ir'
assert `"`l1'"' == "readonly: 0"
display as result "PASS: libraryid writes an id once, reports it after, keeps the marker's other lines"

local rlib "`t16c'/rlib"
capture mkdir "`rlib'"
capture mkdir "`rlib'/.datalib"
capture mkdir "`rlib'/.datalib/marker"
capture noisily datalib_config, libraryid root("`rlib'")
assert _rc == 603
assert ustrregexm(`"`r(newid)'"', "`uuidre'")
assert r(written) == 0
capture mkdir "`t16c'/plain"
capture noisily datalib_config, libraryid root("`t16c'/plain")
assert _rc == 459
display as result "PASS: a library it cannot write is refused with the line to add; a plain folder gets nothing"

*-- (c) the per-user copy is keyed by the id -----------------------------------------
quietly _dtlb_catalog, scan path("`mlib'")
local kloc `"`r(loccsv)'"'
assert strpos(lower(`"`kloc'"'), "id_`=subinstr("`mid'", "-", "_", .)'") > 0
local kinfo = substr(`"`kloc'"', 1, strlen(`"`kloc'"') - 4) + ".scans.csv"
tempname kh
file open `kh' using `"`kinfo'"', read text
file read `kh' khdr
file read `kh' krow
file close `kh'
* by its column, not as the last field: 2.2.0 appends replaces after it
local _pre = substr(",`khdr',", 1, strpos(",`khdr',", ",library_id,"))
local _ki = length("`_pre'") - length(subinstr("`_pre'", ",", "", .))
assert `_ki' > 0
assert ustrregexm(`"`krow'"', "^(?:[^,]*,){`=`_ki'-1'}([^,]*)")
assert "`=ustrregexs(1)'" == "`mid'"
frame dtlb_catalog: quietly count
local nmlib = r(N)
display as result "PASS: the per-user copy is named by the id, and its log records it"

*-- (c1) a COPY of the folder carries the id: not served, said, and fixable ------------
* Review of #191. Copying a library folder copies its marker, so -other- below
* has mlib's id while mlib is still there and still a library: the copy keyed
* by the id describes mlib, not -other-, and is refused. A scan of -other-
* says the two share one id and returns the other folder; libraryid new gives
* -other- an id of its own, keeping the marker's other lines; and after that a
* scan of mlib no longer reports a shared id.
local nrm = lower(subinstr("`mlib'", "\", "/", .))
local other "`t16c'/other"
capture mkdir "`other'"
capture mkdir "`other'/.datalib"
capture erase "`other'/.datalib/catalog.csv"
capture erase "`other'/.datalib/scans.csv"
capture erase "`other'/.datalib/catalog.yml"
copy "`mlib'/.datalib/marker" "`other'/.datalib/marker", replace
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`other'")
assert r(loaded) == 0
display as result "PASS: a copy that shares the id is not served the original's catalogue"

capture frame drop dtlb_catalog
tempfile cap16c
quietly log using "`cap16c'", replace text name(cap16c)
_dtlb_catalog, scan path("`other'")
local shr `"`r(shared_with)'"'
local snote = r(save_note)
quietly log close cap16c
assert lower(subinstr(`"`shr'"', "\", "/", .)) == "`nrm'"
assert `snote' == 1
local said16c = 0
tempname f16c
file open `f16c' using "`cap16c'", read text
file read `f16c' l16c
while r(eof)==0 {
    if strpos(`"`macval(l16c)'"', "libraryid new") local said16c = 1
    file read `f16c' l16c
}
file close `f16c'
assert `said16c' == 1
display as result "PASS: a scan of the copy says the two folders share one id, with the line to fix it"

datalib_config, libraryid new root("`other'")
assert r(written) == 1
assert `"`r(oldid)'"' == `"`mid'"'
local oid `"`r(id)'"'
assert ustrregexm(`"`oid'"', "`uuidre'")
assert `"`oid'"' != `"`mid'"'
__dtlb_libdir, root("`other'")
assert `"`r(id)'"' == `"`oid'"'
__dtlb_libdir, root("`mlib'")
assert `"`r(id)'"' == `"`mid'"'
* one id line, the marker's other lines kept
local nid 0
local nother 0
local nmk 0
tempname mh
file open `mh' using "`mlib'/.datalib/marker", read text
file read `mh' ml
while r(eof)==0 {
    local ++nmk
    file read `mh' ml
}
file close `mh'
file open `mh' using "`other'/.datalib/marker", read text
file read `mh' ml
while r(eof)==0 {
    if lower(substr(trim(`"`ml'"'), 1, 3)) == "id:" local ++nid
    else local ++nother
    file read `mh' ml
}
file close `mh'
assert `nid' == 1
assert `nother' == `nmk' - 1
* without -libraryid-, -new- is refused
capture noisily datalib_config, new root("`other'")
assert _rc == 198
display as result "PASS: libraryid new gives the copy its own id and leaves the original's alone"

quietly _dtlb_catalog, scan path("`other'")
assert `"`r(shared_with)'"' == ""
local oloc `"`r(loccsv)'"'
quietly _dtlb_catalog, scan path("`mlib'")
assert `"`r(shared_with)'"' == ""
display as result "PASS: once the copy has its own id, neither scan reports a shared id"

*-- (c2) a MOVED library: its old root is gone, and the id proves it ---------------------
* The log is edited to name a root that no longer exists -- the library as it
* was before it moved -- and a folder carrying the same marker is loaded: the
* copy keyed by the id serves it, and the source says which root it was
* scanned as. A rescan of mlib then puts its own root back on top of the log.
local gone "`t16c'/gone16c"
tempname rh2 wh2
tempfile klog
file open `rh2' using `"`kinfo'"', read text
file open `wh2' using `"`klog'"', write text replace
file read `rh2' kl
local kn 0
while r(eof)==0 {
    local ++kn
    if (`kn'==2) {
        mata: _f = ustrsplit(st_local("kl"), ","); _f[8] = st_local("gone"); _s = _f[1]; for (_j=2; _j<=cols(_f); _j++) _s = _s + "," + _f[_j]; st_local("kl", _s)
    }
    file write `wh2' `"`kl'"' _n
    file read `rh2' kl
}
file close `rh2'
file close `wh2'
copy `"`klog'"' `"`kinfo'"', replace
local moved "`t16c'/moved"
capture mkdir "`moved'"
capture mkdir "`moved'/.datalib"
copy "`mlib'/.datalib/marker" "`moved'/.datalib/marker", replace
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`moved'")
assert r(loaded) == 1
local msrc `"`r(source)'"'
assert strpos(`"`msrc'"', "local mirror") == 1
assert strpos(`"`msrc'"', "scanned as `gone'") > 0
local ms = subinstr("`moved'", "\", "/", .)
frame dtlb_catalog {
    quietly count
    assert r(N) == `nmlib'
    assert path == "`ms'/" + relpath
}
display as result "PASS: a moved library is served by its id, and the source names the root it was scanned as"
quietly _dtlb_catalog, scan path("`mlib'")

*-- (d) id unknown (library unreachable): the copy is found by its log -------------
erase "`mlib'/.datalib/marker"
erase "`mlib'/.datalib/catalog.csv"
erase "`mlib'/.datalib/scans.csv"
capture erase "`mlib'/.datalib/catalog.yml"
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`mlib'")
assert r(loaded) == 1
assert strpos(`"`r(source)'"', "local mirror") == 1
display as result "PASS: with the id out of reach, the per-user copy is found by the root its log names"

*-- (e) no id: the drive's network address keys the cache --------------------------
* Through the configuration pair, so the test needs no network: zDrive names
* this drive, zDriveUNC an address for it. The session cache of the address is
* cleared before and after, and the pair put back.
local _zd  `"${zDrive}"'
local _zu  `"${zDriveUNC}"'
local _drv = upper(substr("`libroot'", 1, 1))
local _rest = substr(subinstr("`libroot'", "\", "/", .), 3, .)
global DTLB_UNC_`_drv' ""
global zDrive    "`_drv':"
global zDriveUNC "//fakehost/share16c"
quietly _dtlb_catalog, scan path("`libroot'")
local uloc `"`r(loccsv)'"'
* A new name, not the root's, and the root-named copy TEST 16b used was taken
* over: removed once the keyed one was written.
assert `"`uloc'"' != `"`l_loccsv'"'
capture confirm file `"`l_loccsv'"'
assert _rc != 0
local uinfo = substr(`"`uloc'"', 1, strlen(`"`uloc'"') - 4) + ".scans.csv"
tempname uh
file open `uh' using `"`uinfo'"', read text
file read `uh' uhdr
file read `uh' urow
file close `uh'
assert strpos(`"`urow'"', ",//fakehost/share16c`_rest',") > 0
* served from it when the library holds no catalogue
erase "`libroot'/.datalib/catalog.csv"
erase "`libroot'/.datalib/scans.csv"
capture erase "`libroot'/.datalib/catalog.yml"
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
assert r(loaded) == 1
assert strpos(`"`r(source)'"', "local mirror") == 1
display as result "PASS: with no id, the network address keys the cache and is recorded in the log"

global zDrive    `"`_zd'"'
global zDriveUNC `"`_zu'"'
global DTLB_UNC_`_drv' ""
capture erase `"`uloc'"'
capture erase `"`uinfo'"'
capture erase `"`=substr(`"`uloc'"', 1, strlen(`"`uloc'"') - 4)'.yml"'
quietly _dtlb_catalog, scan path("`libroot'")

* The scratch tree under this run's folder (QATMP) is left for a standalone
* run to inspect; run_tests.do removes it. Every step above resets what it
* uses, so a rerun starts from the same state.
capture erase `"`kloc'"'
capture erase `"`kinfo'"'
capture erase `"`=substr(`"`kloc'"', 1, strlen(`"`kloc'"') - 4)'.yml"'
capture erase `"`oloc'"'
capture erase `"`=substr(`"`oloc'"', 1, strlen(`"`oloc'"') - 4)'.yml"'
capture erase `"`=substr(`"`oloc'"', 1, strlen(`"`oloc'"') - 4)'.scans.csv"'
capture frame drop dtlb_catalog

*===============================================================================
* TEST 16d — each catalogue travels with a sidecar that describes it
*===============================================================================
* 2.2.0, plan sections 4.3, 6.1 and 9 (phase C). A scan writes catalog.yml
* beside catalog.csv, and <key>.yml beside the per-user copy: the walk that
* wrote it, the machine and library, and the file's rows and bytes, every
* string quoted. The loader refuses a CSV its sidecar does not describe --
* other bytes, other rows, another walk -- and names both files; a CSV with
* no sidecar (2.1.2 and earlier) is read as before. A copy that does not read
* back is never put in place: the catalogue that was there is unchanged, no
* temporary file is left, and the scan says why (r(693)).
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 16d — sidecars: written with each catalogue, checked on every read"
display as text _dup(80) "="

capture program drop _t16d_set
program define _t16d_set
    * Replace the line of a sidecar that starts with prefix() by line().
    * first: only the first such line. A log's rows can share a stamp -- three
    * scans in one second wrote three rows with the same one, and (f), which
    * takes the newest row by its stamp, then found it three times.
    syntax , file(string) prefix(string) line(string) [first]
    tempfile out
    tempname rh wh
    file open `rh' using `"`file'"', read text
    file open `wh' using `"`out'"', write text replace
    local hit 0
    file read `rh' l
    while (r(eof)==0) {
        if (substr(`"`macval(l)'"', 1, strlen(`"`prefix'"'))==`"`prefix'"' ///
            & !("`first'"!="" & `hit'>0)) {
            file write `wh' `"`line'"' _n
            local ++hit
        }
        else file write `wh' `"`macval(l)'"' _n
        file read `rh' l
    }
    file close `rh'
    file close `wh'
    assert `hit' == 1
    copy `"`out'"' `"`file'"', replace
end

*-- (a) a scan writes both sidecars, and they describe their CSVs ---------------
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`libroot'")
local d_loc `"`r(loccsv)'"'
local d_lib "`libroot'/.datalib/catalog.csv"
local d_libyml "`libroot'/.datalib/catalog.yml"
local d_locyml = substr(`"`d_loc'"', 1, strlen(`"`d_loc'"') - 4) + ".yml"
frame dtlb_catalog: quietly count
local d_n = r(N)
frame dtlb_catalog: local d_walk = walk_id[1]
foreach f in lib loc {
    confirm file `"`d_`f'yml'"'
    _dtlb_catalog, sidecar path(`"`d_`f'yml'"')
    assert r(found) == 1
    assert `"`r(format)'"' == "1"
    assert `"`r(kind)'"' == "catalog"
    assert `"`r(walk_id)'"' == `"`d_walk'"'
    assert `"`r(host)'"' == `"`c(hostname)'"'
    assert `"`r(walk_complete)'"' == "true"
    assert real(`"`r(file_rows)'"') == `d_n'
    local sb = real(`"`r(file_bytes)'"')
    quietly checksum `"`d_`f''"'
    assert r(filelen) == `sb'
}
* every string quoted: a version or a host can never come back as a number
local q_ok 0
tempname yh
file open `yh' using `"`d_libyml'"', read text
file read `yh' yl
while (r(eof)==0) {
    if (ustrregexm(`"`yl'"', `"^datalib: "[0-9]+\.[0-9]+\.[0-9]+"$"')) local ++q_ok
    if (ustrregexm(`"`yl'"', `"^kind: "catalog"$"')) local ++q_ok
    if (ustrregexm(`"`yl'"', `"^  root: ".+"$"')) local ++q_ok
    file read `yh' yl
}
file close `yh'
assert `q_ok' == 3
* and no temporary name left beside either
local tmps : dir "`libroot'/.datalib" files "*.tmp"
assert `"`tmps'"' == ""
display as result "PASS: a scan writes catalog.yml and the per-user sidecar; walk, rows and bytes match"

*-- (b) a pair that matches loads --------------------------------------------------
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
assert r(loaded) == 1
assert `"`r(refused_csv)'"' == ""
display as result "PASS: a catalogue its sidecar describes is read"

*-- (c) a sidecar that does not describe its CSV is refused, both files named -----
* The loader reads the per-user copy first here (its stamp equals the
* library's), so that is the one whose sidecar is altered. Refused, it falls
* back to the library's pair, which is sound and the same scan (review of
* #195: it used to stop and rescan). Each case puts the sidecar back.
tempfile keepyml keeplyml0
copy `"`d_locyml'"' `"`keepyml'"', replace
copy `"`d_libyml'"' `"`keeplyml0'"', replace
local wrong = substr(`"`d_walk'"', 1, strlen(`"`d_walk'"') - 1) + cond(substr(`"`d_walk'"', -1, 1)=="X", "Y", "X")
foreach case in bytes rows walk format kind {
    copy `"`keepyml'"' `"`d_locyml'"', replace
    if ("`case'"=="bytes")  _t16d_set, file(`"`d_locyml'"') prefix("  bytes: ") line("  bytes: 1")
    if ("`case'"=="rows")   _t16d_set, file(`"`d_locyml'"') prefix("  rows: ")  line("  rows: `=`d_n'+1'")
    if ("`case'"=="walk")   _t16d_set, file(`"`d_locyml'"') prefix("walk_id: ") line(`"walk_id: "`wrong'""')
    if ("`case'"=="format") _t16d_set, file(`"`d_locyml'"') prefix("format: ")  line("format: 2")
    if ("`case'"=="kind")   _t16d_set, file(`"`d_locyml'"') prefix("kind: ")    line(`"kind: "index""')
    capture frame drop dtlb_catalog
    _dtlb_catalog, load path("`libroot'")
    local ld = r(loaded)
    local ls_ `"`r(source)'"'
    assert `ld' == 1
    assert `"`ls_'"' == "library (local mirror refused)"
    frame dtlb_catalog: quietly count
    assert r(N) == `d_n'
}
copy `"`keepyml'"' `"`d_locyml'"', replace
display as result "PASS: other bytes, rows, walk_id, format or kind in the per-user sidecar: refused, and the library's pair is read"

* Both refused: nothing is served, and the last copy tried is named, CSV and
* sidecar.
_t16d_set, file(`"`d_locyml'"') prefix("  rows: ") line("  rows: `=`d_n'+1'")
_t16d_set, file(`"`d_libyml'"') prefix("  rows: ") line("  rows: `=`d_n'+1'")
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
local ld = r(loaded)
local rc_ = `"`r(refused_csv)'"'
local ry_ = `"`r(refused_yml)'"'
local rw_ = `"`r(refused_why)'"'
copy `"`keepyml'"' `"`d_locyml'"', replace
copy `"`keeplyml0'"' `"`d_libyml'"', replace
assert `ld' == 0
* compared as paths: the loader names them normalised (forward slashes)
assert lower(subinstr(`"`rc_'"', "\", "/", .)) == lower(subinstr(`"`d_lib'"', "\", "/", .))
assert lower(subinstr(`"`ry_'"', "\", "/", .)) == lower(subinstr(`"`d_libyml'"', "\", "/", .))
assert strpos(`"`rw_'"', "rows") > 0
capture frame dtlb_catalog: describe
assert _rc != 0
display as result "PASS: both copies refused: nothing served, and the CSV and sidecar named"

*-- (d) no sidecar: a catalogue from before 2.2.0 is read as before ---------------
erase `"`d_locyml'"'
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
assert r(loaded) == 1
copy `"`keepyml'"' `"`d_locyml'"', replace
display as result "PASS: a catalogue with no sidecar is still read"

*-- (e) a write that does not read back is never put in place -----------------------
quietly checksum `"`d_lib'"'
local crc0 = r(checksum)
local len0 = r(filelen)
quietly checksum `"`d_libyml'"'
local ycrc0 = r(checksum)
* DTLB_TEST_BADCOPY truncates EVERY copy, so neither is saved: that stops a
* scan with r(603) since #235, and -deferfail- returns the r() checked here.
global DTLB_TEST_BADCOPY 1
capture frame drop dtlb_catalog
tempfile cap16d
quietly log using "`cap16d'", replace text name(cap16d)
_dtlb_catalog, scan path("`libroot'") deferfail
local s_lib = r(saved_lib)
local s_lrc = r(lib_rc)
local s_sfl = r(save_failed)
quietly log close cap16d
global DTLB_TEST_BADCOPY
assert `s_lib' == 0
assert `s_lrc' == 693
assert `s_sfl' == 1
quietly checksum `"`d_lib'"'
assert r(checksum) == `crc0' & r(filelen) == `len0'
quietly checksum `"`d_libyml'"'
assert r(checksum) == `ycrc0'
local tmps : dir "`libroot'/.datalib" files "*.tmp"
assert `"`tmps'"' == ""
local said16d 0
tempname f16d
file open `f16d' using "`cap16d'", read text
file read `f16d' l16d
while r(eof)==0 {
    if strpos(`"`macval(l16d)'"', "r(693)") local said16d 1
    file read `f16d' l16d
}
file close `f16d'
assert `said16d' == 1
display as result "PASS: a copy that does not read back leaves the old catalogue and its sidecar as they were, and says so"

capture frame drop dtlb_catalog_unsaved
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`libroot'")

*-- (f) a library copy refused falls back to this user's own copy ------------------
* As when a release before 2.2.0 rescans the library: its log then names
* another scan than the per-user copy's, so the library copy is read first,
* and its CSV no longer matches the sidecar left beside it. The per-user copy
* is served instead, and says so.
local d_libscans "`libroot'/.datalib/scans.csv"
tempfile keeplog keeplyml
copy `"`d_libscans'"' `"`keeplog'"', replace
copy `"`d_libyml'"' `"`keeplyml'"', replace
tempname sh16
file open `sh16' using `"`d_libscans'"', read text
file read `sh16' sl1
file read `sh16' sl2
file close `sh16'
local st0 = substr(`"`sl2'"', 1, strpos(`"`sl2'"', ",") - 1)
_t16d_set, file(`"`d_libscans'"') prefix(`"`st0',"') first ///
    line(`"2001-01-01T00:00:00`=substr(`"`sl2'"', strlen(`"`st0'"') + 1, .)'"')
_t16d_set, file(`"`d_libyml'"') prefix("  rows: ") line("  rows: `=`d_n'+1'")
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
local ld = r(loaded)
local lsrc `"`r(source)'"'
copy `"`keeplog'"' `"`d_libscans'"', replace
copy `"`keeplyml'"' `"`d_libyml'"', replace
assert `ld' == 1
assert `"`lsrc'"' == "local mirror (library copy refused)"
frame dtlb_catalog: quietly count
assert r(N) == `d_n'
display as result "PASS: a library copy its sidecar refuses falls back to this user's own copy, and says so"
capture frame drop dtlb_catalog

*-- (g) the CSV put in place but not reading back: said as such -----------------
* (review of #195) A verify that fails comes after the CSV was replaced, so the
* note must not say the old copy is unchanged. The per-user leg still runs.
* The next load refuses the library pair (a new CSV under the old sidecar) and
* reads this user's copy.
* The hooks name the library's CSV, not "/.datalib/" (review of #197): the
* per-user copies default to ~/.datalib/catalog_cache, whose path holds
* "/.datalib/" too, so run on its own this suite failed both legs.
global DTLB_TEST_BADVERIFY "/.datalib/catalog.csv"
capture frame drop dtlb_catalog
tempfile cap16g
quietly log using "`cap16g'", replace text name(cap16g)
_dtlb_catalog, scan path("`libroot'")
local s_lib = r(saved_lib)
local s_loc = r(saved_local)
local s_lrc = r(lib_rc)
local s_lst `"`r(lib_step)'"'
quietly log close cap16g
global DTLB_TEST_BADVERIFY
assert `s_lib' == 0
assert `s_loc' == 1
assert `s_lrc' == 693
assert `"`s_lst'"' == "verify"
local said 0
local wrongsaid 0
tempname f16g
file open `f16g' using "`cap16g'", read text
file read `f16g' l16
while r(eof)==0 {
    if strpos(`"`macval(l16)'"', "was put in place but did not read back") local said 1
    if strpos(`"`macval(l16)'"', "the copy that was there is unchanged") local wrongsaid 1
    file read `f16g' l16
}
file close `f16g'
assert `said' == 1
assert `wrongsaid' == 0
local tmps : dir "`libroot'/.datalib" files "*.tmp"
assert `"`tmps'"' == ""
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
assert r(loaded) == 1
* The per-user copy is served either way: when this scan fell in the same
* second as the last one, by equal stamps; else because its log names the
* stamp the library still carries, the scan it replaced (review of #197).
assert inlist(`"`r(source)'"', "local mirror", "local mirror (newer than the library copy)")
display as result "PASS: a CSV that does not verify after it is put in place is said as such; the per-user copy is written and served"

*-- (h) a read-back that fails is a copy that did not read back -----------------
* (review of #195) An uncaptured read used to leave the save altogether: the
* per-user copy was lost too and the temporary file stayed in the library.
capture frame drop dtlb_catalog_unsaved
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`libroot'")
quietly checksum `"`d_lib'"'
local crc0 = r(checksum)
global DTLB_TEST_NOREAD "/.datalib/catalog.csv"
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`libroot'")
local s_lib = r(saved_lib)
local s_loc = r(saved_local)
local s_lrc = r(lib_rc)
local s_src = r(save_rc)
local s_lst `"`r(lib_step)'"'
global DTLB_TEST_NOREAD
assert `s_src' == 0
assert `s_lib' == 0 & `s_lrc' == 693 & `"`s_lst'"' == "readback"
assert `s_loc' == 1
quietly checksum `"`d_lib'"'
assert r(checksum) == `crc0'
local tmps : dir "`libroot'/.datalib" files "*.tmp"
assert `"`tmps'"' == ""
display as result "PASS: a read-back that fails leaves the library pair as it was, no temporary file, and the per-user copy written"

*-- (i) without Python: the same pair, no SHA-256 -------------------------------
capture frame drop dtlb_catalog_unsaved
global DTLB_NOPYTHON 1
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`libroot'")
local s_lib = r(saved_lib)
local s_loc = r(saved_local)
global DTLB_NOPYTHON
assert `s_lib' == 1 & `s_loc' == 1
_dtlb_catalog, sidecar path(`"`d_libyml'"')
assert `"`r(file_sha256)'"' == ""
local tmps : dir "`libroot'/.datalib" files "*.tmp"
assert `"`tmps'"' == ""
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
assert r(loaded) == 1
display as result "PASS: without Python the pair is written (copy, then erase), read back and loaded"

*-- (j) a sound library pair is served as the library's ------------------------
* Equal stamps choose the per-user copy; with its CSV gone, the library's is
* the same scan, and is read (review of #195: this used to give up).
erase `"`d_loc'"'
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
assert r(loaded) == 1
assert `"`r(source)'"' == "library"
quietly _dtlb_catalog, scan path("`libroot'")
display as result "PASS: with the per-user CSV gone, the library's pair is served as the library's"

*-- (k) datalib list names both files when it refuses a saved catalogue ---------
* Both sidecars altered, so nothing is served; datalib list says why, naming
* the CSV and its sidecar, and scans again, which rewrites both.
_t16d_set, file(`"`d_locyml'"') prefix("  rows: ") line("  rows: 1")
_t16d_set, file(`"`d_libyml'"') prefix("  rows: ") line("  rows: 1")
capture frame drop dtlb_catalog
global dtlb_list_root ""
tempfile cap16k
quietly log using "`cap16k'", replace text name(cap16k)
datalib_list, root("`libroot'")
quietly log close cap16k
local said 0
local named 0
tempname f16k
file open `f16k' using "`cap16k'", read text
file read `f16k' l16
while r(eof)==0 {
    if strpos(`"`macval(l16)'"', "does not match its sidecar") local said 1
    * the log wraps a long path, so its start is what is matched
    if strpos(`"`macval(l16)'"', "/.datalib/cata") local ++named
    file read `f16k' l16
}
file close `f16k'
assert `said' == 1
* both files: the CSV and its sidecar (review of #197: >= 1 passed on one)
assert `named' >= 2
_dtlb_catalog, sidecar path(`"`d_libyml'"')
assert real(`"`r(file_rows)'"') == `d_n'
display as result "PASS: datalib list says a saved catalogue was refused, names its sidecar, and the rescan rewrites the pair"
capture frame drop dtlb_catalog
capture frame drop dtlb_catalog_unsaved
global dtlb_list_root ""

* The checks below call the catalogue's helpers, which are private to its
* ado-file: -run- defines them where this file can reach them. Every program
* the file defines is dropped first, so a session that ran it already does
* not stop on r(110). The commands then in use are the same file's.
* The names are read with Mata: the file's lines hold unbalanced quotes,
* which a macro cannot carry.
findfile _dtlb_catalog.ado
local _catfn `"`r(fn)'"'
mata:
_catl = cat(st_local("_catfn"))
_catp = J(1, 0, "")
for (_i = 1; _i <= rows(_catl); _i++) {
    if (regexm(_catl[_i], "^program define ([A-Za-z0-9_]+)")) _catp = _catp, regexs(1)
}
st_local("_catprogs", invtokens(_catp))
mata drop _catl _catp _i
end
assert wordcount("`_catprogs'") > 20
foreach _p of local _catprogs {
    capture program drop `_p'
}
quietly run `"`_catfn'"'

*-- (l) a sidecar value holding $name is written as it came in ------------------
* (review of #197) _dtlb_catalog_yq quotes every string of the sidecar. With
* macval() on its first line only, a value holding a global's name was
* expanded on the second and third: C:/lib$dtlbqa/x was written as
* C:/libEXPANDED/x. (A LIBRARY PATH holding $name stops datalib before the
* sidecar -- measured 14 Dec 2026, the scan reads the folder as expanded --
* while a $ before a separator, as in an admin share \\server\d$\lib, is
* never expanded by Stata.)
global dtlbqa "EXPANDED"
local yv `"C:/a"b\$dtlbqa/x"'
_dtlb_catalog_yq yq_ `"`macval(yv)'"'
global dtlbqa
local yw `""C:/a\"b\$dtlbqa/x""'
assert `"`macval(yq_)'"' == `"`macval(yw)'"'
display as result "PASS: a sidecar value holding a global's name or a quote is written as it came in"

*-- (m) a root with a leading slash is absolute ----------------------------------
* (review of #206) The test was a drive letter or //, so /srv/lib -- every
* root on macOS and Linux -- was put under the working directory.
_dtlb_catalog_cachedirs, root("/srv/lib")
assert `"`r(root)'"' == "/srv/lib"
assert `"`r(libcsv)'"' == "/srv/lib/.datalib/catalog.csv"
_dtlb_catalog_cachedirs, root("rel/lib")
assert `"`r(root)'"' == subinstr(`"`c(pwd)'"', "\", "/", .) + "/rel/lib"
display as result "PASS: a root with a leading slash is absolute; a relative one is put under the working directory"

*-- (n) the per-user note is worded from the step that failed -------------------
* (review of #197) A per-user CSV put in place that then did not verify was
* reported as "could not be written", and the note said the next call would
* scan again -- while the library's copy, saved, is the one read next. The
* paragraph is read on one line: linesize 255 for the capture.
local d_locbase = substr(`"`d_loc'"', strrpos(subinstr(`"`d_loc'"', "\", "/", .), "/") + 1, .)
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`libroot'")
sleep 1100
local _ls16 = c(linesize)
set linesize 255
global DTLB_TEST_BADVERIFY `"`d_locbase'"'
capture frame drop dtlb_catalog
tempfile cap16n
quietly log using "`cap16n'", replace text name(cap16n)
_dtlb_catalog, scan path("`libroot'")
local s_lib = r(saved_lib)
local s_loc = r(saved_local)
local s_lst `"`r(loc_step)'"'
quietly log close cap16n
global DTLB_TEST_BADVERIFY
set linesize `_ls16'
assert `s_lib' == 1 & `s_loc' == 0
assert `"`s_lst'"' == "verify"
local said 0
local instead 0
local wrongsaid 0
tempname f16n
file open `f16n' using "`cap16n'", read text
file read `f16n' l16
while r(eof)==0 {
    if strpos(`"`macval(l16)'"', "was put in place but did not read back as written") local said 1
    if strpos(`"`macval(l16)'"', "reads the copy beside the library instead") local instead 1
    if strpos(`"`macval(l16)'"', "could not be written") local wrongsaid 1
    file read `f16n' l16
}
file close `f16n'
assert `said' == 1
assert `instead' == 1
assert `wrongsaid' == 0
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
assert r(loaded) == 1
assert `"`r(source)'"' == "library"
display as result "PASS: a per-user copy that does not verify is said as such, and the library's copy, saved, is read next"
capture frame drop dtlb_catalog
capture frame drop dtlb_catalog_unsaved
quietly _dtlb_catalog, scan path("`libroot'")

*-- (o) a newer per-user copy is served while the library holds the scan it replaced --
* (review of #197) A scan that cannot write the library's copy -- a share
* this user may only read -- still writes this user's, and its log names the
* stamp the library carried then (replaces). While the library still carries
* it, this user's copy, the newer, is served: it used to be the library's
* older one, while the scan's note said the new scan was in use. Once anyone
* rescans the library, its stamp moves on and it is served again. Stamps are
* to the second, hence the pauses.
_dtlb_catalog_readstamp, file("`libroot'/.datalib/scans.csv")
local st_o1 `"`r(stamp)'"'
sleep 1100
global DTLB_TEST_NOREAD "/.datalib/catalog.csv"
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`libroot'")
local s_lib = r(saved_lib)
local s_loc = r(saved_local)
global DTLB_TEST_NOREAD
assert `s_lib' == 0 & `s_loc' == 1
_dtlb_catalog_readstamp, file("`libroot'/.datalib/scans.csv")
assert `"`r(stamp)'"' == `"`st_o1'"'
capture frame drop dtlb_catalog
capture frame drop dtlb_catalog_unsaved
_dtlb_catalog, load path("`libroot'")
local ld = r(loaded)
local lsrc `"`r(source)'"'
local lst `"`r(stamp)'"'
assert `ld' == 1
assert `"`lsrc'"' == "local mirror (newer than the library copy)"
assert `"`lst'"' > `"`st_o1'"'
frame dtlb_catalog: quietly count
assert r(N) == `d_n'
display as result "PASS: a per-user copy newer than the library's, which still holds the scan it replaced, is served and says so"

* Another user rescans the library. This user's copy is not rewritten -- its
* leg is failed here to stand for that -- so the library's is now the newer.
sleep 1100
global DTLB_TEST_NOREAD `"`d_locbase'"'
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`libroot'")
local s_lib = r(saved_lib)
local s_loc = r(saved_local)
global DTLB_TEST_NOREAD
assert `s_lib' == 1 & `s_loc' == 0
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`libroot'")
assert r(loaded) == 1
assert `"`r(source)'"' == "library"
display as result "PASS: once the library is rescanned, its copy is served again"
capture frame drop dtlb_catalog
capture frame drop dtlb_catalog_unsaved
quietly _dtlb_catalog, scan path("`libroot'")
capture frame drop dtlb_catalog

*===============================================================================
* TEST 12b — the three shapes of the marker, and who may change one
*===============================================================================
* Libraries built before 1.15.1 carry .datalib as a FILE. A reader has to keep
* recognising it or those libraries stop resolving. A scan must NOT convert it
* -- a library the scan did not create is not its to restructure -- so it
* reports the case and keeps the catalogue in the local mirror. Conversion
* belongs to the one command that owns the library it is writing, through
* __dtlb_libdir's -create-, and it keeps the marker's content. Asserted on a
* scratch tree, and so is the third shape: a hand-made .datalib/ with nothing
* in it.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 12b — legacy marker file: recognised, left alone by a scan, converted on request"
display as text _dup(80) "="

local t12 "`QATMP'/dltest12"
capture mkdir "`t12'"
local oldlib "`t12'/oldlib"
capture erase "`oldlib'/.datalib/marker"
capture erase "`oldlib'/.datalib/catalog.csv"
capture erase "`oldlib'/.datalib/scans.csv"
capture erase "`oldlib'/.datalib/catalog.yml"
capture rmdir "`oldlib'/.datalib"
capture erase "`oldlib'/.datalib"
capture mkdir "`oldlib'"
tempname lh
file open `lh' using "`oldlib'/.datalib", write replace text
file write `lh' "# marker written the old way" _n
file write `lh' "demo: true" _n
file close `lh'

* (a) read: the file alone makes it a library, and its flags are read
_dl_islib "`oldlib'"
assert r(islib) == 1
_dl_isdemo "`oldlib'"
assert r(demo) == 1
display as result "PASS: a .datalib FILE still marks a library and still carries its flags"

* (b) a scan leaves it as it found it: no folder, no shared catalogue -- and
*     SAYS SO, and still serves the reader from the per-user mirror.
*
* ALL THREE ARE ASSERTED, and the first two were not. The first cut of this
* test checked only that nothing had been restructured, then announced "the
* scan reported the file-form marker" -- which was false on the tree it
* passed on: the note was written under -capture- and printed to nobody. A
* PASS line is a claim, and an unasserted claim is how a defect ships green.
* The note is read out of a captured log, the way T10a reads its own.
capture mkdir "`oldlib'/XAA"
capture mkdir "`oldlib'/XAA/XAA_2015_XHS"
capture mkdir "`oldlib'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
capture frame drop dtlb_catalog

tempfile cap12b
quietly log using "`cap12b'", replace text name(cap12b)
_dtlb_catalog, scan path("`oldlib'")
quietly log close cap12b

* MATCHED ON TOKENS THAT CANNOT WRAP. The note is a {p} paragraph, so Stata
* rewraps it to the log width and the break lands wherever the library path
* leaves it -- here between "keeps its marker as" and "a FILE named". A
* strpos for the whole phrase therefore failed against a note that HAD been
* printed, which is the same class of mistake as the PASS line this test is
* fixing. "Note:" and ".datalib/marker" carry no spaces, so no rewrap can
* split them: the first proves the note was emitted (the scan's other note,
* about yaml_read, is lower-case), the second that it still says what to do
* about it.
local said12 = 0
local told12 = 0
tempname f12
file open `f12' using "`cap12b'", read text
file read `f12' l12
while r(eof)==0 {
    if strpos(`"`macval(l12)'"', "Note:")           local said12 = `said12' + 1
    if strpos(`"`macval(l12)'"', ".datalib/marker") local told12 = `told12' + 1
    file read `f12' l12
}
file close `f12'
assert `said12' > 0
assert `told12' > 0

mata: st_local("isdir12", strofreal(direxists(st_local("oldlib") + "/.datalib")))
assert "`isdir12'" == "0"
capture confirm file "`oldlib'/.datalib"
assert _rc == 0
capture confirm file "`oldlib'/.datalib/catalog.csv"
assert _rc != 0
_dl_isdemo "`oldlib'"
assert r(demo) == 1
display as result "PASS: the scan said why the shared copy was skipped, and did not restructure the library"

* The other half of that contract: the reader is not left without a
* catalogue. Read into locals before asserting -- r() does not survive an
* intervening command, which is recorded at T10a and is why that test reads
* its own r() the same way.
capture frame drop dtlb_catalog
_dtlb_catalog, load path("`oldlib'")
local loaded12 = r(loaded)
local src12 `"`r(source)'"'
assert `loaded12' == 1
assert strpos(`"`src12'"', "local mirror") > 0
display as result "PASS: the per-user mirror still serves the catalogue (source: `src12')"

* (c) conversion on request keeps the content and makes room for the catalogue
__dtlb_libdir, root("`oldlib'") create
assert r(ok) == 1
assert r(migrated) == 1
mata: st_local("isdir12", strofreal(direxists(st_local("oldlib") + "/.datalib")))
assert "`isdir12'" == "1"
capture confirm file "`oldlib'/.datalib/marker"
assert _rc == 0
_dl_isdemo "`oldlib'"
assert r(demo) == 1
capture frame drop dtlb_catalog
_dtlb_catalog, scan path("`oldlib'")
capture confirm file "`oldlib'/.datalib/catalog.csv"
assert _rc == 0
display as result "PASS: __dtlb_libdir converted the file into .datalib/marker, content kept, and the next scan cached beside it"

* (d) a hand-made .datalib/ with no marker file is a library with no flags
local bare "`t12'/barelib"
capture mkdir "`bare'"
capture mkdir "`bare'/.datalib"
_dl_islib "`bare'"
assert r(islib) == 1
* -not- 1, rather than ==0: with no marker to read, _dl_isdemo exits before
* returning r(readonly) at all, so the guarantee on offer is "deposits are
* not refused here", not "a zero was written down". Asserting ==0 would
* fail against correct behaviour, and asserting nothing would leave the PASS
* line below claiming something no check covers.
_dl_isdemo "`bare'"
assert r(demo) == 0
assert r(readonly) != 1
display as result "PASS: an empty .datalib/ marks a library, and reads as neither demo nor read-only"

capture erase "`oldlib'/.datalib/marker"
capture erase "`oldlib'/.datalib/catalog.csv"
capture erase "`oldlib'/.datalib/scans.csv"
capture erase "`oldlib'/.datalib/catalog.yml"
capture rmdir "`oldlib'/.datalib"
capture rmdir "`oldlib'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
capture rmdir "`oldlib'/XAA/XAA_2015_XHS"
capture rmdir "`oldlib'/XAA"
capture rmdir "`oldlib'"
capture rmdir "`bare'/.datalib"
capture rmdir "`bare'"
capture rmdir "`t12'"
capture frame drop dtlb_catalog

*===============================================================================
* TEST 12c — a scan records what an archive holds; it never makes one
*===============================================================================
* REGRESSION, and the defect was durable. Creating <root>/.datalib is exactly
* what makes _dl_islib call a directory a library, and the writer created it
* unconditionally -- so scanning ANY directory promoted it, permanently, and
* the mirror the scan also leaves kept it listed as a library in
* -datalib config, list- from then on. Found on a live machine, where
* C:/Users/<user>/.config was listed with state "ok" because something had
* once been pointed at it. A mistyped path did not merely fail; it changed
* what the directory WAS.
*
* Both directions are asserted, because a fix that stopped writing anywhere
* would pass the first half and break the product.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 12c — a scan does not promote a directory to a library"
display as text _dup(80) "="

local t12c "`QATMP'/dltest12c"
capture mkdir "`t12c'"
local plain "`t12c'/notalibrary"
capture erase "`plain'/somefile.txt"
capture rmdir "`plain'/.datalib"
capture rmdir "`plain'"
capture mkdir "`plain'"
tempname ph
file open `ph' using "`plain'/somefile.txt", write replace text
file write `ph' "not a library" _n
file close `ph'

_dl_islib "`plain'"
assert r(islib) == 0

capture frame drop dtlb_catalog
_dtlb_catalog, scan path("`plain'")

mata: st_local("mk12c", strofreal(direxists(st_local("plain") + "/.datalib")))
assert "`mk12c'" == "0"
_dl_islib "`plain'"
assert r(islib) == 0
display as result "PASS: scanning an ordinary folder wrote nothing into it and left it not-a-library"

* ...and the product still works: a directory that IS a library, by name
* alone and with nothing in it yet, still gets its shared catalogue.
local named "`t12c'/datalib"
capture erase "`named'/.datalib/catalog.csv"
capture erase "`named'/.datalib/scans.csv"
capture erase "`named'/.datalib/catalog.yml"
capture rmdir "`named'/.datalib"
capture rmdir "`named'"
capture mkdir "`named'"
_dl_islib "`named'"
assert r(islib) == 1
capture frame drop dtlb_catalog
_dtlb_catalog, scan path("`named'")
mata: st_local("mk12d", strofreal(direxists(st_local("named") + "/.datalib")))
assert "`mk12d'" == "1"
display as result "PASS: a directory that is already a library still gets its shared catalogue"

capture erase "`plain'/somefile.txt"
capture rmdir "`plain'"
capture erase "`named'/.datalib/catalog.csv"
capture erase "`named'/.datalib/scans.csv"
capture erase "`named'/.datalib/catalog.yml"
capture rmdir "`named'/.datalib"
capture rmdir "`named'"
capture rmdir "`t12c'"
capture frame drop dtlb_catalog

*===============================================================================
* TEST 12e — a catalogue that could not be saved says so, and can still be kept
*===============================================================================
* REGRESSION (2.1.1). On a read-only L: (JP, 12 Dec 2026) -datalib- printed
* "Inventory: just scanned" and nothing else, while the shared catalogue had
* not been written. The writer recorded saved_lib==0; no caller read it, and
* the callers that users reach -- datalib list, the datalib search -- run the
* scan under -capture- / -capture quietly-, which would have swallowed a note
* anyway.
*
* A read-only drive cannot be made portably from a do-file, so the export is
* made to fail the way it fails there: a DIRECTORY sits where the file must
* go, and -export delimited ..., replace- returns an error. Same for the
* per-user copy, at the path the scan itself reports in r(loccsv).
*
* Asserted: the words (from captured logs, on tokens that cannot wrap), the
* r() a caller relies on, that the recovery line the note prints really
* writes a readable catalogue, that the search path keeps the frame it names
* after dropping its own, and that a clean rescan clears the leftover frame.
*
* THE RULE SINCE #235. One copy that fails is a Warning naming it, and the
* scan goes on: the other copy is in place, so there is no frame to keep and
* no export line. Only when NEITHER copy is saved is the catalogue kept in
* dtlb_catalog_unsaved, and the scan then stops with r(603) after the note --
* or, under -deferfail-, returns r(save_failed) for a caller that captured it.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 12e — a failed save is said, with the way to keep the catalogue"
display as text _dup(80) "="

local t12e "`QATMP'/dltest12e"
local lib12e "`t12e'/datalib"
capture rmdir "`lib12e'/.datalib/catalog.csv"
capture erase "`lib12e'/.datalib/scans.csv"
capture erase "`lib12e'/.datalib/catalog.yml"
capture rmdir "`lib12e'/.datalib"
capture rmdir "`lib12e'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
capture rmdir "`lib12e'/XAA/XAA_2015_XHS"
capture rmdir "`lib12e'/XAA"
capture rmdir "`lib12e'"
capture erase "`t12e'/alt/catalog.csv"
capture rmdir "`t12e'/alt"
capture rmdir "`t12e'"
capture mkdir "`t12e'"
capture mkdir "`lib12e'"
capture mkdir "`lib12e'/XAA"
capture mkdir "`lib12e'/XAA/XAA_2015_XHS"
capture mkdir "`lib12e'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
capture mkdir "`lib12e'/.datalib"
capture mkdir "`lib12e'/.datalib/catalog.csv"
mata: st_local("blk12e", strofreal(direxists(st_local("lib12e") + "/.datalib/catalog.csv")))
assert "`blk12e'" == "1"

* (a) direct scan: the shared copy fails, the local one is written
capture frame drop dtlb_catalog
capture frame drop dtlb_catalog_unsaved
tempfile cap12e
quietly log using "`cap12e'", replace text name(cap12e)
_dtlb_catalog, scan path("`lib12e'")
local e_slib  = r(saved_lib)
local e_sloc  = r(saved_local)
local e_note  = r(save_note)
local e_librc = r(lib_rc)
local e_unsv  `"`r(unsaved)'"'
local e_loc   `"`r(loccsv)'"'
local e_nv    = r(n_versions)
local e_fail  = r(save_failed)
quietly log close cap12e

assert `e_slib' == 0
assert `e_sloc' == 1
assert `e_note' == 1
assert `e_librc' != 0
assert `e_fail' == 0
assert `"`e_unsv'"' == ""
assert `e_nv' == 1
capture frame dtlb_catalog_unsaved: describe, short
assert _rc != 0

local said12e = 0
local keep12e = 0
tempname f12e
file open `f12e' using "`cap12e'", read text
file read `f12e' l12e
while r(eof)==0 {
    if strpos(`"`macval(l12e)'"', "Warning:")             local said12e = `said12e' + 1
    if strpos(`"`macval(l12e)'"', "dtlb_catalog_unsaved") local keep12e = `keep12e' + 1
    file read `f12e' l12e
}
file close `f12e'
assert `said12e' > 0
assert `keep12e' == 0
display as result "PASS: a shared copy that could not be written is a warning; with the own copy saved, nothing is kept or offered for export"

* (c) through the datalib search, which reads the saved catalogue first
*     (#231) and walks only without one: with this user's copy erased and the
*     library's blocked there is none, so it walks, and the warning still
*     reaches the user through -capture quietly-.
local e_logs = subinstr(`"`e_loc'"', ".csv", ".scans.csv", 1)
capture erase `"`e_loc'"'
capture erase `"`=substr(`"`e_loc'"', 1, strlen(`"`e_loc'"') - 4)'.yml"'
capture erase `"`e_logs'"'
local keepdl `"${datalib}"'
global datalib "`lib12e'"
capture frame drop dtlb_catalog_unsaved
tempfile cap12e2
quietly log using "`cap12e2'", replace text name(cap12e2)
capture noisily datalib, country(XAA)
local rc12e = _rc
quietly log close cap12e2
global datalib `"`keepdl'"'
assert `rc12e' == 0
local said12e2 = 0
file open `f12e' using "`cap12e2'", read text
file read `f12e' l12e
while r(eof)==0 {
    if strpos(`"`macval(l12e)'"', "Warning:")             local said12e2 = `said12e2' + 1
    file read `f12e' l12e
}
file close `f12e'
assert `said12e2' > 0
capture frame dtlb_catalog_unsaved: describe, short
assert _rc != 0
display as result "PASS: datalib's quiet scan still says it; with the own copy saved there is no frame to keep"

* (d) the per-user copy fails too, so NO copy is saved: both warnings, the
*     catalog_cache setting named, the frame kept and its export line printed,
*     and the scan stops with r(603) -- the 2.2.x scan returned rc 0 here
capture erase `"`e_loc'"'
capture erase `"`=substr(`"`e_loc'"', 1, strlen(`"`e_loc'"') - 4)'.yml"'
capture erase `"`e_logs'"'
capture mkdir `"`e_loc'"'
mata: st_local("blk12e2", strofreal(direxists(st_local("e_loc"))))
assert "`blk12e2'" == "1"
capture frame drop dtlb_catalog
capture frame drop dtlb_catalog_unsaved
tempfile cap12e3
quietly log using "`cap12e3'", replace text name(cap12e3)
capture noisily _dtlb_catalog, scan path("`lib12e'")
local e_rc4 = _rc
quietly log close cap12e3
assert `e_rc4' == 603
local warn12e = 0
local env12e = 0
local keep12e = 0
file open `f12e' using "`cap12e3'", read text
file read `f12e' l12e
while r(eof)==0 {
    if strpos(`"`macval(l12e)'"', "Warning:")             local warn12e = `warn12e' + 1
    if strpos(`"`macval(l12e)'"', "catalog_cache")        local env12e = `env12e' + 1
    if strpos(`"`macval(l12e)'"', "dtlb_catalog_unsaved") local keep12e = `keep12e' + 1
    file read `f12e' l12e
}
file close `f12e'
assert `warn12e' >= 2
assert `env12e' > 0
assert `keep12e' > 0
display as result "PASS: no copy saved is two warnings, the setting to change, the frame named, and r(603)"

* (d') -deferfail-: the same scan returns rc 0 and r(save_failed) to a caller
*      that captures it, so the caller can say it and stop on its own
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`lib12e'") deferfail
assert r(save_failed) == 1
assert r(saved_local) == 0 & r(saved_lib) == 0
assert r(loc_rc) != 0
assert `"`r(unsaved)'"' == "dtlb_catalog_unsaved"
display as result "PASS: under deferfail the unsaved scan returns rc 0 and r(save_failed) = 1"

* (b) the recovery line the note prints really writes a usable catalogue
capture frame dtlb_catalog_unsaved: describe, short
assert _rc == 0
frame dtlb_catalog_unsaved: quietly count
assert r(N) == `e_nv'
capture mkdir "`t12e'/alt"
frame dtlb_catalog_unsaved: export delimited using "`t12e'/alt/catalog.csv", replace
capture frame drop t12e_back
frame create t12e_back
frame t12e_back: quietly import delimited using "`t12e'/alt/catalog.csv", clear varnames(1)
frame t12e_back: quietly count
assert r(N) == `e_nv'
frame t12e_back: confirm variable country year survey version relpath walk_id
frame drop t12e_back
display as result "PASS: the frame the note names exports to another folder and reads back"

* (d'') the callers that capture the scan stop with r(603) too, after the
*       note: datalib list (leaving no session key), and the datalib search
capture frame drop dtlb_catalog
capture noisily datalib list, library("`lib12e'") rescan
local e_rc5 = _rc
assert `e_rc5' == 603
assert `"${dtlb_list_root}"' == ""
global datalib "`lib12e'"
capture noisily datalib, country(XAA)
local e_rc6 = _rc
global datalib `"`keepdl'"'
assert `e_rc6' == 603
display as result "PASS: datalib list and the datalib search stop with r(603) when no copy is saved"

* (e) once both can be written, a rescan is silent and clears the leftover
capture rmdir `"`e_loc'"'
capture rmdir "`lib12e'/.datalib/catalog.csv"
capture frame drop dtlb_catalog
_dtlb_catalog, scan path("`lib12e'")
local e_note3 = r(save_note)
local e_slib3 = r(saved_lib)
assert `e_note3' == 0
assert `e_slib3' == 1
capture frame dtlb_catalog_unsaved: describe, short
assert _rc != 0
display as result "PASS: a clean rescan says nothing and drops the leftover frame"

* leave nothing behind: the scratch tree, and this tree's per-user mirror
* (the registry lists every *.scans.csv in the cache as a library)
capture erase `"`e_loc'"'
capture erase `"`=substr(`"`e_loc'"', 1, strlen(`"`e_loc'"') - 4)'.yml"'
capture erase `"`e_logs'"'
capture erase "`lib12e'/.datalib/catalog.csv"
capture erase "`lib12e'/.datalib/scans.csv"
capture erase "`lib12e'/.datalib/catalog.yml"
capture rmdir "`lib12e'/.datalib"
capture rmdir "`lib12e'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
capture rmdir "`lib12e'/XAA/XAA_2015_XHS"
capture rmdir "`lib12e'/XAA"
capture rmdir "`lib12e'"
capture erase "`t12e'/alt/catalog.csv"
capture rmdir "`t12e'/alt"
capture rmdir "`t12e'"
capture frame drop dtlb_catalog
capture frame drop dtlb_catalog_unsaved

*===============================================================================
* TEST 12h — where the per-user copies go, and the folder datalib 2.1 used
*===============================================================================
* 2.2.0 moved the per-user copies out of ~/.config/datalib_cache. In order:
* the session global $datalib_catalog_cache, then catalog_cache: in the
* user's block of datalib_config.yml, then ~/.datalib/catalog_cache. The 2.1
* folder is still read, a save moves its library's copy out of it, and
* clearcache empties it.
*
* THE OPERATOR'S FOLDERS ARE NEVER TOUCHED. qa/_qa_scratch.do already points
* both folders into the run's scratch; this test points them at its own
* subfolders and puts the run's values back at the end. cfgfile() reads a
* fixture configuration instead of the operator's.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 12h — the per-user cache folder: session, config, default; the 2.1 folder"
display as text _dup(80) "="

local t12h "`QATMP'/dltest12h"
capture python: import shutil; shutil.rmtree(r"`t12h'", ignore_errors=True)
capture mkdir "`t12h'"
local keepcc `"${datalib_catalog_cache}"'
local keepod `"${DTLB_CC_OLDDIR}"'

* a fixture configuration: the key in the user's block, and a library alias
* of the same name one level down, which must not be taken for it
local u12h "`c(username)'"
tempname h12h
file open `h12h' using "`t12h'/cfg.yml", write text replace
file write `h12h' "`u12h':" _n
file write `h12h' `"  datalib: "X:/nowhere""' _n
file write `h12h' "  libraries:" _n
file write `h12h' `"    catalog_cache: "`t12h'/alias""' _n
file write `h12h' `"  catalog_cache: "`t12h'/cfg"   # a comment"' _n
file close `h12h'
file open `h12h' using "`t12h'/cfg2.yml", write text replace
file write `h12h' "`u12h':" _n
file write `h12h' "  libraries:" _n
file write `h12h' `"    catalog_cache: "`t12h'/alias""' _n
file close `h12h'

* (a) the session global outranks a configured folder
global datalib_catalog_cache "`t12h'/sess"
_dtlb_catalog, cachedir cfgfile("`t12h'/cfg.yml")
assert "`r(src)'" == "session"
assert `"`r(dir)'"' == "`t12h'/sess"
display as result "PASS: the session global outranks the configuration"

* (b) the configured folder, from the user's own block only
global datalib_catalog_cache
_dtlb_catalog, cachedir cfgfile("`t12h'/cfg.yml")
assert "`r(src)'" == "config"
assert `"`r(dir)'"' == "`t12h'/cfg"
display as result "PASS: catalog_cache: in the user's block is read, quotes and comment stripped"

* (c) nothing configured: the default, under datalib's per-user home
_dtlb_catalog, cachedir cfgfile("`t12h'/cfg2.yml")
assert "`r(src)'" == "default"
assert substr(`"`r(dir)'"', -23, .) == "/.datalib/catalog_cache"
display as result "PASS: an alias called catalog_cache is not the setting; the default is ~/.datalib/catalog_cache"

* (d) the 2.1 folder: a copy left there is listed, and the next save moves it
global datalib_catalog_cache "`t12h'/new"
global DTLB_CC_OLDDIR "`t12h'/old"
local lib12h "`t12h'/lib"
capture mkdir "`lib12h'"
capture mkdir "`lib12h'/XAA"
capture mkdir "`lib12h'/XAA/XAA_2015_XHS"
capture mkdir "`lib12h'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
capture mkdir "`lib12h'/.datalib"
capture frame drop dtlb_catalog
_dtlb_catalog, scan path("`lib12h'")
local h_loc `"`r(loccsv)'"'
assert substr(`"`h_loc'"', 1, strlen("`t12h'/new/")) == "`t12h'/new/"
local h_log = subinstr(`"`h_loc'"', ".csv", ".scans.csv", 1)
local h_base = substr(`"`h_loc'"', strlen("`t12h'/new/") + 1, .)
local h_lbase = subinstr(`"`h_base'"', ".csv", ".scans.csv", 1)
capture mkdir "`t12h'/old"
copy `"`h_loc'"' "`t12h'/old/`h_base'", replace
copy `"`h_log'"' "`t12h'/old/`h_lbase'", replace
erase `"`h_loc'"'
erase `"`h_log'"'
display as result "PASS: a scan writes its copy into the folder in use"

_dtlb_catalog, registry
assert r(n_oldfiles) == 2
local h_root = lower(subinstr("`lib12h'", "\", "/", .))
frame dtlb_registry: quietly count if lower(subinstr(root, "\", "/", .)) == "`h_root'"
assert r(N) == 1
display as result "PASS: a copy left in the 2.1 folder is still listed"

capture frame drop dtlb_catalog
_dtlb_catalog, scan path("`lib12h'")
capture confirm file `"`h_loc'"'
assert _rc == 0
capture confirm file "`t12h'/old/`h_base'"
assert _rc != 0
capture confirm file "`t12h'/old/`h_lbase'"
assert _rc != 0
display as result "PASS: the next save moves the library's copy out of the 2.1 folder"

* (e) clearcache empties both folders, files only
capture mkdir "`t12h'/new/index"
tempname h12i
file open `h12i' using "`t12h'/new/index/keep.txt", write text replace
file write `h12i' "kept" _n
file close `h12i'
file open `h12i' using "`t12h'/old/stale.csv", write text replace
file write `h12i' "x" _n
file close `h12i'
_dtlb_catalog, clearcache
assert `"`r(olddir)'"' == "`t12h'/old"
local left : dir "`t12h'/new" files "*"
assert `"`left'"' == ""
local left : dir "`t12h'/old" files "*"
assert `"`left'"' == ""
capture confirm file "`t12h'/new/index/keep.txt"
assert _rc == 0
display as result "PASS: clearcache empties both folders and leaves subfolders alone"

* (f) #214: a per-user folder whose parents do not exist yet is made, parents
* and all. 2.2.0 ran -capture mkdir- on the folder alone: on a machine with no
* ~/.datalib it failed silently and the copy was never kept (r(603)). The
* gate's scratch folder always existed, which is why no test saw it.
global datalib_catalog_cache "`t12h'/deep/a/b"
capture frame drop dtlb_catalog
_dtlb_catalog, scan path("`lib12h'")
local f_sloc  = r(saved_local)
local f_locrc = r(loc_rc)
local f_loc   `"`r(loccsv)'"'
assert `f_sloc' == 1
assert `f_locrc' == 0
assert substr(`"`f_loc'"', 1, strlen("`t12h'/deep/a/b/")) == "`t12h'/deep/a/b/"
confirm file `"`f_loc'"'
display as result "PASS: the catalogue's per-user copy is saved under parents that did not exist (#214)"

local lib12f "`t12h'/libf"
quietly datalib_makelib, path("`lib12f'") families(qa) seed(7) replace
global datalib_catalog_cache "`t12h'/deep2/c"
tempfile cap12f
quietly log using "`cap12f'", replace text name(cap12f)
datalib_index, root("`lib12f'") clear maxnodes(5000)
local f_isloc = r(saved_local)
local f_iloc  `"`r(loccsv)'"'
quietly log close cap12f
assert `f_isloc' == 1
assert substr(`"`f_iloc'"', 1, strlen("`t12h'/deep2/c/index/")) == "`t12h'/deep2/c/index/"
confirm file `"`f_iloc'"'
display as result "PASS: the index's per-user copy is saved under parents that did not exist (#214)"

global datalib_catalog_cache `"`keepcc'"'
global DTLB_CC_OLDDIR `"`keepod'"'
capture frame drop dtlb_catalog
capture frame drop dtlb_registry
capture python: import shutil; shutil.rmtree(r"`t12h'", ignore_errors=True)

*===============================================================================
* TEST 12d — the yaml capability is a VERSION question, not a presence one
*===============================================================================
* -capture which yaml_read- asks whether a file exists. The failure it cannot
* see is an OLD yaml that answers every call at rc 0 and answers wrongly:
* against 1.9.2 the 2.x frame() calls left producer and license empty and put
* every value in the file into the modules column, and that reached the shared
* catalogue beside the library. A plausible wrong value is worse than an
* absent one, so the probe now carries a floor.
*
* The old yaml is SIMULATED -- a stub carrying only a *! stamp, put first on
* the ado-path. Installing a real 1.9.2 to test this would leave the machine
* running it.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 12d — yaml capability carries a version floor"
display as text _dup(80) "="

* the yaml actually installed must read as usable, or the rest is meaningless
__dtlb_yamlver
local realver `"`r(version)'"'
assert r(found) == 1
assert r(usable) == 1
display as result "PASS: the installed yaml (`realver') reads as usable"

local t12d "`QATMP'/dltest12d"
capture mkdir "`t12d'"
capture mkdir "`t12d'/y"
tempname yh
file open `yh' using "`t12d'/y/yaml_read.ado", write replace text
file write `yh' "*! v 1.9.2   22Feb2026" _n
file write `yh' "program define yaml_read" _n
file write `yh' "end" _n
file close `yh'

adopath ++ "`t12d'/y"
__dtlb_yamlver
assert r(found)  == 1
assert r(usable) == 0
assert "`r(version)'" == "1.9.2"
display as result "PASS: an older yaml is FOUND but not usable, and names its version"

* the version must survive to the caller: it read empty once, because the
* first cut captured a log and a log was already open here.
assert "`r(version)'" != ""
adopath - "`t12d'/y"

* THREE ANSWERS, NOT TWO. A yaml that is present but carries no stamp this
* can read is neither absent nor a known-old version, and saying "" for it
* put a hole in the note -- "yaml  is older than 2.0.0". It reports
* "unknown", stays unusable, and the caller says why. (Copilot, PR #147.)
capture mkdir "`t12d'/ns"
tempname nh
file open `nh' using "`t12d'/ns/yaml_read.ado", write replace text
file write `nh' "program define yaml_read" _n
file write `nh' "end" _n
file close `nh'
adopath ++ "`t12d'/ns"
__dtlb_yamlver
assert r(found)  == 1
assert r(usable) == 0
assert "`r(version)'" == "unknown"
display as result "PASS: a yaml with no readable stamp reports unknown, not blank, and is not trusted"
adopath - "`t12d'/ns"
capture erase "`t12d'/ns/yaml_read.ado"
capture rmdir "`t12d'/ns"

__dtlb_yamlver
assert r(usable) == 1
display as result "PASS: removing it from the path restores the usable answer"

capture erase "`t12d'/y/yaml_read.ado"
capture rmdir "`t12d'/y"
capture rmdir "`t12d'"

*===============================================================================
* TEST 17 — the index is saved beside the library and per user, and says where
*===============================================================================
* 2.2.0, plan sections 4.1, 4.4, 6.1 and 9 (phase D). datalib_index writes
* <root>/.datalib/index/index.csv when the tree is a library, and a per-user
* copy always, each with a sidecar (kind "index") and a history row. A walk
* that did not cover the tree -- maxnodes(), Break, a pattern or a depth -- is
* index.partial.csv and never replaces a complete index; a complete walk
* removes the partial it supersedes. A subtree is index__<slug>.csv. A tree
* that is not a library is never written into. A library copy that does not
* read back keeps the per-user copy and says so. Progress is on a clock
* ($DTLB_INDEX_TICK sets it here), and the opening estimate comes from the
* last walk of the same path. The per-user copies land in this run's scratch
* (qa/_qa_scratch.do).
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 17 — the index: saved beside the library and per user, progress, estimate"
display as text _dup(80) "="

capture program drop _t17_saw
program define _t17_saw, rclass
    * r(saw) 1 when a line of the log file() contains text().
    syntax , file(string) text(string)
    local saw 0
    tempname fh
    file open `fh' using `"`file'"', read text
    file read `fh' l
    while (r(eof)==0) {
        if strpos(`"`macval(l)'"', `"`text'"') local saw 1
        file read `fh' l
    }
    file close `fh'
    return scalar saw = `saw'
end

capture program drop _t17_isdir
program define _t17_isdir, rclass
    syntax , path(string)
    mata: st_numscalar("r(isdir)", direxists(st_local("path")))
    return scalar isdir = r(isdir)
end

capture program drop _t17_norm
program define _t17_norm, rclass
    * A path as compared here: lower case, forward slashes, no doubled ones.
    syntax , path(string)
    local p = lower(subinstr(`"`path'"', "\", "/", .))
    while strpos(`"`p'"', "//") {
        local p = subinstr(`"`p'"', "//", "/", .)
    }
    return local path `"`p'"'
end

capture program drop _t17_keep
program define _t17_keep
    * datalib_index's r(), kept as the caller's k_* locals: -log close-
    * empties r(), and each walk below is run inside a captured log.
    foreach s in saved_lib saved_local partial save_rc truncated nodes {
        c_local k_`s' = r(`s')
    }
    foreach s in walk_id libcsv loccsv {
        c_local k_`s' `"`r(`s')'"'
    }
end

local t17 "`QATMP'/dltest17"
capture python: import shutil; shutil.rmtree(r"`t17'", ignore_errors=True)
capture mkdir "`t17'"
local t17lib "`t17'/lib"
quietly datalib_makelib, path("`t17lib'") families(qa) seed(7) replace
local ix "`t17lib'/.datalib/index"
global DTLB_INDEX_TICK
global DTLB_TEST_BREAKAT
global DTLB_TEST_NOREAD

*-- (a) a complete walk writes both copies, each with its sidecar --------------
tempfile cap17a
quietly log using "`cap17a'", replace text name(cap17a)
datalib_index, root("`t17lib'") clear maxnodes(5000)
_t17_keep
quietly log close cap17a
local a_walk `"`k_walk_id'"'
local a_lib  `"`k_libcsv'"'
local a_loc  `"`k_loccsv'"'
local a_nodes = `k_nodes'
assert `k_saved_lib' == 1
assert `k_saved_local' == 1
assert `k_partial' == 0
assert `k_save_rc' == 0
assert `k_truncated' == 0
local a_n = _N
_t17_norm, path(`"`a_lib'"')
local a_libn `"`r(path)'"'
_t17_norm, path("`ix'/index.csv")
assert `"`a_libn'"' == `"`r(path)'"'
foreach f in "`ix'/index.csv" "`ix'/index.yml" "`ix'/scans.csv" `"`a_loc'"' {
    confirm file `"`f'"'
}
local a_locyml = substr(`"`a_loc'"', 1, strlen(`"`a_loc'"') - 4) + ".yml"
confirm file `"`a_locyml'"'
foreach y in "`ix'/index.yml" `"`a_locyml'"' {
    _dtlb_catalog, sidecar path(`"`y'"')
    assert r(found) == 1
    assert `"`r(kind)'"' == "index"
    assert `"`r(format)'"' == "1"
    assert `"`r(walk_id)'"' == `"`a_walk'"'
    assert `"`r(walk_complete)'"' == "true"
    assert `"`r(walk_path)'"' == "."
    assert real(`"`r(walk_nodes)'"') == `a_nodes'
    assert real(`"`r(file_rows)'"') == `a_n'
    assert `"`r(file_name)'"' == "index.csv"
}
local tmps : dir "`ix'" files "*.tmp"
assert `"`tmps'"' == ""
_t17_saw, file("`cap17a'") text("index saved beside the library")
assert r(saw) == 1
_t17_saw, file("`cap17a'") text("your own copy")
assert r(saw) == 1
* every row carries the walk that wrote it
preserve
quietly import delimited using "`ix'/index.csv", varnames(1) stringcols(_all) clear
assert _N == `a_n'
assert walk_id == `"`a_walk'"'
restore
display as result "PASS: a complete walk writes index.csv beside the library and per user, each described by its sidecar"

*-- (b) the history: newest first, the walk named, the columns of section 4.4 --
tempname h17
file open `h17' using "`ix'/scans.csv", read text
file read `h17' hdr
file read `h17' row1
file close `h17'
foreach c in walked_at user host datalib root path maxnodes pattern complete stopped_by nodes n_files n_dirs seconds root_unc walk_id library_id file {
    assert strpos(`",`hdr',"', ",`c',") > 0
}
assert strpos(`"`row1'"', `"`a_walk'"') > 0
assert strpos(`"`row1'"', ",index.csv") > 0
display as result "PASS: the index history names the walk, the library and the file, newest first"

*-- (c) the next walk opens with an estimate from the last one ----------------
_dtlb_catalog, indexlast root("`t17lib'") path("")
assert r(found) == 1
assert r(nodes) == `a_nodes'
assert "`r(from)'" == "local"
assert r(rate) > 0 & r(rate) < .
checksum "`ix'/index.csv"
local a_crc = r(checksum)

*-- (d) a walk stopped by maxnodes() is a partial, and leaves the complete one -
tempfile cap17d
quietly log using "`cap17d'", replace text name(cap17d)
datalib_index, root("`t17lib'") clear maxnodes(2)
_t17_keep
quietly log close cap17d
assert `k_partial' == 1
assert `k_saved_lib' == 1
assert `k_truncated' == 1
local d_walk `"`k_walk_id'"'
confirm file "`ix'/index.partial.csv"
confirm file "`ix'/index.partial.yml"
checksum "`ix'/index.csv"
assert r(checksum) == `a_crc'
_dtlb_catalog, sidecar path("`ix'/index.partial.yml")
assert `"`r(walk_complete)'"' == "false"
assert `"`r(walk_stopped_by)'"' == "maxnodes"
assert `"`r(walk_id)'"' == `"`d_walk'"'
_dtlb_catalog, sidecar path("`ix'/index.yml")
assert `"`r(walk_id)'"' == `"`a_walk'"'
_t17_saw, file("`cap17d'") text("last walk of this folder on this computer")
assert r(saw) == 1
_t17_saw, file("`cap17d'") text("This walk did not cover the whole tree")
assert r(saw) == 1
display as result "PASS: a capped walk is saved as index.partial.csv, the complete index is untouched, and the walk opens with an estimate"

*-- (e) Break saves what was walked, as a partial, and returns 1 -------------
global DTLB_TEST_BREAKAT 3
capture noisily datalib_index, root("`t17lib'") clear maxnodes(5000)
local e_rc = _rc
global DTLB_TEST_BREAKAT
assert `e_rc' == 1
_dtlb_catalog, sidecar path("`ix'/index.partial.yml")
assert `"`r(walk_stopped_by)'"' == "break"
assert real(`"`r(walk_nodes)'"') == 3
checksum "`ix'/index.csv"
assert r(checksum) == `a_crc'
* the estimate is not taken from a walk of three folders
_dtlb_catalog, indexlast root("`t17lib'") path("")
assert r(nodes) >= 25
display as result "PASS: Break saves the folders walked as a partial and returns 1; the estimate skips walks of a few folders"

*-- (f) a complete walk removes the partial it supersedes --------------------
quietly datalib_index, root("`t17lib'") clear maxnodes(5000)
capture confirm file "`ix'/index.partial.csv"
assert _rc != 0
capture confirm file "`ix'/index.partial.yml"
assert _rc != 0
checksum "`ix'/index.csv"
local a_crc = r(checksum)
display as result "PASS: a complete walk removes index.partial.csv and its sidecar"

*-- (g) a subtree is index__<slug>.csv, named by its path ---------------------
local subs : dir "`t17lib'" dirs "*"
local sub ""
foreach s of local subs {
    if ("`sub'"=="" & substr("`s'", 1, 1)!=".") local sub "`s'"
}
assert "`sub'" != ""
quietly datalib_index, root("`t17lib'") path("`sub'") clear maxnodes(5000)
local g_lib `"`r(libcsv)'"'
assert r(saved_lib) == 1
assert r(partial) == 0
_t17_norm, path(`"`g_lib'"')
local g_libn `"`r(path)'"'
_t17_norm, path("`ix'/index__`sub'_")
assert strpos(`"`g_libn'"', `"`r(path)'"') == 1
local g_yml = substr(`"`g_lib'"', 1, strlen(`"`g_lib'"') - 4) + ".yml"
_dtlb_catalog, sidecar path(`"`g_yml'"')
assert `"`r(walk_path)'"' == "`sub'"
checksum "`ix'/index.csv"
assert r(checksum) == `a_crc'
display as result "PASS: a subtree walk is saved as index__<slug>.csv and leaves the whole-tree index alone"

*-- (h) a library copy that does not read back keeps the per-user copy -------
* the library's index only: the per-user folder's path can hold /.datalib/ too
global DTLB_TEST_NOREAD "/.datalib/index/index.csv"
tempfile cap17h
quietly log using "`cap17h'", replace text name(cap17h)
datalib_index, root("`t17lib'") clear maxnodes(5000)
_t17_keep
quietly log close cap17h
global DTLB_TEST_NOREAD
assert `k_save_rc' == 0
assert `k_saved_lib' == 0
assert `k_saved_local' == 1
checksum "`ix'/index.csv"
assert r(checksum) == `a_crc'
local tmps : dir "`ix'" files "*.tmp"
assert `"`tmps'"' == ""
_t17_saw, file("`cap17h'") text("Note: the index was written to a temporary file")
assert r(saw) == 1
display as result "PASS: a library copy that does not read back is not put in place; the per-user copy is saved and the note says so"

*-- (i) a tree that is not a library is never written into ------------------
local t17p "`t17'/plain"
capture mkdir "`t17p'"
capture mkdir "`t17p'/a"
tempfile cap17i
quietly log using "`cap17i'", replace text name(cap17i)
datalib_index, root("`t17p'") clear
_t17_keep
quietly log close cap17i
assert `k_saved_lib' == 0
assert `k_saved_local' == 1
assert `"`k_libcsv'"' == ""
_t17_isdir, path("`t17p'/.datalib")
assert r(isdir) == 0
local pf : dir "`t17p'" files "*"
assert `"`pf'"' == ""
_t17_saw, file("`cap17i'") text("Not written into")
assert r(saw) == 1
display as result "PASS: a plain folder is never written into; its walk is kept per user, and the note says why"

*-- (j) progress on a clock -------------------------------------------------
global DTLB_INDEX_TICK 0
tempfile cap17j
quietly log using "`cap17j'", replace text name(cap17j)
datalib_index, root("`t17lib'") clear maxnodes(6)
quietly log close cap17j
global DTLB_INDEX_TICK
_t17_saw, file("`cap17j'") text("Progress every 0 s")
assert r(saw) == 1
_t17_saw, file("`cap17j'") text("folders, ")
assert r(saw) == 1
_t17_saw, file("`cap17j'") text(" queued")
assert r(saw) == 1
display as result "PASS: progress is printed on a clock, with folders, files and the queue"

*-- (k) saving(): a .csv writes the pair there, a .dta is written as before ---
quietly datalib_index, root("`t17lib'") clear maxnodes(5000) saving("`t17'/mine.csv")
assert r(save_rc) == 0
confirm file "`t17'/mine.csv"
confirm file "`t17'/mine.yml"
_dtlb_catalog, sidecar path("`t17'/mine.yml")
assert `"`r(kind)'"' == "index"
assert `"`r(file_name)'"' == "mine.csv"
* An existing file is not replaced without replace, and that is the
* command's error, 602, as for a .dta (review of #198: it returned 0). The
* index stays in memory.
checksum "`t17'/mine.csv"
local k_crc = r(checksum)
capture noisily datalib_index, root("`t17lib'") clear maxnodes(3) saving("`t17'/mine.csv")
assert _rc == 602
assert _N > 0
checksum "`t17'/mine.csv"
assert r(checksum) == `k_crc'
* nor is its sidecar alone (it was overwritten)
tempname yh17
file open `yh17' using "`t17'/only.yml", write text replace
file write `yh17' "format: 1" _n
file close `yh17'
checksum "`t17'/only.yml"
local k_ycrc = r(checksum)
tempfile cap17k
quietly log using "`cap17k'", replace text name(cap17k)
capture noisily datalib_index, root("`t17lib'") clear maxnodes(3) saving("`t17'/only.csv")
local k_rc = _rc
quietly log close cap17k
assert `k_rc' == 602
capture confirm file "`t17'/only.csv"
assert _rc != 0
checksum "`t17'/only.yml"
assert r(checksum) == `k_ycrc'
_t17_saw, file("`cap17k'") text("only.yml")
assert r(saw) == 1
* and a pair that cannot be written is an error too
capture noisily datalib_index, root("`t17lib'") clear maxnodes(3) saving("`t17'/nofolder/x.csv")
assert _rc != 0
assert _N > 0
quietly datalib_index, root("`t17lib'") clear maxnodes(5000) saving("`t17'/mine.dta")
confirm file "`t17'/mine.dta"
display as result "PASS: saving() writes a .csv with its sidecar; an existing .csv or .yml without replace, or a failed write, is the command's error; a .dta is written as before"

*-- (l) a library it cannot write to keeps the per-user copy, and says so ----
* A read-only drive cannot be made portably from a do-file (TEST 12e), so the
* write is made to fail the way it fails there, at its first step: a FILE
* named index sits where the folder must be, so no copy can be written
* beside the library. The plan's phase D gate: a read-only root writes the
* per-user copy and says so.
local t17r "`t17'/rolib"
quietly datalib_makelib, path("`t17r'") families(qa) seed(7) replace
tempname bh17
file open `bh17' using "`t17r'/.datalib/index", write text replace
file write `bh17' "not a folder" _n
file close `bh17'
tempfile cap17l
quietly log using "`cap17l'", replace text name(cap17l)
datalib_index, root("`t17r'") clear maxnodes(5000)
_t17_keep
quietly log close cap17l
assert `k_save_rc' == 0
assert `k_saved_lib' == 0
assert `k_saved_local' == 1
confirm file `"`k_loccsv'"'
_t17_saw, file("`cap17l'") text("Note: the index could not be written")
assert r(saw) == 1
_t17_saw, file("`cap17l'") text("your own copy")
assert r(saw) == 1
local tmps : dir "`t17r'/.datalib" files "*.tmp"
assert `"`tmps'"' == ""
display as result "PASS: a library the index cannot be written beside keeps the per-user copy, and the note says so"

*-- (m) a walk narrowed by maxdepth() or pattern() is not complete -------------
* (review of #198) Saved as index.partial.csv, but its sidecar and history
* said complete: true -- and the reader ranks a complete index first, so a
* narrowed walk could be served as the whole tree.
quietly datalib_index, root("`t17lib'") clear maxnodes(5000)
checksum "`ix'/index.csv"
local m_crc = r(checksum)
foreach nar in maxdepth pattern {
    if ("`nar'"=="maxdepth") quietly datalib_index, root("`t17lib'") clear maxnodes(5000) maxdepth(1)
    else                     quietly datalib_index, root("`t17lib'") clear maxnodes(5000) pattern("*.dta")
    assert r(partial) == 1
    _dtlb_catalog, sidecar path("`ix'/index.partial.yml")
    assert `"`r(walk_complete)'"' == "false"
    assert `"`r(walk_stopped_by)'"' == ""
    * the history row, by its column
    tempname mh
    file open `mh' using "`ix'/scans.csv", read text
    file read `mh' mhdr
    file read `mh' mrow
    file close `mh'
    local _pre = substr(",`mhdr',", 1, strpos(",`mhdr',", ",complete,"))
    local _ci = length("`_pre'") - length(subinstr("`_pre'", ",", "", .))
    assert `_ci' > 0
    assert ustrregexm(`"`mrow'"', "^(?:[^,]*,){`=`_ci'-1'}([^,]*)")
    assert "`=ustrregexs(1)'" == "0"
    checksum "`ix'/index.csv"
    assert r(checksum) == `m_crc'
}
display as result "PASS: a walk narrowed by maxdepth() or pattern() is recorded as not complete, in its sidecar and its history"

*-- (n) the partial goes when the complete pair is in place -------------------
* (review of #198) It was removed only when the history row was written too,
* so a history that could not be updated left the out-of-date partial beside
* the index that replaced it. The history is made unwritable here by a FOLDER
* named scans.csv.
local t17q "`t17'/qlib"
quietly datalib_makelib, path("`t17q'") families(qa) seed(7) replace
capture mkdir "`t17q'/.datalib/index"
capture mkdir "`t17q'/.datalib/index/scans.csv"
quietly datalib_index, root("`t17q'") clear maxnodes(2)
confirm file "`t17q'/.datalib/index/index.partial.csv"
quietly datalib_index, root("`t17q'") clear maxnodes(5000)
assert r(saved_lib) == 0
confirm file "`t17q'/.datalib/index/index.csv"
confirm file "`t17q'/.datalib/index/index.yml"
capture confirm file "`t17q'/.datalib/index/index.partial.csv"
assert _rc != 0
capture confirm file "`t17q'/.datalib/index/index.partial.yml"
assert _rc != 0
display as result "PASS: a complete pair put in place removes the partial, even when its history cannot be written"

*-- (o) the per-user note is worded from the step that failed -----------------
* (review of #198) A per-user index put in place that then did not verify was
* reported as "could not be written". Read on one line: linesize 255.
local _ls17 = c(linesize)
set linesize 255
global DTLB_TEST_BADVERIFY `"`a_loc'"'
tempfile cap17o
quietly log using "`cap17o'", replace text name(cap17o)
datalib_index, root("`t17lib'") clear maxnodes(5000)
_t17_keep
quietly log close cap17o
global DTLB_TEST_BADVERIFY
set linesize `_ls17'
assert `k_saved_lib' == 1
assert `k_saved_local' == 0
_t17_saw, file("`cap17o'") text("your own copy of the index was put in place but did not read back as written")
assert r(saw) == 1
_t17_saw, file("`cap17o'") text("your own copy of the index could not be written")
assert r(saw) == 0
quietly datalib_index, root("`t17lib'") clear maxnodes(5000)
display as result "PASS: a per-user index that does not verify is said as such"

capture python: import shutil; shutil.rmtree(r"`t17'", ignore_errors=True)
global DTLB_INDEX_TICK
global DTLB_TEST_BREAKAT
global DTLB_TEST_NOREAD
global DTLB_TEST_BADVERIFY

*===============================================================================
* TEST 18 — reading back: the saved catalogue and index into memory (2.2.0, E)
*===============================================================================
* Plan section 6.2 and the phase E gate (section 9): with no saved copy the
* read names the scan or walk and does not run it; a copy made on HOST-A
* (qa/fixtures/portable) is re-rooted here by each rule of step 3, and step
* 3.5 stops with rc 601 and what the copy records. Every library is a copy of
* the portable fixture in the run's scratch, so the committed fixture is only
* ever read.
display _newline as text _dup(80) "="
display as text "TEST 18 — reading back: datalib catalog and datalib, index use"
display as text _dup(80) "="

capture program drop _t18_lib
program define _t18_lib
    * A copy of the portable fixture library at to(). id() replaces the id
    * in its marker, for a copy that must not share the fixture's; idless
    * writes a marker with no id at all. (Not -noid-: syntax reads an option
    * named no<x> as the negation of <x>, and it would swallow id().)
    syntax , from(string) to(string) [id(string) idless]
    capture python: import shutil; shutil.rmtree(r"`to'", ignore_errors=True)
    python: import shutil; shutil.copytree(r"`from'", r"`to'")
    if (`"`id'"'!="" | "`idless'"!="") {
        tempname o
        quietly file open `o' using `"`to'/.datalib/marker"', write text replace
        file write `o' "# datalib library marker" _n
        file write `o' "demo: true" _n
        if (`"`id'"'!="") file write `o' "id: `id'" _n
        file close `o'
    }
end

capture program drop _t18_edit
program define _t18_edit
    * Change a saved CSV without changing its length: the first occurrence of
    * from() becomes to(), which must be as long. Rows, bytes and walk_id
    * still match the sidecar; only the SHA-256 does not.
    syntax , file(string) from(string) to(string)
    assert strlen(`"`from'"') == strlen(`"`to'"')
    python: _p = r"`file'"; _b = open(_p, "rb").read(); assert b"`from'" in _b; open(_p, "wb").write(_b.replace(b"`from'", b"`to'", 1))
end

capture program drop _t18_pair
program define _t18_pair
    * Copy a saved CSV and its sidecar (from() and to() without extension),
    * replacing the sidecar's host, or a field of its library: section, where
    * given; "_" empties it. The CSV is copied as it is, so the pair still
    * pairs: the walk_id, rows and bytes in the sidecar describe it.
    syntax , from(string) to(string) [host(string) root(string) unc(string) ///
             id(string) name(string)]
    quietly copy `"`from'.csv"' `"`to'.csv"', replace
    tempname i o
    file open `i' using `"`from'.yml"', read text
    quietly file open `o' using `"`to'.yml"', write text replace
    local sect ""
    file read `i' l
    while (r(eof)==0) {
        local l = subinstr(`"`macval(l)'"', char(13), "", .)
        if (substr(`"`macval(l)'"', 1, 1)!=" ") {
            local sect ""
            if (substr(`"`macval(l)'"', -1, 1)==":") local sect = substr(`"`macval(l)'"', 1, strlen(`"`macval(l)'"')-1)
        }
        if (`"`host'"'!="" & substr(`"`macval(l)'"', 1, 6)=="host: ") {
            local v = cond(`"`host'"'=="_", "", `"`host'"')
            local l `"host: "`v'""'
        }
        if ("`sect'"=="library") {
            foreach k in root unc id name {
                local key = cond("`k'"=="unc", "root_unc", "`k'")
                local pre "  `key': "
                if (`"``k''"'!="" & substr(`"`macval(l)'"', 1, strlen("`pre'"))=="`pre'") {
                    local v = cond(`"``k''"'=="_", "", `"``k''"')
                    local l `"`pre'"`v'""'
                }
            }
        }
        file write `o' `"`macval(l)'"' _n
        file read `i' l
    }
    file close `i'
    file close `o'
end

capture program drop _t18_cfg
program define _t18_cfg
    * A datalib_config.yml declaring one library, at the file the run reads
    * ($DTLB_TEST_CFGFILE); no alias() erases it.
    syntax [, alias(string) path(string)]
    capture erase `"${DTLB_TEST_CFGFILE}"'
    if (`"`alias'"'=="") exit
    tempname o
    quietly file open `o' using `"${DTLB_TEST_CFGFILE}"', write text replace
    file write `o' "`c(username)':" _n
    file write `o' "  libraries:" _n
    file write `o' `"    `alias': "`path'""' _n
    file close `o'
end

capture program drop _t18_keep
program define _t18_keep
    * r() of a read, kept as the caller's k_* locals: -log close- empties r().
    foreach s in found n nmiss nchk reachable partial age_days catalog_newer nrefused ///
                 complete_refused ndropped {
        c_local k_`s' = r(`s')
    }
    foreach s in by root source csv walk_id host recorded_root library_name ///
                 miss1 stopped_by {
        c_local k_`s' `"`r(`s')'"'
    }
end

capture program drop _t18_lines
program define _t18_lines, rclass
    * Lines in a text file.
    syntax , file(string)
    local n 0
    tempname fh
    capture file open `fh' using `"`file'"', read text
    if (_rc==0) {
        file read `fh' l
        while (r(eof)==0) {
            local ++n
            file read `fh' l
        }
        file close `fh'
    }
    return scalar n = `n'
end

local t18 "`QATMP'/dltest18"
capture python: import shutil; shutil.rmtree(r"`t18'", ignore_errors=True)
capture mkdir "`t18'"
local fx    "`repo'/qa/fixtures/portable"
local fxlib "`fx'/lib"
local fxa   "`fx'/host-a"
local fxid  "5e1f7a2c-0b3d-4c6e-9f81-a2b4c6d8e0f1"
local t18lib "`t18'/lib"
_t18_lib, from("`fxlib'") to("`t18lib'")
local keepdl `"${datalib}"'
local keepcf `"${DTLB_TEST_CFGFILE}"'
global datalib
global DTLB_TEST_CFGFILE "`t18'/datalib_config.yml"
_t18_cfg

*-- (a) no saved catalogue: says so, names the scan, does not scan -------------
clear
set obs 3
gen byte keepme = 1
tempfile cap18a
quietly log using "`cap18a'", replace text name(cap18a)
capture noisily datalib_catalog, clear root("`t18lib'")
local rc = _rc
quietly log close cap18a
assert `rc' == 601
assert _N == 3
confirm variable keepme
capture confirm file "`t18lib'/.datalib/catalog.csv"
assert _rc != 0
capture confirm file "`t18lib'/.datalib/scans.csv"
assert _rc != 0
_t17_saw, file("`cap18a'") text("No saved catalogue of")
assert r(saw) == 1
_t17_saw, file("`cap18a'") text("datalib catalog, clear refresh")
assert r(saw) == 1
display as result "PASS: with no saved catalogue, datalib catalog names the scan, does not run it, and keeps the data"

*-- (b) refresh scans, saves, and gives the catalogue's columns ----------------
tempfile cap18b
quietly log using "`cap18b'", replace text name(cap18b)
datalib_catalog, clear root("`t18lib'") refresh
_t18_keep
quietly log close cap18b
assert "`k_by'" == "scan"
assert _N == 4
confirm variable country year survey kind master_version adaptation_version ///
    collection survey_folder vintage_folder relpath abspath has_yaml producer ///
    license modules
confirm file "`t18lib'/.datalib/catalog.csv"
confirm file "`t18lib'/.datalib/catalog.yml"
quietly count if kind == "adaptation"
assert r(N) == 1
assert collection == "EDU" if kind == "adaptation"
assert adaptation_version == 1 if kind == "adaptation"
assert missing(adaptation_version) if kind == "master"
assert vintage_folder == upper(substr(relpath, strrpos(relpath, "/") + 1, .))
_t17_norm, path("`t18lib'")
local nlib `"`r(path)'"'
gen strL _want = `"`nlib'/"' + lower(relpath)
assert lower(subinstr(abspath, "\", "/", .)) == _want
drop _want
local keepvars country year survey kind master_version adaptation_version collection survey_folder vintage_folder relpath
tempfile rows_b
preserve
keep `keepvars'
save `rows_b'
restore
display as result "PASS: refresh scans and saves, and the rows carry the catalogue's columns plus relpath and abspath"

*-- (c) read back without scanning: the same rows -----------------------------
_t18_lines, file("`t18lib'/.datalib/scans.csv")
local scans0 = r(n)
tempfile cap18c
quietly log using "`cap18c'", replace text name(cap18c)
datalib_catalog, clear root("`t18lib'")
_t18_keep
quietly log close cap18c
_t18_lines, file("`t18lib'/.datalib/scans.csv")
assert r(n) == `scans0'
assert inlist("`k_by'", "library", "mirror")
assert _N == 4
assert `"`: char _dta[datalib_kind]'"' == "catalog"
assert `"`: char _dta[datalib_walk_id]'"' != ""
preserve
keep `keepvars'
cf _all using `rows_b'
restore
_t17_saw, file("`cap18c'") text("read from")
assert r(saw) == 1
datalib_catalog, clear root("`t18lib'") country(xab)
assert _N == 1
assert country == "XAB"
display as result "PASS: datalib catalog reads the saved copy back without scanning, and country() filters it"

*-- (d) a copy made on HOST-A, re-rooted by the library's id (rule 2) ----------
tempfile cap18d
quietly log using "`cap18d'", replace text name(cap18d)
datalib_catalog, clear using("`fxa'/catalog.csv") root("`t18lib'")
_t18_keep
quietly log close cap18d
assert "`k_by'" == "id"
assert "`k_host'" == "HOST-A"
assert `"`k_recorded_root'"' == "X:/lib"
assert `"`k_library_name'"' == "portable"
assert `k_nmiss' == 0 & `k_nchk' == 3
preserve
keep `keepvars'
cf _all using `rows_b'
restore
gen strL _want = `"`nlib'/"' + lower(relpath)
assert lower(subinstr(abspath, "\", "/", .)) == _want
drop _want
assert `"`: char _dta[datalib_host]'"' == "HOST-A"
assert `"`: char _dta[datalib_recorded_root]'"' == "X:/lib"
assert `"`: char _dta[datalib_library_id]'"' == "`fxid'"
_t17_saw, file("`cap18d'") text("scanned on HOST-A from X:/lib; read here under")
assert r(saw) == 1
display as result "PASS: a catalogue made on HOST-A under X:/lib is re-rooted by its id, row for row the scan's"

*-- (e) rule 1: made on this computer, and its root is still there -------------
_t18_pair, from("`fxa'/catalog") to("`t18'/c_host") host("`c(hostname)'") root("`t18lib'")
datalib_catalog, clear using("`t18'/c_host.csv")
_t18_keep
assert "`k_by'" == "host"
_t17_norm, path(`"`k_root'"')
assert `"`r(path)'"' == `"`nlib'"'
* root() comes first (review of #200): a copy of the library at another
* folder, named by root(), is read there, not under the root the copy records
local t18cp "`t18'/lib_copy"
_t18_lib, from("`t18lib'") to("`t18cp'")
datalib_catalog, clear using("`t18'/c_host.csv") root("`t18cp'")
_t18_keep
assert "`k_by'" == "id"
_t17_norm, path(`"`k_root'"')
local got `"`r(path)'"'
_t17_norm, path("`t18cp'")
assert `"`got'"' == `"`r(path)'"'
* ...and the root it records must still hold the library: one that now holds
* another id is passed over, and nothing else places the copy
local t18o "`t18'/lib_other"
_t18_lib, from("`fxlib'") to("`t18o'") id("33333333-3333-4333-8333-333333333333")
_t18_pair, from("`fxa'/catalog") to("`t18'/c_host2") host("`c(hostname)'") root("`t18o'")
clear
set obs 2
capture noisily datalib_catalog, clear using("`t18'/c_host2.csv")
assert _rc == 601
assert _N == 2
display as result "PASS: rule 1 -- a copy made on this computer is read under the root it records, if that root still holds the library; root() comes first"

*-- (f) rule 2: a root the caller names, and a copy that names no library ------
_t18_pair, from("`fxa'/catalog") to("`t18'/c_anon") id("_") unc("_") name("_")
datalib_catalog, clear using("`t18'/c_anon.csv") root("`t18lib'")
_t18_keep
assert "`k_by'" == "given"
* ...but not when the copy names another library: the id outranks the caller
_t18_pair, from("`fxa'/catalog") to("`t18'/c_other") id("00000000-0000-4000-8000-000000000000") name("_")
clear
set obs 2
capture noisily datalib_catalog, clear using("`t18'/c_other.csv") root("`t18lib'")
assert _rc == 601
assert _N == 2
display as result "PASS: rule 2 -- a named root is taken for a copy that names no library, and refused for one that names another"

*-- (g) rule 3: the libraries: block, by name and by id ------------------------
_t18_cfg, alias(portable) path("`t18lib'")
datalib_catalog, clear using("`fxa'/catalog.csv")
_t18_keep
assert "`k_by'" == "name"
_t17_norm, path(`"`k_root'"')
assert `"`r(path)'"' == `"`nlib'"'
_t18_cfg, alias(elsewhere) path("`t18lib'")
datalib_catalog, clear using("`fxa'/catalog.csv")
_t18_keep
assert "`k_by'" == "libid"
* the name is not enough (review of #200): a named folder whose marker holds
* another id, or no id, is not the library the copy records
_t18_cfg, alias(portable) path("`t18o'")
clear
set obs 2
capture noisily datalib_catalog, clear using("`fxa'/catalog.csv")
assert _rc == 601
local t18n "`t18'/lib_noid"
_t18_lib, from("`fxlib'") to("`t18n'") idless
_t18_cfg, alias(portable) path("`t18n'")
capture noisily datalib_catalog, clear using("`fxa'/catalog.csv")
assert _rc == 601
assert _N == 2
_t18_cfg
display as result "PASS: rule 3 -- a libraries: entry places the copy, by its name or by the id in its marker, never against the marker"

*-- (h) rule 4: the network address the copy records, reached -----------------
_t18_pair, from("`fxa'/catalog") to("`t18'/c_addr") id("_") name("_") unc("`t18lib'")
datalib_catalog, clear using("`t18'/c_addr.csv")
_t18_keep
assert "`k_by'" == "address"
* with the id kept: read there when the address holds that id, and passed
* over when it holds another (review of #200)
_t18_pair, from("`fxa'/catalog") to("`t18'/c_addr2") name("_") unc("`t18lib'")
datalib_catalog, clear using("`t18'/c_addr2.csv")
_t18_keep
assert "`k_by'" == "address"
_t18_pair, from("`fxa'/catalog") to("`t18'/c_addr3") name("_") unc("`t18o'")
clear
set obs 2
capture noisily datalib_catalog, clear using("`t18'/c_addr3.csv")
assert _rc == 601
assert _N == 2
display as result "PASS: rule 4 -- a copy whose recorded address can be reached, and holds the library, is read there"

*-- (i) rule 5: nothing places it -- rc 601, with what the copy records --------
clear
set obs 2
tempfile cap18i
quietly log using "`cap18i'", replace text name(cap18i)
capture noisily datalib_catalog, clear using("`fxa'/catalog.csv")
local rc = _rc
quietly log close cap18i
assert `rc' == 601
assert _N == 2
foreach s in "HOST-A" "X:/lib" "//host-a.invalid/share/lib" "Point at the library with" {
    _t17_saw, file("`cap18i'") text("`s'")
    assert r(saw) == 1
}
display as result "PASS: rule 5 -- a copy nothing places stops with rc 601, naming its host, root and address"

*-- (j) a copy its sidecar does not describe is refused, naming both ----------
quietly copy "`fxa'/catalog.csv" "`t18'/c_bad.csv", replace
quietly copy "`fxa'/catalog.yml" "`t18'/c_bad.yml", replace
tempname fh
file open `fh' using "`t18'/c_bad.csv", write text append
file write `fh' "XAC,2020,XHS,v01,master,,,XAC/XAC_2020_XHS/XAC_2020_XHS_v01_M,0,,,,lib,20261201T090000_HOST-A" _n
file close `fh'
tempfile cap18j
quietly log using "`cap18j'", replace text name(cap18j)
capture noisily datalib_catalog, clear using("`t18'/c_bad.csv") root("`t18lib'")
local rc = _rc
quietly log close cap18j
assert `rc' == 459
foreach s in "c_bad.csv" "c_bad.yml" "bytes" {
    _t17_saw, file("`cap18j'") text("`s'")
    assert r(saw) == 1
}
* an edit that keeps the length (v01 -> v02) is caught by the SHA-256 the
* sidecar records (review of #200); without Python only the length is
* checked, and the same file reads
quietly copy "`fxa'/catalog.csv" "`t18'/c_sha.csv", replace
quietly copy "`fxa'/catalog.yml" "`t18'/c_sha.yml", replace
_t18_edit, file("`t18'/c_sha.csv") from("_v01_M") to("_v02_M")
tempfile cap18j2
quietly log using "`cap18j2'", replace text name(cap18j2)
capture noisily datalib_catalog, clear using("`t18'/c_sha.csv") root("`t18lib'")
local rc = _rc
quietly log close cap18j2
assert `rc' == 459
_t17_saw, file("`cap18j2'") text("SHA-256")
assert r(saw) == 1
global DTLB_NOPYTHON 1
capture noisily datalib_catalog, clear using("`t18'/c_sha.csv") root("`t18lib'")
local rc = _rc
global DTLB_NOPYTHON
assert `rc' == 0
display as result "PASS: a catalogue its sidecar does not describe is refused (rc 459), naming both files; a same-length edit by its SHA-256"

*-- (k) three rows are looked for under the root; a miss is a warning ---------
local t18k "`t18'/libk"
_t18_lib, from("`fxlib'") to("`t18k'")
capture python: import shutil; shutil.rmtree(r"`t18k'/XAB", ignore_errors=True)
tempfile cap18k
quietly log using "`cap18k'", replace text name(cap18k)
datalib_catalog, clear using("`fxa'/catalog.csv") root("`t18k'")
_t18_keep
quietly log close cap18k
assert _N == 4
assert `k_nmiss' == 1
assert `"`k_miss1'"' == "XAB/XAB_2018_XLF/XAB_2018_XLF_v01_M"
_t17_saw, file("`cap18k'") text("is in the catalogue but not under")
assert r(saw) == 1
display as result "PASS: a vintage the catalogue names but the library lacks is a warning, not a stop"

*-- (l) the library out of reach: this user's copy, said to be one -------------
python: import shutil; shutil.move(r"`t18lib'", r"`t18'/lib_away")
tempfile cap18l
quietly log using "`cap18l'", replace text name(cap18l)
capture noisily datalib_catalog, clear root("`t18lib'")
local rc = _rc
_t18_keep
quietly log close cap18l
python: import shutil; shutil.move(r"`t18'/lib_away", r"`t18lib'")
assert `rc' == 0
assert _N == 4
assert "`k_by'" == "mirror"
assert `k_reachable' == 0
_t17_saw, file("`cap18l'") text("cannot be reached from here")
assert r(saw) == 1
display as result "PASS: a library out of reach is read from this user's copy, and the read says so"

*-- (m) library.name: from this user's libraries: block, into both sidecars ---
_t18_cfg, alias(portable) path("`t18lib'")
quietly datalib_catalog, clear root("`t18lib'") refresh
_dtlb_catalog, sidecar path("`t18lib'/.datalib/catalog.yml")
assert `"`r(library_name)'"' == "portable"
quietly datalib_index, root("`t18lib'") clear maxnodes(5000)
_dtlb_catalog, sidecar path("`t18lib'/.datalib/index/index.yml")
assert `"`r(library_name)'"' == "portable"
_t18_cfg
quietly datalib_catalog, clear root("`t18lib'") refresh
_dtlb_catalog, sidecar path("`t18lib'/.datalib/catalog.yml")
assert `"`r(library_name)'"' == ""
display as result "PASS: library.name is the alias this user's libraries: block gives the root, and empty without one"

*-- (n) index use: none saved names the walk; a walk reads back as itself ------
local t18i "`t18'/libi"
_t18_lib, from("`fxlib'") to("`t18i'") id("11111111-1111-4111-8111-111111111111")
clear
set obs 2
tempfile cap18n
quietly log using "`cap18n'", replace text name(cap18n)
capture noisily datalib_index, use root("`t18i'") clear
local rc = _rc
quietly log close cap18n
assert `rc' == 601
assert _N == 2
_t17_saw, file("`cap18n'") text("No saved index of")
assert r(saw) == 1
* the walk it names is one -datalib- runs: library(), not root() (review of
* #200); the message wraps, so library( is looked for on its own
_t17_saw, file("`cap18n'") text("library(")
assert r(saw) == 1
* this user's copies of other libraries, looked at because this one has none
* under its own key, are not named as passed over
_t17_saw, file("`cap18n'") text("Passed over your saved copy")
assert r(saw) == 0
* using() names the file: a path() beside it is refused, not dropped
capture datalib_index, use using("`fxa'/index.csv") path("XAB") clear
assert _rc == 198
assert _N == 2
capture confirm file "`t18i'/.datalib/index/index.csv"
assert _rc != 0
quietly datalib_index, root("`t18i'") clear maxnodes(5000)
* the walk of a copy of the fixture library finds the files host-a's index lists
preserve
keep relpath
sort relpath
tempfile walked
save `walked'
quietly import delimited using "`fxa'/index.csv", varnames(1) stringcols(_all) clear
keep relpath
sort relpath
cf _all using `walked'
restore
tempfile walk_n
save `walk_n'
datalib_index, use root("`t18i'") clear
_t18_keep
assert `k_found' == 1 & `k_partial' == 0
assert inlist("`k_by'", "library", "mirror")
assert `"`: char _dta[datalib_kind]'"' == "index"
drop abspath
cf _all using `walk_n'
* the dispatcher's option-mode reads the same copy: -datalib, index use-
quietly datalib, index use library("`t18i'") clear
assert r(found) == 1
drop abspath
cf _all using `walk_n'
display as result "PASS: index use with nothing saved names the walk; after one, it reads back the walk's rows"

*-- (o) newest complete wins; a refused copy is passed over; a partial last ----
local w_full = `"`: char _dta[datalib_walk_id]'"'
sleep 1100
quietly datalib_index, root("`t18i'") clear maxnodes(2)
confirm file "`t18i'/.datalib/index/index.partial.csv"
datalib_index, use root("`t18i'") clear
_t18_keep
assert `k_partial' == 0
assert `"`k_walk_id'"' == `"`w_full'"'
* this user's complete copy damaged: the library's is next
_t17_norm, path("`t18i'/.datalib/index/index.csv")
local lib_full `"`r(path)'"'
_dtlb_catalog, indexread root("`t18i'")
local loc_full `"`r(csv)'"'
_t17_norm, path(`"`loc_full'"')
assert `"`r(path)'"' != `"`lib_full'"'
file open `fh' using `"`loc_full'"', write text append
file write `fh' "x" _n
file close `fh'
tempfile cap18o1
quietly log using "`cap18o1'", replace text name(cap18o1)
datalib_index, use root("`t18i'") clear
_t18_keep
quietly log close cap18o1
assert `k_partial' == 0 & `k_nrefused' == 1 & `k_complete_refused' == 1
_t17_norm, path(`"`k_csv'"')
assert `"`r(path)'"' == `"`lib_full'"'
* the copy passed over is named although another is served (review of #200)
_t17_saw, file("`cap18o1'") text("Note: passed over")
assert r(saw) == 1
* both complete copies damaged -- the library's by a same-length edit, which
* only its SHA-256 shows: the partial, said to be one, and not said to be
* all that is saved
_t18_edit, file("`t18i'/.datalib/index/index.csv") from("XAB_2018") to("XAB_2019")
tempfile cap18o
quietly log using "`cap18o'", replace text name(cap18o)
datalib_index, use root("`t18i'") clear
_t18_keep
quietly log close cap18o
assert `k_partial' == 1 & `k_nrefused' == 2 & `k_complete_refused' == 2
_t17_saw, file("`cap18o'") text("This index is PARTIAL")
assert r(saw) == 1
_t17_saw, file("`cap18o'") text("SHA-256")
assert r(saw) == 1
_t17_saw, file("`cap18o'") text("A complete walk is saved but could not be read")
assert r(saw) == 1
_t17_saw, file("`cap18o'") text("No complete walk is saved")
assert r(saw) == 0
display as result "PASS: index use serves the newest complete copy, passes over and names a refused one, and labels a partial"

*-- (p) the catalogue scanned after the walk: said -----------------------------
local t18c "`t18'/libc"
_t18_lib, from("`fxlib'") to("`t18c'") id("22222222-2222-4222-8222-222222222222")
quietly datalib_index, root("`t18c'") clear maxnodes(5000)
sleep 1100
quietly datalib_catalog, clear root("`t18c'") refresh
tempfile cap18p
quietly log using "`cap18p'", replace text name(cap18p)
datalib_index, use root("`t18c'") clear
_t18_keep
quietly log close cap18p
assert `k_catalog_newer' == 1
_t17_saw, file("`cap18p'") text("after this walk")
assert r(saw) == 1
display as result "PASS: an index older than the library's last catalogue scan says so"

*-- (q) index using(): re-rooted like the catalogue, or stopped ---------------
datalib_index, use using("`fxa'/index.csv") root("`t18lib'") clear
_t18_keep
assert "`k_by'" == "id" & _N == 5 & `k_nmiss' == 0
gen strL _want = `"`nlib'/"' + lower(relpath)
assert lower(subinstr(abspath, "\", "/", .)) == _want
clear
set obs 2
capture noisily datalib_index, use using("`fxa'/index.csv") clear
assert _rc == 601
* a same-length edit is refused by the SHA-256, as for the catalogue
quietly copy "`fxa'/index.csv" "`t18'/i_sha.csv", replace
quietly copy "`fxa'/index.yml" "`t18'/i_sha.yml", replace
_t18_edit, file("`t18'/i_sha.csv") from("XAB_2018") to("XAB_2019")
capture noisily datalib_index, use using("`t18'/i_sha.csv") root("`t18lib'") clear
assert _rc == 459
assert _N == 2
display as result "PASS: an index made on HOST-A is re-rooted by its id, and stops with rc 601 when nothing places it"

*-- (r) this user's copy of a copy: passed over, and said (review of #200) -----
* A library folder copied, marker and id with it, before the original was
* walked: the walk's per-user copy is keyed by the id the two share, and
* describes the original. Read for the copy, it is passed over and named.
local t18a "`t18'/liba"
local t18b "`t18'/liba_copy"
_t18_lib, from("`fxlib'") to("`t18a'") id("44444444-4444-4444-8444-444444444444")
_t18_lib, from("`t18a'") to("`t18b'")
quietly datalib_index, root("`t18a'") clear maxnodes(5000)
_dtlb_catalog, indexread root("`t18b'")
_t18_keep
assert `k_found' == 0 & `k_ndropped' == 1
assert strpos(`"`r(dropped_why1)'"', "a copy of the other") > 0
clear
set obs 2
tempfile cap18r
quietly log using "`cap18r'", replace text name(cap18r)
capture noisily datalib_index, use root("`t18b'") clear
local rc = _rc
quietly log close cap18r
assert `rc' == 601
assert _N == 2
_t17_saw, file("`cap18r'") text("Passed over your saved copy")
assert r(saw) == 1
display as result "PASS: this user's copy of another folder that carries the library's id is passed over, counted and named"

capture python: import shutil; shutil.rmtree(r"`t18'", ignore_errors=True)
global datalib `"`keepdl'"'
global DTLB_TEST_CFGFILE `"`keepcf'"'
clear

*===============================================================================
* TEST 19 — datalib: in the sidecars and scans.csv is the PACKAGE version (#226)
*===============================================================================
* A file's *! stamp says when that one file last changed. The catalogue
* recorded _dtlb_catalog.ado's, so a library scanned with 2.2.1 installed said
* datalib: "2.2.6". It now records the package version, read by
* __dtlb_pkgversion the way -datalib config, list- reads it. Two installs:
*   (a) this checkout: VERSION;
*   (b) an install whose stata.trk says 7.7.7. No stamp in the repository is
*       7.7.7, so (b) tells the two readings apart even on release day, when
*       every stamp touched in the cycle equals VERSION and (a) cannot.
* The catalogue (catalog.yml, the per-user sidecar, scans.csv) and the index
* (index.yml, its scans.csv) are both checked: different routines write
* them, through the one _dtlb_catalog_pkgver. A library of its own, so the
* committed fixture is not scanned again; per-user copies in this run's
* scratch.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 19 — the catalogue records the package version, not a file's stamp (#226)"
display as text _dup(80) "="

capture program drop _t19_ymlver
program define _t19_ymlver, rclass
    * r(v): the value of a sidecar's top-level datalib: line, unquoted;
    * r(n): how many such lines it has.
    args file
    local v ""
    local n 0
    tempname fh
    file open `fh' using `"`file'"', read text
    file read `fh' l
    while (r(eof)==0) {
        if (regexm(`"`macval(l)'"', `"^datalib: "(.*)"$"')) {
            local v = regexs(1)
            local ++n
        }
        file read `fh' l
    }
    file close `fh'
    return local v `"`v'"'
    return scalar n = `n'
end

capture program drop _t19_logver
program define _t19_logver, rclass
    * r(v): the datalib column of the newest row of a scans.csv.
    args file
    preserve
    quietly import delimited using `"`file'"', varnames(1) stringcols(_all) clear
    local v = datalib[1]
    restore
    return local v `"`v'"'
end

local t19 "`QATMP'/dltest19"
capture python: import shutil; shutil.rmtree(r"`t19'", ignore_errors=True)
capture mkdir "`t19'"
local t19lib "`t19'/lib"
quietly datalib_makelib, path("`t19lib'") families(qa) seed(19) replace
local keepcc19 `"${datalib_catalog_cache}"'
global datalib_catalog_cache "`t19'/cc"
tempname vf19
file open `vf19' using "`repo'/VERSION", read text
file read `vf19' t19v
file close `vf19'
local t19v = strtrim(`"`t19v'"')

*-- (a) from this checkout: VERSION ---------------------------------------------
__dtlb_pkgversion
assert `"`r(origin)'"' == "checkout"
assert `"`r(version)'"' == `"`t19v'"'
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`t19lib'")
local a19_loc `"`r(loccsv)'"'
local a19_locyml = substr(`"`a19_loc'"', 1, strlen(`"`a19_loc'"') - 4) + ".yml"
foreach y in "`t19lib'/.datalib/catalog.yml" `"`a19_locyml'"' {
    _t19_ymlver `"`y'"'
    assert r(n) == 1
    assert `"`r(v)'"' == `"`t19v'"'
}
_t19_logver "`t19lib'/.datalib/scans.csv"
assert `"`r(v)'"' == `"`t19v'"'
display as result "PASS: scanned from the checkout, both sidecars and scans.csv record VERSION (`t19v')"

*-- (b) from an install whose stata.trk says 7.7.7 ------------------------------
* The layout -net install- leaves: <ado dir>/d/datalib.ado, and stata.trk in
* <ado dir>, one block per install. Put first on the adopath, it is the
* datalib.ado that findfile answers with.
local t19a "`t19'/ado"
capture mkdir "`t19a'"
capture mkdir "`t19a'/d"
copy "`repo'/stata/src/d/datalib.ado" "`t19a'/d/datalib.ado", replace
tempname th19
file open `th19' using "`t19a'/stata.trk", write text replace
file write `th19' "S `t19'/src" _n
file write `th19' "N datalib.pkg" _n
file write `th19' "D 15 Dec 2026" _n
file write `th19' "U 1" _n
file write `th19' "d datalib. An install made for TEST 19" _n
file write `th19' "d Version 7.7.7" _n
file write `th19' "f d/datalib.ado" _n
file write `th19' "e" _n
file close `th19'
adopath ++ "`t19a'/d"
* Every check inside one capture, so the adopath and the cache setting are put
* back whatever fails; the code is asserted after.
capture noisily {
    __dtlb_pkgversion
    assert `"`r(origin)'"' == "installed"
    assert `"`r(version)'"' == "7.7.7"
    assert r(n) == 1
    capture frame drop dtlb_catalog
    quietly _dtlb_catalog, scan path("`t19lib'")
    local b19_loc `"`r(loccsv)'"'
    local b19_locyml = substr(`"`b19_loc'"', 1, strlen(`"`b19_loc'"') - 4) + ".yml"
    foreach y in "`t19lib'/.datalib/catalog.yml" `"`b19_locyml'"' {
        _t19_ymlver `"`y'"'
        assert r(n) == 1
        assert `"`r(v)'"' == "7.7.7"
    }
    _t19_logver "`t19lib'/.datalib/scans.csv"
    assert `"`r(v)'"' == "7.7.7"
    quietly datalib_index, root("`t19lib'") clear maxnodes(5000)
    _t19_ymlver "`t19lib'/.datalib/index/index.yml"
    assert r(n) == 1
    assert `"`r(v)'"' == "7.7.7"
    _t19_logver "`t19lib'/.datalib/index/scans.csv"
    assert `"`r(v)'"' == "7.7.7"
}
local rc19 = _rc
adopath - "`t19a'/d"
global datalib_catalog_cache `"`keepcc19'"'
assert `rc19' == 0
display as result "PASS: scanned and indexed from an install whose stata.trk says 7.7.7, every record says 7.7.7"
capture python: import shutil; shutil.rmtree(r"`t19'", ignore_errors=True)
capture frame drop dtlb_catalog
clear

*===============================================================================
* TEST 20 — an empty walk is not saved over a catalogue that lists vintages
*===============================================================================
* REGRESSION (#231, reproduced on dev 54e156c). The scan saved whatever the
* walk found. With the country folders moved out for a moment -- which is
* what a share that lists as empty while it reconnects looks like -- a rescan
* replaced the 8-row shared catalogue and this user's copy with empty ones,
* and once the folders were back a read without -rescan- still found
* nothing, for every reader of the library.
*
* Now the empty walk is refused: both copies stay as they were, a Warning
* says so and names them, and the scan returns rc 0, since writing nothing
* on purpose is not a failure. A library that really is empty, with nothing
* saved for it, is still saved. And a folder that is not a library (its
* shared copy is never written) whose own copy also fails has no copy saved,
* which stops with r(603) like any other (#235).
*
* On a scratch copy of the fixture; rows are counted by -import delimited-,
* not by the helper under test.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 20 — an empty walk does not replace a catalogue that lists vintages"
display as text _dup(80) "="

capture program drop _t20_rows
program define _t20_rows, rclass
    args f
    capture confirm file `"`f'"'
    if (_rc) {
        return scalar n = .
        exit
    }
    capture frame drop _t20r
    frame create _t20r
    frame _t20r: quietly import delimited using `"`f'"', clear varnames(1) stringcols(_all)
    frame _t20r: local n = _N
    frame drop _t20r
    return scalar n = `n'
end

local t20 "`QATMP'/dltest20"
capture python: import shutil; shutil.rmtree(r"`t20'", ignore_errors=True)
capture mkdir "`t20'"
local lib20 "`t20'/datalib"
python: import shutil; shutil.copytree(r"`libroot'", r"`lib20'")

* (a) a good scan saves both copies
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`lib20'")
local n20 = r(n_versions)
local c20loc `"`r(loccsv)'"'
local c20lib "`lib20'/.datalib/catalog.csv"
assert `n20' > 0
_t20_rows `"`c20lib'"'
assert r(n) == `n20'
_t20_rows `"`c20loc'"'
assert r(n) == `n20'

* (b) the walk finds nothing: refused, said, rc 0, both copies unchanged
python: import os, shutil; os.makedirs(r"`t20'/away"); [shutil.move(os.path.join(r"`lib20'", d), r"`t20'/away") for d in os.listdir(r"`lib20'") if not d.startswith(".")]
capture frame drop dtlb_catalog
tempfile cap20
quietly log using "`cap20'", replace text name(cap20)
capture noisily _dtlb_catalog, scan path("`lib20'")
local rc20  = _rc
local ref20 = r(save_refused)
local kep20 = r(kept_n)
local slb20 = r(saved_lib)
local slc20 = r(saved_local)
local sfl20 = r(save_failed)
local nv20  = r(n_versions)
quietly log close cap20
assert `rc20' == 0
assert `nv20' == 0
assert `ref20' == 1 & `kep20' == `n20'
assert `slb20' == 0 & `slc20' == 0 & `sfl20' == 0
_t20_rows `"`c20lib'"'
assert r(n) == `n20'
_t20_rows `"`c20loc'"'
assert r(n) == `n20'
local warn20 = 0
tempname f20
file open `f20' using "`cap20'", read text
file read `f20' l20
while r(eof)==0 {
    if strpos(`"`macval(l20)'"', "Warning:") local warn20 = `warn20' + 1
    file read `f20' l20
}
file close `f20'
assert `warn20' > 0
display as result "PASS: an empty walk over a catalogue of `n20' vintages saves nothing, says so, and returns rc 0"

* (c) through datalib list: the rescan says no vintages and keeps no key;
*     with the folders back, a read without -rescan- finds the saved catalogue
capture frame drop dtlb_catalog
quietly datalib list, library("`lib20'") rescan
* r(n) is a macro from datalib list, so compared as text / converted
assert "`r(n)'" == "0"
assert `"${dtlb_list_root}"' == ""
python: import os, shutil; [shutil.move(os.path.join(r"`t20'/away", d), r"`lib20'") for d in os.listdir(r"`t20'/away")]
quietly datalib list, library("`lib20'")
assert real("`r(n)'") > 0 & real("`r(n)'") < .
display as result "PASS: after the empty walk, the saved catalogue still answers datalib list"

* (d) a library that really is empty, with nothing saved, is saved
local lib20e "`t20'/empty/datalib"
capture mkdir "`t20'/empty"
capture mkdir "`lib20e'"
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`lib20e'")
assert r(save_refused) == 0
assert r(saved_local) == 1
assert r(save_failed) == 0
display as result "PASS: an empty library with nothing saved for it is saved as empty"

* (e) a folder that is not a library: a Note with its own copy saved (rc 0);
*     with its own copy failing too, no copy is saved, and that is r(603)
local nl20 "`t20'/notalib"
capture mkdir "`nl20'"
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`nl20'")
assert r(not_a_library) == 1 & r(saved_local) == 1 & r(save_failed) == 0
local nl20loc `"`r(loccsv)'"'
mata: st_local("nl20b", pathbasename(st_local("nl20loc")))
global DTLB_TEST_NOREAD `"`nl20b'"'
capture frame drop dtlb_catalog
capture noisily _dtlb_catalog, scan path("`nl20'")
local rc20e = _rc
global DTLB_TEST_NOREAD
assert `rc20e' == 603
display as result "PASS: not a library is a note with the own copy saved, and r(603) when that copy fails too"

capture frame drop dtlb_catalog
capture frame drop dtlb_catalog_unsaved
global dtlb_list_root ""
capture erase `"`c20loc'"'
capture erase `"`=substr(`"`c20loc'"', 1, strlen(`"`c20loc'"') - 4)'.yml"'
capture erase `"`=subinstr(`"`c20loc'"', ".csv", ".scans.csv", 1)'"'
capture python: import shutil; shutil.rmtree(r"`t20'", ignore_errors=True)

*===============================================================================
* TEST 21 — each copy that fails is a warning; no copy saved stops (#235)
*===============================================================================
* TEST 12e covers this with a directory planted where a file must go; this is
* the same rule through the read-back hook ($DTLB_TEST_NOREAD), which fails
* exactly the copy whose path it names, so all three cases are run on one
* tree: the shared copy only, the own copy only, and both.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 21 — a failed copy is a warning; no copy saved is r(603)"
display as text _dup(80) "="

local t21 "`QATMP'/dltest21"
capture python: import shutil; shutil.rmtree(r"`t21'", ignore_errors=True)
capture mkdir "`t21'"
local lib21 "`t21'/datalib"
python: import shutil; shutil.copytree(r"`libroot'", r"`lib21'")
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`lib21'")
local n21 = r(n_versions)
local loc21 `"`r(loccsv)'"'
mata: st_local("loc21b", pathbasename(st_local("loc21")))

* (a) the shared copy fails: warning, rc 0, own copy saved, nothing kept
capture frame drop dtlb_catalog
capture frame drop dtlb_catalog_unsaved
global DTLB_TEST_NOREAD "/.datalib/catalog.csv"
capture noisily _dtlb_catalog, scan path("`lib21'")
local rc21 = _rc
local a21 "`r(saved_lib)' `r(saved_local)' `r(save_failed)' [`r(unsaved)']"
global DTLB_TEST_NOREAD
assert `rc21' == 0
assert `"`a21'"' == "0 1 0 []"
capture frame dtlb_catalog_unsaved: describe, short
assert _rc != 0
display as result "PASS: the shared copy failing is rc 0 with the own copy saved and nothing kept"

* (b) the own copy fails: rc 0, shared copy saved
capture frame drop dtlb_catalog
global DTLB_TEST_NOREAD `"`loc21b'"'
capture noisily _dtlb_catalog, scan path("`lib21'")
local rc21 = _rc
local b21 "`r(saved_lib)' `r(saved_local)' `r(save_failed)' [`r(unsaved)']"
global DTLB_TEST_NOREAD
assert `rc21' == 0
assert `"`b21'"' == "1 0 0 []"
display as result "PASS: the own copy failing is rc 0 with the shared copy saved"

* (c) both fail: r(603), and the catalogue kept in dtlb_catalog_unsaved
capture frame drop dtlb_catalog
global DTLB_TEST_NOREAD ".csv"
capture noisily _dtlb_catalog, scan path("`lib21'")
local rc21 = _rc
global DTLB_TEST_NOREAD
assert `rc21' == 603
capture frame dtlb_catalog_unsaved: describe, short
assert _rc == 0
frame dtlb_catalog_unsaved: quietly count
assert r(N) == `n21'
display as result "PASS: both copies failing is r(603), with the `n21' rows kept in dtlb_catalog_unsaved"

* (d) a clean scan after it: silent, and the leftover frame goes
capture frame drop dtlb_catalog
quietly _dtlb_catalog, scan path("`lib21'")
assert r(save_note) == 0 & r(save_failed) == 0
capture frame dtlb_catalog_unsaved: describe, short
assert _rc != 0
display as result "PASS: a clean scan afterwards says nothing and drops the leftover frame"

capture frame drop dtlb_catalog
capture erase `"`loc21'"'
capture erase `"`=substr(`"`loc21'"', 1, strlen(`"`loc21'"') - 4)'.yml"'
capture erase `"`=subinstr(`"`loc21'"', ".csv", ".scans.csv", 1)'"'
capture python: import shutil; shutil.rmtree(r"`t21'", ignore_errors=True)

*-- leave the fixture as it was found ------------------------------------------
* The fixture is COMMITTED. A suite that leaves generated files inside it makes
* the next -git status- lie about the working tree.
capture erase "`libroot'/.datalib/catalog.csv"
capture erase "`libroot'/.datalib/scans.csv"
capture erase "`libroot'/.datalib/catalog.yml"

* Undo qa/_qa_scratch.do if this suite made the folder, run on its own (#229).
local qa_failed = (${dtlb_cat_fail} > 0)
include "`repo'/qa/_qa_scratch_end.do"

display _newline as result _dup(80) "="
if (${dtlb_cat_fail} > 0) {
    display as error "${dtlb_cat_fail} CHECK(S) FAILED -- see the FAIL lines above."
    capture log close
    exit 9
}
display as result "ALL TESTS PASSED"
display as result _dup(80) "="

*-- cleanup: nothing to do. The fixture is committed, not generated, so this
*-- suite creates no tree to remove. (It once pointed at qa/fixtures/clean.sh,
*-- retired with build.sh.)

log close
