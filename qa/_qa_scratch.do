*-------------------------------------------------------------------------------
* qa/_qa_scratch.do -- one scratch folder per test run, under c(tmpdir)
*
*   include "qa/_qa_scratch.do"      -> local QATMP, global DTLB_QA_TMP
*
* WHY. Suites built their scratch trees under fixed names in c(tmpdir)
* (dltest12, datalib_verify_ado, ...). c(tmpdir) is shared by every Stata on
* the machine, so two test runs at once -- two worktrees, two sessions --
* built into the same folders and broke each other. Seen 13 Dec 2026: TEST 12b
* found the other run's .datalib directory where it writes a file, rc 603, and
* CATALOG stopped. The per-user catalogue cache is named from the library's
* folder, so the two runs shared cache files too.
*
* THE NAME. The Stata process id, which every tempfile name carries
* (ST_<pid>_<n>.tmp on Windows), plus the second of the day: two runs at once
* are two processes, and a rerun in one process a second later is a new name.
* Kept short on purpose -- the views suites check SMCL links, which stop
* working past 253 characters, and a long scratch path pushed the fixture's
* links past it (VIEW-65d, the same day).
*
* WHO MAKES IT. run_tests.do includes this once, so every suite of one gate
* shares one folder, and removes it at the end. A suite run on its own makes
* its own. -include-, not -do-, so the caller gets the local.
*
* EVERY SUITE INCLUDES IT, AND qa/_qa_scratch_end.do AT ITS END (#229). Only
* 3 of 16 suites did, so the other 13, run on their own, wrote their
* per-user catalogue copies into the operator's real ~/.datalib/catalog_cache,
* where -datalib config, list- then showed the test fixture as a library.
* python/tests/test_qa_scratch.py now checks every suite in run_tests.do.
*-------------------------------------------------------------------------------
* WHO OWNS IT. 1 when this include makes the folder -- the suite runs on its
* own, and qa/_qa_scratch_end.do undoes everything below at its end -- and 0
* when run_tests.do made it, which cleans up once, after the last suite.
local _qa_owned = (`"${DTLB_QA_TMP}"'=="")
if (`"${DTLB_QA_TMP}"'=="") {
    tempfile _qa_t
    local _qa_n = subinstr(`"`_qa_t'"', "\", "/", .)
    local _qa_n = substr(`"`_qa_n'"', strrpos(`"`_qa_n'"', "/") + 1, .)
    local _qa_id ""
    if (regexm(`"`_qa_n'"', "^ST_([0-9A-Za-z]+)_")) local _qa_id = regexs(1)
    if (`"`_qa_id'"'=="") local _qa_id = substr(ustrregexra(`"`_qa_n'"', "[^A-Za-z0-9]", ""), 1, 12)
    local _qa_s = string(floor(mod(clock(c(current_time), "hms"), 86400000) / 1000), "%05.0f")
    local _qa_r = subinstr(`"`c(tmpdir)'"', "\", "/", .)
    while (substr(`"`_qa_r'"', -1, 1)=="/" & strlen(`"`_qa_r'"')>1) {
        local _qa_r = substr(`"`_qa_r'"', 1, strlen(`"`_qa_r'"') - 1)
    }
    global DTLB_QA_TMP `"`_qa_r'/dlqa_`_qa_id'_`_qa_s'"'
}
capture mkdir `"${DTLB_QA_TMP}"'
local QATMP `"${DTLB_QA_TMP}"'

* THE PER-USER CATALOGUE COPIES GO HERE TOO (2.2.0). Every library a test
* builds and scans left a copy in the operator's own cache -- 670 of 924 files
* on the maintainer's machine were test leftovers -- because the cache folder
* came from an environment variable, which a running Stata cannot set. The
* session global $datalib_catalog_cache outranks every other setting
* (_dtlb_catalog_cachehome), so the run's copies land in its scratch folder and
* go with it. The operator's own value, if any, is kept and put back by the
* caller's cleanup (DTLB_QA_CCPREV).
if ("${DTLB_QA_CCSET}"=="") {
    global DTLB_QA_CCPREV `"${datalib_catalog_cache}"'
    global DTLB_QA_CCSET 1
}
global datalib_catalog_cache `"${DTLB_QA_TMP}/catalog_cache"'
* And the folder datalib 2.1 used, which is otherwise the operator's real
* ~/.config/datalib_cache: a save moves copies out of it and clearcache empties
* it, neither of which a test run may do to the operator's files.
global DTLB_CC_OLDDIR `"${DTLB_QA_TMP}/old_cache"'
* And the configuration a saved copy is named and placed from (2.2.0): the
* libraries: block gives library.name in every sidecar a scan writes, and
* re-roots a copy made elsewhere. Pointed at a file that is not there, so no
* run depends on, or records, what the operator has declared; a test that
* needs a libraries: block writes its own and points here at it.
global DTLB_TEST_CFGFILE `"${DTLB_QA_TMP}/datalib_config.yml"'
* And the record of drives that did not answer (2.4.0). _dl_islib reads it
* from the operator's ~/.datalib/offline_volumes.txt and adds to it, and every
* later session skips a drive it lists. Several suites look up folders that
* are not there, on purpose; on 28 Dec 2026 CONFIG put F:, the disk holding the
* checkout, into the operator's record, and DET, VIEWS and the operator's own
* sessions then skipped F:. Marked loaded, so the operator's record is neither
* read into a run nor written by one.
global dtlb_deadmemo_file `"${DTLB_QA_TMP}/offline_volumes.txt"'
global dtlb_deadmemo_loaded 1
