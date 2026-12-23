*===============================================================================
* qa/test_loaddefaults.do
* -------------------------------------------------------------------------------
* What a full specification loads when the caller names no kind.
*
*   LD-1  master-first is the default, and r() says what arrived
*   LD-2  no master, exactly one adaptation -> load it, and SAY so
*   LD-3  no master, -master- asked for explicitly -> error, never substitution
*   LD-4  no master, several adaptations -> refuse to guess, list them
*   LD-5  -master- and -collection()- together -> refuse, they contradict
*   LD-6  the r() contract survives -quietly- (the channel a script reads)
*   LD-10 a vintage deposited without a module loads its one <stem>.dta (#201)
*   LD-11 a vintage with no data file at all is rc 601, never an empty rc 0
*   LD-12 ... LD-17 a load that finds nothing to open lists the .dta files the
*         vintage holds and names the filename() call that opens one (#245);
*         LD-14b a missing second module leaves the data in memory alone
*
* FIXTURES ARE DERIVED, NOT FORGED. Each no-master tree is built by
* datalib_makelib and then has its master vintages removed, so what remains is
* a real adaptation with real files -- the same object the loader meets in an
* archive that received only the harmonized product. An earlier draft
* hand-built the folders and spent its time failing on fixture defects that
* said nothing about the code.
*
* Run: stata-mp -b do qa/test_loaddefaults.do
* Exit code: non-zero on any test failure.
*===============================================================================

clear all
set more off
version 16

capture log close _all
capture mkdir "qa/logs"
log using "qa/logs/test_loaddefaults.log", replace text

local repo "`c(pwd)'"

* This run's scratch folder; the per-user catalogue copies go there too, so a
* suite run on its own writes nothing into the operator's ~/.datalib (#229).
include "`repo'/qa/_qa_scratch.do"
adopath ++ "`repo'/stata/src/_"
adopath ++ "`repo'/stata/src/d"
adopath ++ "`repo'/stata/src/g"
adopath ++ "`repo'/stata/src/y"

local nfail 0

*-- a full library, and a copy of it with the masters taken out ----------------
tempfile stub
local base = subinstr("`stub'", "\", "/", .)
capture mkdir "`base'_ld"
local FULL "`base'_ld/full"
quietly datalib_makelib, path("`FULL'") families(demo) replace quietly

local NOM "`base'_ld/nomaster"
quietly datalib_makelib, path("`NOM'") families(demo) replace quietly
* XAA_2015_XHS ships v01_M, v02_M and v01_M_v01_A_HCL. Drop the two masters and
* the adaptation is all that is left -- the case LD-2 to LD-4 are about.
foreach v in v01 v02 {
    * (__dtlb_rmdir did this until v2.2.0, when it became private to ibge.ado.)
    capture python: import shutil; shutil.rmtree(r"`NOM'/XAA/XAA_2015_XHS/XAA_2015_XHS_`v'_M")
}

*===============================================================================
display as text _dup(80) "="
display as text "LD-1 -- master-first is the default, and r() says what arrived"
display as text _dup(80) "="
*===============================================================================
global datalib "`FULL'"
global datalib_checked "`FULL'"
capture datalib, country(XAA) year(2015) survey(XHS) clear
if (_rc != 0) {
    display as error "FAIL: the plain load errored (rc `=_rc')"
    local nfail = `nfail' + 1
}
else if ("`r(kind)'" != "master") {
    display as error "FAIL: r(kind) is `r(kind)', expected master"
    local nfail = `nfail' + 1
}
else if ("`r(collection)'" != "") {
    display as error "FAIL: r(collection) is `r(collection)', expected empty for a master"
    local nfail = `nfail' + 1
}
else display as result "PASS: master loaded, r(kind)=master, r(vintage)=`r(vintage)'"

*===============================================================================
display as text _dup(80) "="
display as text "LD-2 -- no master, one adaptation: load it and say so"
display as text _dup(80) "="
*===============================================================================
global datalib "`NOM'"
global datalib_checked "`NOM'"
capture noisily datalib, country(XAA) year(2015) survey(XHS) clear
local rc2 = _rc
local k2  "`r(kind)'"
local c2  "`r(collection)'"
if (`rc2' != 0) {
    display as error "FAIL: the fallback did not load (rc `rc2')"
    local nfail = `nfail' + 1
}
else if ("`k2'" != "adaptation") {
    display as error "FAIL: r(kind) is `k2', expected adaptation"
    local nfail = `nfail' + 1
}
else if ("`c2'" != "HCL") {
    display as error "FAIL: r(collection) is `c2', expected HCL"
    local nfail = `nfail' + 1
}
else display as result "PASS: fell back to the HCL adaptation, r(kind)=adaptation"

*===============================================================================
display as text _dup(80) "="
display as text "LD-3 -- -master- asked for explicitly is an error, not a switch"
display as text _dup(80) "="
*===============================================================================
* The whole point of the amendment: a caller who cannot use a harmonized file
* must not be handed one silently. -master- used to be refused outright ("not
* currently supported"); this is the job that makes it meaningful.
capture datalib, country(XAA) year(2015) survey(XHS) master clear
if (_rc != 601) {
    display as error "FAIL: expected rc 601 for master-with-no-master, got `=_rc'"
    local nfail = `nfail' + 1
}
else display as result "PASS: explicit master refuses the fallback (rc 601)"

*===============================================================================
display as text _dup(80) "="
display as text "LD-4 -- several adaptations: refuse to guess"
display as text _dup(80) "="
*===============================================================================
* A second collection beside the first. There is no order ACROSS collections --
* HCL and HLT are different harmonizations, not versions of one thing -- so
* picking one would be this package inventing a preference it has no basis for.
local src "`NOM'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M_v01_A_HCL"
local dst "`NOM'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M_v01_A_HLT"
capture mkdir "`dst'"
capture mkdir "`dst'/Data"
capture mkdir "`dst'/Data/Stata"
local dfiles : dir "`src'/Data/Stata" files "*.dta"
foreach f of local dfiles {
    local nf = subinstr("`f'", "HCL", "HLT", .)
    capture copy "`src'/Data/Stata/`f'" "`dst'/Data/Stata/`nf'", replace
}
capture datalib, country(XAA) year(2015) survey(XHS) clear
if (_rc != 198) {
    display as error "FAIL: expected rc 198 with two collections, got `=_rc'"
    local nfail = `nfail' + 1
}
else display as result "PASS: two collections refuse to resolve (rc 198)"

* ...and naming one resolves it, which is what the error told the user to do.
capture datalib, country(XAA) year(2015) survey(XHS) collection(HCL) clear
if (_rc != 0) {
    display as error "FAIL: collection(HCL) should resolve the ambiguity, got rc `=_rc'"
    local nfail = `nfail' + 1
}
else if ("`r(collection)'" != "HCL") {
    display as error "FAIL: r(collection) is `r(collection)', expected HCL"
    local nfail = `nfail' + 1
}
else display as result "PASS: collection(HCL) resolves it, r(collection)=HCL"

*===============================================================================
display as text _dup(80) "="
display as text "LD-5 -- master and collection() contradict each other"
display as text _dup(80) "="
*===============================================================================
global datalib "`FULL'"
global datalib_checked "`FULL'"
capture datalib, country(XAA) year(2015) survey(XHS) master collection(HCL) clear
if (_rc != 198) {
    display as error "FAIL: expected rc 198 for master+collection(), got `=_rc'"
    local nfail = `nfail' + 1
}
else display as result "PASS: master + collection() refused (rc 198)"

*===============================================================================
display as text _dup(80) "="
display as text "LD-6 -- the r() contract survives -quietly-"
display as text _dup(80) "="
*===============================================================================
* The notice announcing a fallback is printed with -noisily-, which is enough
* for a person and nothing at all for a script: -quietly- swallows it. r(kind)
* is the channel that survives, and this is the case that proves it.
global datalib "`NOM'"
global datalib_checked "`NOM'"
quietly datalib, country(XAA) year(2015) survey(XHS) collection(HCL) clear
if ("`r(kind)'" != "adaptation") {
    display as error "FAIL: r(kind) is `r(kind)' under -quietly-, expected adaptation"
    local nfail = `nfail' + 1
}
else display as result "PASS: r(kind)=adaptation survives -quietly-"

*===============================================================================
display as text _dup(80) "="
display as text "LD-8 -- a failure names the defaults it applied itself"
display as text _dup(80) "="
*
* `datalib resolve, country(XAA)' used to fail with
*
*   No HLT adaptation found under XAA_2021_XSA for master v01.
*
* naming a collection, a survey folder and a vintage the caller never typed.
* Accurate and unreadable. The defaults are NOT the defect and are not changed
* here: internal/divergence_register.md row 6 records them as ported verbatim
* and says neither may change, because datalib_resolve is contract v1.
*
* The capture is a second NAMED log to a tempfile -- the suite's own log cannot
* be reused, and the call must not be wrapped in -quietly-, which would suppress
* output to the log as well as the console.

global datalib "`FULL'"
global datalib_checked "`FULL'"

* WIDEN BEFORE CAPTURING. Stata wraps a log line at c(linesize) and marks the
* continuation "> ", which splits any needle unlucky enough to straddle it --
* "applied as defaults" arrived as "applied as defa" + "> ults." on a narrower
* console and this assertion went red against correct code. The width is
* restored immediately after, so nothing else in the suite sees it.
local _ls0 = c(linesize)
set linesize 240
tempfile ld8cap
quietly log using "`ld8cap'", replace text name(ld8)
capture noisily datalib resolve, country(XAA)
local ld8rc = _rc
quietly log close ld8
set linesize `_ls0'

local saw_assumed 0
local saw_wayout  0
local nbody       0
tempname fh8
file open `fh8' using "`ld8cap'", read text
file read `fh8' l8
while r(eof)==0 {
    if strpos(`"`macval(l8)'"', "No HLT adaptation found")      local nbody      = `nbody' + 1
    if strpos(`"`macval(l8)'"', "applied as defaults")          local saw_assumed = `saw_assumed' + 1
    if strpos(`"`macval(l8)'"', "For the master vintage instead") local saw_wayout = `saw_wayout' + 1
    file read `fh8' l8
}
file close `fh8'

* NON-VACUITY FIRST: without this an empty capture would make every content
* check below iterate zero times and report success.
if (`nbody' != 1) {
    display as error "FAIL: the failure line was not captured (found `nbody')"
    local nfail = `nfail' + 1
}
else if (`ld8rc' != 198) {
    display as error "FAIL: expected rc 198, got `ld8rc'"
    local nfail = `nfail' + 1
}
else if (`saw_assumed' != 1) {
    display as error "FAIL: the applied defaults were not named exactly once (found `saw_assumed')"
    local nfail = `nfail' + 1
}
else if (`saw_wayout' != 1) {
    display as error "FAIL: no way out offered (found `saw_wayout')"
    local nfail = `nfail' + 1
}
else display as result "PASS: LD-8 the failure names kind()/collection() as applied, and offers kind(master)"

*===============================================================================
display as text _dup(80) "="
display as text "LD-9 -- and stays quiet when the caller supplied them"
display as text _dup(80) "="
*
* The discriminating arm. A note printed unconditionally would satisfy LD-8 and
* be a defect: a caller who typed kind() and collection() already knows.

local _ls1 = c(linesize)
set linesize 240
tempfile ld9cap
quietly log using "`ld9cap'", replace text name(ld9)
capture noisily datalib resolve, country(XAA) year(2015) survey(XHS) ///
    kind(adaptation) collection(NOSUCH)
local ld9rc = _rc
quietly log close ld9
set linesize `_ls1'

local said9 0
local nbody9 0
tempname fh9
file open `fh9' using "`ld9cap'", read text
file read `fh9' l9
while r(eof)==0 {
    if strpos(`"`macval(l9)'"', "adaptation found")   local nbody9 = `nbody9' + 1
    if strpos(`"`macval(l9)'"', "applied as")         local said9  = `said9' + 1
    if strpos(`"`macval(l9)'"', "For the master")     local said9  = `said9' + 1
    file read `fh9' l9
}
file close `fh9'

if (`nbody9' != 1) {
    display as error "FAIL: LD-9 failure line not captured (found `nbody9')"
    local nfail = `nfail' + 1
}
else if (`said9' != 0) {
    display as error "FAIL: LD-9 explained a default the caller supplied (found `said9')"
    local nfail = `nfail' + 1
}
else display as result "PASS: LD-9 nothing is explained when the caller supplied it"

*===============================================================================
display as text _dup(80) "="
display as text "LD-10 -- a vintage deposited without a module loads its one file (#201)"
display as text _dup(80) "="
*===============================================================================
* -datalib put- with no module() writes <stem>.dta. The loader used to find no
* module token in it, loop over an empty module list and return rc 0 with
* NOTHING loaded -- the caller's data left in memory. So the data in memory
* before each load here is a one-variable sentinel the load must replace.
local NOMOD "`base'_ld/nomodule"
capture mkdir "`NOMOD'"
sysuse auto, clear
keep make price mpg
quietly datalib put, country(XAA) year(2020) survey(XNM) root("`NOMOD'")
global datalib "`NOMOD'"
global datalib_checked "`NOMOD'"
foreach how in default vm1 {
    local vmopt = cond("`how'"=="vm1", "vm(1)", "")
    sysuse auto, clear
    keep foreign
    capture datalib, country(XAA) year(2020) survey(XNM) `vmopt' clear
    local rc10 = _rc
    local f10 "`r(filename1)'"
    local m10 "`r(modules)'"
    local id10 : char _dta[datalib_idno]
    capture confirm variable price, exact
    local hasprice = (_rc==0)
    capture confirm variable ctrycode, exact
    local hasctry = (_rc==0)
    if (`rc10' != 0) {
        display as error "FAIL: LD-10 (`how') the load errored (rc `rc10')"
        local nfail = `nfail' + 1
    }
    else if (_N != 74) | (!`hasprice') | (!`hasctry') {
        display as error "FAIL: LD-10 (`how') the deposited file did not arrive (N=`=_N', price `hasprice', ctrycode `hasctry')"
        local nfail = `nfail' + 1
    }
    else if ("`f10'" != "XAA_2020_XNM_v01_M.dta") | ("`m10'" != "") | ("`id10'" != "XAA_2020_XNM_v01_M") {
        display as error "FAIL: LD-10 (`how') r(filename1)=`f10', r(modules)=`m10', datalib_idno=`id10'"
        local nfail = `nfail' + 1
    }
    else display as result "PASS: LD-10 (`how') XAA_2020_XNM_v01_M.dta loaded, provenance stamped"
}

*===============================================================================
display as text _dup(80) "="
display as text "LD-11 -- a vintage with no data file at all is an error, not rc 0"
display as text _dup(80) "="
*===============================================================================
erase "`NOMOD'/XAA/XAA_2020_XNM/XAA_2020_XNM_v01_M/Data/Stata/XAA_2020_XNM_v01_M.dta"
sysuse auto, clear
keep foreign
capture datalib, country(XAA) year(2020) survey(XNM) clear
local rc11 = _rc
if (`rc11' != 601) {
    display as error "FAIL: LD-11 expected rc 601 for an empty Data/Stata, got rc `rc11' (k=`=c(k)')"
    local nfail = `nfail' + 1
}
else display as result "PASS: LD-11 an empty vintage is rc 601"

*===============================================================================
display as text _dup(80) "="
display as text "LD-12 to LD-17 -- nothing to open: what the vintage holds, and filename() (#245)"
display as text _dup(80) "="
*===============================================================================
* A load that found nothing to open named what it looked for and not what was
* there, and never mentioned filename(), the one call that opens a file filed
* under its producer's name. The same cases and the same sentences are in R
* (test-load-nothing-to-open.R) and Python (test_load_nothing_to_open.py);
* only the call in the hint is each language's own.
*
* The vintages are made by datalib create, then given their files:
*   2015  AFHR70FL.DTA Zeta.dta alpha.dta "my file.dta" producer_file.dta, plus
*         what must not be listed: .hidden.dta, notes.txt, a folder sub.dta
*   2016  <stem>_hh.dta only
*   2018  <stem>_m01.dta ... <stem>_m11.dta and zz_other.dta
*   2019  notes.txt only
*   2017  an IPUMS adaptation holding producer.dta only
local NTO "`base'_ld/nothing"
capture mkdir "`NTO'"
foreach y in 2015 2016 2018 2019 {
    quietly datalib create, country(XAA) year(`y') survey(XHS) vm(1) root("`NTO'") create
}
quietly datalib create, country(XAA) year(2017) survey(XHS) kind(adaptation) ///
    collection(IPUMS) vm(1) va(1) root("`NTO'") create
local A17 "`NTO'/XAA/XAA_2017_XHS/XAA_2017_XHS_v01_M_v01_A_IPUMS"
capture mkdir "`A17'/Data"
capture mkdir "`A17'/Data/Stata"
local D15 "`NTO'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M/Data/Stata"
local D16 "`NTO'/XAA/XAA_2016_XHS/XAA_2016_XHS_v01_M/Data/Stata"
local D18 "`NTO'/XAA/XAA_2018_XHS/XAA_2018_XHS_v01_M/Data/Stata"
local D19 "`NTO'/XAA/XAA_2019_XHS/XAA_2019_XHS_v01_M/Data/Stata"
local D17 "`A17'/Data/Stata"
sysuse auto, clear
foreach f in AFHR70FL.DTA Zeta.dta alpha.dta "my file.dta" producer_file.dta .hidden.dta {
    quietly save `"`D15'/`f'"', replace
}
capture mkdir "`D15'/sub.dta"
quietly save "`D16'/XAA_2016_XHS_v01_M_hh.dta", replace
forvalues j = 1/11 {
    local jj : display %02.0f `j'
    quietly save "`D18'/XAA_2018_XHS_v01_M_m`jj'.dta", replace
}
quietly save "`D18'/zz_other.dta", replace
quietly save "`D17'/producer.dta", replace
foreach d in D15 D19 {
    tempname fhn
    file open `fhn' using "``d''/notes.txt", write text replace
    file write `fhn' "not data" _char(10)
    file close `fhn'
}
global datalib "`NTO'"
global datalib_checked "`NTO'"

local FIVE "It holds 5 .dta files: AFHR70FL.DTA, Zeta.dta, alpha.dta, my file.dta, producer_file.dta."
local HINT "To open a file not named XAA_2015_XHS_v01_M_<module>.dta, give its name: filename(AFHR70FL.DTA) data"

* Runs the load in `0' with its output captured (widened first), and returns
* the rc and the whole capture as one line: a {p} paragraph wraps at a space,
* so joining the lines with a space gives each sentence back whole.
capture program drop _ld_nto
program define _ld_nto, rclass
    local _ls0 = c(linesize)
    set linesize 255
    tempfile cap
    quietly log using "`cap'", replace text name(ldnto)
    capture noisily `0'
    local rc = _rc
    quietly log close ldnto
    set linesize `_ls0'
    local all ""
    tempname fh
    file open `fh' using "`cap'", read text
    file read `fh' l
    while r(eof)==0 {
        local all `"`all' `macval(l)'"'
        file read `fh' l
    }
    file close `fh'
    return scalar rc = `rc'
    return local text `"`all'"'
end

*-- LD-12 the helper's own sentences, exactly -----------------------------------
* -capture-: a missing helper is a failure of this check, not the end of the
* suite.
local bad12 ""
capture quietly _dl_dtalist, dir("`D15'") stem("XAA_2015_XHS_v01_M")
if (_rc) local bad12 `"`bad12' [_dl_dtalist rc=`=_rc']"'
else if (r(n)!=5) | (`"`r(listing)'"'!=`"`FIVE'"') | (`"`r(hint)'"'!=`"`HINT'"') | (`"`r(file)'"'!="AFHR70FL.DTA") {
    local bad12 `"`bad12' [2015: n=`r(n)' `r(listing)' | `r(hint)']"'
}
capture quietly _dl_dtalist, dir("`D16'") stem("XAA_2016_XHS_v01_M")
if (_rc) local bad12 `"`bad12' [_dl_dtalist rc=`=_rc']"'
else if (`"`r(listing)'"'!="It holds 1 .dta file: XAA_2016_XHS_v01_M_hh.dta.") | (`"`r(hint)'"'!="") {
    local bad12 `"`bad12' [2016: `r(listing)' | `r(hint)']"'
}
local ten ""
forvalues j = 1/10 {
    local jj : display %02.0f `j'
    local ten = cond(`j'==1, "XAA_2018_XHS_v01_M_m`jj'.dta", "`ten', XAA_2018_XHS_v01_M_m`jj'.dta")
}
capture quietly _dl_dtalist, dir("`D18'") stem("XAA_2018_XHS_v01_M")
if (_rc) local bad12 `"`bad12' [_dl_dtalist rc=`=_rc']"'
else if (`"`r(listing)'"'!="It holds 12 .dta files: `ten', and 2 more.") | ///
   (`"`r(hint)'"'!="To open a file not named XAA_2018_XHS_v01_M_<module>.dta, give its name: filename(zz_other.dta) data") {
    local bad12 `"`bad12' [2018: `r(listing)' | `r(hint)']"'
}
capture quietly _dl_dtalist, dir("`D19'") stem("XAA_2019_XHS_v01_M")
if (_rc) local bad12 `"`bad12' [_dl_dtalist rc=`=_rc']"'
else if (r(n)!=0) | (`"`r(listing)'"'!="It holds no .dta files.") | (`"`r(hint)'"'!="") {
    local bad12 `"`bad12' [2019: n=`r(n)' `r(listing)' | `r(hint)']"'
}
if (`"`bad12'"'!="") {
    display as error `"FAIL: LD-12 `bad12'"'
    local nfail = `nfail' + 1
}
else display as result "PASS: LD-12 the listing: sorted, dot-files, folders and non-.dta left out, ten then 'and N more', the hint only for a file no module() opens"

*-- LD-13 no module() asked for, nothing to open --------------------------------
sysuse auto, clear
keep foreign
_ld_nto datalib, country(XAA) year(2015) survey(XHS) vm(v01) clear
local t13 `"`r(text)'"'
local saw13 = strpos(`"`t13'"', "holds neither XAA_2015_XHS_v01_M.dta nor any XAA_2015_XHS_v01_M_<module>.dta.") > 0
if (r(rc)!=601) | (!`saw13') | (!strpos(`"`t13'"', `"`FIVE'"')) | (!strpos(`"`t13'"', `"`HINT'"')) {
    display as error "FAIL: LD-13 rc=`r(rc)', looked-for line `saw13', listing `=strpos(`"`t13'"', `"`FIVE'"')>0', hint `=strpos(`"`t13'"', `"`HINT'"')>0'"
    local nfail = `nfail' + 1
}
else display as result "PASS: LD-13 no module(): rc 601, what was looked for, the five files, filename(AFHR70FL.DTA) data"

*-- LD-14 module() names a file that is not there ------------------------------
* ... and the data in memory is left alone: every module is checked before any
* is read.
sysuse auto, clear
keep foreign
_ld_nto datalib, country(XAA) year(2015) survey(XHS) vm(v01) module(producer_file) clear
local t14 `"`r(text)'"'
local rc14 = r(rc)
local saw14 = strpos(`"`t14'"', "File XAA_2015_XHS_v01_M_producer_file.dta not found under `D15'.") > 0
if (`rc14'!=601) | (!`saw14') | (!strpos(`"`t14'"', `"`FIVE'"')) | (!strpos(`"`t14'"', `"`HINT'"')) {
    display as error "FAIL: LD-14 rc=`rc14', looked-for line `saw14', listing `=strpos(`"`t14'"', `"`FIVE'"')>0', hint `=strpos(`"`t14'"', `"`HINT'"')>0'"
    local nfail = `nfail' + 1
}
else if (c(k)!=1) | (_N!=74) {
    display as error "FAIL: LD-14 the data in memory changed (k=`=c(k)', N=`=_N')"
    local nfail = `nfail' + 1
}
else display as result "PASS: LD-14 module(producer_file): rc 601, the file looked for, the listing, the hint; memory untouched"

*-- LD-14b two modules, the second not there: nothing is read ------------------
* The legacy path read each module in turn with -use, clear-, so the first one
* replaced the data in memory before the second was found missing.
sysuse auto, clear
keep foreign
_ld_nto datalib, country(XAA) year(2016) survey(XHS) vm(v01) module(hh hl) clear
local rc14b = r(rc)
local saw14b = strpos(`"`r(text)'"', "File XAA_2016_XHS_v01_M_hl.dta not found under `D16'.") > 0
if (`rc14b'!=601) | (!`saw14b') {
    display as error "FAIL: LD-14b rc=`rc14b', looked-for line `saw14b'"
    local nfail = `nfail' + 1
}
else if (c(k)!=1) | (_N!=74) {
    display as error "FAIL: LD-14b the data in memory was replaced (k=`=c(k)', N=`=_N')"
    local nfail = `nfail' + 1
}
else display as result "PASS: LD-14b module(hh hl) with no hl: rc 601 before anything is read; memory untouched"

*-- LD-15 the call the hint names opens the file --------------------------------
capture datalib, country(XAA) year(2015) survey(XHS) vm(v01) filename(AFHR70FL.DTA) data clear
if (_rc!=0) | (_N!=74) {
    display as error "FAIL: LD-15 filename(AFHR70FL.DTA) data: rc=`=_rc', N=`=_N'"
    local nfail = `nfail' + 1
}
else display as result "PASS: LD-15 filename(AFHR70FL.DTA) data loads the file the hint names"

*-- LD-16 a module file there but not the one asked for: no hint ---------------
_ld_nto datalib, country(XAA) year(2016) survey(XHS) vm(v01) module(hl) clear
local t16 `"`r(text)'"'
if (r(rc)!=601) | (!strpos(`"`t16'"', "It holds 1 .dta file: XAA_2016_XHS_v01_M_hh.dta.")) | (strpos(`"`t16'"', "give its name")>0) {
    display as error "FAIL: LD-16 rc=`r(rc)': `t16'"
    local nfail = `nfail' + 1
}
else display as result "PASS: LD-16 module(hl) beside <stem>_hh.dta: the one file, and no filename() hint"

*-- LD-17 an IPUMS adaptation: the registry's words, then the listing -----------
local H17 "To open a file not named XAA_2017_XHS_v01_M_v01_A_IPUMS_<module>.dta, give its name: filename(producer.dta) data"
_ld_nto datalib, country(XAA) year(2017) survey(XHS) collection(IPUMS) vm(v01) va(v01) clear
local t17 `"`r(text)'"'
local rc17 = r(rc)
_ld_nto datalib, country(XAA) year(2017) survey(XHS) collection(IPUMS) vm(v01) va(v01) module(hl) clear
local t17b `"`r(text)'"'
local rc17b = r(rc)
local reg17 = strpos(`"`t17'"', "No module the IPUMS registry loads by default (hh hl) is in this vintage") > 0
local fil17 = strpos(`"`t17b'"', "File XAA_2017_XHS_v01_M_v01_A_IPUMS_hl.dta not found under `D17'.") > 0
local one17 = strpos(`"`t17'"', "It holds 1 .dta file: producer.dta.") > 0 & strpos(`"`t17b'"', "It holds 1 .dta file: producer.dta.") > 0
local hin17 = strpos(`"`t17'"', `"`H17'"') > 0 & strpos(`"`t17b'"', `"`H17'"') > 0
if (`rc17'!=601) | (`rc17b'!=601) | (!`reg17') | (!`fil17') | (!`one17') | (!`hin17') {
    display as error "FAIL: LD-17 rc=`rc17'/`rc17b', registry line `reg17', file line `fil17', listing `one17', hint `hin17'"
    local nfail = `nfail' + 1
}
else display as result "PASS: LD-17 IPUMS adaptation: the registry's line (no module()) or the file's (module(hl)), then producer.dta and its filename()"

*===============================================================================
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
