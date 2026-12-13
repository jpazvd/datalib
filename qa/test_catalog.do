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
quietly run "`repo'/stata/src/d/datalib_browse.ado"

local t9lib "`c(tmpdir)'/dltest9/datalib"
capture mkdir "`c(tmpdir)'/dltest9"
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

assert `"`hdr'"' == "scanned_at,user,host,os,platform,datalib,format,root,n_vintages,seconds,root_unc,walk_id"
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
* fits no layout; and the version column is checked against the file's stamp.
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 15b — old scan-log rows keep their columns"
display as text _dup(80) "="

local slog "`libroot'/.datalib/scans.csv"
local h2   "scanned_at,user,host,os,platform,datalib,format,root,n_vintages,seconds"
local h3   "scanned_at,user,host,os,platform,datalib,format,root,n_vintages,seconds,root_unc,walk_id"
local h1   "scanned_at,user,host,os,stata,datalib,format,n_vintages,seconds"
local r1a  "2026-09-03T12:00:19,u1,host-a,Windows,17,1.15.0,1,729,182.0"
local r1b  "2026-09-03T11:28:21,u1,host-a,Windows,17,1.15.0,1,729,177.0"
local m1a  "2026-09-03T12:00:19,u1,host-a,Windows,Stata 17,1.15.0,1,,729,182.0,,"
local m1b  "2026-09-03T11:28:21,u1,host-a,Windows,Stata 17,1.15.0,1,,729,177.0,,"
local r2   "2026-11-20T09:00:00,u2,host-b,Windows,Stata 17,1.16.0,2,L:/datalib,1074,240.5"
local m2   "2026-11-20T09:00:00,u2,host-b,Windows,Stata 17,1.16.0,2,L:/datalib,1074,240.5,,"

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
    assert length(`"`_l'"') - length(subinstr(`"`_l'"', ",", "", .)) == 11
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

*-- (3) the datalib column is the running file's own stamp -----------------------
findfile _dtlb_catalog.ado
tempname vh
file open `vh' using `"`r(fn)'"', read text
file read `vh' vl
local stampv ""
while (r(eof)==0 & "`stampv'"=="") {
    if (regexm(`"`vl'"', "^\*! *v?([0-9]+\.[0-9]+\.[0-9]+)")) local stampv = regexs(1)
    file read `vh' vl
}
file close `vh'
assert "`stampv'" != ""
_t15b_read "`slog'"
local _r1 `"`r(l1)'"'
assert length(`"`_r1'"') - length(subinstr(`"`_r1'"', ",", "", .)) == 11
assert ustrregexm(`"`_r1'"', "^(?:[^,]*,){5}([^,]*),")
assert "`=ustrregexs(1)'" == "`stampv'"
display as result "PASS: the new row records datalib `stampv', the version of the file that wrote it"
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
assert ustrregexm(`"`srow'"', ",([^,]*)$")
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
local t16   "`c(tmpdir)'/dltest16b"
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
quietly _dtlb_catalog, scan path("`libroot'")
local l_loccsv  `"`r(loccsv)'"'
assert `"`l_loccsv'"' != ""
local l_locinfo = substr(`"`l_loccsv'"', 1, strlen(`"`l_loccsv'"') - 4) + ".scans.csv"
confirm file `"`l_locinfo'"'
local lr = subinstr("`libroot'", "\", "/", .)
erase "`libroot'/.datalib/catalog.csv"
erase "`libroot'/.datalib/scans.csv"

tempname mh
file open `mh' using `"`l_locinfo'"', write text replace
file write `mh' "`h3'" _n "2026-12-13T10:00:00,u,h,Windows,Stata 17,2.1.2,3,Z:/another/library,`n16',1.0,," _n
file close `mh'
capture frame drop dtlb_catalog
capture _dtlb_catalog, load path("`libroot'")
assert r(loaded) == 0
display as result "PASS: a mirror whose scan log names another root is refused"

file open `mh' using `"`l_locinfo'"', write text replace
file write `mh' "`h3'" _n "2026-12-13T10:00:00,u,h,Windows,Stata 17,2.1.2,3,`libroot',`n16',1.0,," _n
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

local t12 "`c(tmpdir)'/dltest12"
capture mkdir "`t12'"
local oldlib "`t12'/oldlib"
capture erase "`oldlib'/.datalib/marker"
capture erase "`oldlib'/.datalib/catalog.csv"
capture erase "`oldlib'/.datalib/scans.csv"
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

local t12c "`c(tmpdir)'/dltest12c"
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
*===============================================================================
display _newline as text _dup(80) "="
display as text "TEST 12e — a failed save is said, with the way to keep the catalogue"
display as text _dup(80) "="

local t12e "`c(tmpdir)'/dltest12e"
local lib12e "`t12e'/datalib"
capture rmdir "`lib12e'/.datalib/catalog.csv"
capture erase "`lib12e'/.datalib/scans.csv"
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
quietly log close cap12e

assert `e_slib' == 0
assert `e_sloc' == 1
assert `e_note' == 1
assert `e_librc' != 0
assert `"`e_unsv'"' == "dtlb_catalog_unsaved"
assert `e_nv' == 1

local said12e = 0
local keep12e = 0
tempname f12e
file open `f12e' using "`cap12e'", read text
file read `f12e' l12e
while r(eof)==0 {
    if strpos(`"`macval(l12e)'"', "Note:")                local said12e = `said12e' + 1
    if strpos(`"`macval(l12e)'"', "dtlb_catalog_unsaved") local keep12e = `keep12e' + 1
    file read `f12e' l12e
}
file close `f12e'
assert `said12e' > 0
assert `keep12e' > 0
display as result "PASS: a shared copy that could not be written is said, with r() for callers"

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

* (c) through the datalib search, which scans under -capture quietly- and
*     then drops dtlb_catalog: the note still reaches the user, and the frame
*     it names is still there.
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
    if strpos(`"`macval(l12e)'"', "Note:")                local said12e2 = `said12e2' + 1
    file read `f12e' l12e
}
file close `f12e'
assert `said12e2' > 0
capture frame dtlb_catalog_unsaved: describe, short
assert _rc == 0
display as result "PASS: datalib's quiet scan still says it, and keeps the frame it names"

* (d) the per-user copy fails too: a warning, naming DATALIB_CONFIG_DIR
local e_logs = subinstr(`"`e_loc'"', ".csv", ".scans.csv", 1)
capture erase `"`e_loc'"'
capture mkdir `"`e_loc'"'
mata: st_local("blk12e2", strofreal(direxists(st_local("e_loc"))))
assert "`blk12e2'" == "1"
capture frame drop dtlb_catalog
tempfile cap12e3
quietly log using "`cap12e3'", replace text name(cap12e3)
_dtlb_catalog, scan path("`lib12e'")
local e_sloc2 = r(saved_local)
local e_locrc = r(loc_rc)
quietly log close cap12e3
assert `e_sloc2' == 0
assert `e_locrc' != 0
local warn12e = 0
local env12e = 0
file open `f12e' using "`cap12e3'", read text
file read `f12e' l12e
while r(eof)==0 {
    if strpos(`"`macval(l12e)'"', "Warning:")           local warn12e = `warn12e' + 1
    if strpos(`"`macval(l12e)'"', "DATALIB_CONFIG_DIR") local env12e = `env12e' + 1
    file read `f12e' l12e
}
file close `f12e'
assert `warn12e' > 0
assert `env12e' > 0
display as result "PASS: a per-user copy that could not be written is a warning that says what to do"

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
capture erase `"`e_logs'"'
capture erase "`lib12e'/.datalib/catalog.csv"
capture erase "`lib12e'/.datalib/scans.csv"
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

local t12d "`c(tmpdir)'/dltest12d"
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

*-- leave the fixture as it was found ------------------------------------------
* The fixture is COMMITTED. A suite that leaves generated files inside it makes
* the next -git status- lie about the working tree.
capture erase "`libroot'/.datalib/catalog.csv"
capture erase "`libroot'/.datalib/scans.csv"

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
