*-------------------------------------------------------------------------------
* qa/_qa_scratch_end.do -- undo qa/_qa_scratch.do, when this suite made the folder
*
*   local qa_failed = (<the suite's failure count> > 0)
*   include "`repo'/qa/_qa_scratch_end.do"     <- before the pass/fail summary
*
* WHY (#229). qa/_qa_scratch.do points the per-user catalogue copies, the
* folder datalib 2.1 used and the configuration file at this run's scratch
* folder, through session globals. run_tests.do puts them back after the last
* suite. A suite run on its own had nothing to do that, so its session kept
* pointing datalib at a folder about to be deleted.
*
* ONLY THE SUITE THAT MADE THE FOLDER UNDOES IT. qa/_qa_scratch.do sets the
* local _qa_owned to 1 when it made the folder (the suite runs on its own) and
* to 0 when run_tests.do had made it. Under run_tests.do this file therefore
* does nothing, and the gate cleans up once. -include-, not -do-, so both
* locals are the caller's.
*
* THE FOLDER GOES ONLY WHEN THE SUITE PASSED. A failed run keeps it, and says
* where, because what a test left there is often the evidence. The settings go
* back either way.
*
* A SUITE STOPPED BY AN ERROR never reaches this line. In batch the session
* ends with it; in an interactive session the scratch settings stay until
* Stata is restarted, and the folder stays in c(tmpdir).
*-------------------------------------------------------------------------------
if (0`_qa_owned') {
    if (0`qa_failed') {
        display as text "  The scratch folder is kept for inspection: ${DTLB_QA_TMP}"
    }
    else {
        capture python: import shutil; shutil.rmtree(r"${DTLB_QA_TMP}", ignore_errors=True)
    }
    global datalib_catalog_cache `"${DTLB_QA_CCPREV}"'
    global DTLB_QA_CCPREV
    global DTLB_QA_CCSET
    global DTLB_CC_OLDDIR
    global DTLB_TEST_CFGFILE
    global dtlb_deadmemo_file
    global dtlb_deadmemo_loaded
    global DTLB_QA_TMP
    local _qa_owned 0
}
