*******************************************************
* datalib_catalog: the library's catalogue as the dataset in memory
* Author: Joao Pedro Azevedo
*! Version: 2.3.0      Date: <2026-12-15>  refresh: no copy saved stops with r(603) after the note (#235)
* Version: 2.2.0      Date: <2026-12-14>
* 2.2.0: reads the catalogue saved beside the library, or this user's copy,
*   instead of walking the tree on every call (plan section 6.2). -refresh-
*   scans again and saves what it found; using() reads a catalogue file and
*   finds this machine's root for it. With no saved copy it says so and names
*   the scan: it never starts one the user did not ask for.
* One row per survey-vintage: country year survey kind master_version
* adaptation_version collection survey_folder vintage_folder, as before,
* then relpath, abspath, has_yaml, producer, license and modules. Requires
* -clear-. The work is done by _dtlb_catalog, read; this command words it.
*******************************************************

capture program drop datalib_catalog
program define datalib_catalog, rclass

    version 16

    syntax , clear [ root(string) country(string) REFresh using(string) ]

    if ("`refresh'"!="" & `"`using'"'!="") {
        di as err "{p}{bf:refresh} scans the library and {bf:using()} reads a file: choose one.{p_end}"
        exit 198
    }
    local given `"`root'"'
    if (`"`root'"'=="") local root "${datalib}"
    if (`"`root'"'=="") local root : environment DATALIB_ROOT
    if (`"`root'"'=="" & `"`using'"'=="") {
        di as err "datalib root not set: pass root(), set global datalib, or set DATALIB_ROOT."
        exit 198
    }
    local country = upper(trim("`country'"))
    * The scan to name when there is no saved copy, spelled as typed.
    local rfx "datalib catalog, clear refresh"
    if (`"`given'"'!="") local rfx `"datalib catalog, clear refresh root(`given')"'

    if ("`refresh'"!="") {
        * not_found legitimately reaches 601 when the library itself is absent
        * (config/grammar.md section 6); this makes that deliberate.
        mata: st_local("_dlok", strofreal(direxists(st_local("root"))))
        if ("`_dlok'"!="1") {
            di as err "datalib library root not found: `root'."
            exit 601
        }
        * -quietly-: the scan's per-folder progress is a report about the
        * machine. Its note on where the catalogue went is an answer the user
        * can act on, so it is reprinted from r(), as -datalib- does (2.1.1).
        * -deferfail- (#235): a catalogue no copy could hold comes back as
        * r(save_failed), so the rc below is only a walk that failed.
        capture quietly _dtlb_catalog, scan path(`"`root'"') deferfail
        if (_rc) {
            local _src = _rc
            di as err `"{p}Could not read the library at {bf:`root'} (error r(`_src')).{p_end}"'
            exit 601
        }
        local _sfail = (r(save_failed)==1)
        if (r(save_note)==1) {
            noi _dtlb_catalog, savenote path(`"`r(path)'"')           ///
                savedlib(`r(saved_lib)') savedlocal(`r(saved_local)') ///
                markerfile(`r(marker_file)') notalib(`r(not_a_library)') ///
                saverc(`r(save_rc)') librc(`r(lib_rc)') locrc(`r(loc_rc)') ///
                libcsv(`"`r(libcsv)'"') loccsv(`"`r(loccsv)'"')       ///
                unsaved(`"`r(unsaved)'"')                             ///
                sharedwith(`"`r(shared_with)'"')                      ///
                libstep(`"`r(lib_step)'"') locstep(`"`r(loc_step)'"') ///
                refused(`r(save_refused)') keptn(`r(kept_n)')      ///
                savefail(`r(save_failed)')
        }
        * NO COPY SAVED (#235): said above; the data in memory is untouched.
        if (`_sfail') exit 603
        _dtlb_catalog, read root(`"`root'"') country(`"`country'"') scanned
    }
    else if (`"`using'"'!="") {
        _dtlb_catalog, read using(`"`using'"') root(`"`given'"') country(`"`country'"')
    }
    else {
        _dtlb_catalog, read root(`"`root'"') country(`"`country'"')
    }

    * ------------------------------------------------------------------
    * NOTHING TO READ. Each case names what was looked for and what to do;
    * the data in memory is untouched in all of them.
    * ------------------------------------------------------------------
    if (r(found)!=1) {
        if (r(noroot)==1) {
            local _h `"`r(host)'"'
            local _r `"`r(recorded_root)'"'
            local _u `"`r(root_unc)'"'
            if (`"`_u'"'=="") local _u "no network address recorded"
            di as err `"{p}This catalogue was made on `_h' from `_r' (`_u'), and no folder on this machine could be shown to be that library.{p_end}"'
            di as err `"{p}Point at the library with {bf:root()}, or add it to the {bf:libraries:} block of your configuration.{p_end}"'
            exit 601
        }
        if (`"`r(refused_csv)'"'!="") {
            local _c `"`r(refused_csv)'"'
            local _y `"`r(refused_yml)'"'
            local _w `"`r(refused_why)'"'
            if (`"`_y'"'!="") di as err `"{p}The saved catalogue {bf:`_c'} does not match its sidecar {bf:`_y'}: `_w'.{p_end}"'
            else              di as err `"{p}{bf:`_c'} could not be read as a catalogue: `_w'.{p_end}"'
            if (`"`using'"'=="") di as err `"{p}Scan the library again with {bf:`rfx'}.{p_end}"'
            exit 459
        }
        if (`"`using'"'!="") {
            di as err `"{p}Catalogue file not found: `using'{p_end}"'
            exit 601
        }
        di as err `"{p}No saved catalogue of {bf:`root'}, beside the library or on this machine.{p_end}"'
        di as err `"{p}Scan it with {bf:`rfx'}: that reads its folders and saves the catalogue for next time.{p_end}"'
        exit 601
    }

    * ------------------------------------------------------------------
    * SAY WHAT WAS READ -- internal/console_feedback_plan.md section 1: how
    * many, from where, how old, and anything the reader should know before
    * trusting it. Read into locals first: -return add- empties r().
    * ------------------------------------------------------------------
    local n     = r(n)
    local age   = r(age_days)
    local reach = r(reachable)
    local nmiss = r(nmiss)
    forvalues i = 1/`nmiss' {
        local m`i' `"`r(miss`i')'"'
    }
    local src   `"`r(source)'"'
    local by    "`r(by)'"
    local used  `"`r(root)'"'
    local csv   `"`r(csv)'"'
    local host  `"`r(host)'"'
    local rroot `"`r(recorded_root)'"'
    local made  = substr(`"`r(created)'"', 1, 10)
    return add

    local _s = cond(`n'==1, "vintage", "vintages")
    if ("`by'"=="scan") {
        di as text "  " as result "`n'" as text " `_s' in memory from " as result `"`used'"' ///
            as text ", scanned now"
        exit
    }
    di as text "  " as result "`n'" as text " `_s' in memory from " as result `"`used'"'
    if (`age'==0)      local _ag "today"
    else if (`age'==1) local _ag "yesterday"
    else if (`age'<.)  local _ag "`age' days ago"
    else               local _ag "date not recorded"
    if (`"`made'"'!="") local _ag "`made', `_ag'"
    if ("`by'"=="library")     local _wh "the catalogue saved beside the library"
    else if ("`by'"=="mirror") local _wh "your own saved copy"
    else                       local _wh `"`csv'"'
    di as text `"  read from `_wh' (scanned `_ag')"'
    if (strpos(`"`src'"', "not reachable")) {
        di as text "  The library cannot be reached from here: this is the copy saved when it last could."
    }
    _dl_catalog_rndiff `"`rroot'"' `"`used'"'
    if (`"`host'"'!="" & (lower(`"`host'"')!=lower(`"`c(hostname)'"') | `_rn_diff')) {
        di as text `"  scanned on `host' from `rroot'; read here under `used'"'
    }
    if (!`reach') {
        di as text `"  Note: `used' cannot be reached from here; {bf:abspath} shows where its folders would be."'
    }
    forvalues i = 1/`nmiss' {
        di as text `"  Note: `m`i'' is in the catalogue but not under `used'."'
    }
    if (`nmiss'>0) di as text `"  If the library has changed, scan it again with {bf:`rfx'}."'
end

* Are two spellings of a root different? Sets _rn_diff in the caller.
capture program drop _dl_catalog_rndiff
program define _dl_catalog_rndiff
    args a b
    local a = lower(subinstr(`"`a'"', "\", "/", .))
    local b = lower(subinstr(`"`b'"', "\", "/", .))
    while (substr(`"`a'"', -1, 1)=="/" & strlen(`"`a'"')>1) {
        local a = substr(`"`a'"', 1, strlen(`"`a'"')-1)
    }
    while (substr(`"`b'"', -1, 1)=="/" & strlen(`"`b'"')>1) {
        local b = substr(`"`b'"', 1, strlen(`"`b'"')-1)
    }
    local d = (`"`a'"'!=`"`b'"')
    c_local _rn_diff `d'
end
