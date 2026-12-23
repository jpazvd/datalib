*===============================================================================
* qa/test_integration.do  --  INT family
*-------------------------------------------------------------------------------
* Does the VENDORED DEPENDENCY still satisfy what we need from it?
*
* datalib vendors the `yaml' package -- 14 .ado and 3 .sthlp re-shipped by
* datalib.pkg -- and _dtlb_catalog reads every per-survey datalib.yaml through
* it. That makes yaml a hard runtime dependency wearing the costume of a
* convenience.
*
* Three facts make this worth its own family, all from stata/src/y/VENDOR_NOTES.md:
*
*   1. The pin is to yaml v3.0.2, tag v3.0.2 (commit 3f72a89) of yaml-dev.
*      It was v3.0.1 (e11e594) on 9 Dec 2026, v3.0.0 (ce24eaf) on 8 Dec and,
*      before that, v2.0.0 at commit e52d59f on the unmerged branch
*      `rr/sj-revision'. 3.0.0 is where -yaml read, fastread- returns the
*      default parser's layout, which the catalogue relies on (see
*      _dtlb_catalog); 3.0.1 reads a quoted value over several lines whole;
*      3.0.2 reads it the same wrapped and unwrapped, in all three readers.
*   2. The 14 vendored .ado files install into the PLUS tree and will COLLIDE
*      with a user's own -yaml- installation. Whichever resolves first wins.
*   3. The previous vendoring was taken from wbopendata-dev rather than from
*      yaml itself and drifted three minor versions behind without anyone
*      noticing -- the failure this family exists to make loud.
*
* The yaml-dev QA suite runs an INT family for the same reason in the opposite
* direction: it pins the frame-based query patterns that wbopendata and
* unicefdata depend on, so a yaml change cannot silently break its consumers.
* This is the consumer side of that same contract.
*
*   INT-01  the vendored yaml is present and is the pinned version
*   INT-02  the four operations _dtlb_catalog actually uses still work
*   INT-03  the frame-name prefixing contract holds
*   INT-04  the vendored tree carries no local modifications (checksums)
*
* Run: stata -b do qa/test_integration.do [<repo-root>]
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

capture mkdir "`repo'/qa/logs"
capture log close _all
log using "`repo'/qa/logs/test_integration.log", replace text

adopath ++ "`repo'/stata/src/_"
adopath ++ "`repo'/stata/src/d"
adopath ++ "`repo'/stata/src/g"
adopath ++ "`repo'/stata/src/y"

global dtlb_int_n = 0

capture program drop chk
global dtlb_int_fail = 0

* RECORD AND CONTINUE, NOT ABORT ON FIRST FAILURE (15aug2026).
* This helper used to -exit 9- on a failing check, which aborts the do-file:
* one red check hid every check behind it, so a broken run had to be
* rediscovered one failure at a time. It now counts and returns, and the suite
* exits nonzero at the end if anything failed. Same verdicts, all of them.
*
* Bare -exit- returns from the PROGRAM; only -exit <nonzero>- stops the
* do-file. That distinction is the whole fix.
program define chk
    syntax , cond(string asis) [msg(string)]
    if !(`cond') {
        display as error `"FAIL: `msg'"'
        display as error `"      condition: `cond'"'
        global dtlb_int_fail = ${dtlb_int_fail} + 1
        exit
    }
    global dtlb_int_n = ${dtlb_int_n} + 1
    display as result `"PASS: `msg'"'
end

display as text _n "{hline 78}"
display as text "INT -- vendored yaml compatibility contract"
display as text "{hline 78}"

*===============================================================================
* INT-01 -- the dependency is present, and is the version we pinned.
*
* Version is read from the shipped file's own stamp rather than from
* VENDOR_NOTES.md, so a vendoring that updates the note but not the code (or the
* reverse) fails here instead of at a user's prompt.
*===============================================================================
capture which yaml
chk, cond(_rc==0) msg("INT-01a the vendored yaml command resolves")

local pinned "3.0.2"
tempname yfh
local yver ""
file open `yfh' using "`repo'/stata/src/y/yaml.ado", read text
file read `yfh' line
local i = 0
while (r(eof)==0) & (`i' < 12) {
    if (substr(trim(`"`macval(line)'"'),1,2)=="*!") {
        local stamp = trim(`"`macval(line)'"')
        if (regexm(`"`macval(stamp)'"', "([0-9]+\.[0-9]+\.[0-9]+)")) {
            local yver = regexs(1)
        }
    }
    local i = `i' + 1
    file read `yfh' line
}
file close `yfh'

chk, cond("`yver'"=="`pinned'") ///
    msg("INT-01b vendored yaml is the pinned version (`yver' vs `pinned')")

*===============================================================================
* INT-02 -- the four operations _dtlb_catalog actually calls.
*
* Not "yaml works" in the abstract: exactly the calls at _dtlb_catalog.ado:326,
* :338, :341, :344. If yaml changes any of these, the catalog scanner loses its
* metadata silently -- capture wraps every one of them there.
*===============================================================================
tempfile stub
local base = subinstr("`stub'", "\", "/", .)
capture mkdir "`base'_int"
local yml "`base'_int/datalib.yaml"

tempname w
file open `w' using "`yml'", write replace text
file write `w' "country: XAA" _n
file write `w' "year: 2015" _n
file write `w' "survey: XHS" _n
file write `w' "producer: IBGE" _n
file write `w' "license: CC-BY-4.0" _n
file write `w' "modules:" _n
file write `w' "  - dom" _n
file write `w' "  - pes" _n
file close `w'

local stem "dtlb_int_tmp"
capture frame drop yaml_`stem'
capture quietly yaml read using "`yml'", frame(`stem') replace
chk, cond(_rc==0) msg("INT-02a yaml read using ..., frame() replace  (rc `=_rc')")

capture quietly yaml get producer, frame(`stem')
local got_producer `"`r(value)'"'
chk, cond(_rc==0 & `"`got_producer'"'=="IBGE") ///
    msg("INT-02b yaml get producer returns r(value) (got '`got_producer'')")

capture quietly yaml get license, frame(`stem')
local got_license `"`r(value)'"'
chk, cond(_rc==0 & `"`got_license'"'=="CC-BY-4.0") ///
    msg("INT-02c yaml get license returns r(value) (got '`got_license'')")

capture quietly yaml list modules, frame(`stem')
chk, cond(_rc==0) msg("INT-02d yaml list modules succeeds (rc `=_rc')")

*===============================================================================
* INT-03 -- the frame-name prefixing contract.
*
* _dtlb_catalog.ado:320-322 hardcodes this: it passes the RAW stem to yaml read
* and then addresses `yaml_<stem>' when dropping the frame. If yaml ever stopped
* prefixing -- or started double-prefixing -- the scanner would leak a frame per
* survey and drop the wrong one. The yaml SJ referee raised this exact ambiguity
* (whether callers supply the logical name or the prefixed one), so it is not a
* hypothetical corner.
*===============================================================================
capture frame drop yaml_`stem'
capture quietly yaml read using "`yml'", frame(`stem') replace
capture confirm frame yaml_`stem'
chk, cond(_rc==0) ///
    msg("INT-03a a raw stem yields the yaml_-prefixed frame the scanner drops")

* And it must be idempotent: passing the already-prefixed name must not produce
* yaml_yaml_<stem>.
capture frame drop yaml_`stem'
capture quietly yaml read using "`yml'", frame(yaml_`stem') replace
capture confirm frame yaml_yaml_`stem'
chk, cond(_rc!=0) ///
    msg("INT-03b prefixing is idempotent -- no yaml_yaml_ frame is created")

*===============================================================================
* INT-04 -- no local modifications to the vendored tree.
*
* VENDOR_NOTES.md states the copy is byte-identical to upstream and that the
* previous vendoring drifted three minor versions without being noticed. A local
* edit is how that starts, so assert the claim the notes make, byte for byte:
* every file of stata/src/y (but VENDOR_NOTES.md, datalib's own note) must have
* the length and Stata -checksum- recorded in qa/vendor_yaml.checksums when the
* tree was vendored, and the tree must hold exactly the files recorded there.
*
* THIS USED TO MATCH STAMPS AGAINST datalib's VERSION, and that broke at 2.0.0:
* eight vendored files carry yaml's own upstream stamp "*! v 2.0.0 26Jul2026",
* so the release of datalib 2.0.0 turned the check red on an untouched tree.
* A version number can collide; a checksum of the bytes cannot, and it also
* catches an edit that keeps the stamp, which the old check never saw.
* Regenerate the list with qa/make_vendor_checksums.do when re-vendoring only.
*===============================================================================
local ydir "`repo'/stata/src/y"
local man  "`repo'/qa/vendor_yaml.checksums"

* The recorded files, lengths and checksums.
local m_files ""
tempname mh
capture file open `mh' using "`man'", read text
local man_ok = (_rc == 0)
if (`man_ok') {
    file read `mh' line
    while (r(eof) == 0) {
        local line = strtrim(`"`macval(line)'"')
        if (`"`line'"' != "" & substr(`"`line'"', 1, 1) != "#") {
            gettoken f   rest : line
            gettoken len rest : rest
            gettoken sum rest : rest
            * Lower case as the key, so the comparison is name to name on any
            * filesystem; -: dir- below lists stored names with -respectcase-.
            local k = strtoname(strlower("`f'"))
            local m_files `"`m_files' `=strlower("`f'")'"'
            local mlen_`k' `len'
            local msum_`k' `sum'
        }
        file read `mh' line
    }
    file close `mh'
}
local n_m : word count `m_files'
chk, cond(`man_ok' & `n_m' > 0) ///
    msg("INT-04a the vendored checksum list qa/vendor_yaml.checksums is readable (`n_m' files)")

* The tree as it is.
local t_files ""
local tf : dir "`ydir'" files "*", respectcase
foreach f of local tf {
    if ("`f'" == "VENDOR_NOTES.md") continue
    local t_files `"`t_files' `=strlower("`f'")'"'
}
local extra   : list t_files - m_files
local missing : list m_files - t_files
if ("`extra'" != "")   display as error "  In stata/src/y but not in the list: `extra'"
if ("`missing'" != "") display as error "  In the list but not in stata/src/y: `missing'"
chk, cond("`extra'" == "" & "`missing'" == "") ///
    msg("INT-04b stata/src/y holds exactly the recorded files")

local n_y 0
local bad ""
foreach f of local tf {
    if ("`f'" == "VENDOR_NOTES.md") continue
    local k = strtoname(strlower("`f'"))
    if ("`mlen_`k''" == "") continue
    local ++n_y
    quietly checksum "`ydir'/`f'"
    if ("`r(filelen)'" != "`mlen_`k''" | "`r(checksum)'" != "`msum_`k''") {
        local bad `"`bad' "`f'""'
    }
}
if (`"`bad'"' != "") {
    display as error "  Vendored files that differ from the recorded upstream bytes:"
    foreach b of local bad {
        display as error "    `b'"
    }
}
chk, cond(`"`bad'"' == "" & `n_y' > 0) ///
    msg("INT-04c every vendored yaml file matches its recorded checksum (`n_y' checked)")

capture frame drop yaml_`stem'

*===============================================================================
* Undo qa/_qa_scratch.do if this suite made the folder, run on its own (#229).
local qa_failed = (${dtlb_int_fail} > 0)
include "`repo'/qa/_qa_scratch_end.do"

display _newline as text _dup(78) "="
if (${dtlb_int_fail} > 0) {
    display as error "${dtlb_int_fail} CHECK(S) FAILED -- see the FAIL lines above."
    capture log close
    exit 9
}
display as result "INT: ALL CHECKS PASSED (${dtlb_int_n} checks)"
display as text _dup(78) "="

capture log close _all
exit 0
