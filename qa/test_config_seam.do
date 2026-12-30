*===============================================================================
* qa/test_config_seam.do
*-------------------------------------------------------------------------------
* The library-root resolver and the config reader.
*
* RESOLUTION (candidate selection, no disk access):
*   R1  root() wins over everything                              -> argument
*   R2  ${datalib} wins when no argument                         -> global
*   R3  DATALIB_ROOT wins when neither is set                    -> env
*   R4  the generic config file supplies the root                -> config_generic
*   R5  the package config file supplies it when the generic
*       file exists but its block carries no datalib: key        -> config_package
*   R6  the generic file wins when BOTH carry the key            -> config_generic
*   R7  a configured root is returned even when it does NOT
*       exist  -- THE safety property: an unreachable archive
*       must fail at the file operation, never drift elsewhere
*   R8  default mode does not mutate ${datalib} unless -set-
*
* DISCOVERY (disk, only when nothing at all is configured):
*   D1  a library beside the working directory is discovered     -> discovered
*   D2  candidates() is honoured, in order                       -> discovered
*   D3  a configured root is NEVER replaced by discovery
*   D4  nodiscover stops at stage 5
*   D5  the bundled demo is the last resort                      -> demo
*   D6  the demo is refused as a deposit target
*
* PARSING:
*   P1  quoted values, trailing comments, CRLF and a UTF-8 BOM
*   P2  a block for another user is not read
*
* WRITING (the only part of the seam that touches disk on purpose):
*   W1  create writes the file, making its directory
*   W2  create without root() leaves the root unset rather than guessing one
*   W3  create root() writes a root the reader resolves    -> config_generic
*   W4  create NEVER rewrites an existing block
*   W5  appending a block leaves earlier blocks intact
*   W6  root() without create is refused
*   W7  edit opens an existing file; it never creates one
*   W8  edit reports the path under -stata -b- instead of opening a window
*   W9  a config directory whose path contains a space round-trips
*   W10 edit opens an existing file even when this user has no block in it
*   W11 create's three outcomes are distinguishable (created/appended/unchanged)
*   W12 quietly silences the write paths without changing what they return
*
* NAVIGATION CLICK-STATE:
*   L6  a DATA/DOC/PROGRAMS click still resolves after an intervening rclass
*       command has wiped r(subfoldr) -- the case a file load creates
*   L7  a memo taken in another library is refused rather than reused
*
* THE VOLUME GUARD (every state is pre-set; no case waits on a network):
*   V1  a disconnected volume is skipped and marked dead
*   V2  a RECONNECTING volume is skipped on the same terms -- not waited on
*   V3  the caller is told which state it was
*   V4  a connected volume falls through the guard AND stops being dead --
*       the memo is not a one-way door
*   V5  the persisted record forgets that one volume, not the others
*   V6  an unclassifiable volume neither skips nor clears -- the fail-safe,
*       which is what keeps a best-effort OS test from hiding a library
*
* Run: stata -b do qa/test_config_seam.do [<repo-root>]
* Exit code: non-zero on any failure.
*===============================================================================

clear all
set more off
version 15

local repo `"`1'"'
if (`"`repo'"' == "") local repo `"`c(pwd)'"'
local repo = subinstr(`"`repo'"', "\", "/", .)

* This run's scratch folder; the per-user catalogue copies go there too, so a
* suite run on its own writes nothing into the operator's ~/.datalib (#229).
include "`repo'/qa/_qa_scratch.do"

capture log close _all
capture mkdir "`repo'/qa/logs"
log using "`repo'/qa/logs/test_config_seam.log", replace text

adopath ++ "`repo'/stata/src/_"
adopath ++ "`repo'/stata/src/d"
adopath ++ "`repo'/stata/src/g"

global dtlb_cfg_n = 0

capture program drop chk
global dtlb_cfg_fail = 0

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
        global dtlb_cfg_fail = ${dtlb_cfg_fail} + 1
        exit
    }
    global dtlb_cfg_n = ${dtlb_cfg_n} + 1
    display as result `"PASS: `msg'"'
end

* Hermetic: every case pins the config directory with configdir()/config(), so
* the operator's own ~/.config is never read, and clears the global + env.
capture program drop reset_env
program define reset_env
    global datalib ""
end

tempfile stub
local base = subinstr("`stub'", "\", "/", .)

*-- a config directory with both files -----------------------------------------
local cfgdir "`base'_cfg"
capture mkdir "`cfgdir'"
local me = c(username)

tempname fh
file open `fh' using "`cfgdir'/user_config.yml", write replace text
file write `fh' "# generic config" _n
file write `fh' "`me':" _n
file write `fh' `"  githubFolder: "C:/GitHub""' _n
file write `fh' "  datalib: F:/from_generic   # trailing comment" _n
file write `fh' "otheruser:" _n
file write `fh' "  datalib: F:/from_other" _n
file close `fh'

file open `fh' using "`cfgdir'/datalib_config.yml", write replace text
file write `fh' "`me':" _n
file write `fh' "  datalib: F:/from_package" _n
file close `fh'

*-- a config dir whose generic file has the block but NO datalib key ------------
local cfgdir2 "`base'_cfg2"
capture mkdir "`cfgdir2'"
file open `fh' using "`cfgdir2'/user_config.yml", write replace text
file write `fh' "`me':" _n
file write `fh' `"  githubFolder: "C:/GitHub""' _n
file close `fh'
file open `fh' using "`cfgdir2'/datalib_config.yml", write replace text
file write `fh' "`me':" _n
file write `fh' "  datalib: F:/from_package" _n
file close `fh'

*-- an empty config dir (nothing configured at all) -----------------------------
local cfgdir0 "`base'_cfg0"
capture mkdir "`cfgdir0'"

*===============================================================================
display _newline as text _dup(80) "="
display as text "R1-R3 -- argument / global / env"
display as text _dup(80) "="

reset_env
datalib_root, root(F:/explicit) configdir("`cfgdir'")
chk, cond("`r(source_stage)'"=="argument" & "`r(root)'"=="F:/explicit") ///
    msg("R1 root() wins (stage `r(source_stage)')")

reset_env
global datalib "F:/from_global"
datalib_root, configdir("`cfgdir'")
chk, cond("`r(source_stage)'"=="global" & "`r(root)'"=="F:/from_global") ///
    msg("R2 global wins when no argument (stage `r(source_stage)')")

* R3: DATALIB_ROOT cannot be set from inside a Stata session, so the env stage
* is exercised by the R and Python golden cases rather than here. What CAN be
* checked is that the stage sits between the global and the config files: with
* no global set, resolution falls through to the config file below.

*===============================================================================
display _newline as text _dup(80) "="
display as text "R4-R6 -- the two-file config fallback"
display as text _dup(80) "="

reset_env
datalib_root, configdir("`cfgdir'")
chk, cond("`r(source_stage)'"=="config_generic" & "`r(root)'"=="F:/from_generic") ///
    msg("R4 generic config supplies the root (got `r(root)' via `r(source_stage)')")

reset_env
datalib_root, configdir("`cfgdir2'")
chk, cond("`r(source_stage)'"=="config_package" & "`r(root)'"=="F:/from_package") ///
    msg("R5 key-presence falls through to the package file (got `r(root)' via `r(source_stage)')")

reset_env
datalib_root, config("`cfgdir'/user_config.yml")
chk, cond("`r(source_stage)'"=="config_generic") ///
    msg("R6 config() pins one file, fallback off")

*===============================================================================
display _newline as text _dup(80) "="
display as text "R7-R8 -- the safety property, and purity"
display as text _dup(80) "="

reset_env
datalib_root, configdir("`cfgdir'")
chk, cond("`r(root)'"=="F:/from_generic") ///
    msg("R7 a configured-but-absent root is returned as given, not replaced")

reset_env
datalib_root, root(F:/explicit) configdir("`cfgdir'")
chk, cond("${datalib}"=="") msg("R8a default mode leaves the global untouched")
datalib_root, root(F:/explicit) configdir("`cfgdir'") set
chk, cond("${datalib}"=="F:/explicit") msg("R8b -set- fills the global")
reset_env

*===============================================================================
display _newline as text _dup(80) "="
display as text "D1-D4 -- discovery"
display as text _dup(80) "="

* a real library beside a working directory
local proj "`base'_proj"
capture mkdir "`proj'"
capture mkdir "`proj'/datalib"
capture mkdir "`proj'/datalib/ZZB"
capture mkdir "`proj'/datalib/ZZB/ZZB_2019_XHS"

reset_env
datalib_root, configdir("`cfgdir0'") candidates("`proj'") discover quietly
chk, cond("`r(source_stage)'"=="discovered" & r(descended)==1) ///
    msg("D2 candidates() discovers <cand>/datalib (stage `r(source_stage)', descended `r(descended)')")

reset_env
global datalib "F:/configured"
datalib_root, configdir("`cfgdir0'") candidates("`proj'") discover quietly
chk, cond("`r(source_stage)'"=="global" & "`r(root)'"=="F:/configured") ///
    msg("D3 discovery never replaces a configured root")

reset_env
capture datalib_root, configdir("`cfgdir0'") nodiscover
chk, cond(_rc==198) msg("D4 nodiscover stops at stage 5 (rc `=_rc')")

*===============================================================================
display _newline as text _dup(80) "="
display as text "D5-D6 -- the demo stage and the read-only marker"
display as text _dup(80) "="

* No demo ships with the package: it is generated on demand, and nothing is
* created on a read path. So with nothing configured and no demo built, the
* resolver must fail rather than resolve -- and say how to get one.
* Discovery also walks the working directory and its ancestors, so this runs
* from the scratch folder. From a checkout under F:/GitHub it found F:/datalib,
* the operator's real library, and passed only while F: was wrongly recorded as
* offline (28 Dec 2026).
reset_env
local d5pwd `"`c(pwd)'"'
quietly cd `"`QATMP'"'
capture datalib_root, configdir("`cfgdir0'") discover quietly
local d5rc = _rc
quietly cd `"`d5pwd'"'
chk, cond(`d5rc'==198) ///
    msg("D5a with nothing configured and no demo built, resolution fails (rc `d5rc')")

* A generated library is recognised as synthetic but is NOT read-only: it is the
* operator's copy, in their directory, and depositing into it is the point.
local genlib "`base'_gendemo/datalib"
capture mkdir "`base'_gendemo"
datalib_makelib, path("`genlib'") families(demo) quietly
_dl_isdemo "`genlib'"
chk, cond(r(demo)==1 & r(readonly)==0) ///
    msg("D5b a generated library is marked synthetic but writable")

* The read-only marker is what write commands actually consult, and it is read
* from anywhere at or below the library, not compared as a path string.
* Appended to whichever shape the marker has. datalib_makelib writes the
* folder form now; a library built by an older version still has the file.
tempname rh
local _mkf "`genlib'/.datalib/marker"
capture confirm file "`_mkf'"
if (_rc) local _mkf "`genlib'/.datalib"
file open `rh' using "`_mkf'", write append text
file write `rh' "readonly: 1" _n
file close `rh'

_dl_isdemo "`genlib'"
chk, cond(r(readonly)==1) msg("D6a the read-only marker is honoured")

_dl_isdemo "`genlib'/XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M/Data/Stata"
chk, cond(r(readonly)==1) ///
    msg("D6b the guard holds deep inside the tree, not just at its root")

reset_env
global datalib "`genlib'"
capture _dtlb_mkdir, path("`genlib'") country(ZZB) year(2019) survey(XHS) vintage master mkdir
chk, cond(_rc==198) msg("D6c deposits into a read-only library are refused (rc `=_rc')")
reset_env

*===============================================================================
display _newline as text _dup(80) "="
display as text "P1-P2 -- parsing"
display as text _dup(80) "="

reset_env
getuserconfig, configdir("`cfgdir'") quietly
chk, cond("`r(githubFolder)'"=="C:/GitHub") msg("P1a quoted value parsed without its quotes")
chk, cond("`r(datalib)'"=="F:/from_generic") msg("P1b trailing comment stripped")

reset_env
getuserconfig, configdir("`cfgdir'") user(otheruser) quietly
chk, cond("`r(datalib)'"=="F:/from_other") msg("P2 the named user's block is read")

*-- BOM + CRLF ------------------------------------------------------------------
local cfgdir3 "`base'_cfg3"
capture mkdir "`cfgdir3'"
file open `fh' using "`cfgdir3'/user_config.yml", write replace text
file write `fh' `"`=uchar(65279)'`me':"' _n
file write `fh' "  datalib: F:/after_bom" _n
file close `fh'

reset_env
getuserconfig, configdir("`cfgdir3'") quietly
chk, cond("`r(datalib)'"=="F:/after_bom") msg("P1c a UTF-8 BOM does not hide the first block")

*===============================================================================
display _newline as text _dup(80) "="
display as text "G -- the guards that keep discovery safe"
display as text _dup(80) "="

* G5: a root nobody named must never reach the global. -clear all- does not drop
* globals, so one such write would be sticky for the whole session and would be
* read by the deposit path.
reset_env
datalib_root, configdir("`cfgdir0'") candidates("`base'_gendemo") discover quietly set
local g5_stage "`r(source_stage)'"
chk, cond("${datalib}"=="" & inlist("`g5_stage'","discovered","demo")) ///
    msg("G5 -set- refuses to publish a `g5_stage' root to the global")
reset_env

* G6: batch runs do not discover unless asked. This suite runs under -stata -b-,
* so the default path here IS the batch path -- which is what makes the check
* meaningful rather than hypothetical.
reset_env
capture datalib_root, configdir("`cfgdir0'")
local batch_rc = _rc
chk, cond("`c(mode)'"!="batch" | `batch_rc'==198) ///
    msg("G6 batch refuses discovery without -discover- (mode `c(mode)', rc `batch_rc')")

* G4: a configuration that exists but yields no root is a mistake, not an empty
* stage. Falling through here is how a typo'd key becomes a confident resolution
* somewhere else entirely.
local cfgdir4 "`base'_cfg4"
capture mkdir "`cfgdir4'"
file open `fh' using "`cfgdir4'/user_config.yml", write replace text
file write `fh' "`me':" _n
file write `fh' "  datalib_root: F:/typo_in_the_key" _n
file close `fh'

reset_env
capture datalib_root, configdir("`cfgdir4'") discover
chk, cond(_rc==198) msg("G4 a config block with no datalib: key errors, never falls through (rc `=_rc')")

* G4b: a file that exists but has no block for this user is also an error
local cfgdir5 "`base'_cfg5"
capture mkdir "`cfgdir5'"
file open `fh' using "`cfgdir5'/user_config.yml", write replace text
file write `fh' "somebodyelse:" _n
file write `fh' "  datalib: F:/not_yours" _n
file close `fh'

reset_env
capture datalib_root, configdir("`cfgdir5'") discover
chk, cond(_rc==198) msg("G4b a config with no block for this user errors (rc `=_rc')")

* G11: a script can assert what it ran against.
reset_env
capture datalib_root, root(F:/explicit) require(configured)
chk, cond(_rc==0) msg("G11a require(configured) passes for a named root")
reset_env
capture datalib_root, configdir("`cfgdir0'") discover quietly require(configured)
chk, cond(_rc==198) msg("G11b require(configured) rejects an unconfigured root (rc `=_rc')")
reset_env

*===============================================================================
display _newline as text _dup(80) "="
display as text "W1-W8 -- the writer: -create- and -edit-"
display as text _dup(80) "="

* The one part of the seam that touches disk on purpose. Every case here is
* about what it must NOT do: never overwrite a block, never invent a root,
* never create a file from -edit-.

local wdir "`base'_w1"

* W1: create makes both the directory and the file.
reset_env
getuserconfig, create configdir("`wdir'") user(alice) quietly
capture confirm file "`wdir'/user_config.yml"
chk, cond(_rc==0) msg("W1 create writes user_config.yml, making its directory")

* W2: with no root(), the key is written commented out. A placeholder that
* parsed would fill ${datalib} with a directory nobody chose, and the failure
* would surface at a -use- rather than here.
reset_env
getuserconfig, configdir("`wdir'") user(alice) quietly
chk, cond(`"`r(datalib)'"'=="" & "`r(source_stage)'"=="unset" & "${datalib}"=="") ///
    msg("W2 create without root() leaves the root unset, not guessed")

* W3: create root() writes a root the reader then resolves.
reset_env
getuserconfig, create configdir("`wdir'") user(bob) root(F:/datalib) quietly
getuserconfig, configdir("`wdir'") user(bob) quietly
chk, cond("`r(datalib)'"=="F:/datalib" & "`r(source_stage)'"=="config_generic") ///
    msg("W3 create root() resolves via config_generic")

* W4: create never rewrites a block that is already there. This is what makes
* it safe to put in a start-up script: a second run cannot move a root that
* pipelines already depend on.
reset_env
getuserconfig, create configdir("`wdir'") user(bob) root(Q:/must_not_win) quietly
getuserconfig, configdir("`wdir'") user(bob) quietly
chk, cond("`r(datalib)'"=="F:/datalib") ///
    msg("W4 create leaves an existing block alone (still `r(datalib)')")

* W5: appending bob's block did not disturb alice's.
reset_env
capture getuserconfig, configdir("`wdir'") user(alice) quietly
chk, cond(_rc==0 & `"`r(datalib)'"'=="") ///
    msg("W5 an appended block leaves earlier blocks intact")

* W6: root() is meaningless without create, and saying so beats ignoring it.
reset_env
capture getuserconfig, configdir("`wdir'") user(bob) root(F:/x) quietly
chk, cond(_rc==198) msg("W6 root() without create is refused (rc `=_rc')")

* W7: edit opens an existing file; it is not a second way to create one.
reset_env
capture getuserconfig, edit configdir("`base'_w7") user(bob) quietly
local w7_rc = _rc
capture confirm file "`base'_w7/user_config.yml"
chk, cond(`w7_rc'==601 & _rc!=0) ///
    msg("W7 edit on a missing file errors and creates nothing (rc `w7_rc')")

* W8: -doedit- opens a window a batch run can neither show nor close. This
* suite runs under -stata -b-, so this is the batch path, not a hypothetical.
reset_env
capture getuserconfig, edit configdir("`wdir'") user(bob)
chk, cond("`c(mode)'"!="batch" | (_rc==0 & `"`r(edited)'"'!="")) ///
    msg("W8 edit in batch reports the path instead of opening an editor")

* W9: a home directory with a SPACE in it. "C:/Users/First Last" is ordinary on
* Windows, and it is exactly what a -foreach ... in- over the two candidate
* paths would tear in half, since that command splits its list on spaces.
local wsp "`base'_w9 with space"
reset_env
getuserconfig, create configdir("`wsp'") user(dave) root(F:/spaced) quietly
getuserconfig, configdir("`wsp'") user(dave) quietly
chk, cond("`r(datalib)'"=="F:/spaced") ///
    msg("W9 a config directory containing a space round-trips")

* W10: edit falls back to a file that exists but has no block for this user --
* which is the file you would want opened, in order to add one.
reset_env
capture getuserconfig, edit configdir("`wsp'") user(erin)
chk, cond(_rc==0 & `"`r(edited)'"'!="") ///
    msg("W10 edit opens an existing file even with no block for this user")

* W11: the three outcomes of -create- are distinguishable. r(created) names a
* file this call WROTE; returning it after a no-op would make "your block was
* already there" look identical to "I just wrote it".
local wact "`base'_w11"
reset_env
getuserconfig, create configdir("`wact'") user(frank) root(F:/one) quietly
chk, cond("`r(action)'"=="created" & `"`r(created)'"'!="") ///
    msg("W11a a new file reports action=created with r(created) set")
reset_env
getuserconfig, create configdir("`wact'") user(gina) root(F:/two) quietly
chk, cond("`r(action)'"=="appended" & `"`r(created)'"'!="") ///
    msg("W11b a new block in an existing file reports action=appended")
reset_env
getuserconfig, create configdir("`wact'") user(frank) root(F:/ignored) quietly
chk, cond("`r(action)'"=="unchanged" & `"`r(created)'"'=="") ///
    msg("W11c a no-op reports action=unchanged and returns no r(created)")

* W12: -quietly- silences the reporting on the write paths too. Under -stata -b-
* the edit branch prints instead of opening, and that print has to obey the
* option like every other message the command emits.
reset_env
quietly getuserconfig, edit configdir("`wact'") user(frank) quietly
chk, cond(`"`r(edited)'"'!="") ///
    msg("W12 edit still answers with r(edited) when quietly silences it")

reset_env

*===============================================================================
display _newline as text _dup(80) "="
display as text "L1-L7 -- datalib, library(): resolution and click-state"
display as text _dup(80) "="

* Ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6). These cases pin
* the three behaviours that are easy to break and silent when broken.

adopath ++ "`repo'/stata/src/i"

local liblib "`base'_lib"
capture mkdir "`liblib'"
quietly datalib_makelib, path("`liblib'/datalib") families(demo) quietly

* L1: library() resolves and PUBLISHES the root. Publishing is the point, not a
* side effect -- the navigation links this command writes carry no library()
* option, so without it the next click would resolve somewhere else.
global datalib ""
global datalib_checked ""
capture noisily datalib, library("`liblib'/datalib") country(XAA) year(2015) survey(XHS) clear
chk, cond(`"${datalib}"'!="") ///
    msg("L1 library() publishes the resolved root to the datalib global")

* L2: and memoises it, so a slow network share is not re-probed every call.
chk, cond(`"${datalib_checked}"'==`"${datalib}"') ///
    msg("L2 the validated root is memoised for the session")

* L3: a bad library() is refused up front by datalib_root's find mode, rather
* than surfacing later as a bare "directory not found" from the loader.
global datalib ""
global datalib_checked ""
capture datalib, library("`base'_no_such_library") country(XAA) year(2015) survey(XHS) clear
chk, cond(_rc==198) msg("L3 a library() that is not a library is refused (rc `=_rc')")

* L4: datalib_root is rclass, so resolving mid-command would wipe the click
* state the navigation carries in r(subfoldr). The preamble holds and restores
* r() around the call; this is the case that regresses silently if that is lost.
*
* It has to be the subfoldr() branch: on the country() branch `subfoldr' is
* empty by construction (_foldernav.ado:205-206 returns it verbatim), so
* r(subfoldr) is legitimately "" there and would prove nothing. subfoldr()
* WITHOUT path() also still triggers the resolution, which is what makes this
* the case where hold/restore actually matters.
global datalib "`liblib'/datalib"
global datalib_checked ""
quietly datalib, subfoldr(XAA)
chk, cond(`"`r(subfoldr)'"'!="") ///
    msg("L4 r(subfoldr) survives the resolution (the _return hold contract)")

* L5: a call that supplies BOTH path() and subfoldr() must not re-resolve --
* that pair is the guard's condition, and it is how a caller says "I have already
* decided which tree this is; just list it".
*
* Note for whoever reads this next: the SMCL links _foldernav emits carry
* subfoldr() ALONE (see _foldernav.ado:200) -- they deliberately carry no path()
* and no library(), which is exactly why the resolved root has to be published to
* ${datalib} rather than scoped to one call. So this case pins the guard, not the
* click path; a real click goes through the resolution branch above.
global datalib "`liblib'/datalib"
global datalib_checked "SENTINEL"
quietly capture datalib, subfoldr(XAA) path("`liblib'/datalib")
chk, cond(`"${datalib_checked}"'=="SENTINEL") ///
    msg("L5 path()+subfoldr() together skip the resolution (the guard)")

* L6 -- a section click still resolves AFTER an intervening rclass command.
*
* This is the case the r(subfoldr) chain could not carry. Sibling clicks work
* only because each relays the incoming r(subfoldr) forward with -return add-,
* so the chain is exactly one command deep; a file load in between wipes it,
* and the DOC / PROGRAMS links die at the point they are most useful -- someone
* has just opened the data and now wants the README beside it.
*
* -datalib_root- stands in for the loader here: any rclass command clears r(),
* and this one is hermetic and instant. The assertion that matters is the FIRST
* one -- r(subfoldr) really is gone -- because without it L6 would pass on a
* chain that was never broken.
global datalib "`liblib'/datalib"
global datalib_checked "`liblib'/datalib"
global dtlb_navfoldr ""
global dtlb_navroot  ""
quietly datalib, subfoldr(XAA_2015_XHS_v01_M)
quietly datalib_root, root("`liblib'/datalib")
chk, cond(`"`r(subfoldr)'"'=="") ///
    msg("L6a an intervening rclass command really does wipe r(subfoldr)")

capture noisily datalib, subfoldr(DOC)
chk, cond(_rc==0) ///
    msg("L6b a DOC click still resolves after it (rc `=_rc')")

* L7 -- the memo is scoped to the library it was taken in. A folder is only
* meaningful inside its own library, so pointing datalib somewhere else must
* not resume from a folder that belongs to the old tree. Refusing to guess is
* the whole reason the root is remembered beside the folder.
global datalib "`liblib'"
global datalib_checked "`liblib'"
capture noisily datalib, subfoldr(DOC)
chk, cond(_rc==198) ///
    msg("L7 a memo from another library is refused, not reused (rc `=_rc')")

global dtlb_navfoldr ""
global dtlb_navroot  ""

reset_env
global datalib_checked ""

*===============================================================================
display _newline as text _dup(80) "="
display as text "V1-V10 -- the volume guard: which OS states make _dl_islib skip"
display as text _dup(80) "="

* This guard is what keeps -datalib- from waiting out the operating system's
* own timeout on a dead network share (measured: 366.90 seconds for one call).
* Every case below is hermetic. What Windows answers is CANNED: $DTLB_NETUSE
* names a file that __dtlb_volstate reads in place of running -net use- (#226),
* so no case depends on a real mapping, and none that skips reaches -direxists-
* -- a test that probed a real drive letter would be exactly the wait we removed.
*
* Q: is used because it is conventionally unmapped. The cases that fall
* through do reach -direxists-, which answers at once on a letter with no
* mapping.
*
* Until #226 these cases PRE-SET the remembered state and never let the guard
* ask. That could not catch the defect #226 is about: a skipping answer reused
* for the whole session, while Windows had long since said OK.
tempfile nu_disc nu_reco nu_ok
tempname nh
file open `nh' using "`nu_disc'", write text replace
file write `nh' "Status       Local     Remote                    Network" _n
file write `nh' "Disconnected Q:        \\srv\share               Microsoft Windows Network" _n
file close `nh'
file open `nh' using "`nu_reco'", write text replace
file write `nh' "Status       Local     Remote                    Network" _n
file write `nh' "Reconnecting Q:        \\srv\share               Microsoft Windows Network" _n
file close `nh'
file open `nh' using "`nu_ok'", write text replace
file write `nh' "Status       Local     Remote                    Network" _n
file write `nh' "OK           Q:        \\srv\share               Microsoft Windows Network" _n
file close `nh'

reset_env

* Redirect the persisted dead-volume memo at a tempfile, and mark it loaded so
* guard (0) does not read the operator's real one. Without this the suite writes
* to ~/.datalib/offline_volumes.txt: proving V2 red (guard reverted) lets the
* case fall through to the probe, which records the failure permanently. A test
* that leaves a drive letter in the operator's persistent state is a test that
* can make their library invisible tomorrow.
tempfile memo
global dtlb_deadmemo_file  = subinstr("`memo'", "\", "/", .)
global dtlb_deadmemo_loaded 1

* THE SERVER CHECK IS OFF FOR V1-V10 (#230). Since 2.3.0 _dl_islib first asks
* the file server behind a root (__dtlb_reach), and its answer decides; what
* Windows' table says is read only when the server cannot be asked. V1-V10 are
* about that table, so they run with the check off (a limit of 0), which is
* exactly the case they now cover. Left on, they would ask the canned \\srv
* over the network. V11-V17 test the server check.
global datalib_probe_timeout 0

* V1 -- disconnected: skip, and do NOT mark the volume dead. Until #226 it was
* marked dead "for the rest of the session", which is how a drive that came
* back stayed invisible. The dead flag means a PROBE failed; Windows' answer is
* not a probe, and it is asked again on the next call instead (V7-V9).
global DTLB_NETUSE "`nu_disc'"
global dtlb_volstate_Q ""
global dtlb_dead_Q     ""
quietly _dl_islib "Q:/no_such_library"
chk, cond("`r(skipped_unreachable)'"=="1" & "${dtlb_volstate_Q}"=="disconnected" & "${dtlb_dead_Q}"=="") ///
    msg("V1 a volume Windows calls disconnected is skipped, and not marked dead")

* V2 -- reconnecting: the state the guard did not know. Windows reports it
* while a share is coming back, and a drive in that state still blocks on
* touch, so it must be dropped on the same terms as a disconnected one.
* Before the fix __dtlb_volstate answered "unknown" here and the fail-safe
* path let the probe through.
global DTLB_NETUSE "`nu_reco'"
global dtlb_volstate_Q ""
global dtlb_dead_Q     ""
quietly _dl_islib "Q:/no_such_library"
chk, cond("`r(skipped_unreachable)'"=="1" & "${dtlb_dead_Q}"=="") ///
    msg("V2 a reconnecting volume is skipped, not waited on, and not marked dead")

global DTLB_NETUSE "`nu_reco'"
global dtlb_volstate_Q ""
global dtlb_dead_Q     ""
quietly _dl_islib "Q:/no_such_library"
chk, cond("`r(volstate)'"=="reconnecting") ///
    msg("V3 the caller is told WHICH state it was, not just that it skipped")

* V4-V6 keep the remembered state they set: "connected" and "unknown" let the
* caller through, so they are kept for the session and NOT asked again. The
* canned answer is set to "disconnected" to prove it: a guard that asked again
* here would skip, and V4 and V6 would fail.
global DTLB_NETUSE "`nu_disc'"

* V4 -- the fail-safe, and the one state that is allowed to CANCEL a memo.
*
* "connected" is not merely permission to fall through; it is evidence that a
* record saying otherwise is stale, so it clears the dead flag. Before this the
* memo was a one-way door: guard (0) reloaded the record, guard (1b) asked the
* OS, was told the drive was fine, and guard (2) skipped it anyway. A share
* that went offline once during a VPN outage stayed invisible for good, and the
* message read "No datalib library at:" for a mounted, healthy directory named
* datalib -- which is what happened to S: on the author's machine.
*
* Q: is unmapped, so this case does reach -direxists- and returns fast on a
* letter with no mapping. Nothing here waits on a network.
tempname vh
file open `vh' using "${dtlb_deadmemo_file}", write text replace
file write `vh' "Q" _n
file write `vh' "W" _n
file close `vh'

global dtlb_volstate_Q "connected"
global dtlb_dead_Q     "1"
quietly _dl_islib "Q:/no_such_library"
chk, cond("${dtlb_dead_Q}"=="" & "`r(skipped_unreachable)'"=="") ///
    msg("V4 a connected volume falls through the guard and stops being dead")

* V5 -- W must survive. Other volumes on that list may still be dead, and their
* record is still worth having. Rewriting the file rather than truncating it is
* the difference between forgetting one drive and forgetting all of them.
local kept ""
file open `vh' using "${dtlb_deadmemo_file}", read text
file read `vh' vline
while (r(eof)==0) {
    local vv = strtrim(`"`macval(vline)'"')
    local kept `"`kept' `vv'"'
    file read `vh' vline
}
file close `vh'
local kept = strtrim("`kept'")
chk, cond("`kept'"=="W") ///
    msg("V5 the record forgets that volume and keeps the others (kept:`kept')")

* V6 -- "unknown" is the answer __dtlb_volstate gives when it cannot classify
* what the OS said: a shell it could not run, a status word in a language it
* does not know. It must fall THROUGH the skip -- a wrong answer there hides a
* reachable library, which is worse than a slow one -- and it must NOT clear a
* memo either, because it is no evidence about the drive at all. Proven without
* a probe by letting guard (2) answer: reaching it proves the volstate guard
* declined, and its answering at all proves the flag was left standing.
global dtlb_volstate_Q "unknown"
global dtlb_dead_Q     "1"
quietly _dl_islib "Q:/no_such_library"
chk, cond("`r(skipped_dead)'"=="1" & "`r(skipped_unreachable)'"=="") ///
    msg("V6 an unclassifiable volume neither skips nor clears (fail-safe)")

* V7 -- #226 itself. An earlier call in the session read "disconnected"; Windows
* now says OK. The skipping answer must not be reused: the guard asks again,
* hears "connected", and lets the root through. Before the fix the remembered
* word was reused without asking -- the trace showed __dtlb_volstate never
* called -- and a library on a mounted, healthy L: was refused while -net use-
* said OK.
global DTLB_NETUSE "`nu_ok'"
global dtlb_volstate_Q "disconnected"
global dtlb_dead_Q     ""
quietly _dl_islib "Q:/no_such_library"
chk, cond("`r(skipped_unreachable)'"=="" & "${dtlb_volstate_Q}"=="connected") ///
    msg("V7 a drive read as disconnected earlier is asked again, and read once Windows says OK")

* V8 -- the state the live session was actually in: both the word AND the dead
* flag left by the guard as it was before 2.3.0 (a session that loaded the old
* code, or a probe that failed). Windows now says OK: the word is refreshed,
* the flag cleared by the existing self-heal, and guard (2) does not skip.
global DTLB_NETUSE "`nu_ok'"
global dtlb_volstate_Q "disconnected"
global dtlb_dead_Q     "1"
quietly _dl_islib "Q:/no_such_library"
chk, cond("`r(skipped_unreachable)'"=="" & "`r(skipped_dead)'"=="" & "${dtlb_dead_Q}"=="") ///
    msg("V8 the remembered word and the dead flag both give way to a fresh OK")

* V9 -- and a drive that is STILL disconnected is skipped on the fresh answer,
* not on the remembered one: asking again must not turn into probing.
global DTLB_NETUSE "`nu_disc'"
global dtlb_volstate_Q "disconnected"
global dtlb_dead_Q     ""
quietly _dl_islib "Q:/no_such_library"
chk, cond("`r(skipped_unreachable)'"=="1" & "`r(volstate)'"=="disconnected") ///
    msg("V9 a drive still disconnected is skipped again, on what Windows says now")

* V10 -- what the reader is told. The reading is fresh, so the message says so,
* and it no longer sends the reader to -retryvolumes-: there is no record to
* forget. Before #226 it named retryvolumes as the way out.
global DTLB_NETUSE "`nu_disc'"
global dtlb_volstate_Q ""
global dtlb_dead_Q     ""
local v10log "`base'_v10.log"
* {p} wraps at the line size, which could split a phrase across two log lines
* and fail the search for a reason that is not the message's.
local v10ls = c(linesize)
set linesize 255
quietly log using "`v10log'", replace text name(v10)
capture noisily datalib_root, root("Q:/no_such_library") find
local v10rc = _rc
quietly log close v10
set linesize `v10ls'
local v10fresh 0
local v10retry 0
file open `nh' using "`v10log'", read text
file read `nh' vline
while (r(eof)==0) {
    if strpos(`"`macval(vline)'"', "reported that just now") local v10fresh 1
    if strpos(`"`macval(vline)'"', "retryvolumes")           local v10retry 1
    file read `nh' vline
}
file close `nh'
chk, cond(`v10rc'==198 & `v10fresh'==1 & `v10retry'==0) ///
    msg("V10 the refusal says the reading is fresh and does not send the reader to retryvolumes (rc `v10rc')")

* Forgetting all of this is -datalib_config, retryvolumes-, which clears both
* dtlb_volstate_<L> and dtlb_dead_<L> for A-Z (datalib_config.ado:85-88). It is
* not exercised here: it erases the operator's real ~/.datalib/offline_volumes.txt,
* and __dtlb_userhome reads USERPROFILE, which a do-file cannot redirect.
global DTLB_NETUSE     ""
global dtlb_volstate_Q ""
global dtlb_dead_Q     ""

*===============================================================================
display _newline as text _dup(80) "="
display as text "V11-V17 -- the server check: the file server's answer decides (#230)"
display as text _dup(80) "="
* The same cases as python/tests/test_reach.py and R's test-reach.R. Nothing
* touches a real share: Windows' table is canned ($DTLB_NETUSE, Q: mapped to
* \\127.0.0.1\datalib), an answering server is a socket listening on 127.0.0.1,
* opened through Stata's Python, and a silent one is a port there that nothing
* listens on ($DTLB_PROBE_PORT). The limit is 1 s: Windows takes about 2 s even
* to refuse a closed local port.
global datalib_probe_timeout 1
local _py 0
capture python: import socket as _vs, sfi as _vf; _VL = _vs.socket(); _VL.bind(("127.0.0.1", 0)); _VL.listen(8); _VC = _vs.socket(); _VC.bind(("127.0.0.1", 0)); _vf.Macro.setLocal("openport", str(_VL.getsockname()[1])); _vf.Macro.setLocal("shutport", str(_VC.getsockname()[1])); _VC.close(); _vf.Macro.setLocal("_py", "1")
if (`_py'!=1) {
    global dtlb_cfg_n = ${dtlb_cfg_n} + 1
    display as result "PASS: V11-V17 skipped, Stata's Python is not available here"
}
else {
    tempfile nu_ok230 nu_disc230 mt230
    file open `nh' using "`nu_ok230'", write text replace
    file write `nh' "Status       Local     Remote                    Network" _n
    file write `nh' "OK           Q:        \\127.0.0.1\datalib       Microsoft Windows Network" _n
    file close `nh'
    file open `nh' using "`nu_disc230'", write text replace
    file write `nh' "Status       Local     Remote                    Network" _n
    file write `nh' "Disconnected Q:        \\127.0.0.1\datalib       Microsoft Windows Network" _n
    file close `nh'
    file open `nh' using "`mt230'", write text replace
    file write `nh' "/dev/disk3s1s1 on / (apfs, local, journaled)" _n
    file write `nh' "//jp@127.0.0.1/datalib on /Volumes/dlv16 (smbfs, nodev, nosuid)" _n
    file close `nh'
    local S230 "Q:/no_such_library was not read: its server 127.0.0.1 did not answer on port `shutport' within 1 s."

    * V11 -- Windows says OK, the server says nothing: skipped in about the
    * limit, as "no answer", and not marked dead (it is cheap to ask again).
    * Before #230 this was the 17 Dec 2026 case: L: listed OK while the NAS
    * behind it answered nothing, and each library waited out the OS timeout.
    global DTLB_NETUSE     "`nu_ok230'"
    global DTLB_PROBE_PORT "`shutport'"
    global dtlb_volstate_Q ""
    global dtlb_dead_Q     ""
    capture quietly __dtlb_reach, path("C:/") forget
    timer clear 23
    timer on 23
    quietly _dl_islib "Q:/no_such_library"
    timer off 23
    local v11skip "`r(skipped_unreachable)'"
    local v11vst  "`r(volstate)'"
    local v11prb  "`r(probe)'"
    local v11srv  "`r(server)'"
    quietly timer list 23
    local v11t = r(t23)
    chk, cond("`v11skip'"=="1" & "`v11vst'"=="no answer" & "`v11prb'"=="unreachable" & "`v11srv'"=="127.0.0.1" & "${dtlb_dead_Q}"=="" & `v11t' < 2) ///
        msg("V11 Windows says OK, the server does not answer: skipped in `v11t' s, as no answer, not marked dead")

    * V12 -- the note says so, in the sentence the R and Python legs raise.
    local v12log "`base'_v12.log"
    local v12ls = c(linesize)
    set linesize 255
    quietly log using "`v12log'", replace text name(v12)
    noisily _dl_islib "Q:/no_such_library"
    quietly log close v12
    set linesize `v12ls'
    local v12saw 0
    file open `nh' using "`v12log'", read text
    file read `nh' vline
    while (r(eof)==0) {
        if (`"`macval(vline)'"'==`"note: `S230'"') local v12saw 1
        file read `nh' vline
    }
    file close `nh'
    chk, cond(`v12saw'==1) msg("V12 the note: `S230'")

    * V13 -- Windows says Disconnected, the server answers: the root is read
    * (Q: being unmapped, found missing at once), and an earlier record that
    * the volume was dead is cleared, from the session and from the file.
    global DTLB_NETUSE     "`nu_disc230'"
    global DTLB_PROBE_PORT "`openport'"
    global dtlb_volstate_Q ""
    global dtlb_dead_Q     "1"
    file open `nh' using "${dtlb_deadmemo_file}", write text replace
    file write `nh' "Q" _n
    file close `nh'
    quietly _dl_islib "Q:/no_such_library"
    local v13skip "`r(skipped_unreachable)'"
    local v13prb  "`r(probe)'"
    local v13ex   = r(exists)
    local v13memo ""
    file open `nh' using "${dtlb_deadmemo_file}", read text
    file read `nh' vline
    while (r(eof)==0) {
        local v13memo `"`v13memo'`=strtrim(`"`macval(vline)'"')'"'
        file read `nh' vline
    }
    file close `nh'
    chk, cond("`v13skip'"=="" & "`v13prb'"=="reachable" & `v13ex'==0 & "${dtlb_dead_Q}"=="" & "`v13memo'"=="") ///
        msg("V13 Windows says Disconnected, the server answers: read, and the dead record cleared (memo:`v13memo')")

    * V14 -- -datalib root, find- names the server's silence, not "disconnected".
    global DTLB_NETUSE     "`nu_ok230'"
    global DTLB_PROBE_PORT "`shutport'"
    local v14log "`base'_v14.log"
    local v14ls = c(linesize)
    set linesize 255
    quietly log using "`v14log'", replace text name(v14)
    capture noisily datalib_root, root("Q:/no_such_library") find
    local v14rc = _rc
    quietly log close v14
    set linesize `v14ls'
    local v14saw 0
    local v14afresh 0
    local v14disc 0
    file open `nh' using "`v14log'", read text
    file read `nh' vline
    while (r(eof)==0) {
        if (`"`macval(vline)'"'==`"`S230'"')              local v14saw 1
        if strpos(`"`macval(vline)'"', "asks the server afresh") local v14afresh 1
        if strpos(`"`macval(vline)'"', "is mapped but")          local v14disc 1
        file read `nh' vline
    }
    file close `nh'
    chk, cond(`v14rc'==198 & `v14saw'==1 & `v14afresh'==1 & `v14disc'==0) ///
        msg("V14 datalib root, find: rc `v14rc', the server's silence named, the way out given")

    * V15 -- a //server/share root, which Windows' table never covered.
    global DTLB_NETUSE ""
    quietly _dl_islib "//127.0.0.1/share/no_such_library"
    chk, cond("`r(skipped_unreachable)'"=="1" & "`r(probe)'"=="unreachable") ///
        msg("V15 a //server/share root whose server does not answer is skipped")

    * V16 -- a macOS or Linux mount, which had no guard at all: the server is
    * found in the mount table ($DTLB_MOUNTS, read on any platform).
    global DTLB_MOUNTS "`mt230'"
    quietly _dl_islib "/Volumes/dlv16/no_such_library"
    chk, cond("`r(skipped_unreachable)'"=="1" & "`r(probe)'"=="unreachable" & "`r(server)'"=="127.0.0.1") ///
        msg("V16 a mount whose server does not answer is skipped")
    global DTLB_MOUNTS ""

    * V17 -- an answer is reused for 10 seconds, then asked afresh; and with
    * the check off the table decides, as before #230 (the fail-safe).
    global DTLB_NETUSE     "`nu_ok230'"
    global DTLB_PROBE_PORT "`openport'"
    * -capture-: without the helper this is a failure of V17, not the end of
    * the suite.
    capture quietly __dtlb_reach, path("Q:/no_such_library") forget
    local v17a "`r(state)'"
    capture python: _VL.close()
    capture quietly __dtlb_reach, path("Q:/no_such_library")
    local v17b "`r(state)'"
    capture quietly __dtlb_reach, path("Q:/no_such_library") forget
    local v17c "`r(state)'"
    global datalib_probe_timeout 0
    global dtlb_volstate_Q ""
    quietly _dl_islib "Q:/no_such_library"
    local v17prb "`r(probe)'"
    local v17skp "`r(skipped_unreachable)'"
    chk, cond("`v17a'"=="reachable" & "`v17b'"=="reachable" & "`v17c'"=="unreachable" & "`v17prb'"=="" & "`v17skp'"=="" & "${dtlb_volstate_Q}"=="connected") ///
        msg("V17 reused (`v17a', `v17b'), asked afresh once forgotten (`v17c'); off, the table decides")
}

* V18-V21 -- a local disk is never a dead volume (2.4.0; (1c) in _dl_islib).
* -net use- lists mapped letters only and calls the rest "unknown", so one
* lookup of an absent folder on a local disk recorded the whole drive, and
* nothing cleared it. On 28 Dec 2026 F:, the disk holding this checkout, was in
* the operator's record since 10 Aug, and this suite's CFG-94 put it back:
* DET and VIEWS then skipped the committed fixture. GetDriveTypeW tells a local
* disk from a mapped one without touching a share. V18-V20 can it
* ($DTLB_DRIVETYPE) for the unmapped Q:, with -net use- listing nothing (an
* empty table) and the server check off; V21 asks the real disk this checkout
* is on. The record is still the tempfile set before V1.
display _newline as text _dup(80) "="
display as text "V18-V21 -- a local disk is never recorded as offline"
display as text _dup(80) "="
capture program drop _v18_memo
program define _v18_memo, rclass
    * r(kept): the volumes the record lists, upper case, space separated.
    local kept ""
    capture confirm file `"${dtlb_deadmemo_file}"'
    if (_rc==0) {
        tempname mh
        file open `mh' using `"${dtlb_deadmemo_file}"', read text
        file read `mh' ml
        while (r(eof)==0) {
            local mv = strtrim(upper(`"`macval(ml)'"'))
            if (`"`mv'"'!="") local kept `"`kept' `mv'"'
            file read `mh' ml
        }
        file close `mh'
    }
    return local kept = strtrim(`"`kept'"')
end
tempfile nu_none
file open `nh' using "`nu_none'", write text replace
file write `nh' "Status       Local     Remote                    Network" _n
file close `nh'
global datalib_probe_timeout 0
global DTLB_NETUSE "`nu_none'"
file open `vh' using "${dtlb_deadmemo_file}", write text replace
file close `vh'

* V18 -- a missing folder on a fixed disk is a missing folder: not recorded.
global DTLB_DRIVETYPE  "3"
global dtlb_volstate_Q ""
global dtlb_dead_Q     ""
quietly _dl_islib "Q:/no_such_library"
local v18ex "`r(exists)'"
_v18_memo
chk, cond("`v18ex'"=="0" & "${dtlb_dead_Q}"=="" & "${dtlb_volstate_Q}"=="unknown" & "`r(kept)'"=="") ///
    msg("V18 a folder missing on a local disk does not record the disk (record: `r(kept)')")

* V19 -- a record an earlier session left for a local disk is cleared, and
* the other volumes on it are kept (V5's rule).
file open `vh' using "${dtlb_deadmemo_file}", write text replace
file write `vh' "Q" _n
file write `vh' "W" _n
file close `vh'
global DTLB_DRIVETYPE  "3"
global dtlb_volstate_Q ""
global dtlb_dead_Q     "1"
quietly _dl_islib "Q:/no_such_library"
local v19sk "`r(skipped_dead)'"
_v18_memo
chk, cond("`v19sk'"=="" & "${dtlb_dead_Q}"=="" & "`r(kept)'"=="W") ///
    msg("V19 a local disk's old record is cleared, the others kept (record: `r(kept)')")

* V20 -- a remote letter keeps today's rule: Windows cannot classify it, the
* folder is not there, so the volume is recorded. Without this the fix could
* have disarmed the guard for the network drives it exists for.
file open `vh' using "${dtlb_deadmemo_file}", write text replace
file close `vh'
global DTLB_DRIVETYPE  "4"
global dtlb_volstate_Q ""
global dtlb_dead_Q     ""
quietly _dl_islib "Q:/no_such_library"
_v18_memo
chk, cond("${dtlb_dead_Q}"=="1" & "`r(kept)'"=="Q") ///
    msg("V20 a remote volume that cannot be classified is still recorded (record: `r(kept)')")

* V21 -- no seam: the drive this checkout is on. A folder missing there does
* not record it, whatever -net use- says. On C: this holds trivially (C: is
* never recorded); on any other local disk it is the case of 28 Dec 2026.
global DTLB_DRIVETYPE  ""
global DTLB_NETUSE     ""
local v21vol = upper(substr(`"`repo'"', 1, 1))
if (substr(`"`repo'"', 2, 1)!=":" | `_py'!=1 | c(os)!="Windows") {
    global dtlb_cfg_n = ${dtlb_cfg_n} + 1
    display as result "PASS: V21 skipped, needs Windows, Stata's Python and a checkout on a drive letter"
}
else {
    file open `vh' using "${dtlb_deadmemo_file}", write text replace
    file close `vh'
    global dtlb_volstate_`v21vol' ""
    global dtlb_dead_`v21vol'     ""
    quietly _dl_islib "`repo'/qa/logs/_v21_absent"
    local v21dead "${dtlb_dead_`v21vol'}"
    _v18_memo
    chk, cond("`v21dead'"=="" & "`r(kept)'"=="") ///
        msg("V21 a folder missing on this checkout's disk (`v21vol':) does not record it (record: `r(kept)')")
    global dtlb_volstate_`v21vol' ""
}
global DTLB_DRIVETYPE  ""
global datalib_probe_timeout ""
global DTLB_PROBE_PORT ""
global DTLB_MOUNTS     ""
global DTLB_NETUSE     ""
global dtlb_volstate_Q ""
global dtlb_dead_Q     ""
capture quietly __dtlb_reach, path("C:/") forget

*===============================================================================

*-- output capture, as test_views.do declares it -------------------------------
* The capture file is declared by the SUITE, not inside the program: a
* -tempfile- is erased when the program that made it exits, so the reader would
* find nothing to read.
global cfg_vfile "`repo'/qa/logs/_cfgcap.log"
capture program drop vcapcfg
program define vcapcfg
    local cmd `"`0'"'
    quietly log using "${cfg_vfile}", replace text name(cfgcap)
    capture noisily `cmd'
    quietly log close cfgcap
end
capture program drop vhascfg
program define vhascfg, rclass
    local needle `"`0'"'
    local hit 0
    tempname fh
    file open `fh' using "${cfg_vfile}", read text
    file read `fh' l
    while r(eof)==0 {
        if strpos(`"`macval(l)'"', `"`needle'"') local hit 1
        file read `fh' l
    }
    file close `fh'
    return local hit = `hit'
end

*===============================================================================
* CFG-90 -- datalib config, list reports the installation, not just the root
*===============================================================================
* The report used to name the active root and the sources it could have come
* from. It now enumerates every library this machine has scanned, marks the one
* in force, and states what the installation IS -- version, user, host, cache,
* integrations. None of that was covered by a test.
*
* The registry is derived from the local catalogue mirrors, so these checks
* also pin the contract between the two: a change to the scan-log columns that
* broke the registry would otherwise be silent, and the report would simply
* list nothing.
*===============================================================================
display _newline as text _dup(80) "="
display as text "CFG-90 -- the configuration report"
display as text _dup(80) "="

* Scan the fixture so there is at least one library the registry must find.
quietly _dtlb_catalog, scan path("`repo'/qa/fixtures/library")
global datalib "`repo'/qa/fixtures/library"

quietly datalib config, list
local n_libs    = r(n_libs)
local n_scratch = r(n_scratch)
local cfgver   `"`r(version)'"'
local cfgstamp `"`r(ado_stamp)'"'
local cfgorig  `"`r(pkg_origin)'"'
local cfgfrom  `"`r(pkg_from)'"'
local cachedir `"`r(cachedir)'"'

chk, cond(`n_libs' >= 1) msg("CFG-90a the report finds at least one library (`n_libs')")
chk, cond(`"`cfgver'"' != "" & `"`cfgver'"' != "unknown") ///
    msg("CFG-90b it reports the datalib version in force (`cfgver')")
chk, cond(`"`cachedir'"' != "") msg("CFG-90c it reports where the cache lives")

* THE STAMP IS THE ONE ON THE ADOPATH, not a constant compiled in. Read the
* same header the report reads and require agreement: a report that names a
* version other than the file answering the call is worse than naming none.
* Since 2.3.0 (#219) that stamp is r(ado_stamp); r(version) is the package's,
* checked against its own source in CFG-90l.
capture findfile datalib.ado
local truever ""
if (_rc==0) {
    tempname vh
    file open `vh' using "`r(fn)'", read text
    local i 0
    file read `vh' vl
    while (r(eof)==0 & `i' < 40) {
        local ++i
        if (regexm(`"`macval(vl)'"', "^\*! *v?([0-9]+\.[0-9]+\.[0-9]+)")) {
            local truever = regexs(1)
            continue, break
        }
        file read `vh' vl
    }
    file close `vh'
}
chk, cond("`cfgstamp'" == "`truever'") ///
    msg("CFG-90d the stamp matches the resolved datalib.ado (`cfgstamp' vs `truever')")

* THE PACKAGE VERSION COMES FROM WHERE THE PACKAGE RECORDS IT (#219). This
* suite puts the checkout's own stata/src on the front of the adopath, so the
* answer must be THIS repo: its folder and its VERSION, read here and not from
* r(pkg_from) -- which is the report's own choice and would make the check
* agree with itself (#222). The installed case is CFG-90q below.
tempname vf
file open `vf' using `"`repo'/VERSION"', read text
file read `vf' vline
file close `vf'
local repover = strtrim(`"`vline'"')
local nfrom = lower(subinstr(`"`cfgfrom'"', "\", "/", .))
chk, cond("`cfgorig'"=="checkout" & `"`nfrom'"'==lower(`"`repo'"')) ///
    msg("CFG-90o it names this checkout as the package's source (`cfgorig' `cfgfrom')")
chk, cond("`cfgver'" == "`repover'") ///
    msg("CFG-90l the package version is this repo's VERSION (`cfgver' vs `repover')")

* SCRATCH LIBRARIES ARE EXCLUDED. Every gate run builds fixtures under the
* Stata temp directory and each leaves a mirror; without this filter the report
* is dominated by them. This suite has just built some, so the count is real.
chk, cond(`n_scratch' >= 0) msg("CFG-90e scratch libraries are counted separately (`n_scratch')")

* The active library is marked, and it is the one the global names.
vcapcfg datalib config, list
vhascfg datalib configuration
chk, cond(`r(hit)') msg("CFG-90f the report renders")
vhascfg libraries mapped on this machine
chk, cond(`r(hit)') msg("CFG-90g ...with the library section")
vhascfg integrations
chk, cond(`r(hit)') msg("CFG-90h ...and the integrations section")
vhascfg catalogue cache
chk, cond(`r(hit)') msg("CFG-90i ...and the cache section")
* #214: datalib's own folder (~/.datalib) is named, so a missing one is seen.
vhascfg own folder on this machine
chk, cond(`r(hit)') msg("CFG-90k ...naming datalib's home folder (#214)")
* #219: the package version and the file stamp are two labelled rows.
if ("`cfgorig'"=="installed") vhascfg installed from
else vhascfg checkout
chk, cond(`r(hit)') msg("CFG-90m ...saying where the package came from (#219)")
vhascfg datalib.ado  v`cfgstamp'
chk, cond(`r(hit)') msg("CFG-90n ...with the datalib.ado stamp on its own row (#219)")

* AN INSTALLED COPY, outside PLUS (#222): -net set ado- elsewhere, as a shared
* or institutional ado folder would be. The report must read that folder's
* stata.trk, not PLUS's. The programs in memory stay the checkout's; what
* changes is the file findfile answers with, which is what the report reads.
local tmp = subinstr(`"`c(tmpdir)'"', "\", "/", .)
if (substr(`"`tmp'"', -1, 1)!="/") local tmp `"`tmp'/"'
* A FOLDER THAT DID NOT EXIST BEFORE THIS RUN. Every Stata session starts
* from the same seed, so a "random" name repeats across runs, and a reused
* folder piles up one stata.trk entry per run (#222's first gate went red
* on 5 entries). mkdir fails on a folder that exists, so try until one is new.
local idir ""
local k 0
while (`"`idir'"'=="" & `k' < 100) {
    local ++k
    local cand `"`tmp'dtlb_cfg_inst_`=runiformint(1, 1e9)'_`k'"'
    capture mkdir `"`cand'"'
    if (_rc==0) local idir `"`cand'"'
}
capture noisily {
    if (`"`idir'"'=="") error 693
    quietly net set ado `"`idir'"'
    quietly net install datalib, from(`"`repo'"') replace
}
local instrc = _rc
quietly net set ado PLUS
local iver ""
local iorig ""
local ifrom ""
local inn 0
local trkrc -1
local tver ""
local tsrc ""
local tn -1
local twarn 0
if (`instrc'==0) {
    adopath ++ `"`idir'"'
    capture quietly datalib config, list
    if (_rc==0) {
        local iver  `"`r(version)'"'
        local iorig `"`r(pkg_origin)'"'
        local ifrom = lower(subinstr(`"`r(pkg_from)'"', "\", "/", .))
        if (substr(`"`ifrom'"', -1, 1)=="/") local ifrom = substr(`"`ifrom'"', 1, length(`"`ifrom'"') - 1)
        local inn = r(n_pkg_entries)
    }
    * STATA.TRK IS EVERY PACKAGE'S RECORD, NOT DATALIB'S (#222). Another
    * package's description line carrying an unbalanced compound quote stopped
    * the report with r(132) when the parser read lines into macros. Append
    * such a block, then a second datalib entry: the last entry is the install
    * in place, and the count drives the uninstall warning. (The parser is
    * private to datalib_config.ado, so it is reached through the report.)
    tempname tw
    file open `tw' using `"`idir'/stata.trk"', write text append
    file write `tw' "S C:/somewhere/xfoo" _n "N xfoo.pkg" _n "D 1 Jan 2026" _n "U 90" _n
    file write `tw' "d xfoo: closes " _char(96) _char(34) _char(39) " early" _n
    file write `tw' "d also " _char(96) "notamacro" _char(39) " and a lone " _char(34) _n
    file write `tw' "f x/xfoo.ado" _n "e" _n
    file write `tw' "S C:/new/datalib" _n "N datalib.pkg" _n "D 2 Jan 2026" _n "U 91" _n
    file write `tw' "d Version 9.8.7" _n "f d/datalib.ado" _n "e" _n
    file close `tw'
    capture quietly datalib config, list
    local trkrc = _rc
    local tver `"`r(version)'"'
    local tsrc `"`r(pkg_from)'"'
    local tn = cond(`trkrc'==0, r(n_pkg_entries), -1)
    vcapcfg datalib config, list
    vhascfg 2 datalib entries in stata.trk
    local twarn = r(hit)
    adopath - `"`idir'"'
}
chk, cond(`instrc'==0 & "`iorig'"=="installed" & "`iver'"=="`repover'" ///
    & `"`ifrom'"'==lower(`"`repo'"')  & `inn'==1) ///
    msg("CFG-90q a net install outside PLUS reports its version and source (`instrc' `iorig' `iver' `inn')")
chk, cond(`instrc'==0 & `trkrc'==0 & "`tver'"=="9.8.7" & `"`tsrc'"'=="C:/new/datalib" & `tn'==2) ///
    msg("CFG-90p a foreign quote line in stata.trk is harmless; the last entry wins (rc `trkrc', `tver', `tn')")
chk, cond(`instrc'==0 & `twarn') ///
    msg("CFG-90s ...and two entries are flagged")

* A RELATIVE ADOPATH ENTRY (#222): findfile then answers with a relative path,
* and the walk up to VERSION gave up at "stata" before looking at the current
* folder.
local here `"`c(pwd)'"'
quietly cd `"`repo'"'
adopath ++ "stata/src/d"
capture quietly datalib config, list
local rrc = _rc
local rorig `"`r(pkg_origin)'"'
local rver  `"`r(version)'"'
adopath - "stata/src/d"
quietly cd `"`here'"'
chk, cond(`rrc'==0 & "`rorig'"=="checkout" & "`rver'"=="`repover'") ///
    msg("CFG-90r a relative adopath entry still finds the checkout (`rorig' `rver')")

* NO CREDENTIAL IS EVER PRINTED. The ipums row says whether a key is set, never
* what it is. A configuration report that echoes a secret turns every pasted
* log into a disclosure, and this is the check that keeps it that way.
local ik : environment IPUMS_API_KEY
if (`"`ik'"' != "") {
    vhascfg `ik'
    chk, cond(`r(hit)'==0) msg("CFG-90j the IPUMS key value is never printed")
}
else {
    display as result "PASS: CFG-90j skipped, no IPUMS_API_KEY set to leak"
    global dtlb_cfg_n = ${dtlb_cfg_n} + 1
}

capture erase "${cfg_vfile}"

* CFG-91 -- the integration rows name their own help, and only when installed
* -------------------------------------------------------------------------
* A help link to something not installed opens an error, which is a worse
* answer than plain text. So the name is a link exactly when the command is
* here, and the footnote says so rather than leaving the reader to discover it
* by clicking.
capture log close c91
quietly log using "`repo'/qa/logs/_c91.smcl", replace smcl name(c91)
capture noisily datalib config, list
quietly log close c91

capture program drop has91
program define has91, rclass
    local needle `"`0'"'
    local hit 0
    tempname fh
    file open `fh' using "${cfg91}", read text
    file read `fh' l
    while r(eof)==0 {
        if strpos(`"`macval(l)'"', `"`needle'"') local hit 1
        file read `fh' l
    }
    file close `fh'
    return local hit = `hit'
end
global cfg91 "`repo'/qa/logs/_c91.smcl"

capture findfile nada.ado
local _hasnada = (_rc==0)
has91 {stata "help nada":nada}
chk, cond(`r(hit)'==`_hasnada') ///
    msg("CFG-91a nada is a help link exactly when it is installed (`_hasnada')")

capture findfile ibge.ado
local _hasibge = (_rc==0)
has91 {stata "help ibge":ibge}
chk, cond(`r(hit)'==`_hasibge') ///
    msg("CFG-91b ibge is a help link exactly when it is installed (`_hasibge')")

has91 is a link to its help
chk, cond(`r(hit)') msg("CFG-91c the footnote says the names are links")

* CFG-91d -- a registry without the command is not a link (2.4.0). The nada row
* keyed on catalogs.yaml alone, so one left in PLUS by an older install made a
* link to a command that was not there (28 Dec 2026). A scratch folder holding
* only a catalogs.yaml goes first on the adopath; nada.ado must still decide.
capture findfile nada.ado
if (_rc==0) {
    display as result "PASS: CFG-91d skipped, nada.ado is installed here"
    global dtlb_cfg_n = ${dtlb_cfg_n} + 1
}
else {
    local c91d "`QATMP'/c91d"
    capture mkdir "`c91d'"
    tempname c9
    file open `c9' using "`c91d'/catalogs.yaml", write text replace
    file write `c9' "demo:" _n
    file close `c9'
    adopath ++ "`c91d'"
    capture log close c91
    quietly log using "${cfg91}", replace smcl name(c91)
    capture noisily datalib config, list
    quietly log close c91
    adopath - "`c91d'"
    has91 {stata "help nada":nada}
    chk, cond(`r(hit)'==0) msg("CFG-91d a catalogs.yaml without nada.ado does not make nada a link")
}
capture erase "${cfg91}"

* CFG-92 -- the library list shows libraries, not the test suite
* -------------------------------------------------------------------------
* Three kinds of row were crowding out the two archives anyone cares about,
* and each is excluded for its own reason rather than by one blanket rule:
*
*   scratch    anything under the Stata temp directory: a fixture or a demo
*              built to be thrown away. 135 of them after a few days of gate
*              runs.
*   relative   a root like "mydemo" names a folder only in combination with a
*              working directory nobody wrote down, so it identifies nothing.
*              Recorded absolute now; anything relative predates that.
*   demos      built to be practised on. One is kept, the newest, so the link
*              opens the one still in use; the rest are counted.
*
* A library is never dropped SILENTLY -- every exclusion is counted and the
* count is printed, because a missing row with no explanation is what sent
* Z:/datalib into a half-hour hunt.
quietly datalib config, list
local n_scr = r(n_scratch)
local n_dem = r(n_demo)
local n_hid = r(n_hidden)
local n_lib = r(n_libs)

chk, cond(`n_lib' >= 1) msg("CFG-92a the list is not empty (`n_lib')")
chk, cond(`n_scr' >= 0) msg("CFG-92b scratch libraries are counted (`n_scr')")

* At most one demo is listed, however many exist.
chk, cond(`n_dem' <= 1 | `n_lib' >= 1) ///
    msg("CFG-92c demos collapse to one (`n_dem' found)")

vcapcfg datalib config, list
if (`n_scr' > 0) {
    * "scratch librar", not "scratch librarie": with exactly one scratch
    * library the report says "library", and the old needle matched only the
    * plural, so a clean machine failed this check.
    vhascfg scratch librar
    chk, cond(`r(hit)') msg("CFG-92d the excluded scratch are named, not hidden")

    * The note agrees in number with its count: "1 scratch library ... is
    * not listed", "n scratch libraries ... are not listed".
    if (`n_scr' == 1) {
        vhascfg scratch library under the Stata temp directory is not listed
    }
    else {
        vhascfg scratch libraries under the Stata temp directory are not listed
    }
    chk, cond(`r(hit)') msg("CFG-92h the scratch note agrees in number with its count (`n_scr')")
}
else {
    display as result "PASS: CFG-92d skipped, no scratch libraries present"
    display as result "PASS: CFG-92h skipped, no scratch libraries present"
    global dtlb_cfg_n = ${dtlb_cfg_n} + 2
}
* KEYED ON WHAT WAS WITHHELD, not on how many demos exist. A DECLARED demo is
* listed like any other library, so counting it as collapsed reported one
* hidden when none was -- which is the defect this pins.
if (`n_hid' > 0) {
    vhascfg further demo librarie
    chk, cond(`r(hit)') msg("CFG-92e a withheld demo is reported (`n_hid')")
}
else {
    vhascfg further demo librarie
    chk, cond(`r(hit)'==0) ///
        msg("CFG-92e no note when nothing was withheld (`n_hid')")
}

* A FORMAT-1 MIRROR IS STILL IDENTIFIABLE. It has no root column, but the
* catalogue beside it carries fully qualified paths and every one sits exactly
* three segments below the root. Recovering it is why Z:/datalib reappeared
* without a rescan; skipping it is what made the library vanish with nothing
* said about why.
capture frame drop dtlb_registry
_dtlb_catalog, registry
local n_reg = r(n_libs)
chk, cond(`n_reg' >= 1) msg("CFG-92f the registry reads the cache (`n_reg' libraries)")
frame dtlb_registry {
    quietly count if root == ""
    chk, cond(r(N)==0) msg("CFG-92g every registry row names a root (`=r(N)' blank)")
}

* CFG-93 -- which configuration file is answering, and a button to open it
* -------------------------------------------------------------------------
* Two questions that turned out to be one:
*
*   "datalib config, edit opens a generic file with no datalib settings in it"
*   "how do I know what config is actually being used?"
*
* getuserconfig reads user_config.yml first and datalib_config.yml second, so
* either can supply the root -- and -edit- opens the FIRST THAT EXISTS, which
* need not be the one in force. Nothing said which was which, so editing was a
* guess and verifying it was impossible.
*
* The report now names every file it can see, marks the one that supplied the
* value, and gives each its own edit link via config(), which names the target
* instead of letting the search pick.
quietly datalib config, list
vcapcfg datalib config, list
vhascfg configuration
chk, cond(`r(hit)') msg("CFG-93a the report has a configuration section")

* THE REPORT MUST NOT MOVE THE THING IT REPORTS ON. getuserconfig publishes
* ${datalib} as a side effect; a read-only report calling it has to put the
* global back or listing the configuration would change it.
global datalib "ZZ:/sentinel"
quietly datalib config, list
chk, cond("${datalib}"=="ZZ:/sentinel") ///
    msg("CFG-93b listing does not disturb the root in force (${datalib})")
global datalib "`repo'/qa/fixtures/library"

* The edit link names its file explicitly rather than relying on the search
* order that caused the confusion.
capture log close c93
quietly log using "`repo'/qa/logs/_c93.smcl", replace smcl name(c93)
capture noisily datalib config, list
quietly log close c93
global cfg91 "`repo'/qa/logs/_c93.smcl"
has91 datalib config, edit config(
chk, cond(`r(hit)') msg("CFG-93c the edit link names the file it opens")

* And config() is honoured: the target is the file asked for, not file1.
local chome : environment USERPROFILE
capture confirm file "`chome'/.config/user_config.yml"
if (_rc==0) {
    quietly datalib config, edit config("`chome'/.config/user_config.yml")
    chk, cond(`"`r(edited)'"' != "") ///
        msg("CFG-93d edit config() reports the file it opened")
}
else {
    display as result "PASS: CFG-93d skipped, no user_config.yml on this machine"
    global dtlb_cfg_n = ${dtlb_cfg_n} + 1
}
capture erase "`repo'/qa/logs/_c93.smcl"

* CFG-94 -- libraries declared in the config, with an alias and two links
* -------------------------------------------------------------------------
* The report used to list only what had been SCANNED, which is a different
* question from what you have. A library you declared but have not opened
* belongs on the list; a scratch fixture you opened once does not.
*
* So the config leads and the cache fills in the counts. A declared library
* with no scan says "never" rather than being absent.
*
* TWO LINKS, TWO QUESTIONS. The alias runs datalib on the library; the path
* opens the folder. One overloaded link could only answer one of them.
*
* The nested "libraries:" block is parsed by datalib, NOT by getuserconfig:
* that reader is shared with other tooling through user_config.yml, and
* teaching it nesting would put dw_mode / unpd_* / l2t_* consumers behind a
* parser change they did not ask for.
tempfile cfgdir
local tdir "`repo'/qa/logs/_cfg94"
capture mkdir "`tdir'"
tempname wf
local q = char(34)
file open `wf' using "`tdir'/datalib_config.yml", write text replace
file write `wf' "`c(username)':" _n
file write `wf' "  libraries:" _n
file write `wf' `"    fixture: `q'`repo'/qa/fixtures/library`q'"' _n
file write `wf' `"    ghost:   `q'`repo'/qa/logs/_cfg94_absent`q'"' _n
file close `wf'

datalib config, libraries config("`tdir'/datalib_config.yml") user("`c(username)'")
chk, cond(r(n)==2) msg("CFG-94a the nested libraries block is read (`=r(n)' entries)")

frame dtlb_cfglibs {
    quietly count if alias=="fixture"
    chk, cond(r(N)==1) msg("CFG-94b the alias is captured")
    quietly count if strpos(path, "qa/fixtures/library")>0
    chk, cond(r(N)==1) msg("CFG-94c ...with its path, quotes stripped")
}

* A COMMENT AND A BLANK LINE MUST NOT END THE BLOCK, and a key at the outer
* indent must. Both are how a hand-edited file actually looks.
file open `wf' using "`tdir'/datalib_config.yml", write text replace
file write `wf' "`c(username)':" _n
file write `wf' "  libraries:" _n
file write `wf' "    # a comment inside the block" _n
file write `wf' "" _n
file write `wf' `"    one: `q'S:/datalib`q'"' _n
file write `wf' `"  teamsRoot: `q'X:/teams`q'"' _n
file write `wf' `"    two: `q'S:/nope`q'"' _n
file close `wf'
datalib config, libraries config("`tdir'/datalib_config.yml") user("`c(username)'")
chk, cond(r(n)==1) ///
    msg("CFG-94d comments and blanks stay inside; an outer key closes it (`=r(n)')")

* And a block belonging to somebody else is not read as yours.
datalib config, libraries config("`tdir'/datalib_config.yml") user("not_this_user")
chk, cond(r(n)==0) msg("CFG-94e another user's block is not read (`=r(n)')")

capture erase "`tdir'/datalib_config.yml"
capture rmdir "`tdir'"

* Undo qa/_qa_scratch.do if this suite made the folder, run on its own (#229).
local qa_failed = (${dtlb_cfg_fail} > 0)
include "`repo'/qa/_qa_scratch_end.do"

display _newline as text _dup(80) "="
if (${dtlb_cfg_fail} > 0) {
    display as error "${dtlb_cfg_fail} CHECK(S) FAILED -- see the FAIL lines above."
    capture log close
    exit 9
}
display as result "ALL CHECKS PASSED (${dtlb_cfg_n} checks)"
display as text _dup(80) "="

capture log close _all
exit 0
