*******************************************************
* _foldernav: Folder Navigation Utility
* Author: Joao Pedro Azevedo
* Co-author: Minh Cong Nguyen (World Bank)
*! Version: 1.16.3      Date: 2026-12-11
* Description:
* This program is designed to navigate through folder structures
* in the datalib repository, enabling the selection of subfolders
* based on the structure of the data collection.
*
* Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
* stata/src/_/_foldernav.ado. Generalized: none (the utility is generic).
* Before this port the program was defined inline at the bottom of
* _dtlb_load.ado and was never listed in datalib.pkg, so a clean net-install
* left datalib's three _foldernav calls unresolved until _dtlb_load had run
* once in the session. Extracting it fixes that load-order defect.
* Also carries the upstream r()-clobber fix (see the prevfoldr note below),
* with one correction to the upstream copy: its DOC section extracted `vm'
* with subinstr(...,"_","",.) instead of subinstr(...,"_"," ",.).
*******************************************************

capture program drop _foldernav
program define _foldernav, rclass

    version 15

    syntax  [varlist]                     ///
            [in] [if]                     ///
            [,                            ///
                country(string)           ///
                path(string)              ///
                subfoldr(string)          ///
                filename(string)          ///
            ]

    * The DATA / DOC / PROGRAMS sections resume from the folder the PREVIOUS
    * call left in r(subfoldr). Read it once, as a string: any rclass command
    * running between the two calls wipes r(), and -local x = r(subfoldr)- on a
    * missing result yields "." , which used to build "${datalib}/./Data/..."
    * and fail with a confusing r(601).
    local prevfoldr `"`r(subfoldr)'"'

    * WHY r() ALONE IS NOT ENOUGH (2026-08-09)
    * r() is the most volatile store Stata has, and the chain above is exactly
    * one command deep. Sibling clicks work only because each relays the
    * incoming r(subfoldr) forward with -return add-; the moment anything else
    * rclass runs in between, the folder is gone.
    *
    * A file load is exactly that. Observed, with -set trace on-:
    *
    *     datalib, subfoldr(XBB_2019_XHS_v01_M)   -> DATA / DOC / PROGRAMS
    *     datalib, subfoldr(DATA)                 -> lists the two .dta
    *     datalib, country(XBB) ... clear data    -> loads one
    *     datalib, subfoldr(DOC)                  -> "no longer known"
    *
    * The trace shows -local prevfoldr `""'- on that last call: _dtlb_load's
    * own -return add- had replaced r() with its load results, which carry no
    * subfoldr. So the links die at the point they are most useful -- someone
    * has just opened the data and now wants the README beside it.
    *
    * The remedy is the one this codebase already uses for the ROOT. The SMCL
    * links carry no library() (see datalib.ado), so the resolved root is
    * published to ${datalib} rather than scoped to one call; the folder needs
    * publishing for the same reason and by the same argument.
    *
    * Kept as a FALLBACK, not a replacement: r(subfoldr) still wins when it is
    * there, so an immediate sibling click behaves exactly as before and the
    * memo can never override a fresher answer.
    *
    * The root is remembered with it. A folder is only meaningful inside the
    * library it was listed from, so a memo taken in another library is
    * discarded rather than used to build a path that does not exist.
    if (`"`prevfoldr'"'=="" & `"${dtlb_navroot}"'==`"${datalib}"') {
        local prevfoldr `"${dtlb_navfoldr}"'
    }

    * Determine subfolder depth and structure
    local stubcnt = wordcount(subinstr("`subfoldr'", "_", " ",.))

    if (`stubcnt'==1) {
        local subfoldr = "`subfoldr'"
    }
    if (`stubcnt'==3) {
        local stub1  = word(subinstr("`subfoldr'", "_", " ",.),1)
        local subfoldr = "`stub1'/`subfoldr'"
    }
    if (`stubcnt'==5) {
        local stub1  = word(subinstr("`subfoldr'", "_", " ",.),1)
        local stub2  = word(subinstr("`subfoldr'", "_", " ",.),2)
        local stub3  = word(subinstr("`subfoldr'", "_", " ",.),3)
        local subfoldr = "`stub1'/`stub1'_`stub2'_`stub3'/`subfoldr'"
    }
    if (`stubcnt'==8) {
        local subfoldr = "`subfoldr'"
        local stub1  = word(subinstr("`subfoldr'", "_", " ",.),1)
        local stub2  = word(subinstr("`subfoldr'", "_", " ",.),2)
        local stub3  = word(subinstr("`subfoldr'", "_", " ",.),3)
        local subfoldr = "`stub1'/`stub1'_`stub2'_`stub3'/`subfoldr'"
    }

    * Set the path based on the provided or default value
    if ("`path'"=="") & ("`subfoldr'" == "") {
        local path "${datalib}/"
    }
    else if ("`path'"=="") & ("`subfoldr'" != "") {
        local path "${datalib}/`subfoldr'/"
    }
    else if ("`path'"!="") & ("`subfoldr'" != "") {
        local path "`path'/`subfoldr'/"
    }

    * Handle navigation for DATA subfolder
    if ("`subfoldr'"=="DATA") {
        local subfoldr `"`prevfoldr'"'
        if (`"`subfoldr'"'=="") | (`"`subfoldr'"'==".") {
            noi di as err `"{p}Cannot open DATA: the folder being navigated is no longer known.{p_end}"'
            noi di as err `"{p}The section links resume from the previous {bf:datalib} call. Re-run the navigation step (for example {bf:datalib, subfoldr(}{it:CCC_YYYY_SURVEY_vNN_M}{bf:)}) and click through again, or address the vintage directly with {bf:datalib, country() year() survey()}.{p_end}"'
            exit 198
        }
        local path "${datalib}/`subfoldr'/Data/Stata/"
        * The names as stored, not lowercased by Windows (#159). With
        * -respectcase- a "*.dta" pattern would also miss X.DTA on Windows, so
        * the folder is listed whole and the extension tested here.
        local _all : dir "`path'" files "*", respectcase
        local list ""
        * The sidecars too, from the same read: each listed .dta that has one
        * gets a [provenance] link (see _dl_fileaction's _dl_filelist).
        local _pj ""
        foreach _f of local _all {
            if (strlower(substr(`"`_f'"', -4, .))==".dta") local list `"`list' "`_f'""'
            else if (strlower(substr(`"`_f'"', -16, .))==".provenance.json") local _pj `"`_pj' "`_f'""'
        }

        * THE LISTING EVERY SECTION VIEW SHARES (1.16.2), printed by
        * _dl_fileaction: a count, a rule, one linked name per line, a rule.
        * A .dta is now DESCRIBED on click, not loaded: the old link ran
        * `datalib, ... filename() clear data', which replaced the data in
        * memory without asking. Loading has its own links (datalib study's
        * Load line); a click in a listing should only show what is there.
        *
        * -return add- comes FIRST: it adopts the incoming r(subfoldr) that the
        * next DOC/PROGRAMS click reads, and the listing calls an rclass
        * program, which replaces r(). A pending -return- of this program
        * survives that call; r() as read by -return add- does not.
        return add
        noi di in smcl _newline
        if (`"`list'"'=="") {
            noi di as text "  No .dta files in " as result "Data/Stata"
        }
        else {
            noi _dl_fileaction `"${datalib}/`subfoldr'/Data/Stata"', ///
                section("Data/Stata") names(`list') sidecars(`_pj')
        }
        return local fullfoldr = "`subfoldr'/Data/Stata/"
        * Stop here. The generic navigation block below is guarded only by
        * ("`subfoldr'"!="DATA"), but this branch has already reassigned
        * subfoldr to the previous folder, so without this -exit- the guard
        * passes, an empty directory listing is printed under Data/Stata, and a
        * spurious r(subfoldr1) is returned (stubcnt is 1 here, from "DATA").
        * The click chain is unaffected: -return add- above already carries the
        * incoming r(subfoldr) into this call's return list, which is what the
        * next DOC/PROGRAMS click reads.
        exit
    }
    * Handle navigation for DOC subfolder
    if ("`subfoldr'"=="DOC") {
        local subfoldr `"`prevfoldr'"'
        if (`"`subfoldr'"'=="") | (`"`subfoldr'"'==".") {
            noi di as err `"{p}Cannot open DOC: the folder being navigated is no longer known.{p_end}"'
            noi di as err `"{p}The section links resume from the previous {bf:datalib} call. Re-run the navigation step (for example {bf:datalib, subfoldr(}{it:CCC_YYYY_SURVEY_vNN_M}{bf:)}) and click through again, or address the vintage directly with {bf:datalib, country() year() survey()}.{p_end}"'
            exit 198
        }
        local path "${datalib}/`subfoldr'/Doc/"
        local list : dir "`path'" files "*", respectcase
        * Provenance sidecars (<file>.provenance.json) are machinery, not
        * documents: dropped by suffix, case-insensitively. Compound quotes
        * keep a name with spaces whole. See _dtlb_load_section.
        local _pj ""
        foreach _f of local list {
            if (strlower(substr(`"`_f'"', -16, .))==".provenance.json") local _pj `"`_pj' "`_f'""'
        }
        local list : list list - _pj

        * The shared listing, as in the DATA branch: each name opens its file
        * (the Viewer for text, the OS for the rest) instead of re-entering
        * datalib with filename(). -return add- first, for the same reason.
        return add
        noi di in smcl _newline
        if (`"`list'"'=="") {
            noi di as text "  No files in " as result "Doc"
        }
        else {
            noi _dl_fileaction `"${datalib}/`subfoldr'/Doc"', ///
                section("Doc") names(`list') sidecars(`_pj')
        }
        return local fullfoldr = "`subfoldr'/Doc/"
        * See the note in the DATA branch. DOC was never excluded by the guard
        * below at all, so it always fell through before this -exit-.
        exit
    }
    * Handle navigation for PROGRAMS subfolder
    if ("`subfoldr'"=="PROGRAMS") {
        local subfoldr `"`prevfoldr'"'
        if (`"`subfoldr'"'=="") | (`"`subfoldr'"'==".") {
            noi di as err `"{p}Cannot open PROGRAMS: the folder being navigated is no longer known.{p_end}"'
            noi di as err `"{p}The section links resume from the previous {bf:datalib} call. Re-run the navigation step (for example {bf:datalib, subfoldr(}{it:CCC_YYYY_SURVEY_vNN_M}{bf:)}) and click through again, or address the vintage directly with {bf:datalib, country() year() survey()}.{p_end}"'
            exit 198
        }
        local path "${datalib}/`subfoldr'/Programs/"
        local list : dir "`path'" files "*", respectcase
        * Sidecars dropped, as in the DOC branch.
        local _pj ""
        foreach _f of local list {
            if (strlower(substr(`"`_f'"', -16, .))==".provenance.json") local _pj `"`_pj' "`_f'""'
        }
        local list : list list - _pj

        * The shared listing, as in the DATA branch: each name opens its file
        * (the Viewer for text, the OS for the rest) instead of re-entering
        * datalib with filename(). -return add- first, for the same reason.
        return add
        noi di in smcl _newline
        if (`"`list'"'=="") {
            noi di as text "  No files in " as result "Programs"
        }
        else {
            noi _dl_fileaction `"${datalib}/`subfoldr'/Programs"', ///
                section("Programs") names(`list') sidecars(`_pj')
        }
        return local fullfoldr = "`subfoldr'/Programs/"
        * See the note in the DATA branch. PROGRAMS, like DOC, was never
        * excluded by the guard below.
        exit
    }


    * Navigate through folders and list available options
    if (`stubcnt'<=8) & ("`subfoldr'"!="DATA") {

        * List available folders in the specified path
        if ("`country'"=="") {
            local list : dir "`path'" dirs "*"
        }
        else {
            local list `"`country'"'
        }

        noi di in smcl _newline
        noi di in g in smcl "{hline}"
        foreach folders in `list' {
            * Machinery, not a country: the catalogue cache lives in a
            * dot-directory at the library root and is never navigable.
            if (substr("`folders'", 1, 1)==".") continue
            * -: dir- lowercases directory names on Windows, so the raw listing
            * would read zza_2022_xhs_v01_m. Uppercasing compensates -- but
            * blanket-uppercasing OVERSHOOTS: the canonical form is upper
            * throughout EXCEPT the "v" of vNN, so this printed
            * ZZA_2022_XHS_V01_M for a directory named ZZA_2022_XHS_v01_M.
            *
            * That is not cosmetic. The name is offered for copying, and the
            * clickable link below carries the same spelling, so both fail on
            * any case-sensitive filesystem. Windows hid it.
            *
            * subinstr per digit rather than a regexr loop: it replaces EVERY
            * occurrence, which an adaptation needs (..._v01_M_v01_A_HCL has
            * two), and it cannot loop forever.
            local folders = upper("`folders'")
            forvalues d = 0/9 {
                local folders = subinstr("`folders'", "_V`d'", "_v`d'", .)
            }
            noi di in g in smcl `" {stata `"datalib, subfoldr(`folders')"': {bf: `folders'}} "'
        }
        noi di in g in smcl "{hline}"

        * Return the selected subfolder -- and publish it, so a DATA / DOC /
        * PROGRAMS click still finds it after an intervening rclass command.
        * See the note beside -prevfoldr- for why r() alone is not enough.
        global dtlb_navfoldr `"`subfoldr'"'
        global dtlb_navroot  `"${datalib}"'

        return add
        return local subfoldr`stubcnt' = "`subfoldr'"
        return local subfoldr = "`subfoldr'"
    }

end

/*******************************************************
Version History

v1.16.3 (2026-12-11)
DATA, DOC and PROGRAMS pass the provenance sidecars they already read to the
shared listing, which puts a [provenance] link after each file that has one.
The sidecars are still not listed as files or counted. DATA now collects them
from the same folder read that finds the .dta files.

v1.16.2 (2026-12-10)
DATA, DOC and PROGRAMS print the listing every section view shares, from
_dl_fileaction: a count, a rule as wide as -datalib study-'s, one name per
line, a rule. Each name opens its own file -- describe using for a .dta, the
Viewer for text, the OS for the rest -- where it used to re-enter datalib with
filename(). DATA no longer loads on click: that link ran -use, clear- on the
caller's data. -return add- moved ahead of the listing, which calls an rclass
program and would otherwise have replaced the r(subfoldr) it relays.

v1.14.2 (2026-11-22)
DOC and PROGRAMS no longer list provenance sidecars. The library keeps a
<file>.provenance.json beside every file, so each document would have shown
twice, once as itself and once as its sidecar. DATA lists *.dta only and was
never affected. The .sthlp stamp now matches the .ado (it read 1.12.1 against
1.12.0), so the pair leaves PAIRS_ALLOWED_TO_DIFFER.

v1.8.4 (2026-08-09)
Section links stopped dying after a file load. DATA / DOC / PROGRAMS resumed
from r(subfoldr) alone -- a chain exactly one command deep, since each call
relays the incoming value forward with -return add- and any other rclass
command in between wipes it. A file load is exactly that, so the links broke
where they matter most: the data is open and the README is wanted next.

The folder is now published in ${dtlb_navfoldr}, with the root it was listed
from in ${dtlb_navroot}, and read as a FALLBACK -- r(subfoldr) still wins when
present, so a sibling click behaves exactly as before. Remembering the root is
what stops a folder from one library being used to build a path in another.

Same argument the package already makes for the ROOT: the SMCL links carry no
library(), so what they need has to be published rather than scoped to one
call.

v1.8.1 (2026-08-09)
Stopped printing folder names that do not exist on disk. The listing
uppercased each name to compensate for Stata's -: dir- lowercasing on
Windows, which overshoots the canonical form: upper throughout EXCEPT the
"v" of vNN. It printed ZZA_2022_XHS_V01_M for a directory named
ZZA_2022_XHS_v01_M, and the clickable link carried the same spelling, so
both failed on any case-sensitive filesystem.

From here the stamp above tracks the PACKAGE version rather than this
file's own count, which is why it jumps 1.1 -> 1.8.1. The bump guards
compare each file's stamp against VERSION, so a private numbering can only
diverge.

v1.1 (2026-08-04)
Extracted from _dtlb_load.ado into its own file and added to datalib.pkg, so
that a clean net-install resolves _foldernav without first running _dtlb_load.
Fixed the r()-clobber defect: the DATA / DOC / PROGRAMS sections read
r(subfoldr) after an intervening rclass call had already wiped r(), producing
"." and a confusing r(601); the previous folder is now captured once at entry
and each section fails with an actionable message when it is unavailable.

v1.0 (2024-03-21)
Initial release as an inline utility inside _dtlb_load.ado.
*******************************************************/
