*===============================================================================
* qa/test_clone.do  --  CLONE family
* -------------------------------------------------------------------------------
* datalib_clone: local copies of library files, each checked against the sha256
* the library's manifest records. The same cases, under the same ids, as
* python/tests/test_clone.py and R/tests/testthat/test-clone.R, so the three
* legs are held to one behaviour -- all but CLN-12, which checks r() and is
* Stata's alone.
*
*   CLN-1   a recorded file is copied and checked
*   CLN-2   a matching local copy is kept (sha256, and size)
*   CLN-3   a corrupt local copy is replaced under sha256 (and missed by size)
*   CLN-4   a source that differs from its record is refused, nothing left
*   CLN-4b  a mismatching local copy is moved aside when it cannot be refreshed
*   CLN-5   an unrecorded file is refused unless -unrecorded-
*   CLN-6   a damaged row is refused even with -unrecorded-
*   CLN-7   a folder selects its files; the vintage shorthand expands
*   CLN-7b  a folder mixing good and bad files reports every one
*   CLN-8   a file missing at the source fails
*   CLN-8b  a local copy is kept while the source is unreachable
*   CLN-9   the manifest is required and must name the library
*   CLN-10  paths must stay inside the library
*   CLN-11  verify() takes two values; -datalib clone- dispatches
*   CLN-12  r() and frame dtlb_clone carry the report (Stata only)
*   CLN-13  a failed final rename is reported, the next file still runs, no .part
*   CLN-14  a manifest row whose path leaves the library is ignored
*   CLN-15  to() must lie outside the library root (not it, in it, or around it)
*   CLN-16  the shorthand takes hyphenated survey names (PISA-D)
*   CLN-17  a path matching a row only when case is ignored is refused
*   CLN-18  a mismatching local copy that cannot be moved aside says so
*   CLN-19  a damaged row leaves a local copy in place, untouched
*   CLN-20  verify() ignores case; verify(size) with no recorded size hashes
*   CLN-21  a manifest that lists a path twice is refused
*   CLN-22  a folder's files are reported in byte order
*
* NEVER TOUCHES A REAL LIBRARY. The source library, its manifest and the
* destination are built under c(tmpdir) and removed at the end. The reference
* hashes below are written out as literals, computed once outside Stata, so the
* suite does not check the command with the command's own hashing.
*
* Needs Stata's Python integration (datalib_clone hashes through it); without
* it the suite reports SKIP rather than failing the gate.
*
* Run: from the repository root, do qa/test_clone.do
* Exit code: non-zero on any test failure.
*===============================================================================

clear all
set more off
version 16

capture log close _all
capture mkdir "qa/logs"
log using "qa/logs/test_clone.log", replace text

*-- environment ----------------------------------------------------------------
local repo = subinstr("`c(pwd)'", "\", "/", .)

* This run's scratch folder; the per-user catalogue copies go there too, so a
* suite run on its own writes nothing into the operator's ~/.datalib (#229).
include "`repo'/qa/_qa_scratch.do"
adopath ++ "`repo'/stata/src/_"
adopath ++ "`repo'/stata/src/d"
adopath ++ "`repo'/stata/src/g"
global datalib ""
global datalib_checked ""

capture python: import hashlib
if (_rc) {
    display as text "SKIP: Stata's Python integration is not available (rc `=_rc'); datalib_clone needs it"
    display as result "ALL TESTS PASSED"
    log close
    exit 0
}

capture program drop cln_chk
program define cln_chk
    syntax , id(string) cond(string asis) msg(string)
    if (`cond') display as result `"PASS: `id' `msg'"'
    else {
        display as error `"FAIL: `id' `msg'"'
        global cln_nfail = ${cln_nfail} + 1
    }
end
global cln_nfail 0

* mkdir -p
capture program drop cln_mkdirs
program define cln_mkdirs
    args path
    local acc ""
    local rest `"`path'"'
    while (`"`rest'"'!="") {
        local k = strpos(`"`rest'"', "/")
        if (`k'==0) {
            local seg `"`rest'"'
            local rest ""
        }
        else {
            local seg = substr(`"`rest'"', 1, `k' - 1)
            local rest = substr(`"`rest'"', `k' + 1, .)
        }
        local acc = cond(`"`acc'"'=="" & `"`seg'"'=="", "/", `"`acc'`seg'/"')
        if (`"`seg'"'!="") capture mkdir `"`acc'"'
    }
end

* write a file with no trailing newline, creating its folder
capture program drop cln_write
program define cln_write
    args path text
    cln_mkdirs `"`=substr(`"`path'"', 1, strrpos(`"`path'"', "/") - 1)'"'
    tempname fh
    file open `fh' using `"`path'"', write text replace
    file write `fh' `"`text'"'
    file close `fh'
end

* first line of a file, or "<none>"
capture program drop cln_read
program define cln_read
    args path
    local line "<none>"
    capture confirm file `"`path'"'
    if (_rc==0) {
        tempname fh
        file open `fh' using `"`path'"', read text
        file read `fh' line
        file close `fh'
    }
    c_local cln_line `"`line'"'
end

*-- the fixture ----------------------------------------------------------------
tempfile tb
local base = subinstr("`tb'", "\", "/", .) + "_clone"
local LIB  "datalib-tst"
local root "`base'/nas/`LIB'"
local man  "`base'/manifest"
local to   "`base'/local"
local V    "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
* a real survey acronym carries a hyphen (WLD_2017_PISA-D, EAP_2019_SEA-PLM)
local W    "WLD/WLD_2017_PISA-D/WLD_2017_PISA-D_v01_M"

cln_write "`root'/`V'/Data/Original/a.zip"           "alpha payload"
cln_write "`root'/`V'/Data/Original/b.csv"           "id,x;1,2"
cln_write "`root'/`V'/Doc/Reports/r.pdf"             "%PDF report"
cln_write "`root'/`V'/Doc/Reports/unrec.txt"         "not in the manifest"
cln_write "`root'/`V'/Programs/bad.do"               "the NAS copy is not what was recorded"
cln_write "`root'/`V'/Programs/dmg.do"               "damaged in the library"
cln_write "`root'/`V'/Data/Original/a.zip.provenance.json" "{}"
cln_write "`root'/`V'/Doc/Sizes/nosize.txt"          "no size recorded"
cln_write "`root'/`W'/Data/x.csv"                    "pisa-d"

cln_mkdirs "`man'"
tempname mh
file open `mh' using "`man'/`LIB'.tsv", write text replace
file write `mh' "path" _tab "size_bytes" _tab "sha256" _tab "status" _tab "action" _tab "origin" _tab "recorded_utc" _n
file write `mh' "`LIB'/`V'/Data/Original/a.zip" _tab "13" _tab "eff06793ffedfdcede5a75b9980ac637506820bad0f4f0865f2f9b9f4c972ff9" _tab "baseline" _tab "fingerprint" _tab "test" _tab "2026-11-25T00:00:00Z" _n
file write `mh' "`LIB'/`V'/Data/Original/b.csv" _tab "8" _tab "f3566a5acfd968458b0c155b0f0a9e3abce14ef88a44ba369765acbe1c7f20f9" _tab "baseline" _tab "fingerprint" _tab "test" _tab "2026-11-25T00:00:00Z" _n
file write `mh' "`LIB'/`V'/Doc/Reports/r.pdf" _tab "11" _tab "79356d66d4d951c39e3ea98f3e998e03586f9e10e28369950b3ef20f88eaa54f" _tab "verified" _tab "deposit" _tab "test" _tab "2026-11-25T00:00:00Z" _n
* recorded as something other than what the source now holds
file write `mh' "`LIB'/`V'/Programs/bad.do" _tab "38" _tab "6c098097de59b71455fb0847629a88a6498ee193757130676bee20b212c5b328" _tab "baseline" _tab "fingerprint" _tab "test" _tab "2026-11-25T00:00:00Z" _n
file write `mh' "`LIB'/`V'/Programs/dmg.do" _tab "22" _tab "" _tab "damaged" _tab "fingerprint" _tab "test" _tab "2026-11-25T00:00:00Z" _n
* a row that records no size
file write `mh' "`LIB'/`V'/Doc/Sizes/nosize.txt" _tab "" _tab "9c403c3b6933fc3051ef159f7a3bd71eb2857b6c01ce3be301f5e5c6d8abab15" _tab "baseline" _tab "fingerprint" _tab "test" _tab "2026-11-25T00:00:00Z" _n
file write `mh' "`LIB'/`W'/Data/x.csv" _tab "6" _tab "88f26f64a1b7d50d95df09636709fd0aff819673fe9f71ab1ff0962972ff3384" _tab "baseline" _tab "fingerprint" _tab "test" _tab "2026-11-25T00:00:00Z" _n
* a row of ANOTHER library, which must be ignored
file write `mh' "datalib-other/`V'/Data/Original/a.zip" _tab "1" _tab "00" _tab "baseline" _tab "fingerprint" _tab "test" _tab "2026-11-25T00:00:00Z" _n
file close `mh'

local A "`V'/Data/Original/a.zip"

*===============================================================================
display as text _dup(80) "="
display as text "CLN-1 — a recorded file is copied and checked"
display as text _dup(80) "="
*===============================================================================
capture noisily datalib_clone, paths("`A'") to("`to'") root("`root'") manifest("`man'")
local rc = _rc
cln_chk, id(CLN-1a) cond(`rc'==0) msg("a recorded file clones (rc `rc')")
frame dtlb_clone {
    cln_chk, id(CLN-1b) cond(_N==1 & status[1]=="copied" & check[1]=="sha256") msg("reported copied, checked by sha256")
    cln_chk, id(CLN-1c) cond(bytes[1]==13 & path[1]=="`A'") msg("the report carries the path and the recorded size")
}
cln_read "`to'/`A'"
cln_chk, id(CLN-1d) cond(`"`cln_line'"'=="alpha payload") msg("the local copy holds the library's bytes")
local pl : dir "`to'/`V'/Data/Original" files "*.part"
cln_chk, id(CLN-1e) cond(`"`pl'"'=="") msg("no .part is left behind")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-2 — a matching local copy is kept"
display as text _dup(80) "="
*===============================================================================
capture noisily datalib_clone, paths("`A'") to("`to'") root("`root'") manifest("`man'")
frame dtlb_clone: cln_chk, id(CLN-2a) cond(status[1]=="kept" & check[1]=="sha256") msg("kept after a full hash")
capture noisily datalib_clone, paths("`A'") to("`to'") root("`root'") manifest("`man'") verify(size)
frame dtlb_clone: cln_chk, id(CLN-2b) cond(status[1]=="kept" & check[1]=="size") msg("kept after a size check")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-3 — a corrupt local copy is replaced under sha256"
display as text _dup(80) "="
*===============================================================================
cln_write "`to'/`A'" "XXXXXXXXXXXXX"
capture noisily datalib_clone, paths("`A'") to("`to'") root("`root'") manifest("`man'") verify(size)
frame dtlb_clone: cln_chk, id(CLN-3a) cond(status[1]=="kept") msg("the size check cannot see a same-size corruption (its documented limit)")
capture noisily datalib_clone, paths("`A'") to("`to'") root("`root'") manifest("`man'")
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-3b) cond(`rc'==0 & status[1]=="copied" & strpos(reason[1], "did not match")) msg("the hash sees it and the copy is replaced")
cln_read "`to'/`A'"
cln_chk, id(CLN-3c) cond(`"`cln_line'"'=="alpha payload") msg("the local copy is good again")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-4 — a source that differs from its record is refused"
display as text _dup(80) "="
*===============================================================================
local B "`V'/Programs/bad.do"
capture noisily datalib_clone, paths("`B'") to("`to'") root("`root'") manifest("`man'")
local rc = _rc
cln_chk, id(CLN-4a) cond(`rc'==459) msg("exits 459, integrity_failed (rc `rc')")
frame dtlb_clone: cln_chk, id(CLN-4b) cond(status[1]=="failed" & strpos(reason[1], "does not match the recorded sha256")) msg("the report says why")
capture confirm file "`to'/`B'"
local r1 = _rc
local pl : dir "`to'/`V'/Programs" files "*.part"
cln_chk, id(CLN-4c) cond(`r1'!=0 & `"`pl'"'=="") msg("neither the file nor a .part is left")

cln_write "`to'/`B'" "stale"
capture noisily datalib_clone, paths("`B'") to("`to'") root("`root'") manifest("`man'")
frame dtlb_clone: cln_chk, id(CLN-4d) cond(strpos(reason[1], "moved to bad.do.mismatch")) msg("a mismatching local copy is moved aside")
capture confirm file "`to'/`B'"
local r1 = _rc
cln_read "`to'/`B'.mismatch"
cln_chk, id(CLN-4e) cond(`r1'!=0 & `"`cln_line'"'=="stale") msg("the local path no longer holds it; the .mismatch does")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-5 — an unrecorded file is refused unless asked"
display as text _dup(80) "="
*===============================================================================
local U "`V'/Doc/Reports/unrec.txt"
capture noisily datalib_clone, paths("`U'") to("`to'") root("`root'") manifest("`man'")
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-5a) cond(`rc'==459 & strpos(reason[1], "no recorded checksum")) msg("refused, and says how to opt out")
capture confirm file "`to'/`U'"
cln_chk, id(CLN-5b) cond(_rc!=0) msg("nothing was copied")
capture noisily datalib_clone, paths("`U'") to("`to'") root("`root'") manifest("`man'") unrecorded
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-5c) cond(`rc'==0 & status[1]=="copied" & check[1]=="none") msg("-unrecorded- copies it, unverified")
capture noisily datalib_clone, paths("`U'") to("`to'") root("`root'") manifest("`man'") unrecorded
frame dtlb_clone: cln_chk, id(CLN-5d) cond(status[1]=="kept") msg("and keeps it next time")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-6 — a damaged row is refused even with -unrecorded-"
display as text _dup(80) "="
*===============================================================================
capture noisily datalib_clone, paths("`V'/Programs/dmg.do") to("`to'") root("`root'") manifest("`man'") unrecorded
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-6) cond(`rc'==459 & strpos(reason[1], "damaged")) msg("refused, naming the status")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-7 — a folder selects its files; the shorthand expands"
display as text _dup(80) "="
*===============================================================================
local to2 "`base'/local2"
capture noisily datalib_clone, paths("XAA_2015_XHS_v01_M/Data/Original") to("`to2'") root("`root'") manifest("`man'")
local rc = _rc
frame dtlb_clone {
    cln_chk, id(CLN-7a) cond(`rc'==0 & _N==2) msg("two files selected (rc `rc')")
    cln_chk, id(CLN-7b) cond(path[1]=="`V'/Data/Original/a.zip" & path[2]=="`V'/Data/Original/b.csv") msg("expanded to the full path, sorted")
    cln_chk, id(CLN-7c) cond(status[1]=="copied" & status[2]=="copied") msg("both copied")
}
capture confirm file "`to2'/`V'/Data/Original/a.zip.provenance.json"
cln_chk, id(CLN-7d) cond(_rc!=0) msg("the sidecar is machinery and is not cloned")
capture noisily datalib_clone, paths("XAA_2015_XHS/XAA_2015_XHS_v01_M/Data/Original/a.zip" "`V'/Data/Original/b.csv") to("`to2'") root("`root'") manifest("`man'")
frame dtlb_clone: cln_chk, id(CLN-7e) cond(_N==2 & status[1]=="kept" & status[2]=="kept") msg("two quoted paths, one in survey-folder shorthand")

capture noisily datalib_clone, paths("`V'/Programs") to("`to2'") root("`root'") manifest("`man'")
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-7f) cond(`rc'==459 & _N==2 & path[1]=="`V'/Programs/bad.do" & status[1]=="failed" & status[2]=="failed") msg("a mixed folder: every file attempted and reported")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-8 — a file missing at the source"
display as text _dup(80) "="
*===============================================================================
local R "`V'/Doc/Reports/r.pdf"
capture noisily datalib_clone, paths("`R'") to("`to'") root("`base'/offline/`LIB'") manifest("`man'")
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-8a) cond(`rc'==459 & strpos(reason[1], "not found at the source")) msg("fails, naming the source path")
capture noisily datalib_clone, paths("`A'") to("`to'") root("`base'/offline/`LIB'") manifest("`man'")
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-8b) cond(`rc'==0 & status[1]=="kept") msg("a good local copy is kept while the source is unreachable")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-9 — the manifest is required and must name the library"
display as text _dup(80) "="
*===============================================================================
local envman : environment DATALIB_MANIFEST
if (`"`envman'"'=="") {
    capture noisily datalib_clone, paths("`A'") to("`to'") root("`root'")
    cln_chk, id(CLN-9a) cond(_rc==198) msg("no manifest and no -unrecorded-: refused before copying")
}
else display as text "SKIP: CLN-9a -- DATALIB_MANIFEST is set in this environment"
capture noisily datalib_clone, paths("`A'") to("`to'") root("`root'") manifest("`base'")
cln_chk, id(CLN-9b) cond(_rc==198) msg("a manifest folder without datalib-tst.tsv is refused")
capture noisily datalib_clone, paths("`A'") to("`to'") root("`root'") manifest("`man'/`LIB'.tsv")
cln_chk, id(CLN-9c) cond(_rc==0) msg("the .tsv itself is accepted")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-10 — paths must stay inside the library"
display as text _dup(80) "="
*===============================================================================
local k = 0
foreach bad in "C:/x/a.zip" "/abs/a.zip" "`V'/../../etc" {
    local k = `k' + 1
    capture noisily datalib_clone, paths("`bad'") to("`to'") root("`root'") manifest("`man'")
    cln_chk, id(CLN-10`=char(96+`k')') cond(_rc==198) msg("refused: `bad'")
}

*===============================================================================
display as text _dup(80) "="
display as text "CLN-11 — verify() takes two values; -datalib clone- dispatches"
display as text _dup(80) "="
*===============================================================================
capture noisily datalib_clone, paths("`A'") to("`to'") root("`root'") manifest("`man'") verify(md5)
cln_chk, id(CLN-11a) cond(_rc==198) msg("verify(md5) is refused")
capture noisily datalib clone, paths("`A'") to("`to'") root("`root'") manifest("`man'")
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-11b) cond(`rc'==0 & status[1]=="kept") msg("datalib clone runs datalib_clone")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-12 — r() carries the counts"
display as text _dup(80) "="
*===============================================================================
datalib_clone, paths("`V'/Data/Original" "`R'") to("`base'/local3") root("`root'") manifest("`man'")
cln_chk, id(CLN-12a) cond(r(n)==3 & r(n_copied)==3 & r(n_kept)==0 & r(n_failed)==0) msg("r(n) and the per-status counts")
cln_chk, id(CLN-12b) cond(`"`r(library)'"'=="`LIB'" & `"`r(manifest)'"'=="`man'/`LIB'.tsv") msg("r(library) names the manifest file used")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-13 — a failed final rename is reported and leaves no .part"
display as text _dup(80) "="
*===============================================================================
local to6 "`base'/local6"
cln_write "`to6'/`A'/keep.txt" "x"
capture noisily datalib_clone, paths("`A'" "`V'/Data/Original/b.csv") to("`to6'") root("`root'") manifest("`man'")
local rc = _rc
frame dtlb_clone {
    cln_chk, id(CLN-13a) cond(`rc'==459 & _N==2 & status[1]=="failed" & status[2]=="copied") msg("one failed row; the next file still runs")
    cln_chk, id(CLN-13b) cond(strpos(reason[1], "could not move the verified copy into place")) msg("the report says the copy could not be moved into place")
}
local pl : dir "`to6'/`V'/Data/Original" files "*.part"
cln_chk, id(CLN-13c) cond(`"`pl'"'=="") msg("no .part is left behind")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-14 — a manifest row whose path leaves the library is ignored"
display as text _dup(80) "="
*===============================================================================
cln_write "`base'/nas/outside.txt" "outside"
local man2 "`base'/manifest2"
cln_mkdirs "`man2'"
copy "`man'/`LIB'.tsv" "`man2'/`LIB'.tsv", replace
file open `mh' using "`man2'/`LIB'.tsv", write text append
file write `mh' "`LIB'/`V'/Data/../../../../../outside.txt" _tab "7" _tab "31207a2065f46a5b948fce6fe5c13e85abaf5631e2f894b47dcd4fce14f6c57b" _tab "baseline" _tab "fingerprint" _tab "test" _tab "2026-11-25T00:00:00Z" _n
file close `mh'
capture noisily datalib_clone, paths("`V'/Data") to("`base'/local7") root("`root'") manifest("`man2'")
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-14a) cond(`rc'==0 & _N==2 & path[1]=="`A'" & path[2]=="`V'/Data/Original/b.csv") msg("the row is ignored; the folder's own files are cloned")
capture confirm file "`base'/outside.txt"
cln_chk, id(CLN-14b) cond(_rc!=0) msg("nothing is written where the row pointed")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-15 — to() must lie outside the library root"
display as text _dup(80) "="
*===============================================================================
local bad15 `""`root'" "`root'/" "`root'/XAA" "`base'/nas""'
if ("`c(os)'"=="Windows") local bad15 `"`bad15' "`=upper("`root'")'""'
local k = 0
foreach t of local bad15 {
    local k = `k' + 1
    capture noisily datalib_clone, paths("`A'") to("`t'") root("`root'") manifest("`man'")
    cln_chk, id(CLN-15`=char(96+`k')') cond(_rc==198) msg("to() refused: `t'")
}
capture noisily datalib_clone, paths("`A'") to("`root'-local") root("`root'") manifest("`man'")
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-15s) cond(`rc'==0 & status[1]=="copied") msg("a sibling whose name starts with the root's is outside it")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-16 — the shorthand takes hyphenated survey names"
display as text _dup(80) "="
*===============================================================================
capture noisily datalib_clone, paths("WLD_2017_PISA-D_v01_M/Data") to("`to2'") root("`root'") manifest("`man'")
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-16a) cond(`rc'==0 & _N==1 & path[1]=="`W'/Data/x.csv" & status[1]=="copied") msg("a hyphenated vintage shorthand expands")
capture noisily datalib_clone, paths("WLD_2017_PISA-D/WLD_2017_PISA-D_v01_M/Data/x.csv") to("`to2'") root("`root'") manifest("`man'")
frame dtlb_clone: cln_chk, id(CLN-16b) cond(_N==1 & path[1]=="`W'/Data/x.csv" & status[1]=="kept") msg("and so does the survey-folder shorthand")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-17 — a path matching a row only when case is ignored is refused"
display as text _dup(80) "="
*===============================================================================
local to4 "`base'/local4"
local k = 0
foreach p in "`=lower("`A'")'" "`=subinstr("`A'", "Original", "ORIGINAL", 1)'" {
    local k = `k' + 1
    capture noisily datalib_clone, paths("`p'") to("`to4'") root("`root'") manifest("`man'") unrecorded
    local rc = _rc
    frame dtlb_clone: cln_chk, id(CLN-17`=char(96+`k')') cond(`rc'==459 & status[1]=="failed" & strpos(reason[1], "the case differs") & strpos(reason[1], "`A'")) msg("refused even with -unrecorded-: `p'")
}
capture confirm file "`to4'/`A'"
cln_chk, id(CLN-17c) cond(_rc!=0) msg("nothing was copied")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-18 — a mismatching local copy that cannot be moved aside says so"
display as text _dup(80) "="
*===============================================================================
local to5 "`base'/local5"
cln_write "`to5'/`B'" "stale"
cln_write "`to5'/`B'.mismatch/keep.txt" "x"
capture noisily datalib_clone, paths("`B'") to("`to5'") root("`root'") manifest("`man'")
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-18a) cond(`rc'==459 & strpos(reason[1], "could not be moved aside") & !strpos(reason[1], "was moved")) msg("a move aside that fails is reported as such")
cln_read "`to5'/`B'"
cln_chk, id(CLN-18b) cond(`"`cln_line'"'=="stale") msg("the local copy is still where it was")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-19 — a damaged row leaves a local copy in place"
display as text _dup(80) "="
*===============================================================================
local D "`V'/Programs/dmg.do"
cln_write "`to5'/`D'" "my earlier copy"
capture noisily datalib_clone, paths("`D'") to("`to5'") root("`root'") manifest("`man'")
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-19a) cond(`rc'==459 & strpos(reason[1], "damaged") & strpos(reason[1], "left in place")) msg("refused, saying the local copy is left in place")
cln_read "`to5'/`D'"
local l1 `"`cln_line'"'
capture confirm file "`to5'/`D'.mismatch"
cln_chk, id(CLN-19b) cond(`"`l1'"'=="my earlier copy" & _rc!=0) msg("its bytes are untouched and nothing is moved aside")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-20 — verify() ignores case; verify(size) with no recorded size hashes"
display as text _dup(80) "="
*===============================================================================
local to8 "`base'/local8"
capture noisily datalib_clone, paths("`A'") to("`to8'") root("`root'") manifest("`man'") verify(SHA256)
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-20a) cond(`rc'==0 & status[1]=="copied") msg("verify(SHA256) is accepted")
local NS "`V'/Doc/Sizes/nosize.txt"
capture noisily datalib_clone, paths("`NS'") to("`to8'") root("`root'") manifest("`man'")
frame dtlb_clone: cln_chk, id(CLN-20b) cond(status[1]=="copied") msg("a row with no recorded size clones")
capture noisily datalib_clone, paths("`NS'") to("`to8'") root("`root'") manifest("`man'") verify(size)
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-20c) cond(`rc'==0 & status[1]=="kept" & check[1]=="sha256" & missing(bytes[1])) msg("verify(size) with no recorded size checks the hash")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-21 — a manifest that lists a path twice is refused"
display as text _dup(80) "="
*===============================================================================
local man3 "`base'/manifest3"
cln_mkdirs "`man3'"
copy "`man'/`LIB'.tsv" "`man3'/`LIB'.tsv", replace
file open `mh' using "`man3'/`LIB'.tsv", write text append
file write `mh' "`LIB'/`A'" _tab "13" _tab _dup(64) "0" _tab "baseline" _tab "fingerprint" _tab "test" _tab "2026-11-25T00:00:00Z" _n
file close `mh'
capture noisily datalib_clone, paths("`A'") to("`base'/local9") root("`root'") manifest("`man3'")
cln_chk, id(CLN-21) cond(_rc==198) msg("refused before anything is copied")

*===============================================================================
display as text _dup(80) "="
display as text "CLN-22 — a folder's files are reported in byte order"
display as text _dup(80) "="
*===============================================================================
foreach f in a.txt _c.txt Z.txt B.txt {
    cln_write "`root'/`V'/Order/`f'" "`f'"
}
capture noisily datalib_clone, paths("`V'/Order") to("`base'/local9") root("`root'") manifest("`man'") unrecorded
local rc = _rc
frame dtlb_clone: cln_chk, id(CLN-22) cond(`rc'==0 & _N==4 & path[1]=="`V'/Order/B.txt" & path[2]=="`V'/Order/Z.txt" & path[3]=="`V'/Order/_c.txt" & path[4]=="`V'/Order/a.txt") msg("B, Z, _c, a: byte order, not dictionary order")

*===============================================================================
* DONE
*===============================================================================
capture python: import shutil; shutil.rmtree(r"`base'", ignore_errors=True)
local nfail = ${cln_nfail}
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
