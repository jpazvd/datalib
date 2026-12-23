*===============================================================================
* qa/test_conformance.do  --  CONF family: the shared golden cases, in Stata
*-------------------------------------------------------------------------------
* The cross-language contract cases in tests/ run against the committed fixture
* library tests/fixtures/library, unmodified. The R leg runs the same four
* files (R/tests/testthat/test-conformance-*.R), the Python leg too
* (python/tests/test_conformance_*.py); this is the Stata leg's run.
*
*   CONF-R  tests/cases_resolve.csv    datalib_resolve -> r(vintage_folder)
*   CONF-L  tests/cases_load.csv       datalib_load    -> _N, windex5==8 kept,
*                                                         ctrycode/year present
*   CONF-D  the registry default (v1.14.1; contract 2): module() omitted loads
*           the registry's DEFAULT modules the vintage has, naming the absent
*           ones and the vintage's other registry modules
*   CONF-I  the IPUMS registry join (contract 2): the verified keys, the serial
*           trap, the birth level (bh) and its refusal next to person modules
*   CONF-Z  OPT-IN, a real library: set DATALIB_ZSMOKE to its root (for example
*           Z:/datalib) and the BLR and BGD 2019 MICS v04 IPUMS defaults are
*           loaded from it. Skipped otherwise. Read-only: nothing is written.
*   CONF-E  tests/cases_enumerate.csv  datalib_countries / _surveys /
*                                       _vintages / _adaptations -> value set
*   CONF-F  tests/cases_files.csv      datalib_files -> the names as stored
*                                       (#159)
*
* Provenance: Parts 1, 2 and 7 of stata/tests/run_conformance.do in
* unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6), ported with the case
* loops, the field lists and the comparisons unchanged. Changed: the output is
* this runner's PASS:/FAIL: lines and completion sentinel (qa/run_tests.do
* reads the log, not the return code), the working-tree commands come from the
* adopath rather than from -run- one by one, and the suite takes the
* repository root as its argument like the other suites.
*
* NOT PORTED, and why: upstream's Parts 3-6 and 8-12 test its own Stata-only
* surface -- dispatch equivalence (here: qa/test_dispatch.do), -datalib_root,
* find-, -getuserconfig, init-, the CFG config cases (here: qa/test_config_seam.do),
* tests/error_taxonomy.csv and tests/cases_filekind.csv (neither exists in this
* repository), config/surface.yml acceptance, -datalib, update- (absent here,
* divergence register row 4), and datalib_explorer / datalib_index, which have
* their own suites. Only the shared case files are the cross-language
* contract, and those are what this suite runs: the three ported from upstream,
* and tests/cases_files.csv, added here for #159 (no upstream counterpart).
*
* Run: stata -b do qa/test_conformance.do [<repo-root>]
* Exit code: non-zero on any failure.
*===============================================================================

clear all
set more off
version 16

local repo `"`1'"'
if (`"`repo'"' == "") local repo `"`c(pwd)'"'
local repo = subinstr(`"`repo'"', "\", "/", .)

* This run's scratch folder; the per-user catalogue copies go there too, so a
* suite run on its own writes nothing into the operator's ~/.datalib (#229).
include "`repo'/qa/_qa_scratch.do"

capture log close _all
capture mkdir "`repo'/qa/logs"
log using "`repo'/qa/logs/test_conformance.log", replace text

* The working tree, not an installed copy: a wrapper under test must not be
* paired with an older installed copy of a command it calls.
adopath ++ "`repo'/stata/src/_"
adopath ++ "`repo'/stata/src/d"
adopath ++ "`repo'/stata/src/g"

local ROOT "`repo'/tests/fixtures/library"
capture confirm file "`ROOT'/ZWE/ZWE_2019_MICS/ZWE_2019_MICS_v02_M/Data/Stata/ZWE_2019_MICS_v02_M_household.dta"
if (_rc) {
    display as error "SKIP: Fixtures missing -- tests/fixtures/library is not in this tree"
    log close
    exit 0
}

* Session state the cases touch, restored at the end.
local dl_saved  `"${datalib}"'
local dlc_saved `"${datalib_checked}"'

local fails 0
local total 0

*===============================================================================
display as text _dup(80) "="
display as text "CONF-R -- resolve cases (tests/cases_resolve.csv)"
display as text _dup(80) "="
*===============================================================================
import delimited "`repo'/tests/cases_resolve.csv", varnames(1) stringcols(_all) clear
local N = _N
forvalues i = 1/`N' {
    foreach v in case_id country year survey kind collection master_version ///
                 adaptation_version expect_error expect_vintage_folder {
        local `v' = `v'[`i']
        if ("``v''"==".") local `v' ""
    }
    local ++total
    capture datalib_resolve, country(`country') year(`year') survey(`survey') ///
        kind(`kind') collection(`collection') master_version(`master_version') ///
        adaptation_version(`adaptation_version') root("`ROOT'")
    local rc = _rc
    if ("`expect_error'"!="") {
        if (`rc'==0) {
            display as error "FAIL: `case_id' expected an error, got success"
            local ++fails
        }
        else display as result "PASS: `case_id' (error as expected, rc=`rc')"
    }
    else if (`rc'!=0) {
        display as error "FAIL: `case_id' unexpected rc=`rc'"
        local ++fails
    }
    else if ("`r(vintage_folder)'" != "`expect_vintage_folder'") {
        display as error "FAIL: `case_id' got `r(vintage_folder)', expected `expect_vintage_folder'"
        local ++fails
    }
    else display as result "PASS: `case_id' -> `r(vintage_folder)'"
}

*===============================================================================
display as text _dup(80) "="
display as text "CONF-L -- load cases (tests/cases_load.csv)"
display as text _dup(80) "="
*===============================================================================
* Content equivalence: row count, windex5==8 preserved (loaders never mutate
* values), and the ctrycode/year provenance columns.
import delimited "`repo'/tests/cases_load.csv", varnames(1) stringcols(_all) clear
local N = _N
forvalues i = 1/`N' {
    foreach v in case_id country year survey kind collection modules ///
                 master_version nomerge expect_error expect_n expect_windex8 ///
                 expect_provenance {
        local `v' = `v'[`i']
        if ("``v''"==".") local `v' ""
    }
    * stash the remaining rows: datalib_load replaces the data in memory
    tempfile stash
    quietly save `stash'

    local ++total
    capture noisily datalib_load, country(`country') year(`year') survey(`survey') ///
        kind(`kind') collection(`collection') modules(`modules') ///
        master_version(`master_version') `nomerge' clear root("`ROOT'")
    local rc = _rc
    if ("`expect_error'"!="") {
        if (`rc'==0) {
            display as error "FAIL: `case_id' expected an error, got success"
            local ++fails
        }
        else display as result "PASS: `case_id' (error as expected, rc=`rc')"
    }
    else if (`rc'!=0) {
        display as error "FAIL: `case_id' unexpected rc=`rc'"
        local ++fails
    }
    else {
        local ok 1
        if (_N != real("`expect_n'")) {
            display as error "FAIL: `case_id' got _N=" _N ", expected `expect_n'"
            local ++fails
            local ok 0
        }
        if ("`expect_windex8'"!="") & (`ok') {
            quietly count if windex5==8
            if (r(N) != real("`expect_windex8'")) {
                display as error "FAIL: `case_id' windex5==8 count " r(N) ", expected `expect_windex8'"
                local ++fails
                local ok 0
            }
        }
        if ("`expect_provenance'"=="1") & (`ok') {
            capture confirm variable ctrycode
            local rc1 = _rc
            capture confirm variable year
            if (`rc1' != 0) | (_rc != 0) {
                display as error "FAIL: `case_id' provenance columns ctrycode/year missing"
                local ++fails
                local ok 0
            }
        }
        if (`ok') display as result "PASS: `case_id' (_N=" _N ")"
    }
    use `stash', clear
}

*===============================================================================
display as text _dup(80) "="
display as text "CONF-E -- enumerator cases (tests/cases_enumerate.csv)"
display as text _dup(80) "="
*===============================================================================
* The contract pins the VALUE SET an enumerator returns, not the container, so
* Stata's r() strings are normalised to the same sorted list R and Python
* assert from their own return types.
import delimited "`repo'/tests/cases_enumerate.csv", varnames(1) stringcols(_all) clear
local NE = _N
forvalues i = 1/`NE' {
    foreach v in case_id fn country year survey expect_values {
        local `v' = `v'[`i']
        if ("``v''"==".") local `v' ""
    }
    local ++total
    local got ""
    local erc 0

    if ("`fn'"=="countries") {
        capture datalib_countries, root("`ROOT'")
        local erc = _rc
        local got `"`r(countries)'"'
        local got : list sort got
    }
    else if ("`fn'"=="surveys") {
        capture datalib_surveys, country("`country'") root("`ROOT'")
        local erc = _rc
        local got `"`r(surveys)'"'
        local got : list sort got
    }
    else if ("`fn'"=="vintages") {
        capture datalib_vintages, country("`country'") year("`year'") ///
                                  survey("`survey'") root("`ROOT'")
        local erc = _rc
        local raw `"`r(masters)'"'
        * NUMERIC ascending: -: list sort- is a string sort and would order the
        * masters 9 and 10 as "10 9".
        local got ""
        if (`"`raw'"'!="") {
            numlist `"`raw'"', sort
            local got `"`r(numlist)'"'
        }
    }
    else if ("`fn'"=="adaptations") {
        capture datalib_adaptations, country("`country'") year("`year'") ///
                                     survey("`survey'") root("`ROOT'")
        local erc = _rc
        local got `"`r(collections)'"'
        local got : list sort got
    }
    else {
        display as error "FAIL: `case_id' unknown fn `fn' in cases_enumerate.csv"
        local ++fails
        continue
    }

    if (`erc'!=0) {
        display as error "FAIL: `case_id' (`fn') rc=`erc' (expected a value list)"
        local ++fails
    }
    else if (`"`got'"'!=`"`expect_values'"') {
        display as error `"FAIL: `case_id' (`fn') expected [`expect_values'] got [`got']"'
        local ++fails
    }
    else display as result `"PASS: `case_id' (`fn' -> `got')"'
}

*===============================================================================
display as text _dup(80) "="
display as text "CONF-F -- file listing cases (tests/cases_files.csv)"
display as text _dup(80) "="
*===============================================================================
* #159: the names one section lists, spelled as stored; pattern() matched
* case-insensitively; sidecars never listed. Without -respectcase- this leg
* returned every name lowercased on Windows, so f01-f03 and f05 failed here
* while R and Python passed. Normalised as CONF-E: the names, sorted.
import delimited "`repo'/tests/cases_files.csv", varnames(1) stringcols(_all) clear
local NF = _N
forvalues i = 1/`NF' {
    foreach v in case_id country year survey kind collection section pattern ///
                 expect_values {
        local `v' = `v'[`i']
        if ("``v''"==".") local `v' ""
    }
    local ++total
    capture datalib_files, country(`country') year(`year') survey(`survey') ///
        kind(`kind') collection(`collection') section(`section') ///
        pattern(`"`pattern'"') root("`ROOT'")
    local erc = _rc
    local got `"`r(files)'"'
    local got : list sort got
    * -: list sort- keeps the quotes a name came with; the corpus has none.
    local got : list clean got
    if (`erc'!=0) {
        display as error "FAIL: `case_id' rc=`erc' (expected a file list)"
        local ++fails
    }
    else if (`"`got'"'!=`"`expect_values'"') {
        display as error `"FAIL: `case_id' expected [`expect_values'] got [`got']"'
        local ++fails
    }
    else display as result `"PASS: `case_id' (`got')"'
}

*===============================================================================
display as text _dup(80) "="
display as text "CONF-D -- the registry default: the registry's default modules the vintage has"
display as text _dup(80) "="
*===============================================================================
* v1.14.1, the same rule and the same notes in R and Python. Each case is a
* load whose console output is captured (widened first, so a note is one line)
* and searched for a note. Registry contract 2: IPUMS defaults to hh and hl;
* the fixture vintage holds hh hl ch wm bh, so the default names the other
* three in a second note.
local XNOTE "note: the IPUMS default is hh hl; this vintage also has ch wm bh, loaded only when you name them."
local SNOTE "note: serial is a record counter (each IPUMS file numbers its own rows), not an identifier: never join on it. IPUMS households are identified by sample cluster hhno."
local NOTE  "note: the IPUMS registry loads 2 modules by default; this vintage has 1 (hh). Not found: hl."
capture program drop _conf_capture
program define _conf_capture, rclass
    * runs the command in `0', returns rc and whether the needle line appeared
    gettoken needle 0 : 0
    local _ls0 = c(linesize)
    set linesize 240
    tempfile cap
    quietly log using "`cap'", replace text name(confd)
    capture noisily `0'
    local rc = _rc
    local n  = _N
    quietly log close confd
    set linesize `_ls0'
    local saw 0
    local anynote 0
    local sawser 0
    tempname fh
    file open `fh' using "`cap'", read text
    file read `fh' l
    while r(eof)==0 {
        if (`"`macval(l)'"'==`"`needle'"') local saw 1
        if (strpos(`"`macval(l)'"', "note: the ")==1 & (strpos(`"`macval(l)'"', " registry loads ")>0 | strpos(`"`macval(l)'"', " default is ")>0)) local anynote 1
        if (strpos(`"`macval(l)'"', "note: serial is a record counter")==1) local sawser 1
        file read `fh' l
    }
    file close `fh'
    return scalar rc = `rc'
    return scalar n  = `n'
    return scalar saw = `saw'
    return scalar anynote = `anynote'
    return scalar sawser = `sawser'
end

* (a) IPUMS fixture, module() omitted: hh and hl, joined -- 7 persons -- and
*     the note naming what the default leaves out
local ++total
_conf_capture `"`XNOTE'"' datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) clear root("`ROOT'")
if (r(rc)!=0 | r(n)!=7 | r(saw)!=1) {
    display as error "FAIL: d-a IPUMS default rc=" r(rc) " N=" r(n) " note=" r(saw) " (want 0, 7, 1)"
    local ++fails
}
else display as result "PASS: d-a IPUMS default loads hh hl (7 rows) and names ch wm bh"

* (a2) ... and says that serial is a record counter, once
local ++total
_conf_capture `"`SNOTE'"' datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) clear root("`ROOT'")
if (r(rc)!=0 | r(saw)!=1) {
    display as error "FAIL: d-a2 IPUMS load: serial note=" r(saw) " (want 1)"
    local ++fails
}
else display as result "PASS: d-a2 an IPUMS load says serial is a record counter"

* (b) a full HLT vintage: every registry module present, no note, no serial note
local ++total
_conf_capture `"`XNOTE'"' datalib_load, country(ZWE) year(2019) survey(MICS) collection(HLT) clear root("`ROOT'")
if (r(rc)!=0 | r(n)!=6 | r(anynote)!=0 | r(sawser)!=0) {
    display as error "FAIL: d-b full HLT default rc=" r(rc) " N=" r(n) " note=" r(anynote) " serial=" r(sawser) " (want 0, 6, 0, 0)"
    local ++fails
}
else display as result "PASS: d-b full HLT vintage loads all four modules, no note"

* (c) an explicit module() naming a module the vintage lacks still errors
local ++total
capture datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) modules(hh fs) clear root("`ROOT'")
if (_rc!=601) {
    display as error "FAIL: d-c explicit modules(hh fs) rc=`=_rc' (want 601)"
    local ++fails
}
else display as result "PASS: d-c explicit modules(hh fs) is still an error (rc 601)"

* (d) a default module absent (hl): hh alone, the absent one named;
* (d2) none of the default modules present: rc 601, naming them
tempfile stub
local T = subinstr("`stub'", "\", "/", .) + "_confd"
local V "`T'/ZWE/ZWE_2019_MICS/ZWE_2019_MICS_v02_M_v01_A_IPUMS"
local S "ZWE_2019_MICS_v02_M_v01_A_IPUMS"
foreach d in "`T'" "`T'/ZWE" "`T'/ZWE/ZWE_2019_MICS" "`T'/ZWE/ZWE_2019_MICS/ZWE_2019_MICS_v02_M" "`V'" "`V'/Data" "`V'/Data/Stata" {
    capture mkdir "`d'"
}
copy "`ROOT'/ZWE/ZWE_2019_MICS/`S'/Data/Stata/`S'_hh.dta" "`V'/Data/Stata/`S'_hh.dta", replace
local ++total
_conf_capture `"`NOTE'"' datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) clear root("`T'")
if (r(rc)!=0 | r(n)!=3 | r(saw)!=1) {
    display as error "FAIL: d-d hl absent rc=" r(rc) " N=" r(n) " note=" r(saw) " (want 0, 3, 1)"
    local ++fails
}
else display as result "PASS: d-d a default module absent: the others load, the absent one named"
capture erase "`V'/Data/Stata/`S'_hh.dta"
copy "`ROOT'/ZWE/ZWE_2019_MICS/`S'/Data/Stata/`S'_wm.dta" "`V'/Data/Stata/`S'_wm.dta", replace
local ++total
_conf_capture "No module the IPUMS registry loads by default" datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) clear root("`T'")
if (r(rc)!=601) {
    display as error "FAIL: d-d2 no default module present rc=" r(rc) " (want 601)"
    local ++fails
}
else display as result "PASS: d-d2 no default module present: rc 601"
capture erase "`V'/Data/Stata/`S'_wm.dta"

* (e) -quietly- silences the notes, as it does the loader's other notes
local ++total
_conf_capture `"`XNOTE'"' quietly datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) clear root("`ROOT'")
if (r(rc)!=0 | r(n)!=7 | r(anynote)!=0 | r(sawser)!=0) {
    display as error "FAIL: d-e quietly: rc=" r(rc) " N=" r(n) " note=" r(anynote) " serial=" r(sawser) " (want 0, 7, 0, 0)"
    local ++fails
}
else display as result "PASS: d-e quietly datalib_load prints no note"
clear

*===============================================================================
display as text _dup(80) "="
display as text "CONF-I -- the IPUMS registry join: verified keys, the serial trap, births"
display as text _dup(80) "="
*===============================================================================
* The keys are the ones verified on the real deposits (collections.yml): hh
* sample cluster hhno, person modules + their own line variable read as
* line_number, bh + linenobh. Every fixture module carries <m>_ref =
* 100*cluster+hhno, so a join that pairs the wrong household shows as unequal
* refs. Same cases: python/tests/test_conformance_load.py,
* R/tests/testthat/test-conformance-load.R.
capture program drop _conf_refs
program define _conf_refs, rclass
    * rows where two refs are both present but differ (a wrong pairing)
    args a b
    * -1 when either ref is absent (the load failed): a FAIL line, not a crash
    capture confirm variable `a' `b', exact
    if (_rc) {
        return scalar bad = -1
        exit
    }
    quietly count if !missing(`a') & !missing(`b') & `a'!=`b'
    return scalar bad = r(N)
end

* (a) the trap is armed: joined on (sample serial) -- what isid accepts in
*     every file -- ch's rows land on other households
local S "ZWE_2019_MICS_v02_M_v01_A_IPUMS"
local F "`ROOT'/ZWE/ZWE_2019_MICS/`S'/Data/Stata/`S'"
local ++total
quietly use "`F'_ch.dta", clear
quietly merge 1:1 sample serial using "`F'_hh.dta", keep(match) nogenerate
_conf_refs ch_ref hh_ref
if (r(bad)!=_N | _N==0) {
    display as error "FAIL: i-a the fixture's serial does not mislead (bad=" r(bad) " of " _N ")"
    local ++fails
}
else display as result "PASS: i-a joined on serial, `=_N' of `=_N' ch rows land on another household (the trap)"

* (b) the default join puts every person on their own household
local ++total
capture noisily datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) clear root("`ROOT'")
local _rc = _rc
local _plan `"`r(mergeplan)'"'
local _mods `"`r(modules)'"'
_conf_refs hl_ref hh_ref
if (`_rc'!=0 | `"`_plan'"'!="hl <- hh" | `"`_mods'"'!="hh hl" | r(bad)!=0 | _N!=7) {
    display as error `"FAIL: i-b default rc=`_rc' plan=[`_plan'] modules=[`_mods'] bad=`=r(bad)' N=`=_N'"'
    local ++fails
}
else display as result "PASS: i-b default: plan hl <- hh, 7 rows, every person on their own household"

* (c) lineno is read as line_number (and not left beside it)
local ++total
capture confirm variable line_number, exact
local _a = _rc
capture confirm variable lineno, exact
local _b = _rc
if (`_a'!=0 | `_b'==0) {
    display as error "FAIL: i-c hl's lineno not renamed to line_number"
    local ++fails
}
else display as result "PASS: i-c hl's lineno is line_number"

* (d) ch and hh: the serial trap does not spring -- 2 children plus household
*     A, which has none (outer join): 3 rows, refs equal
local ++total
capture noisily datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) modules(hh ch) clear root("`ROOT'")
local _rc = _rc
_conf_refs ch_ref hh_ref
local _bad = r(bad)
capture confirm variable linemc, exact
local _mc = _rc
if (`_rc'!=0 | `_bad'!=0 | _N!=3 | `_mc'!=0) {
    display as error "FAIL: i-d modules(hh ch) rc=`_rc' bad=`_bad' N=`=_N' linemc=`_mc' (want 0, 0, 3, 0)"
    local ++fails
}
else display as result "PASS: i-d modules(hh ch): 3 rows, each child on its own household, linemc kept as is"

* (e) person modules chain on the person keys: hl ch wm hh, 7 rows, all refs equal
local ++total
capture noisily datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) modules(hh hl ch wm) clear root("`ROOT'")
local _rc = _rc
local _bad 0
foreach r in ch_ref wm_ref hh_ref {
    _conf_refs hl_ref `r'
    local _bad = `_bad' + r(bad)
}
if (`_rc'!=0 | `_bad'!=0 | _N!=7) {
    display as error "FAIL: i-e modules(hh hl ch wm) rc=`_rc' bad=`_bad' N=`=_N' (want 0, 0, 7)"
    local ++fails
}
else display as result "PASS: i-e modules(hh hl ch wm): 7 rows, every module on the right household"

* (f) bh alone: 4 births, linewm read as line_number, linenobh kept
local ++total
capture noisily datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) modules(bh) clear root("`ROOT'")
local _rc = _rc
capture confirm variable line_number linenobh, exact
local _v = _rc
if (`_rc'!=0 | _N!=4 | `_v'!=0) {
    display as error "FAIL: i-f modules(bh) rc=`_rc' N=`=_N' vars=`_v' (want 0, 4, 0)"
    local ++fails
}
else display as result "PASS: i-f modules(bh): 4 births, line_number is the mother's line"

* (g) bh with hh: births the base, the household attached m:1 -- 4 births plus
*     household B, which has none (outer join): 5 rows
local ++total
capture noisily datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) modules(hh bh) clear root("`ROOT'")
local _rc = _rc
local _plan `"`r(mergeplan)'"'
local _keys `"`r(keys)'"'
_conf_refs bh_ref hh_ref
local _bad = r(bad)
if (`_rc'!=0 | _N!=5 | `_bad'!=0 | `"`_plan'"'!="bh <- hh" | `"`_keys'"'!="sample cluster hhno line_number linenobh") {
    display as error `"FAIL: i-g modules(hh bh) rc=`_rc' N=`=_N' bad=`_bad' plan=[`_plan'] keys=[`_keys']"'
    local ++fails
}
else display as result "PASS: i-g modules(hh bh): bh <- hh on the birth keys, 5 rows, every birth on its household"

* (h) bh with a person module is refused, naming what to do
local ++total
_conf_capture "" datalib_load, country(ZWE) year(2019) survey(MICS) collection(IPUMS) modules(wm bh) clear root("`ROOT'")
if (r(rc)!=198) {
    display as error "FAIL: i-h modules(wm bh) rc=" r(rc) " (want 198)"
    local ++fails
}
else display as result "PASS: i-h modules(wm bh) is refused (rc 198)"
clear

*===============================================================================
display as text _dup(80) "="
display as text "CONF-Z -- opt-in: the IPUMS defaults on a real library (DATALIB_ZSMOKE)"
display as text _dup(80) "="
*===============================================================================
* The two deposits the keys were verified on (collections.yml). Each default
* load must succeed, hold hh and hl, carry one row per hl person -- every
* person on a household row -- and be unique on the person keys. Opt-in
* because it needs the library share and loads two full modules per survey.
local ZS : environment DATALIB_ZSMOKE
if (`"`ZS'"'=="") {
    * Not "SKIP: ": qa/_scanlog.do reads that prefix as the whole suite skipped.
    display as text "CONF-Z not run (opt-in) -- set DATALIB_ZSMOKE to a library root (e.g. Z:/datalib) to run it"
}
else {
    local ZS = subinstr(`"`ZS'"', "\", "/", .)
    foreach c in BLR BGD {
        local hlf "`ZS'/`c'/`c'_2019_MICS/`c'_2019_MICS_v01_M_v04_A_IPUMS/Data/Stata/`c'_2019_MICS_v01_M_v04_A_IPUMS_hl.dta"
        local ++total
        capture quietly describe using "`hlf'"
        local nhl = cond(_rc, -1, r(N))
        capture noisily datalib_load, country(`c') year(2019) survey(MICS) collection(IPUMS) ///
            master_version(1) adaptation_version(4) clear root("`ZS'")
        local _rc = _rc
        local _mods `"`r(modules)'"'
        local _plan `"`r(mergeplan)'"'
        local _np -1
        local _id 1
        if (`_rc'==0) {
            quietly count if !missing(line_number)
            local _np = r(N)
            capture isid sample cluster hhno line_number, missok
            local _id = _rc
        }
        if (`_rc'!=0 | `"`_mods'"'!="hh hl" | `"`_plan'"'!="hl <- hh" | `_np'!=`nhl' | `_id'!=0) {
            display as error `"FAIL: z-`c' rc=`_rc' modules=[`_mods'] plan=[`_plan'] persons=`_np' (hl `nhl') isid=`_id'"'
            local ++fails
        }
        else display as result "PASS: z-`c' 2019 MICS v04 IPUMS default: hh hl, `_np' persons, unique on the person keys"
        clear
    }
}

*-- restore session state ------------------------------------------------------
global datalib         `"`dl_saved'"'
global datalib_checked `"`dlc_saved'"'
clear

*===============================================================================
* Undo qa/_qa_scratch.do if this suite made the folder, run on its own (#229).
local qa_failed = (`fails' > 0)
include "`repo'/qa/_qa_scratch_end.do"

display _newline as text _dup(80) "="
display as text "Conformance: `=`total'-`fails''/`total' passed."
if (`fails' > 0) {
    display as error "`fails' CHECK(S) FAILED"
    display as text _dup(80) "="
    log close
    exit 9
}
display as result "ALL TESTS PASSED"
display as text _dup(80) "="

log close
