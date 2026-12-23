*===============================================================================
* qa/test_nada.do
*-------------------------------------------------------------------------------
* `nada' -- the standalone NADA catalogue client (PR-5, plan section 5, D2).
*
*   NADA-1..7    the shape of the command: verb guard, the cloud-only guard,
*                and the shared grammar
*   NADA-8..10   THE NEGATIVE CONTROL -- proof that the write-detector detects
*   NADA-11..16  THE INVARIANCE: the same call under three library
*                configurations returns identical output, r() and rc
*   NADA-17..22  THE ABSENCE OF WRITES: every configured library byte-identical
*                afterwards, and the inventory specifically untouched
*
* WHAT IS BEING PROVED, AND WHY IT IS STATED AS AN INVARIANCE
*
* `nada' behaviour is invariant to library configuration BECAUSE IT DOES NOT
* CONSULT A LIBRARY AT ALL. That is a stronger claim than "it works with
* ${datalib} unset", and it is the claim section 1 of the redesign plan rests
* on: if `nada' consults or writes a library, then `datalib nada' buys nothing
* and the whole subcommand split is decorative.
*
* So the same call runs under three configurations --
*
*   1  ${datalib} unset, no config file present
*   2  ${datalib} set to a single ordinary library
*   3  ${datalib} set inside a CONSOLIDATED tree holding several teams' roots
*
* -- and all three must agree on rc, on r(), and on printed output. Then every
* library tree involved must be byte-identical afterwards, INCLUDING the root
* nobody named: a consolidated archive is shared, sits on a network drive, and
* is read by people who did not run your command. A catalogue client that
* wrote there would be editing other people's reference data as a side effect
* of a search.
*
* A COMMAND THAT WRITES AND SUCCEEDS LOOKS EXACTLY LIKE ONE THAT DOES NOT.
* Hence the snapshot, hence rc 0 is never accepted as evidence of anything, and
* hence NADA-8..10 come BEFORE the invariance cases: a write-detector nobody
* has seen fire is not a detector. NADA-9 plants a file and requires the
* comparison to go RED. Three checks were found green-while-testing-nothing in
* this repository this month; this is the containment.
*
* WHAT THE SNAPSHOT COVERS, STATED HONESTLY
*
* Every path (file and directory) under the root, plus for every non-.dta file
* a digest of (line count, character count). That catches creation, deletion
* and appending anywhere, and modification that changes length. A same-length
* in-place edit of a text file would slip through, and .dta files are compared
* on presence only. Both gaps are acceptable here for a stated reason rather
* than an assumed one: `nada' has no code path that opens any file for writing,
* and the download verb that would is deliberately not in this PR. The
* inventory files the design note names -- the library registry marker and each
* vintage's datalib.yaml -- are additionally probed BY NAME (NADA-21, NADA-22),
* because Stata's -: dir- pattern matching is not guaranteed to return dotted
* names on every platform, and the one file that most needs guarding must not
* depend on that.
*
* NO NETWORK, AND THE REASON IS NOT `nofetch'. Every call goes through
* __dtlb_api_read's file:// transport against the committed fixtures in
* qa/fixtures/api, because the fixture registry gives the fixture catalogue a
* file:// base. `nofetch' contributes less than it looks: it stops the REGISTRY
* reaching for its canonical URL, and says nothing at all about the API call.
* NADA-0b and NADA-0c assert the thing that actually keeps this suite offline,
* because the resolver falls through to the machine's own registry for any name
* the fixture file does not carry -- and that registry holds real https bases.
*
* A LIMIT OF CONFIGURATION 3, RECORDED RATHER THAN GLOSSED. The `libraries:'
* block of internal/multi_library_design_note.md is "proposed, not started" --
* no resolver reads it today. So configuration 3 is the consolidated case in
* the form that EXISTS: several library roots side by side in one tree, with
* ${datalib} naming one of them and a config file present. When the
* `libraries:' block lands, this is the suite that extends to it, and the
* sibling-root check (NADA-20) is already the case that matters.
*
* Run: stata-mp -b do qa/test_nada.do  (or interactively, from the repo root)
* Exit code: non-zero on any test failure.
*===============================================================================

clear all
set more off
version 16

capture log close _all
capture mkdir "qa/logs"
log using "qa/logs/test_nada.log", replace text

*-- environment ----------------------------------------------------------------
local repo "`c(pwd)'"
local repo = subinstr(`"`repo'"', "\", "/", .)

* This run's scratch folder; the per-user catalogue copies go there too, so a
* suite run on its own writes nothing into the operator's ~/.datalib (#229).
include "`repo'/qa/_qa_scratch.do"
adopath ++ "`repo'/stata/src/_"
adopath ++ "`repo'/stata/src/d"
adopath ++ "`repo'/stata/src/g"
adopath ++ "`repo'/stata/src/y"
* n/ holds nada.ado. This line was missing from the move that took the command
* out of d/, and the suite went on reporting 27 green -- against a copy in the
* operator's PLUS tree left behind by the -which nada- collision check. Stata
* resolves a command from wherever it first appears on the ado-path, so an
* installed artefact silently stood in for the working tree, and this suite
* could not have failed on a change to the file it exists to guard.
adopath ++ "`repo'/stata/src/n"

*===============================================================================
* the check helper -- RECORDS AND CONTINUES
*
* It must not abort on the first failure. Six suites were converted away from
* abort-on-first this week and a new one must not reintroduce it: a suite that
* stops at the first red hides every failure behind it, and the runner cannot
* tell "one broken thing" from "everything broken".
*
* Bare -exit- inside a program RETURNS FROM THE PROGRAM; only -exit <nonzero>-
* stops the do-file. So the tally lives in a global (locals do not survive the
* program boundary) and the single -exit 9- is at the very bottom of the file.
*===============================================================================
capture program drop nchk
program define nchk
    syntax , cond(string asis) msg(string)
    if !(`cond') {
        display as error `"FAIL: `msg'"'
        display as error `"      condition: `cond'"'
        global dtlb_n_fail = ${dtlb_n_fail} + 1
    }
    else display as result `"PASS: `msg'"'
end
global dtlb_n_fail = 0

*===============================================================================
* the write-detector
*
* nada_snap builds a deterministic string describing a whole tree. Comparing
* two of them is the assertion. See the header for exactly what it covers.
*===============================================================================
capture program drop nada_txtdigest
program define nada_txtdigest, rclass
    syntax , file(string)
    tempname fh
    local nl = 0
    local nc = 0
    capture file open `fh' using `"`file'"', read text
    if _rc {
        return local digest "unreadable"
        exit
    }
    file read `fh' line
    while r(eof)==0 {
        local nl = `nl' + 1
        local nc = `nc' + length(`"`macval(line)'"')
        file read `fh' line
    }
    capture file close `fh'
    return local digest "`nl'l`nc'c"
end

capture program drop nada_snap_walk
program define nada_snap_walk
    * rel() is OPTIONAL, not required, and that is not a style choice: Stata
    * cannot tell an option given an empty argument from an option omitted, so
    * the top-level call -nada_snap_walk, root(X) rel("")- fails a required
    * rel() with "option rel() required". Found by running it.
    syntax , root(string) [rel(string)]
    local here `"`root'`rel'"'

    local fs : dir `"`here'"' files "*"
    local fs : list sort fs
    foreach f of local fs {
        local ext = lower(substr(`"`f'"', strrpos(`"`f'"', ".")+1, .))
        * .dta is binary: -file read ... text- on it is not meaningfully
        * comparable, so it is carried on presence alone. Stated in the header.
        if ("`ext'"=="dta") local dig "binary"
        else {
            nada_txtdigest, file(`"`here'/`f'"')
            local dig "`r(digest)'"
        }
        global NADA_SNAP `"${NADA_SNAP}F `rel'/`f' `dig'|"'
    }

    local ds : dir `"`here'"' dirs "*"
    local ds : list sort ds
    foreach d of local ds {
        global NADA_SNAP `"${NADA_SNAP}D `rel'/`d'|"'
        nada_snap_walk, root(`"`root'"') rel(`"`rel'/`d'"')
    }
end

capture program drop nada_snap
program define nada_snap, rclass
    syntax , root(string)
    global NADA_SNAP ""
    nada_snap_walk, root(`"`root'"')
    return local snap `"${NADA_SNAP}"'
    return local n = length(`"${NADA_SNAP}"')
end

*-- the inventory probe: named files, not pattern-matched ----------------------
* -: dir- is not guaranteed to return dotted names on every platform, and the
* library registry marker is precisely the file that must not be allowed to
* change unobserved. So it is read by name.
capture program drop nada_inventory
program define nada_inventory, rclass
    syntax , root(string)
    local acc ""
    foreach p in ".datalib" ".datalib/surveys.yaml" "MANIFEST.txt" {
        local d "absent"
        capture confirm file `"`root'/`p'"'
        if _rc==0 {
            nada_txtdigest, file(`"`root'/`p'"')
            local d "`r(digest)'"
        }
        local acc `"`acc'`p'=`d';"'
    }
    return local inv `"`acc'"'
end

*===============================================================================
* fixture homes and the fixture catalogue registry
*===============================================================================
local home  "`repo'/qa/fixtures/_tmp_nada_home"
local chome "`repo'/qa/fixtures/_tmp_nada_consol"

capture mkdir "`home'"
* A stale registry or consent marker makes a check pass for the wrong reason,
* so the home is rebuilt rather than reused.
foreach f in catalogs.yaml audit.log cache/catalogs.yaml cache/catalogs.stamp {
    capture erase "`home'/`f'"
}

tempname fh
file open `fh' using "`home'/catalogs.yaml", write text replace
file write `fh' "# nada-suite override registry (generated by qa/test_nada.do)" _n
file write `fh' "fx:" _n
file write `fh' "  name: Fixture Catalog" _n
file write `fh' `"  base_url: file://`repo'/qa/fixtures/api"' _n
file write `fh' "  api_version: v2" _n
file write `fh' "  auth_type: none" _n
file close `fh'

*-- configuration 3's consolidated tree ----------------------------------------
* Two team roots side by side under one parent, which is the shape the design
* note's WHY describes: several teams' microdata in one tree on a shared drive.
* Built here rather than committed because it must be provably pristine at the
* start of each run, and a committed tree accumulates whatever a previous red
* run left behind.
capture mkdir "`chome'"
foreach t in teamA teamB {
    capture mkdir "`chome'/`t'"
    capture mkdir "`chome'/`t'/XAA"
    capture mkdir "`chome'/`t'/XAA/XAA_2015_XHS"
    capture mkdir "`chome'/`t'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
    tempname ch
    file open `ch' using "`chome'/`t'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M/datalib.yaml", write text replace
    file write `ch' "# synthetic vintage manifest -- fictional, generated by qa/test_nada.do" _n
    file write `ch' "producer: Fictional Statistics Office" _n
    file write `ch' "license: CC-BY-4.0" _n
    file close `ch'
    * the library-root registry PR-6 will write into, and PR-5 must not
    tempname rh
    file open `rh' using "`chome'/`t'/.datalib", write text replace
    file write `rh' "# library root marker -- generated by qa/test_nada.do" _n
    file close `rh'
}

*===============================================================================
display _newline as text _dup(80) "="
display as text "NADA-0..7 -- the shape of the command"
display as text _dup(80) "="
*===============================================================================
* WHICH nada IS UNDER TEST. Everything below asserts what the command does, and
* none of it says anything at all unless the command being run is the one in
* this working tree. That is not hypothetical: after nada moved from d/ to n/
* this suite lost its ado-path entry and spent a day reporting 27 green against
* a copy in the operator's PLUS tree. Stata takes the first match on the path
* and says nothing about the ones it passed over, so the substitution is
* invisible in the log -- the checks pass, and they pass about the wrong file.
qui findfile nada.ado
local nada_src = subinstr(`"`r(fn)'"', "\", "/", .)
nchk, cond(strpos(`"`nada_src'"', `"`repo'/stata/src/n"')==1) ///
    msg("NADA-0 the nada under test is this tree's (`nada_src')")

* IS THIS SUITE ACTUALLY OFFLINE? The header promises it runs on a plane, and
* that promise rests on a premise nothing has been checking: that every
* catalogue named below resolves to a file:// base out of the fixture registry
* written above.
*
* -nofetch- does NOT enforce it. nofetch stops the REGISTRY reaching for its
* canonical URL; it says nothing about the API call that follows. And the
* registry resolver FALLS THROUGH -- a name absent from the fixture file is
* looked for next in the cache, then the canonical URL, then the bundled
* fallback, which on an installed machine is a stale
* <PLUS>/c/catalogs.yaml carrying REAL https:// bases. Measured: adding
* -catalog(ihsn)- to a call in this suite returns rc 0, status 200 and 12,881
* live records from catalog.ihsn.org, with nofetch set and registryhome()
* pointed here. Nothing would have failed; the suite would simply have been
* quietly online, and slower.
*
* So the premise is asserted rather than assumed. It costs one check and it
* fires the moment someone adds a real catalogue name, or the fixture registry
* fails to load and resolution slips to the machine's own.
qui _dtlb_catalogregistry, get(fx) registryhome("`home'") nofetch
local fx_base   `"`r(base_url)'"'
local fx_source `"`r(source)'"'
nchk, cond(strpos(`"`fx_base'"', "file://")==1) ///
    msg("NADA-0b the fixture catalogue is file://, so this suite is offline (`fx_base')")
nchk, cond(`"`fx_source'"'!="bundled_fallback") ///
    msg("NADA-0c fx resolved from the fixture registry, not the machine's (`fx_source')")

* NEGATIVE CONTROL for the two checks above. They assert a base_url STARTS WITH
* file://, and a check of that shape passes just as happily against a resolver
* that is broken, a registry that failed to load, or an r(base_url) that came
* back empty -- strpos("", "file://") is 0, but so is strpos of anything else,
* and a test that can only fail one way has not been shown to work at all.
*
* So a second registry is written carrying a deliberately LIVE https base, and
* NADA-0b's own condition is required to come back FALSE for it. This uses only
* files the suite creates, so it proves the discrimination without depending on
* what is installed on the machine and without touching the network: the base
* is never fetched, only resolved.
local nhome "`repo'/qa/fixtures/_tmp_nada_neg"
capture mkdir "`nhome'"
capture erase "`nhome'/catalogs.yaml"
tempname nfh
file open `nfh' using "`nhome'/catalogs.yaml", write text replace
file write `nfh' "# negative control -- resolved, never fetched" _n
file write `nfh' "notafixture:" _n
file write `nfh' "  name: Deliberately live base" _n
file write `nfh' "  base_url: https://catalog.ihsn.org/index.php/api" _n
file write `nfh' "  api_version: v2" _n
file write `nfh' "  auth_type: none" _n
file close `nfh'
qui _dtlb_catalogregistry, get(notafixture) registryhome("`nhome'") nofetch
local neg_base `"`r(base_url)'"'
nchk, cond(strpos(`"`neg_base'"', "file://")!=1 & `"`neg_base'"'!="") ///
    msg("NADA-0d NEGATIVE CONTROL: an https base FAILS the offline test (`neg_base')")

* The empty-token guard. `:list "" in verbs' is TRUE, so a dispatcher without
* the explicit non-empty test would let a bare call through.
capture nada
nchk, cond(_rc==198) msg("NADA-1 bare nada asks for a verb (rc `=_rc')")

* A leading comma means the user omitted the verb, not that they mistyped one.
capture nada, catalog(fx)
nchk, cond(_rc==198) msg("NADA-2 nada with options but no verb is refused (rc `=_rc')")

* scan is the LOCAL half of _dtlb_catalog. Exposing it here would contradict
* the command's definition, so it is refused by name with a pointer.
capture nada scan
nchk, cond(_rc==198) msg("NADA-3 nada scan is refused -- scan walks a local library (rc `=_rc')")

capture nada nosuchverb
nchk, cond(_rc==199) msg("NADA-4 an unknown verb is rc 199, not a syntax complaint (rc `=_rc')")

* THE CLOUD-ONLY GUARD. -_dtlb_catalog, list- without catalog() reads the LOCAL
* frame. Reaching that branch through nada would make the catalogue client
* answer from local state, which is the exact conflation D2 exists to prevent.
capture nada list, ctry(XAA)
nchk, cond(_rc==198) msg("NADA-5 nada list without catalog() is refused (rc `=_rc')")

capture nada files, ctry(XAA) year(2015) survey(XHS)
nchk, cond(_rc==198) msg("NADA-5b nada files without catalog() is refused (rc `=_rc')")

* The shared grammar: ctry() is the design note's spelling, country() is
* datalib's. Both are accepted; disagreeing values are an error rather than a
* silent precedence rule.
capture nada list, catalog(fx) ctry(XAA) country(QMA) registryhome("`home'") nofetch
nchk, cond(_rc==198) msg("NADA-6 ctry() and country() in conflict is an error (rc `=_rc')")

capture nada list, catalog(fx) ctry(XAA) registryhome("`home'") nofetch
local rc_ctry = _rc
local n_ctry  = r(rows_returned)
capture nada list, catalog(fx) country(XAA) registryhome("`home'") nofetch
local rc_ctto = _rc
local n_ctto  = r(rows_returned)
nchk, cond(`rc_ctry'==0 & `rc_ctto'==0 & `n_ctry'==`n_ctto') ///
    msg("NADA-7 ctry() and country() are the same grammar (`n_ctry' vs `n_ctto' rows)")

* THE CONSUMED-OPTIONS TABLE, from the other side. One -syntax- block serves
* every verb, so an option a verb does not consume parses cleanly and vanishes.
* The table refuses that, and the refusal was half-written: the record verbs'
* options were checked in their own branch and NOT in list's, so all five below
* returned rc 0 -- saving() saved nothing, fid() filtered nothing, and replace
* authorised an overwrite that was never on offer.
*
* Each is asserted separately rather than in one loop: a single tally would go
* green again the moment four of the five were fixed.
foreach o in "saving(sink)" "metaformat(json)" "fid(F1)" "vid(V1)" {
    capture nada list, catalog(fx) `o' registryhome("`home'") nofetch
    nchk, cond(_rc==198) msg("NADA-7b nada list refuses `o' (rc `=_rc')")
}
capture nada list, catalog(fx) replace registryhome("`home'") nofetch
nchk, cond(_rc==198) msg("NADA-7c nada list refuses a bare replace (rc `=_rc')")

* replace belongs to no verb without saving(), so the record family refuses it
* too -- and study, which DOES consume saving(), still refuses it alone.
capture nada study, catalog(fx) idno(XAA_2015_XHS_v01_M) replace registryhome("`home'") nofetch
nchk, cond(_rc==198) msg("NADA-7d nada study refuses replace without saving() (rc `=_rc')")

* CONTROL. The table must not have become a blanket refusal: the options each
* verb DOES consume have to keep working, or the four checks above would pass
* for the wrong reason.
capture nada list, catalog(fx) limit(3) registryhome("`home'") nofetch
nchk, cond(_rc==0) msg("NADA-7e CONTROL: list still consumes limit() (rc `=_rc')")

*===============================================================================
display _newline as text _dup(80) "="
display as text "NADA-8..10 -- THE NEGATIVE CONTROL: does the detector detect?"
display as text _dup(80) "="
*===============================================================================
* A write-detector nobody has watched fire is not a detector. Everything below
* NADA-11 is worthless if these three do not hold, which is why they are here
* and not at the end.
nada_snap, root("`chome'/teamA")
local snap_a `"`r(snap)'"'
nchk, cond(length(`"`snap_a'"') > 0) ///
    msg("NADA-8 the snapshot of a populated tree is non-empty (`=length(`"`snap_a'"')' chars)")

* Plant a file the way a careless command would, and require RED.
tempname pf
file open `pf' using "`chome'/teamA/PLANTED.txt", write text replace
file write `pf' "a command wrote here" _n
file close `pf'
nada_snap, root("`chome'/teamA")
local snap_planted `"`r(snap)'"'
nchk, cond(`"`snap_planted'"' != `"`snap_a'"') ///
    msg("NADA-9 NEGATIVE CONTROL: a planted file CHANGES the snapshot")

* And require the detector to come back green once the plant is removed, so
* NADA-9 cannot be passing because the snapshot is simply unstable.
erase "`chome'/teamA/PLANTED.txt"
nada_snap, root("`chome'/teamA")
local snap_restored `"`r(snap)'"'
nchk, cond(`"`snap_restored'"' == `"`snap_a'"') ///
    msg("NADA-10 the snapshot is stable: removing the plant restores it exactly")

* Does the WALKER see dotted names? -: dir- pattern matching is not documented
* to, and if it does not then NADA-17..19 silently stop covering the library
* registry marker -- which is the one file that most needs covering. Asserted
* rather than assumed, because the alternative is a check that looks like it
* guards the inventory and does not.
nchk, cond(strpos(`"`snap_a'"', ".datalib") > 0) ///
    msg("NADA-10b the tree walker reaches dotted names, so .datalib is in the snapshot")

* NEGATIVE CONTROL FOR THE INVENTORY PROBE. NADA-9 proved the tree snapshot
* fires on a CREATED file; it proved nothing about the by-name probe, and an
* in-place edit of the registry is the exact damage a mis-scoped deposit would
* do. So edit it and require RED.
nada_inventory, root("`chome'/teamA")
local inv_clean `"`r(inv)'"'
tempname mf
file open `mf' using "`chome'/teamA/.datalib", write text append
file write `mf' "surveys: someone else's entry" _n
file close `mf'
nada_inventory, root("`chome'/teamA")
local inv_dirty `"`r(inv)'"'
nchk, cond(`"`inv_dirty'"' != `"`inv_clean'"') ///
    msg("NADA-10c NEGATIVE CONTROL: an APPEND to .datalib changes the inventory probe")

* Restore it byte for byte, or every later inventory check compares against a
* tampered baseline and passes for the wrong reason.
file open `mf' using "`chome'/teamA/.datalib", write text replace
file write `mf' "# library root marker -- generated by qa/test_nada.do" _n
file close `mf'
nada_inventory, root("`chome'/teamA")
local inv_restored `"`r(inv)'"'
nchk, cond(`"`inv_restored'"' == `"`inv_clean'"') ///
    msg("NADA-10d the inventory probe is stable: the restore is exact")

*===============================================================================
display _newline as text _dup(80) "="
display as text "NADA-11..16 -- THE INVARIANCE across three configurations"
display as text _dup(80) "="
*===============================================================================
* One call, three configurations, and the results must be indistinguishable.

*-- snapshots BEFORE -----------------------------------------------------------
nada_snap, root("`repo'/qa/fixtures/library")
local lib_before `"`r(snap)'"'
nada_inventory, root("`repo'/qa/fixtures/library")
local lib_inv_before `"`r(inv)'"'

nada_snap, root("`chome'/teamA")
local ta_before `"`r(snap)'"'
nada_snap, root("`chome'/teamB")
local tb_before `"`r(snap)'"'
nada_inventory, root("`chome'/teamA")
local ta_inv_before `"`r(inv)'"'

*-- CONFIGURATION 1: nothing configured ----------------------------------------
global datalib ""
global datalib_checked ""
capture nada list, catalog(fx) ctry(XAA) registryhome("`home'") nofetch
local rc1   = _rc
local rows1 = r(rows_returned)
local fnd1  = r(rows_found)
local st1   = r(status_code)
local url1  `"`r(api_url)'"'

capture nada files, catalog(fx) idno(XAA_2015_XHS_v01_M) registryhome("`home'") nofetch
local frc1  = _rc
local fn1   = r(n_files)
local fid1  `"`r(idno)'"'
local fst1  = r(has_stata)

nchk, cond(`rc1'==0 & `rows1'>0) ///
    msg("NADA-11 CONFIG 1 (no library at all): list works (rc `rc1', `rows1' rows)")
nchk, cond(`frc1'==0 & `fn1'>0) ///
    msg("NADA-11b CONFIG 1: files works (rc `frc1', `fn1' files)")

*-- CONFIGURATION 2: one ordinary library --------------------------------------
global datalib "`repo'/qa/fixtures/library"
global datalib_checked "${datalib}"
capture nada list, catalog(fx) ctry(XAA) registryhome("`home'") nofetch
local rc2   = _rc
local rows2 = r(rows_returned)
local fnd2  = r(rows_found)
local st2   = r(status_code)
local url2  `"`r(api_url)'"'

capture nada files, catalog(fx) idno(XAA_2015_XHS_v01_M) registryhome("`home'") nofetch
local frc2  = _rc
local fn2   = r(n_files)
local fid2  `"`r(idno)'"'
local fst2  = r(has_stata)

*-- CONFIGURATION 3: a consolidated multi-root tree -----------------------------
global datalib "`chome'/teamA"
global datalib_checked "${datalib}"
capture nada list, catalog(fx) ctry(XAA) registryhome("`home'") nofetch
local rc3   = _rc
local rows3 = r(rows_returned)
local fnd3  = r(rows_found)
local st3   = r(status_code)
local url3  `"`r(api_url)'"'

capture nada files, catalog(fx) idno(XAA_2015_XHS_v01_M) registryhome("`home'") nofetch
local frc3  = _rc
local fn3   = r(n_files)
local fid3  `"`r(idno)'"'
local fst3  = r(has_stata)

*-- and they must all agree ----------------------------------------------------
nchk, cond(`rc1'==`rc2' & `rc2'==`rc3') ///
    msg("NADA-12 list rc is invariant (`rc1' / `rc2' / `rc3')")
nchk, cond(`rows1'==`rows2' & `rows2'==`rows3' & `fnd1'==`fnd2' & `fnd2'==`fnd3') ///
    msg("NADA-13 list r() row counts are invariant (`rows1' / `rows2' / `rows3')")
nchk, cond(`st1'==`st2' & `st2'==`st3' & `"`url1'"'==`"`url2'"' & `"`url2'"'==`"`url3'"') ///
    msg("NADA-14 list reached the SAME url with the same status (`st1' / `st2' / `st3')")
nchk, cond(`frc1'==`frc2' & `frc2'==`frc3' & `fn1'==`fn2' & `fn2'==`fn3') ///
    msg("NADA-15 files rc and file count are invariant (`fn1' / `fn2' / `fn3')")
nchk, cond(`"`fid1'"'==`"`fid2'"' & `"`fid2'"'==`"`fid3'"' & `fst1'==`fst2' & `fst2'==`fst3') ///
    msg("NADA-16 files resolved the same idno in all three (`fid1')")

*===============================================================================
display _newline as text _dup(80) "="
display as text "NADA-17..22 -- THE ABSENCE OF WRITES"
display as text _dup(80) "="
*===============================================================================
* rc 0 is not evidence. A command that writes and succeeds looks exactly like a
* command that does not write, so the trees are compared, not the return codes.
nada_snap, root("`repo'/qa/fixtures/library")
local lib_after `"`r(snap)'"'
nchk, cond(`"`lib_after'"' == `"`lib_before'"') ///
    msg("NADA-17 CONFIG 2's library is byte-identical after nada ran against it")

nada_snap, root("`chome'/teamA")
local ta_after `"`r(snap)'"'
nchk, cond(`"`ta_after'"' == `"`ta_before'"') ///
    msg("NADA-18 CONFIG 3's named root is unchanged")

* The root nobody named. This is the case the design note's WHY is about: a
* consolidated archive is shared, and a sibling team's data must not move
* because someone else ran a search.
nada_snap, root("`chome'/teamB")
local tb_after `"`r(snap)'"'
nchk, cond(`"`tb_after'"' == `"`tb_before'"') ///
    msg("NADA-19 CONFIG 3's SIBLING root -- another team's data -- is unchanged")

* Nothing was created at the consolidated parent either: a deposit that
* mis-resolved its root would land here.
local stray : dir "`chome'" files "*"
nchk, cond(`:list sizeof stray'==0) ///
    msg("NADA-20 no stray file at the consolidated tree's root (`:list sizeof stray' found)")

*-- the inventory, probed by name ----------------------------------------------
* The specific thing to guard: the library registry, and the per-vintage
* manifest. Writing these is `datalib put''s job, reached only through
* `datalib nada' (PR-6). If a nada verb ever wants to record what it fetched,
* that is the signal it belongs on the through-form instead.
nada_inventory, root("`repo'/qa/fixtures/library")
local lib_inv_after `"`r(inv)'"'
nchk, cond(`"`lib_inv_after'"' == `"`lib_inv_before'"') ///
    msg("NADA-21 CONFIG 2's inventory is untouched (`lib_inv_after')")

nada_inventory, root("`chome'/teamA")
local ta_inv_after `"`r(inv)'"'
nchk, cond(`"`ta_inv_after'"' == `"`ta_inv_before'"') ///
    msg("NADA-22 CONFIG 3's inventory is untouched (`ta_inv_after')")

*-- restore --------------------------------------------------------------------
global datalib ""
global datalib_checked ""

*===============================================================================
* DONE
*===============================================================================
local nfail = ${dtlb_n_fail}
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
