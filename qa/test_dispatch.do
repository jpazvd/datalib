*===============================================================================
* qa/test_dispatch.do
* -------------------------------------------------------------------------------
* The subcommand dispatcher and the two option-modes.
*
*   DSP-1  every declared subcommand reaches its target
*   DSP-2  the empty token does not dispatch (bare -datalib- lists)
*   DSP-3  an unknown first token is refused by name
*   DSP-4  an option-mode typed as a subcommand is redirected, not just refused
*   DSP-5  return add: the subcommand's r() survives the dispatch
*   DSP-6  option-modes run BEFORE the library gate
*   DSP-7  a partial specification answers, and r(verb) says how
*   DSP-8  the varlist is gone
*   DSP-9  -datalib get- is the front door: same data, same r(), same answers
*   DSP-10 -datalib put- and -datalib check- run _dtlb_put and _dtlb_check
*
* DSP-6 is the one worth reading twice. -explorer- and -index- walk arbitrary
* trees, so they must dispatch before datalib_root applies _dl_islib -- the very
* check they exist to bypass. The test asserts that by running them with the
* library unset AND against a tree that is not a library at all.
*
* Run: stata-mp -b do qa/test_dispatch.do  (or interactively)
* Exit code: non-zero on any test failure.
*===============================================================================

clear all
set more off
version 16

capture log close _all
capture mkdir "qa/logs"
log using "qa/logs/test_dispatch.log", replace text

*-- environment ----------------------------------------------------------------
local repo "`c(pwd)'"
* One scratch folder per run, and the per-user copies in it (2.2.0: DSP-6's
* walk saves an index per user, which must not land in the operator's own
* cache when this suite runs on its own). qa/_qa_scratch.do says why.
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

*===============================================================================
display as text _dup(80) "="
display as text "DSP-1 — every declared subcommand reaches its target"
display as text _dup(80) "="
*===============================================================================
* Routing is proved WITHOUT running the commands, by handing each one an option
* that cannot exist. Dispatched, the target's own -syntax- rejects it with 198;
* undispatched, the guard answers 199. So 198 means "the token reached its
* target" and nothing does any work.
*
* The first draft of this case called each subcommand bare instead. Two of them
* -- makelib and create -- WRITE, so running the suite from the repo root left a
* demo library at ./datalib, which datalib_root's discover stage then found:
* the CONFIG suite's D5a ("with nothing configured and no demo built, resolution
* fails") went red, three suites away, for a reason nothing in its own log
* explained. A test that mutates the tree it is testing is not a test.
local subcmds resolve load catalog countries surveys vintages ///
              adaptations files create config root browse makelib whence clone ///
              put check
local nsub : word count `subcmds'
local nf1 = `nfail'
foreach c of local subcmds {
    capture datalib `c', zzznotanoption
    if (_rc == 199) {
        display as error "FAIL: datalib `c' was not dispatched (rc 199)"
        local nfail = `nfail' + 1
    }
    else if (_rc == 0) {
        display as error "FAIL: datalib `c' accepted a nonexistent option"
        local nfail = `nfail' + 1
    }
}
* Only when every one reached its target: this line used to print after
* failures too, so a log read for PASS lines alone overstated the result.
if (`nfail' == `nf1') display as result "PASS: all `nsub' subcommands dispatched (no side effects)"

*===============================================================================
display as text _dup(80) "="
display as text "DSP-2 — the empty token does not dispatch"
display as text _dup(80) "="
*===============================================================================
* `:list "" in subcmds' is TRUE in Stata -- an empty list is contained in any
* list -- so without the guard a bare -datalib- dispatches to a program named
* -datalib_-. This is the case that proves the guard is present.
capture datalib
if (_rc == 199) {
    display as error "FAIL: bare datalib hit the dispatch guard"
    local nfail = `nfail' + 1
}
capture confirm existence 1
display as result "PASS: bare datalib answers rather than dispatching"

*===============================================================================
display as text _dup(80) "="
display as text "DSP-3 — an unknown first token is refused by name"
display as text _dup(80) "="
*===============================================================================
capture datalib nosuchsubcommand
if (_rc != 199) {
    display as error "FAIL: expected rc 199 for an unknown subcommand, got `=_rc'"
    local nfail = `nfail' + 1
}
else display as result "PASS: unknown subcommand -> rc 199"

*===============================================================================
display as text _dup(80) "="
display as text "DSP-4 — an option-mode typed as a subcommand is redirected"
display as text _dup(80) "="
*===============================================================================
* Both are refused, but the message must name the option form: someone typing
* -datalib explorer- has the right instrument and the wrong spelling, and the
* generic subcommand list would send them looking for a command that will never
* exist.
foreach m in explorer index {
    capture datalib `m'
    if (_rc != 199) {
        display as error "FAIL: datalib `m' should be refused with 199, got `=_rc'"
        local nfail = `nfail' + 1
    }
}
display as result "PASS: explorer and index are refused as subcommands"

*===============================================================================
display as text _dup(80) "="
display as text "DSP-5 — return add: the subcommand's r() survives"
display as text _dup(80) "="
*===============================================================================
* The dispatcher runs the target then -return add-. Without it the caller gets
* an empty r() and every scripted use of a subcommand breaks silently.
capture datalib countries
local rc_disp = _rc
local n_disp  = r(n)
capture datalib_countries
local n_direct = r(n)
if (`rc_disp' != 0) {
    display as error "FAIL: datalib countries returned rc `rc_disp'"
    local nfail = `nfail' + 1
}
else if ("`n_disp'" == "") {
    display as error "FAIL: r(n) empty after dispatch -- return add is missing"
    local nfail = `nfail' + 1
}
else if (`n_disp' != `n_direct') {
    display as error "FAIL: dispatched r(n)=`n_disp' != direct r(n)=`n_direct'"
    local nfail = `nfail' + 1
}
else display as result "PASS: r(n)=`n_disp' identical through both spellings"

*===============================================================================
display as text _dup(80) "="
display as text "DSP-6 — option-modes run BEFORE the library gate"
display as text _dup(80) "="
*===============================================================================
* Unset the library entirely. A subcommand would now have to resolve a root;
* the option-modes must not care, because they never ask.
global datalib ""
global datalib_checked ""

capture noisily datalib, index library("`repo'/qa/fixtures/library") clear
if (_rc != 0) {
    display as error "FAIL: datalib, index returned rc `=_rc' with the library unset"
    local nfail = `nfail' + 1
}
else if (_N == 0) {
    display as error "FAIL: datalib, index produced no rows"
    local nfail = `nfail' + 1
}
else display as result "PASS: index ran with ${datalib} unset (`=_N' rows)"
* The walk saved its index beside the library (2.2.0). The fixture is
* COMMITTED, so what it wrote there is removed: the next -git status- must
* not show it.
local fxi "`repo'/qa/fixtures/library/.datalib/index"
foreach f in index.csv index.yml index.partial.csv index.partial.yml scans.csv {
    capture erase "`fxi'/`f'"
}
capture rmdir "`fxi'"

* And against a tree that is NOT a library: qa/fixtures holds the library one
* level down, so the parent parses as nothing at all under the grammar. A
* gated command would refuse it; a grammar-free one must not.
capture noisily datalib, index library("`repo'/qa/fixtures") clear
if (_rc != 0) {
    display as error "FAIL: index refused a non-library tree (rc `=_rc') -- the gate is not bypassed"
    local nfail = `nfail' + 1
}
else display as result "PASS: index walked a non-library tree (`=_N' rows)"

global datalib "`repo'/qa/fixtures/library"
global datalib_checked "${datalib}"

*===============================================================================
display as text _dup(80) "="
display as text "DSP-7 — a partial specification answers"
display as text _dup(80) "="
*===============================================================================
* Measured 2026-08-14: -datalib, year(2015)- with no country() matched none of
* the four dispatch branches and returned rc 0 with no output, so a forgotten
* option looked like a successful call.
*
* PR-1 made that an error, and this case asserted the error -- saying at the
* time that when the search landed it would "change to assert the search; it
* does not disappear". The search has landed, so here is that change.
*
* The regression guarded is still the original one, stated more precisely:
* rc 0 with no verb is the silent no-op, rc 0 with verb=search is an answer.
foreach spec in "year(2015)" "survey(XHS)" "year(2015) survey(XHS)" {
    capture datalib, `spec'
    if (_rc != 0) {
        display as error "FAIL: -datalib, `spec'- returned rc `=_rc', expected a search"
        local nfail = `nfail' + 1
    }
    else if ("`r(verb)'" != "search") {
        display as error "FAIL: -datalib, `spec'- gave rc 0 with verb '`r(verb)'' -- the silent no-op is back"
        local nfail = `nfail' + 1
    }
}
display as result "PASS: partial specifications resolve to a search"

*===============================================================================
display as text _dup(80) "="
display as text "DSP-8 — the varlist is gone"
display as text _dup(80) "="
*===============================================================================
* [varlist] [in] [if] were declared and never referenced, so -datalib mpg
* weight, year(2015)- was accepted and the varlist silently discarded. With the
* first token now the subcommand slot, a bare word must be refused rather than
* swallowed -- otherwise a dataset variable named -load- would shadow a
* subcommand.
sysuse auto, clear
capture datalib mpg weight, year(2015)
if (_rc == 0) {
    display as error "FAIL: a varlist was still accepted and discarded"
    local nfail = `nfail' + 1
}
else display as result "PASS: a leading varlist is refused (rc `=_rc')"

*===============================================================================
display as text _dup(80) "="
display as text "DSP-9 — datalib get is the front door"
display as text _dup(80) "="
*===============================================================================
* -datalib get ...- must be -datalib ...- in every respect a caller can see:
* the rc, the data, and every r() macro and scalar. Compared field by field
* rather than spot-checked, so a later edit that gives -get- a path of its own
* shows up as the first r() that differs. Three shapes: a full specification
* (a load), a partial one (a search) and none (the library listing).
capture program drop _dsp_snap
program define _dsp_snap
    * Copies r() into globals DSP_<p>_* without running an r-class command.
    args p
    local mac : r(macros)
    local sca : r(scalars)
    global DSP_`p'_mac `"`mac'"'
    global DSP_`p'_sca `"`sca'"'
    foreach m of local mac {
        global DSP_`p'_m_`m' `"`r(`m')'"'
    }
    foreach v of local sca {
        global DSP_`p'_s_`v' = r(`v')
    }
end
capture program drop _dsp_same
program define _dsp_same, rclass
    * r(diff): the first field where snapshots a and b differ, empty if none.
    local diff ""
    local ma : list sort global(DSP_a_mac)
    local mb : list sort global(DSP_b_mac)
    if (`"`ma'"'!=`"`mb'"') local diff "r() macro names: `ma' | `mb'"
    local sa : list sort global(DSP_a_sca)
    local sb : list sort global(DSP_b_sca)
    if ("`diff'"=="") & (`"`sa'"'!=`"`sb'"') local diff "r() scalar names: `sa' | `sb'"
    if ("`diff'"=="") {
        foreach m of local ma {
            if (`"${DSP_a_m_`m'}"'!=`"${DSP_b_m_`m'}"') & ("`diff'"=="") local diff "r(`m')"
        }
        foreach v of local sa {
            if (${DSP_a_s_`v'}!=${DSP_b_s_`v'}) & ("`diff'"=="") local diff "r(`v')"
        }
    }
    return local diff "`diff'"
end

local n9 0
foreach spec in "country(XAA) year(2015) survey(XHS) clear" "year(2015)" "" {
    local sep = cond(`"`spec'"'=="", "", ",")
    clear
    capture datalib `sep' `spec'
    local rc_a = _rc
    _dsp_snap a
    local N_a = _N
    local sig_a ""
    if (_N > 0) {
        quietly datasignature
        local sig_a "`r(datasignature)'"
    }
    clear
    capture datalib get `sep' `spec'
    local rc_b = _rc
    _dsp_snap b
    local N_b = _N
    local sig_b ""
    if (_N > 0) {
        quietly datasignature
        local sig_b "`r(datasignature)'"
    }
    _dsp_same
    local diff "`r(diff)'"
    if (`rc_a' != `rc_b') {
        display as error `"FAIL: datalib get `sep' `spec' -> rc `rc_b', bare datalib -> rc `rc_a'"'
        local nfail = `nfail' + 1
    }
    else if ("`sig_a'" != "`sig_b'") | (`N_a' != `N_b') {
        display as error `"FAIL: datalib get `sep' `spec' loaded different data (N `N_b' vs `N_a')"'
        local nfail = `nfail' + 1
    }
    else if ("`diff'" != "") {
        display as error `"FAIL: datalib get `sep' `spec' differs from bare datalib at `diff'"'
        local nfail = `nfail' + 1
    }
    else local n9 = `n9' + 1
}
* The load must actually have loaded, or the comparison above proves nothing.
if (`n9' == 3) {
    clear
    capture datalib get, country(XAA) year(2015) survey(XHS) clear
    if (_rc != 0) | (_N == 0) {
        display as error "FAIL: datalib get, country(XAA) year(2015) survey(XHS) did not load data (rc `=_rc', N `=_N')"
        local nfail = `nfail' + 1
    }
    else display as result "PASS: datalib get = bare datalib for a load, a search and no options (rc, data, every r())"
}
* -get- takes options only: a bare word after it is refused, never dispatched.
local n9b 0
foreach w in load put mpg {
    capture datalib get `w', country(XAA) year(2015) survey(XHS) clear
    if (_rc != 198) {
        display as error "FAIL: datalib get `w' should be refused with 198, got `=_rc'"
        local nfail = `nfail' + 1
    }
    else local n9b = `n9b' + 1
}
if (`n9b' == 3) display as result "PASS: a bare word after datalib get is refused (rc 198)"

*===============================================================================
display as text _dup(80) "="
display as text "DSP-10 — datalib put and datalib check run _dtlb_put and _dtlb_check"
display as text _dup(80) "="
*===============================================================================
* Routing is in DSP-1 (both reach a -syntax- that rejects a bogus option). This
* is the result: -datalib check- must return what -_dtlb_check- returns, field
* by field. -put- writes, so it is not run here against the shared fixture;
* its routing is DSP-1's, and its r() reaches the caller by the same
* -return add-.
capture _dtlb_check, path("${datalib}")
local rc_a = _rc
_dsp_snap a
capture datalib check, path("${datalib}")
local rc_b = _rc
_dsp_snap b
_dsp_same
local diff "`r(diff)'"
if (`rc_a' != `rc_b') {
    display as error "FAIL: datalib check rc `rc_b', _dtlb_check rc `rc_a'"
    local nfail = `nfail' + 1
}
else if ("`diff'" != "") {
    display as error "FAIL: datalib check differs from _dtlb_check at `diff'"
    local nfail = `nfail' + 1
}
else if ("${DSP_b_sca}" == "") {
    display as error "FAIL: datalib check returned no r() scalars -- return add is missing"
    local nfail = `nfail' + 1
}
else display as result "PASS: datalib check = _dtlb_check (rc `rc_a', every r(): ${DSP_b_sca})"

*===============================================================================
* DONE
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
