*******************************************************************************
* _dtlb_catalog
*! v2.3.0 15Dec2026  an empty walk is not saved over a catalogue that lists vintages (#231); a failed write is a warning, and no copy saved stops the scan, r(603), unless deferfail (#235)
* v2.3.0 15Dec2026  datalib: in the sidecars and scans.csv is the package version (__dtlb_pkgversion), no longer this file's stamp (#226)
* v2.2.6 14Dec2026  the per-user folder is made with its parents, so a machine with no ~/.datalib keeps its copy (#214)
* v2.2.5 14Dec2026  a saved catalogue or index read into memory, re-rooted on this machine (read, indexread); the SHA-256 is compared; root() first, and a folder must hold the copy's id
* v2.2.4 14Dec2026  the index saved beside the library and per user (indexsave, indexlast); a narrowed walk is not complete
* v2.2.3 14Dec2026  a failed read-back is reported as one; a refused copy falls back to the other; a newer per-user copy is served; / roots are absolute
* v2.2.2 13Dec2026  per-user copies in ~/.datalib/catalog_cache, or catalog_cache: / $datalib_catalog_cache
* v2.2.1 13Dec2026  each catalogue written with a sidecar, read back, then put in place
* v2.2.0 13Dec2026  per-user caches keyed by the library: id, else network address
* v2.1.2 13Dec2026  the catalogue holds no absolute path: any root reads it
* v2.1.0 12Dec2026  naming: help and messages say datalib <verb>
*! v1.16.2  10Dec2026               by Joao Pedro Azevedo (UNICEF)
*!                                  and Minh Cong Nguyen (World Bank)
* Build and query a frame of all surveys/versions in a datalib tree — from
* the local filesystem, or from a remote NADA catalog (api:// read story).
*
* Subcommands (mutually exclusive — pass exactly one):
*   scan   : walk ${datalib} (or path()), build frame `dtlb_catalog`
*   list   : print rows from the catalog, optionally filtered.
*            With catalog(<short>) the rows come from the NADA REST search
*            of that catalog (registry: _dtlb_catalogregistry) instead of a
*            filesystem walk, with CAPPED pagination: one 100-row page by
*            default; r(more_pages_available)=1 signals the rest, fetched
*            only with the -all- option (bounded by max_rows(), progress
*            every 5 pages). The visible cap is deliberate — see NA-5 of
*            internal/datalib_nada_improvement_plan.md.
*   files  : NADA data_files endpoint for one survey -> frame `dtlb_files`
*            plus r() shortcuts (first <=5 files + summary scalars).
*   clear  : drop the catalog (and files) frames
*
* The filesystem frame schema is one row per master OR adaptation version:
*   country (str3) year (int) survey (str10) version (str3) kind (str10)
*   adaptation (str10) aversion (str3) path (strL) relpath (strL)
*   has_yaml (byte) producer (str80) license (str10) modules (str120)
*   library (str32) walk_id (strL)
* path is this machine's absolute folder, rebuilt from the root on every scan
* and load and never written to disk; relpath (<CCC>/<survey>/<vintage>) is
* what catalog.csv stores (2.1.2, catalogue format 3).
* REST rows carry the same structural fields (parsed from the idno via
* _dtlb_idno; blank when an idno does not follow the convention) plus
*   idno (str120) title (str244) source (str12, "api:<short>")
*
* If the YAML library (yaml_read) is on the ado-path, master-folder
* `datalib.yaml` files are parsed for producer/license/modules. Otherwise
* those columns stay empty and only structural fields (parsed from folder
* names) are populated.
*
* Step 3 of the v1 restructuring plan; REST paths are NA-5/NA-6 of
* internal/datalib_nada_improvement_plan.md.
*******************************************************************************

program define _dtlb_catalog, rclass
    version 16

    syntax [,                       ///
                SCAN                ///
                LOAD                ///
                LIST                ///
                FILES               ///
                RESources           ///
                STUdy               ///
                VARiables           ///
                VARDetail           ///
                CLEAR               ///
                REGistry            ///
                CLEARCache          ///
                CACHEDir            ///
                SAVENote            ///
                SIDECar             ///
                indexsave           ///
                indexlast           ///
                read                ///
                indexread           ///
                using(string)       ///
                scanned             ///
                path(string)        ///
                country(string)     ///
                year(integer 0)     ///
                survey(string)      ///
                catalog(string)     ///
                sk(string)          ///
                ALL                 ///
                max_rows(integer 5000) ///
                ps(integer 100)     ///
                startpage(integer 1) ///
                version(string)     ///
                adaptation(string)  ///
                aversion(string)    ///
                idno(string)        ///
                fid(string)         ///
                vid(string)         ///
                saving(string)      ///
                metaformat(string)  ///
                replace             ///
                registryhome(string) ///
                NOFETch             ///
                savedlib(integer 1) ///
                savedlocal(integer 1) ///
                markerfile(integer 0) ///
                notalib(integer 0)  ///
                saverc(integer 0)   ///
                librc(integer 0)    ///
                locrc(integer 0)    ///
                libcsv(string)      ///
                loccsv(string)      ///
                unsaved(string)     ///
                sharedwith(string)  ///
                cfgfile(string)     ///
                libstep(string)     ///
                locstep(string)     ///
                DEFERfail           ///
                refused(integer 0)  ///
                keptn(integer 0)    ///
                savefail(integer 0) ///
                root(string)        ///
                maxdepth(integer 0) ///
                maxnodes(integer 0) ///
                pattern(string)     ///
                sizes(integer 0)    ///
                dirs(integer 0)     ///
                complete(integer 1) ///
                stoppedby(string)   ///
                nnodes(integer 0)   ///
                nfiles(integer 0)   ///
                ndirs(integer 0)    ///
                bytes(real -1)      ///
                seconds(string)     ///
            ]

    // Exactly-one subcommand validation
    * ONE LIST, USED THREE TIMES. Both messages below named a subset frozen
    * at the time they were written -- "scan, load, list, files, clear" while
    * the command had grown resources, study, variables, vardetail, registry
    * and clearcache -- so a caller who passed a real subcommand pair was told
    * about options that were not the ones they gave. Naming the set from the
    * same local the loop counts means the message cannot fall behind the code
    * again. (Copilot, PR #145.)
    local _subcmds scan load list files resources study variables vardetail ///
                   clear registry clearcache cachedir savenote sidecar indexsave indexlast ///
                   read indexread
    local n_subcmds = 0
    foreach c of local _subcmds {
        if "``c''" != "" local ++n_subcmds
    }
    local _named : subinstr local _subcmds " " ", ", all
    if `n_subcmds' == 0 {
        display as error "specify one of: `_named'"
        exit 198
    }
    if `n_subcmds' > 1 {
        display as error "these options are mutually exclusive: `_named'"
        exit 198
    }

    if "`scan'" != "" {
        * Wall clock around the walk, recorded in the scan log so the cost of a
        * rescan on this share is a measured number rather than a memory. Read
        * from c(current_time) rather than -timer- because -timer- slots are
        * global and clearing one would silently destroy a timer the caller set.
        local _t0 = clock("`c(current_time)'", "hms")
        _dtlb_catalog_scan, path("`path'")
        local _sec = (clock("`c(current_time)'", "hms") - `_t0')/1000
        if (`_sec'<0) local _sec = `_sec' + 86400
        local _sec : display %9.1f `_sec'
        local _sec = trim("`_sec'")
        local _nv = r(n_versions)
        local _nm = r(n_masters)
        local _na = r(n_adaptations)
        local _pt = r(path)
        local _yf = r(yaml_fastread)
        * PERSIST HERE, and only here. The clock the display shows is "when was
        * this library last read", so it must reset exactly when the library
        * was actually walked -- not when a cached copy was loaded.
        *
        * A WALK THAT FOUND NOTHING IS NOT SAVED OVER ONE THAT FOUND SOMETHING
        * (#231). The walk saves what it saw, and a share that lists as empty
        * while it reconnects, a wrong mount, or folders moved out for a moment
        * all look like an empty library. Saved, that emptied the shared
        * catalogue every reader of the archive uses, and the per-user copy
        * with it, until someone rescanned -- reproduced on dev 54e156c: 8 rows
        * to 0, and still 0 once the folders were back. So when the walk counts
        * no vintages and a saved copy lists some, nothing is written and the
        * note says why. A library that really is empty has no rows to lose and
        * is saved as before.
        local _refused 0
        local _keptn   0
        local _keptlib ""
        local _keptloc ""
        if (`_nv'==0) {
            capture _dtlb_catalog_keptrows, root("`_pt'")
            if (_rc==0) {
                if (r(n)>0 & r(n)<.) {
                    local _refused 1
                    local _keptn = r(n)
                    local _keptlib `"`r(libcsv)'"'
                    local _keptloc `"`r(loccsv)'"'
                }
            }
        }
        local _svrc 0
        if (!`_refused') {
            capture _dtlb_catalog_save, root("`_pt'") n_versions(`_nv') seconds(`_sec')
            local _svrc = _rc
        }

        * SAID HERE, NOT IN THE WRITER. -capture- suppresses output from the
        * command it captures -- a -noisily- display inside that command
        * included -- so the note the writer used to print reached nobody, and
        * a scan that could not write the shared catalogue was silent about
        * the only thing the operator could act on. Measured in Stata 17: a
        * program whose body is -noi di- prints nothing when invoked under
        * -capture-, and prints under -capture noisily-.
        *
        * Reported from here rather than un-capturing the call, because the
        * capture is load-bearing: a library nobody can write to must not stop
        * a scan. r() survives -capture-, so the writer records the fact in
        * r(marker_file) and the caller is the one that speaks. Same defect,
        * same remedy, as the unreachable-volume note in datalib_root.ado.
        *
        * AND SAID AGAIN BY EVERY CALLER THAT CAPTURES THIS COMMAND (2.1.1).
        * Moving the note up one level only moved the silence: datalib_list.ado
        * runs this scan under -capture- and datalib.ado's search under
        * -capture quietly-, so on the paths users actually take the note was
        * swallowed once more. Measured on a read-only L: (JP, 12 Dec 2026):
        * -datalib- printed "Inventory: just scanned" and nothing else, while
        * neither copy of the catalogue had been written. So the facts go out
        * in r() -- which survives -capture- -- and a caller that captured the
        * scan prints them with -_dtlb_catalog, savenote-, the same routine
        * this branch uses for a direct call.
        *
        * A WRITE THAT FAILED IS NOW SAID, not only the two layouts that
        * prevent one. The case that was missing is the common one: a library
        * that is a library, on a drive this user cannot write to. The writer
        * recorded saved_lib==0 and nobody read it.
        *
        * Read into locals before anything else runs: r() does not survive the
        * next rclass call. Each flag is compared with 1, because a writer that
        * exited early leaves r(marker_file) missing, and -if (.)- is true.
        * _svrc was taken right after the save, above; a refused walk never
        * called it, so r() here is the count's and is not read.
        local _slib = 0
        local _sloc = 0
        local _smf  = 0
        local _snl  = 0
        local _slibrc = 0
        local _slocrc = 0
        local _slibcsv ""
        local _sloccsv ""
        local _sshr    ""
        local _slibst  ""
        local _slocst  ""
        if (`_svrc'==0 & !`_refused') {
            local _slib = (r(saved_lib)==1)
            local _sloc = (r(saved_local)==1)
            local _smf  = (r(marker_file)==1)
            local _snl  = (r(not_a_library)==1)
            local _slibrc = cond(missing(r(lib_rc)), 0, r(lib_rc))
            local _slocrc = cond(missing(r(loc_rc)), 0, r(loc_rc))
            local _slibcsv `"`r(libcsv)'"'
            local _sloccsv `"`r(loccsv)'"'
            local _sshr    `"`r(shared_with)'"'
            local _slibst  `"`r(lib_step)'"'
            local _slocst  `"`r(loc_step)'"'
        }
        if (`_refused') {
            local _slibcsv `"`_keptlib'"'
            local _sloccsv `"`_keptloc'"'
        }

        * A COPY THAT FAILED AND NO COPY SAVED ARE DIFFERENT FACTS (#235). One
        * write that fails is a warning naming the copy and where it was to go:
        * the other copy is in place, and is what readers get. Only when
        * neither copy is saved does the catalogue exist in memory alone --
        * then it is kept in a frame of its own, the note says how to write it
        * out, and the scan stops with an error once it has said so.
        *
        * Deliberate non-writes are not failures: a folder that is not a
        * library and a marker left as a file are not written beside, on
        * purpose, and a refused empty walk writes nothing at all. With the
        * per-user copy saved they are notes; with it lost too, nothing was
        * saved, and that is the failure.
        *
        * KEEP WHAT COULD NOT BE WRITTEN. A caller is free to change or drop
        * dtlb_catalog the moment this returns -- the search in datalib.ado
        * filters it and then drops it -- so telling the user "it is in memory"
        * would be true for an instant. A copy under its own name is what the
        * note can honestly point at. A stale copy from an earlier failure is
        * dropped once a scan saves a copy, so the frame's presence keeps
        * meaning "this one was not saved anywhere".
        local _anyfail = (`_svrc'!=0) | (!`_refused' & !`_sloc') | (!`_refused' & !`_slib' & !`_snl' & !`_smf')
        local _nosave  = !`_refused' & ((`_svrc'!=0) | (!`_sloc' & !`_slib'))
        local _unsv ""
        if (`_nosave') {
            capture frame copy dtlb_catalog dtlb_catalog_unsaved, replace
            * Without this machine's absolute path (2.1.2), so the line the
            * note prints writes a file in the catalogue's own format, the
            * one a reader on another machine can use.
            if (_rc==0) capture frame dtlb_catalog_unsaved: drop path
            if (_rc==0) local _unsv "dtlb_catalog_unsaved"
        }
        else capture frame drop dtlb_catalog_unsaved

        local _note = `_anyfail' | `_smf' | `_snl' | (`"`_sshr'"'!="") | `_refused'
        if (`_note') {
            _dtlb_catalog_savenote, root(`"`_pt'"') savedlib(`_slib')    ///
                savedlocal(`_sloc') markerfile(`_smf') notalib(`_snl')   ///
                saverc(`_svrc') librc(`_slibrc') locrc(`_slocrc')        ///
                libcsv(`"`_slibcsv'"') loccsv(`"`_sloccsv'"')            ///
                unsaved(`"`_unsv'"') sharedwith(`"`_sshr'"')             ///
                libstep(`"`_slibst'"') locstep(`"`_slocst'"')            ///
                refused(`_refused') keptn(`_keptn') savefail(`_nosave')
        }

        return scalar save_failed   = `_nosave'
        return scalar save_refused  = `_refused'
        return scalar kept_n        = `_keptn'
        return scalar saved_lib     = `_slib'
        return scalar saved_local   = `_sloc'
        return scalar marker_file   = `_smf'
        return scalar not_a_library = `_snl'
        return scalar save_rc       = `_svrc'
        return scalar lib_rc        = `_slibrc'
        return scalar loc_rc        = `_slocrc'
        return scalar save_note     = `_note'
        return local  libcsv        `"`_slibcsv'"'
        return local  loccsv        `"`_sloccsv'"'
        return local  unsaved       `"`_unsv'"'
        return local  shared_with   `"`_sshr'"'
        return local  lib_step      `"`_slibst'"'
        return local  loc_step      `"`_slocst'"'

        return scalar n_versions    = `_nv'
        return scalar n_masters     = `_nm'
        return scalar n_adaptations = `_na'
        return scalar yaml_fastread = `_yf'
        return local  path          = "`_pt'"

        * NOTHING SAVED STOPS THE SCAN (#235), after the note above. A caller
        * that runs the scan under -capture- passes -deferfail-: it gets rc 0
        * and r(save_failed), reprints the note, and stops itself. Without
        * that, its -capture- would read the 603 as a walk that failed --
        * datalib list ran such a scan again to show the error, reading the
        * whole library a second time.
        if (`_nosave' & "`deferfail'"=="") {
            exit `=cond(`_svrc', `_svrc', 603)'
        }
    }
    else if "`savenote'" != "" {
        * For callers that ran -scan- under -capture-: they pass the r() the
        * scan returned and the note is printed by the same routine, so a
        * direct call and a captured one say the same words.
        _dtlb_catalog_savenote, root(`"`path'"') savedlib(`savedlib')    ///
            savedlocal(`savedlocal') markerfile(`markerfile')            ///
            notalib(`notalib') saverc(`saverc') librc(`librc')           ///
            locrc(`locrc') libcsv(`"`libcsv'"') loccsv(`"`loccsv'"')     ///
            unsaved(`"`unsaved'"') sharedwith(`"`sharedwith'"')          ///
            libstep(`"`libstep'"') locstep(`"`locstep'"')                ///
            refused(`refused') keptn(`keptn') savefail(`savefail')
    }
    else if "`sidecar'" != "" {
        * The sidecar of a saved catalogue, read (2.2.0): every field in r(),
        * named by its path with "_" between levels -- r(walk_id),
        * r(library_root), r(file_rows) -- and r(found). For the readers to
        * come (plan phase E) and for the tests.
        _dtlb_catalog_sidecar, file(`"`path'"')
        return add
    }
    else if "`indexsave'" != "" {
        * The index datalib_index has in memory, saved beside the library and
        * per user, each copy with its sidecar and a history row (2.2.0, plan
        * phase D), then the note saying where each went.
        _dtlb_catalog_indexsave, root(`"`root'"') path(`"`path'"')            ///
            maxdepth(`maxdepth') maxnodes(`maxnodes') pattern(`"`pattern'"') ///
            sizes(`sizes') dirs(`dirs') complete(`complete')                 ///
            stoppedby(`"`stoppedby'"') nnodes(`nnodes') nfiles(`nfiles')     ///
            ndirs(`ndirs') bytes(`bytes') seconds(`"`seconds'"')             ///
            saving(`"`saving'"') `replace'
        * Read into locals FIRST: -return add- leaves r() empty, so the note
        * below would be handed blanks (found by the first smoke run).
        foreach _s in saved_lib saved_local saved_csv lib_rc loc_rc csv_rc ///
                      not_a_library marker_file partial {
            local _i_`_s' = r(`_s')
        }
        foreach _s in libcsv loccsv csvfile name lib_step loc_step {
            local _i_`_s' `"`r(`_s')'"'
        }
        return add
        _dtlb_catalog_indexnote, root(`"`root'"') libcsv(`"`_i_libcsv'"')    ///
            loccsv(`"`_i_loccsv'"') csvfile(`"`_i_csvfile'"')               ///
            savedlib(`_i_saved_lib') savedlocal(`_i_saved_local')            ///
            savedcsv(`_i_saved_csv') librc(`_i_lib_rc') locrc(`_i_loc_rc')   ///
            csvrc(`_i_csv_rc') notalib(`_i_not_a_library')                   ///
            markerfile(`_i_marker_file') partial(`_i_partial')              ///
            stoppedby(`"`stoppedby'"') name(`"`_i_name'"')                   ///
            libstep(`"`_i_lib_step'"') locstep(`"`_i_loc_step'"')
    }
    else if "`indexlast'" != "" {
        * The seconds per folder of the last walk of this path, for the
        * opening estimate of the next (2.2.0).
        _dtlb_catalog_indexlast, root(`"`root'"') path(`"`path'"')
        return add
    }
    else if "`read'" != "" {
        * The saved catalogue as the data in memory, for -datalib catalog-
        * (2.2.0, plan section 6.2). Says nothing; the caller words it.
        _dtlb_catalog_read, root(`"`root'"') using(`"`using'"') ///
            country(`"`country'"') `scanned'
        return add
    }
    else if "`indexread'" != "" {
        * A saved index as the data in memory, for -datalib, index use-.
        _dtlb_catalog_indexread, root(`"`root'"') path(`"`path'"') ///
            using(`"`using'"')
        return add
    }
    else if "`load'" != "" {
        _dtlb_catalog_load, root("`path'")
        return scalar loaded   = r(loaded)
        return scalar age_days = r(age_days)
        * Compound quotes, not = r(source). Kept alongside stamp so the
        * two are read the same way.
        return local  source   `"`r(source)'"'
        return local  stamp    `"`r(stamp)'"'
        return local  refused_csv `"`r(refused_csv)'"'
        return local  refused_yml `"`r(refused_yml)'"'
        return local  refused_why `"`r(refused_why)'"'
    }
    else if "`registry'" != "" {
        _dtlb_catalog_registry
        return scalar n_libs = r(n_libs)
        return local  dir    `"`r(dir)'"'
        return scalar n_files = r(n_files)
        return local  olddir `"`r(olddir)'"'
        return scalar n_oldfiles = r(n_oldfiles)
    }
    else if "`clearcache'" != "" {
        _dtlb_catalog_clearcache
        return scalar n_erased = r(n_erased)
        return local  dir      `"`r(dir)'"'
        return local  olddir   `"`r(olddir)'"'
    }
    else if "`cachedir'" != "" {
        * Where the per-user copies go, and which setting chose it (2.2.0).
        * Asked by -datalib config, list- and by the tests; touches no file
        * but the configuration it reads.
        _dtlb_catalog_cachehome, cfgfile(`"`cfgfile'"')
        return local dir     `"`r(dir)'"'
        return local src     "`r(src)'"
        return local cfgfile `"`r(cfgfile)'"'
        return local olddir  `"`r(olddir)'"'
    }
    else if "`list'" != "" {
        if "`catalog'" != "" {
            _dtlb_catalog_list_api, catalog(`catalog') country("`country'") ///
                year(`year') survey("`survey'") sk(`"`sk'"') `all'          ///
                max_rows(`max_rows') ps(`ps') startpage(`startpage')        ///
                registryhome(`"`registryhome'"') `nofetch'
            return scalar rows_found           = r(rows_found)
            return scalar rows_returned        = r(rows_returned)
            return scalar pages_fetched        = r(pages_fetched)
            return scalar more_pages_available = r(more_pages_available)
            return scalar status_code          = r(status_code)
            return local  api_url              `"`r(api_url)'"'
            return scalar N                    = r(rows_returned)
        }
        else {
            _dtlb_catalog_list, country("`country'") year(`year') survey("`survey'")
            return scalar N = r(N)
        }
    }
    else if "`files'" != "" {
        if "`catalog'" == "" {
            display as error "files requires catalog(<short>) — it queries a remote NADA catalog"
            exit 198
        }
        _dtlb_catalog_files, catalog(`catalog') country("`country'")     ///
            year(`year') survey("`survey'") version("`version'")         ///
            adaptation("`adaptation'") aversion("`aversion'")            ///
            idno(`"`idno'"') registryhome(`"`registryhome'"') `nofetch'
        return add
    }
    else if "`resources'" != "" {
        if "`catalog'" == "" {
            display as error "resources requires catalog(<short>) — it queries a remote NADA catalog"
            exit 198
        }
        _dtlb_catalog_resources, catalog(`catalog') country("`country'")  ///
            year(`year') survey("`survey'") version("`version'")          ///
            adaptation("`adaptation'") aversion("`aversion'")             ///
            idno(`"`idno'"') registryhome(`"`registryhome'"') `nofetch'
        return add
    }
    else if "`study'" != "" {
        if "`catalog'" == "" {
            display as error "study requires catalog(<short>) — it queries a remote NADA catalog"
            exit 198
        }
        _dtlb_catalog_study, catalog(`catalog') country("`country'")      ///
            year(`year') survey("`survey'") version("`version'")          ///
            adaptation("`adaptation'") aversion("`aversion'")             ///
            idno(`"`idno'"') saving(`"`saving'"')                         ///
            metaformat(`"`metaformat'"') `replace'                        ///
            registryhome(`"`registryhome'"') `nofetch'
        return add
    }
    else if "`variables'" != "" {
        if "`catalog'" == "" {
            display as error "variables requires catalog(<short>)"
            exit 198
        }
        _dtlb_catalog_variables, catalog(`catalog') country("`country'")  ///
            year(`year') survey("`survey'") version("`version'")          ///
            adaptation("`adaptation'") aversion("`aversion'")             ///
            idno(`"`idno'"') fid(`"`fid'"')                               ///
            registryhome(`"`registryhome'"') `nofetch'
        return add
    }
    else if "`vardetail'" != "" {
        if "`catalog'" == "" {
            display as error "vardetail requires catalog(<short>)"
            exit 198
        }
        _dtlb_catalog_variable, catalog(`catalog') idno(`"`idno'"')       ///
            vid(`"`vid'"') registryhome(`"`registryhome'"') `nofetch'
        return add
    }
    else if "`clear'" != "" {
        capture frame drop dtlb_catalog
        capture frame drop dtlb_apicatalog
        capture frame drop dtlb_files
        capture frame drop dtlb_docs
        capture frame drop dtlb_study
        capture frame drop dtlb_vars
        capture frame drop dtlb_var
    }
end


*===============================================================================
* _dtlb_catalog_resources : NADA resources endpoint for one survey
*
* THIS IS THE ONLY ENDPOINT IN THE WHOLE API THAT SERVES A WORKING DOWNLOAD.
* data_files carries no url, no size and no MIME type; resources carries all
* three, absolute and unauthenticated. Verified 2026-08-16 against
* catalog.ihsn.org: BRA_2025_WBES_v01_M resource 110464 returns HTTP 200,
* content-disposition attachment, content-type application/octet-stream, and
* exactly the 1,083,638 bytes it declares -- fetched by plain Stata -copy-,
* magic bytes %PDF. So the URLs in this frame are live download links, not
* record-page links.
*
* Envelope: {"status":..,"total":N,"resources":[ {...}, ... ]} -- a real ARRAY
* here, unlike data_files, which is a map keyed by file id.
*===============================================================================
program define _dtlb_catalog_resources, rclass
    version 16
    syntax , catalog(string) [country(string) year(integer 0) survey(string) ///
        version(string) adaptation(string) aversion(string) idno(string) ///
        registryhome(string) NOFETch]

    // Same tolerant identifier handling as -files-: parse when the grammar
    // recognises it, otherwise take the caller's string. Most real catalogue
    // identifiers do not satisfy datalib's grammar.
    if `"`idno'"' != "" {
        capture _dtlb_idno, parse(`"`idno'"')
        if _rc == 0  local IDNO "`r(idno)'"
        else         local IDNO `"`idno'"'
    }
    else {
        if "`country'" == "" | `year' == 0 | "`survey'" == "" {
            display as error "resources needs idno() or the country() year() survey() triple"
            exit 198
        }
        if "`version'" == "" local version "v01"
        _dtlb_idno, country(`country') year(`year') survey(`survey') ///
            version(`version') adaptation(`adaptation') aversion(`aversion')
        local IDNO "`r(idno)'"
    }

    _dtlb_catalogregistry, get(`catalog') registryhome(`"`registryhome'"') `nofetch'
    local base  `"`r(base_url)'"'
    local auth  "`r(auth_type)'"
    local short "`r(short)'"

    __dtlb_api_read using `"`base'/catalog/`IDNO'/resources"', auth_type(`auth') ///
        query(format=json)
    local status = r(status_code)
    local body   `"`r(body_path)'"'
    local apiurl `"`r(url)'"'

    if `status' == 0 {
        display as error `"cannot reach catalog '`short'' at `base' (transport failure, rc=`r(rc)')"'
        exit 677
    }
    // 400 IS THIS API'S NOT-FOUND, not 404. Measured: an unknown identifier
    // returns HTTP 400 with {"status":"failed","message":"IDNO-NOT-FOUND"},
    // so mapping only 404 sent every mistyped idno to transport_failed (677)
    // -- an error that says the network broke when the record simply is not
    // there.
    if `status' == 404 | `status' == 400 {
        display as error `"survey `IDNO' not found in catalog '`short''"'
        exit 601
    }
    if `status' >= 400 {
        display as error `"catalog '`short'' returned HTTP `status' for resources/`IDNO'"'
        exit 677
    }

    tempfile objlist
    __dtlb_json split, file(`"`body'"') array(resources) saving(`"`objlist'"')
    local n_res = r(n)
    capture erase `"`body'"'

    capture frame drop dtlb_docs
    frame create dtlb_docs                                            ///
        double resource_id  str60 dctype     str100 dcformat          ///
        double filesize     str244 title     str244 filename          ///
        str244 url

    local total_bytes = 0
    local i = 0

    if `n_res' > 0 {
        tempname fh
        file open `fh' using `"`objlist'"', read text
        file read `fh' line
        local eof = r(eof)
        while `eof' == 0 {
            local obj `"`macval(line)'"'
            if strtrim(`"`obj'"') != "" {
                local ++i
                local _rid  = .
                local _typ  ""
                local _fmt  ""
                local _size = .
                local _ttl  ""
                local _fn   ""
                local _url  ""
                if ustrregexm(`"`obj'"', `""resource_id"[ ]*:[ ]*"?([0-9]+)"')  local _rid  = real(ustrregexs(1))
                if ustrregexm(`"`obj'"', `""dctype"[ ]*:[ ]*"([^"]*)""')        local _typ  = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""dcformat"[ ]*:[ ]*"([^"]*)""')      local _fmt  = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""filesize"[ ]*:[ ]*"?([0-9]+)"')     local _size = real(ustrregexs(1))
                if ustrregexm(`"`obj'"', `""title"[ ]*:[ ]*"([^"]*)""')         local _ttl  = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""filename"[ ]*:[ ]*"([^"]*)""')      local _fn   = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""url"[ ]*:[ ]*"([^"]*)""')           local _url  = ustrregexs(1)

                // JSON escapes forward slashes, and NADA does it EVERYWHERE,
                // not only in urls: dctype arrives as "Document, Questionnaire
                // [doc\/qst]" and printed as `doc\/qst' until this covered
                // every field rather than just the url.
                local _url = subinstr(`"`_url'"', "\/", "/", .)
                local _typ = subinstr(`"`_typ'"', "\/", "/", .)
                local _fmt = subinstr(`"`_fmt'"', "\/", "/", .)
                local _ttl = subinstr(`"`_ttl'"', "\/", "/", .)
                local _fn  = subinstr(`"`_fn'"',  "\/", "/", .)

                local _typ = substr(`"`_typ'"', 1, 60)
                local _fmt = substr(`"`_fmt'"', 1, 100)
                local _ttl = substr(`"`_ttl'"', 1, 244)
                local _fn  = substr(`"`_fn'"',  1, 244)
                local _url = substr(`"`_url'"', 1, 244)

                frame post dtlb_docs (`_rid') (`"`_typ'"') (`"`_fmt'"')  ///
                    (`_size') (`"`_ttl'"') (`"`_fn'"') (`"`_url'"')

                if `_size' < . local total_bytes = `total_bytes' + `_size'

                // EVERY resource is mirrored into r(), not just the first five.
                // The D-4 cap exists because a file list can run to hundreds;
                // a documentation list is a handful (3 for BRA_2025_WBES), and
                // the caller asked to be able to script over all of them.
                if `i' <= 50 {
                    local r`i'_title `"`_ttl'"'
                    local r`i'_type  `"`_typ'"'
                    local r`i'_fmt   `"`_fmt'"'
                    local r`i'_file  `"`_fn'"'
                    local r`i'_url   `"`_url'"'
                    local r`i'_size  = `_size'
                    local allnames `"`allnames' "`_fn'""'
                }
            }
            file read `fh' line
            local eof = r(eof)
        }
        file close `fh'
    }

    display as text "`IDNO': " as result `i' as text " resource(s) in frame dtlb_docs"

    return local  web_base     `"`=subinstr(`"`base'"', "/api", "", .)'"'
    return local  frame        "dtlb_docs"
    return local  idno         "`IDNO'"
    return scalar n_resources  = `i'
    return scalar total_bytes  = `total_bytes'
    return scalar status_code  = `status'
    return local  api_url      `"`apiurl'"'
    return local  filenames    `"`allnames'"'
    forvalues k = 1/`=min(`i', 50)' {
        return local res_`k'_title    `"`r`k'_title'"'
        return local res_`k'_type     `"`r`k'_type'"'
        return local res_`k'_format   `"`r`k'_fmt'"'
        return local res_`k'_filename `"`r`k'_file'"'
        return local res_`k'_url      `"`r`k'_url'"'
        return scalar res_`k'_size    = `r`k'_size'
    }
end


*===============================================================================
* _dtlb_catalog_scan : walk tree, build frame
*===============================================================================
program define _dtlb_catalog_scan, rclass
    version 16
    syntax [, path(string)]

    // Resolve path
    if "`path'" == "" {
        if "${datalib}" == "" {
            display as error "neither path() nor \${datalib} is set"
            exit 198
        }
        local path "${datalib}"
    }
    // Normalise backslashes so dir-listing works cross-platform
    local path = subinstr("`path'", "\", "/", .)
    // Probe directory by listing it; missing dir -> error from `: dir`
    capture local _probe : dir "`path'" dirs "*"
    if _rc {
        display as error "datalib path does not exist or is not a directory: `path'"
        exit 601
    }

    * YAML CAPABILITY, WITH A VERSION FLOOR. -capture which yaml_read- asks
    * whether a file exists, and answers "yes, works" for a yaml too old to
    * mean what this code says. Measured: against 1.9.2 the 2.x frame() calls
    * return rc 0, leave producer and license empty, and put every value in
    * the file into the modules column. That reached the shared catalogue.
    * A plausible wrong value is worse than an absent one, so the degradation
    * path -- which already existed and already said the right thing -- is now
    * actually reachable. See __dtlb_yamlver.
    * Read into locals by MACRO EXPANSION, not inline evaluation. An
    * -= cond(...)- assignment is an expression, and an expression is
    * terminated by the first closing quote it meets -- which is how the
    * version came out empty here while the floor beside it came out right.
    * The same trap is recorded at _dtlb_catalog_readstamp.
    capture __dtlb_yamlver
    local _yrc = _rc
    local has_yaml_lib = 0
    local _yamlfound   = 0
    local _yamlver     ""
    local _yamlfloor   "2.0.0"
    if (`_yrc' == 0) {
        local _yamlfound = r(found)
        local _yamlver  `"`r(version)'"'
        local _yamlfloor `"`r(floor)'"'
        local has_yaml_lib = (r(usable) == 1)
    }
    * FASTREAD FROM yaml 3.0.0. From 3.0.0, -yaml read, fastread- is the
    * default parser written in Mata: the same variables, keys and rows, so
    * -yaml get- and -yaml list- read its frame as they read the default
    * one, and no line is expanded as a Stata macro. Before 3.0.0 fastread had
    * its own layout, which -yaml get- and -yaml list- do not read: under
    * the -capture- below they would return empty values, not an error. So
    * fastread is used only from 3.0.0; an older yaml (>= 2.0.0) keeps the
    * default parser.
    local yaml_fast = 0
    if (`has_yaml_lib') {
        capture __dtlb_yamlver, floor("3.0.0")
        if (_rc == 0) local yaml_fast = (r(usable) == 1)
    }
    * $dtlb_test_yaml_nofast (tests only): use the default parser even with
    * yaml >= 3.0.0, so QA can compare the two readings of the same tree.
    if ("$dtlb_test_yaml_nofast" != "") local yaml_fast = 0
    local _fastopt = cond(`yaml_fast', "fast", "")

    // (Re-)create frame
    capture frame drop dtlb_catalog
    * RELPATH IS THE ROW'S ADDRESS; PATH IS THIS MACHINE'S SPELLING OF IT
    * (2.1.2). The shared catalog.csv used to carry the absolute path of the
    * machine that scanned last, so on any machine reaching the library by
    * another drive letter it pointed nowhere, and the loader's prefix check
    * threw the file away and rescanned -- silently, at the full cost the cache
    * exists to avoid. relpath (<CCC>/<survey>/<vintage>, as stored on disk) is
    * what is written; path is rebuilt in memory from the root this machine
    * used, so every consumer that reads path keeps working. Both strL: a deep
    * vintage under a long root was cut at 244 characters.
    frame create dtlb_catalog                                       ///
        str3 country     int year      str10 survey                 ///
        str3 version     str10 kind    str10 adaptation             ///
        str3 aversion    strL path     strL relpath                 ///
        byte has_yaml    str80 producer str10 license               ///
        str120 modules   str32 library

    // Which library a row came from. One scan fills one value, so today the
    // library axis has a single column -- but an operator with several
    // configured roots is exactly the case a country-by-library view exists
    // for, and a column nobody adds until several exist is a column nobody
    // adds in time. Derived from the root's own folder name.
    //
    // NOT THE SIDECAR'S library: name (#226). That one is the name the
    // scanning user's configuration gives the root (_dtlb_catalog_libname:
    // "main" for L:/datalib, say), empty when no libraries: entry names it.
    // This column is the folder ("datalib"), the same for every user. The
    // Python leg reads both by name, so the help says which is which rather
    // than either being renamed.
    local libname = subinstr(`"`path'"', "\", "/", .)
    if (substr("`libname'", -1, 1)=="/") local libname = substr("`libname'", 1, length("`libname'")-1)
    local libname = substr("`libname'", strrpos("`libname'", "/")+1, .)
    if ("`libname'"=="") local libname "datalib"

    local n_versions    = 0
    local n_masters     = 0
    local n_adaptations = 0

    // ----- walk: country -> survey -> version ----------------------
    // -respectcase- (#159): the names as stored, so the path column holds the
    // folders' real spelling rather than Windows' lowercased one. Safe with
    // "*"; every test below uppercases before matching.
    local countries : dir "`path'" dirs "*", respectcase
    foreach c of local countries {
        // ISO3 must be three letters. Match case-INSENSITIVELY: Stata's
        // -: dir- extended macro function lowercases directory names on
        // Windows, so a tree containing BRA/ IND/ came back as "bra" "ind"
        // and the old uppercase-only test skipped every country, making the
        // scan silently return 0 rows on Windows. On Linux and macOS -: dir-
        // preserves the real case, so the old test happened to work there.
        //
        // Two distinct values are needed from here on:
        //   `c'   the name AS RETURNED -- used for filesystem paths, which
        //         matters on case-sensitive filesystems
        //   `cup' the canonical uppercase ISO3 -- used for matching and for
        //         what is stored in the catalog frame
        local cup = upper("`c'")
        if !regexm("`cup'", "^[A-Z][A-Z][A-Z]$") continue

        local cdir "`path'/`c'"
        local surveys : dir "`cdir'" dirs "*", respectcase
        foreach s of local surveys {
            // survey folder: CCC_YYYY_SSSS. The CANONICAL case is uppercase
            // (see internal/demo_test_fixture_protocol.md section 6), but the
            // match is case-INSENSITIVE, exactly as the country folder above
            // already is: it uppercases before matching rather than demanding a
            // case on disk.
            //
            // This is not politeness. Until 2026-08-08 this regex required
            // lowercase while _dtlb_load.ado:436,443 built the path it loads
            // from the caller's country/survey with uppercase _M and _A
            // literals. Loader wanted uppercase, scanner demanded lowercase,
            // and the two only ever coexisted because every recorded gate run
            // is on Windows, whose filesystem is case-insensitive. Requiring
            // uppercase instead of tolerating both would have fixed the
            // disagreement while making every EXISTING lowercase archive on a
            // user's disk invisible to the scanner.
            local sup = upper("`s'")
            if !regexm("`sup'", "^[A-Z][A-Z][A-Z]_[0-9][0-9][0-9][0-9]_[A-Z0-9]+$") continue

            local sdir "`cdir'/`s'"
            local versions : dir "`sdir'" dirs "*", respectcase
            foreach v of local versions {
                _dtlb_catalog_parse_version, name("`v'") country("`cup'")
                if `r(parsed)' == 0 continue

                local _kind       = "`r(kind)'"
                local _year       = `r(year)'
                local _survey     = "`r(survey)'"
                local _version    = "`r(version)'"
                local _aversion   = "`r(aversion)'"
                local _adaptation = "`r(adaptation)'"

                local vdir "`sdir'/`v'"

                // YAML detection (master folders only)
                local has_yaml = 0
                local _producer ""
                local _license ""
                local _modules ""
                if "`_kind'" == "master" {
                    capture confirm file "`vdir'/datalib.yaml"
                    if _rc == 0 {
                        local has_yaml = 1
                        if `has_yaml_lib' {
                            capture _dtlb_catalog_read_yaml, file("`vdir'/datalib.yaml") `_fastopt'
                            if _rc == 0 {
                                local _producer "`r(producer)'"
                                local _license  "`r(license)'"
                                local _modules  "`r(modules)'"
                            }
                        }
                    }
                }

                // Append row
                frame dtlb_catalog {
                    local newrow = _N + 1
                    set obs `newrow'
                    replace country     = "`cup'"         in `newrow'
                    replace year        = `_year'         in `newrow'
                    replace survey      = "`_survey'"     in `newrow'
                    replace version     = "`_version'"    in `newrow'
                    replace kind        = "`_kind'"       in `newrow'
                    replace adaptation  = "`_adaptation'" in `newrow'
                    replace aversion    = "`_aversion'"   in `newrow'
                    replace path        = "`vdir'"        in `newrow'
                    replace relpath     = "`c'/`s'/`v'"   in `newrow'
                    replace has_yaml    = `has_yaml'      in `newrow'
                    replace producer    = "`_producer'"   in `newrow'
                    replace license     = "`_license'"    in `newrow'
                    replace modules     = "`_modules'"    in `newrow'
                    replace library     = "`libname'"    in `newrow'
                }

                local ++n_versions
                if "`_kind'" == "master" local ++n_masters
                else                     local ++n_adaptations
            }
        }
    }

    // Sort frame
    frame dtlb_catalog: sort country year survey version kind aversion

    display as text "Scanned: " as result `n_versions' as text " version dirs (" ///
        as result `n_masters' as text " master, " ///
        as result `n_adaptations' as text " adaptation)"
    if `has_yaml_lib' == 0 {
        * THREE reasons, three fixes, three sentences. "Not installed" is a
        * missing optional dependency. "No readable stamp" is one that may be
        * fine and cannot be shown to be, so it is not trusted. "Too old" is
        * one that would have answered, and answered wrongly, and there the
        * number is what the reader needs in order to act. Collapsing any two
        * of them produces a note with a hole in it, which is how this block
        * came to print "yaml  is older than 2.0.0" in the first place.
        if (`_yamlfound' == 0) {
            display as text "  note: yaml is not on the ado-path; YAML metadata not parsed."
            display as text "        net install yaml, from(https://raw.githubusercontent.com/jpazvd/yaml/main/src/)"
        }
        else if (`"`_yamlver'"'=="unknown" | `"`_yamlver'"'=="") {
            display as text "  note: a yaml is installed but carries no version stamp this can read,"
            display as text "        so it is not trusted to parse metadata. datalib needs `_yamlfloor' or"
            display as text "        newer. Reinstall a known copy with:"
            display as text "        net install yaml, from(https://raw.githubusercontent.com/jpazvd/yaml/main/src/) replace"
        }
        else {
            display as text "  note: yaml `_yamlver' is older than `_yamlfloor'; YAML metadata not parsed."
            display as text "        It would answer, and answer wrongly -- producer, license and"
            display as text "        modules would be recorded blank or garbled. Upgrade with:"
            display as text "        net install yaml, from(https://raw.githubusercontent.com/jpazvd/yaml/main/src/) replace"
        }
    }

    return scalar n_versions    = `n_versions'
    return scalar n_masters     = `n_masters'
    return scalar n_adaptations = `n_adaptations'
    return scalar yaml_fastread = `yaml_fast'
    return local  path          = "`path'"
end


*===============================================================================
* _dtlb_catalog_parse_version : parse a CCC_YYYY_SSSS_vNN_M[_vNN_A_HHHH] folder name
*===============================================================================
program define _dtlb_catalog_parse_version, rclass
    version 16
    syntax , name(string) country(string)

    // Match case-INSENSITIVELY by uppercasing both the name and the country
    // prefix. The canonical case on disk is uppercase except the module token
    // (which does not appear in a FOLDER name, only in a file name), but a
    // legacy lowercase archive must still parse -- see the note at the survey
    // -foreach- above.
    local ccc  = upper("`country'")
    local name = upper("`name'")

    // Adaptation: CCC_YYYY_SSSS_vNN_M_vNN_A_HHHH
    if regexm("`name'", ///
        "^`ccc'_([0-9][0-9][0-9][0-9])_([A-Z0-9]+)_V([0-9][0-9])_M_V([0-9][0-9])_A_([A-Z0-9]+)$") ///
    {
        // Capture regex groups before issuing return statements
        local _y  = real(regexs(1))
        local _s  = upper(regexs(2))
        local _v  = "v" + regexs(3)
        local _av = "v" + regexs(4)
        local _h  = upper(regexs(5))

        return scalar parsed     = 1
        return local  kind       = "adaptation"
        return scalar year       = `_y'
        return local  survey     = "`_s'"
        return local  version    = "`_v'"
        return local  aversion   = "`_av'"
        return local  adaptation = "`_h'"
        exit
    }

    // Master: CCC_YYYY_SSSS_vNN_M
    if regexm("`name'", ///
        "^`ccc'_([0-9][0-9][0-9][0-9])_([A-Z0-9]+)_V([0-9][0-9])_M$") ///
    {
        local _y = real(regexs(1))
        local _s = upper(regexs(2))
        local _v = "v" + regexs(3)

        return scalar parsed     = 1
        return local  kind       = "master"
        return scalar year       = `_y'
        return local  survey     = "`_s'"
        return local  version    = "`_v'"
        return local  aversion   = ""
        return local  adaptation = ""
        exit
    }

    return scalar parsed = 0
end


*===============================================================================
* _dtlb_catalog_read_yaml : extract producer/license/modules from a datalib.yaml
*===============================================================================
program define _dtlb_catalog_read_yaml, rclass
    version 16
    syntax , file(string) [FAST]

    // yaml_read prefixes frame names with `yaml_` if not already present;
    // we pass the raw stem and address the prefixed name when dropping.
    local frame_stem "dtlb_tmp"
    local frame_actual "yaml_`frame_stem'"

    // -fast- (set by the caller only for yaml >= 3.0.0): the Mata parser,
    // whose frame is the default parser's, row for row.
    local _fr = cond("`fast'" != "", "fastread", "")
    capture frame drop `frame_actual'
    capture quietly yaml read using "`file'", frame(`frame_stem') replace `_fr'
    if _rc {
        return local producer = ""
        return local license  = ""
        return local modules  = ""
        exit 0
    }

    local _producer ""
    local _license  ""
    local _modules  ""

    capture quietly yaml get producer, frame(`frame_stem')
    if _rc == 0 local _producer = "`r(value)'"

    capture quietly yaml get license, frame(`frame_stem')
    if _rc == 0 local _license = "`r(value)'"

    capture quietly yaml list modules, frame(`frame_stem')
    if _rc == 0 local _modules = "`r(values)'"

    capture frame drop `frame_actual'

    return local producer = "`_producer'"
    return local license  = "`_license'"
    return local modules  = "`_modules'"
end


*===============================================================================
* _dtlb_catalog_list : print rows from the frame, optionally filtered
*===============================================================================
program define _dtlb_catalog_list, rclass
    version 16
    syntax [, country(string) year(integer 0) survey(string)]

    // Capture caller's frame so we restore it on exit
    local original_frame = c(frame)

    // Confirm frame exists
    capture frame change dtlb_catalog
    if _rc {
        display as error "catalog frame not built — run _dtlb_catalog, scan first"
        exit 198
    }

    // Build filter
    local conds ""
    if "`country'" != "" {
        local CC = upper("`country'")
        local conds `"`conds' & country == "`CC'""'
    }
    if `year' != 0 {
        local conds "`conds' & year == `year'"
    }
    if "`survey'" != "" {
        local SS = upper("`survey'")
        local conds `"`conds' & survey == "`SS'""'
    }
    if `"`conds'"' != "" {
        local conds = substr(`"`conds'"', 4, .)
        local where `"if `conds'"'
    }
    else {
        local where ""
    }

    // List
    list country year survey version kind adaptation aversion has_yaml `where', ///
        sepby(country) noobs abbreviate(15)

    quietly count `where'
    return scalar N = r(N)

    // Restore caller's frame
    frame change `original_frame'
end


*===============================================================================
* _dtlb_catalog_list_api : NADA REST search -> frame (NA-5)
*
* Capped pagination: NADA serves at most 100 rows per page (ps=100 — do not
* ask for more). One page is fetched by default; if the catalog reports
* more, r(more_pages_available)=1 and a note tells the user to pass -all-.
* With -all-, pages stream in (progress every 5 pages) up to max_rows(), so
* an unfiltered scan of a 12,826-survey catalog cannot happen by accident.
*===============================================================================
program define _dtlb_catalog_list_api, rclass
    version 16
    // sk() and idno() take -string-, NOT -string asis-. The dispatcher
    // forwards them compound-quoted (sk(`"`sk'"')), and an -asis- option
    // keeps that wrapper verbatim: the receiving local ends up 4 characters
    // longer, holding `"value"' rather than value. Verified — asis gives
    // len 23 for a 19-character idno, plain string gives 19.
    //
    // That broke both paths: an unspecified sk() arrived as a non-empty
    // wrapper that put &sk="" in the query URL, and every idno() failed
    // _dtlb_idno with "cannot parse study identifier", so -files idno()-
    // never worked at all.
    syntax , catalog(string) [country(string) year(integer 0) survey(string) ///
        sk(string) ALL max_rows(integer 5000) ps(integer 100)              ///
        startpage(integer 1) registryhome(string) NOFETch]

    // ----- resolve the catalog --------------------------------------------
    _dtlb_catalogregistry, get(`catalog') registryhome(`"`registryhome'"') `nofetch'
    local base       `"`r(base_url)'"'
    local auth       "`r(auth_type)'"
    local expect_api "`r(api_version)'"
    local short      "`r(short)'"
    local src_label  "api:`short'"

    // ----- opportunistic version probe (session-cached; R-H early signal) --
    capture __dtlb_extensions_probe, host(`"`base'"')
    if _rc == 0 {
        if "`r(nada_api)'" != "" & "`expect_api'" != "" & "`r(nada_api)'" != "`expect_api'" {
            display as text "note: catalog '`short'' reports NADA API `r(nada_api)' " ///
                "(registry expects `expect_api') — update the catalog registry"
        }
    }

    // ----- build the search query -----------------------------------------
    //
    // Every value interpolated here ends up in a URL that __dtlb_api_read
    // hands to curl. Previously only spaces were encoded, so & = # and quotes
    // passed through untouched: country("X&ps=10000") injected a parameter,
    // and quote characters reached the shell command line the transport used
    // to build. Both values are now validated against a whitelist.
    //
    // Whitelist, not percent-encoding, on purpose. These fields hold ISO3
    // codes and survey keywords, which are alphanumeric; a caller passing &
    // or a quote is far more likely to be probing than to be naming a survey,
    // and failing loudly beats silently transforming their input. Space is
    // the one legitimate exception and is encoded.
    // format=json is NOT optional decoration. NADA content-negotiates on the
    // Accept header, and Stata's -copy- transport sends Accept: text/html, so
    // the API answered with its HTML <table> view and HTTP 200. The JSON parser
    // then found no `found' key and no `rows' array, and every live search
    // returned rc 0 with ZERO rows -- silently, because 200 plus a body reads
    // as success. Measured 2026-08-16 against catalog.ihsn.org:
    //     Accept: */*        -> JSON      (what curl sends, so curl worked)
    //     Accept: text/html  -> HTML      (what -copy- sends, so Stata did not)
    //     Accept: text/html + format=json -> JSON
    // Forcing it in the query fixes every transport at once and keeps the pure
    // Stata -copy- path, which sending an Accept header would have cost (headers
    // require the curl fallback).
    // ps IS A PARAMETER, and the old comment claiming NADA caps it at 100 was
    // WRONG. Measured 2026-08-16 against catalog.ihsn.org: ps=200 returned 200
    // rows and ps=500 returned 500. The 100 was our own ceiling, and it was the
    // reason a 179-record search could only ever surface 100 of them.
    local q "format=json&ps=`ps'"
    if "`country'" != "" {
        local ctry = upper(strtrim("`country'"))
        // Same ISO3 rule the scan path already enforces; the REST path
        // skipped it entirely.
        if !ustrregexm("`ctry'", "^[A-Z][A-Z][A-Z]$") {
            display as error "catalog: country() must be a 3-letter ISO code; got '`ctry''"
            exit 198
        }
        local q "`q'&country=`ctry'"
    }
    if `year' != 0 {
        local q "`q'&from=`year'&to=`year'"
    }
    if "`survey'" != "" {
        local sk = strtrim(`"`sk' `=upper(strtrim("`survey'"))'"')
    }
    if `"`sk'"' != "" {
        if !ustrregexm(`"`sk'"', "^[A-Za-z0-9 ._-]*$") {
            display as error "catalog: survey()/sk() may contain only letters, digits, space, dot, underscore and hyphen"
            display as error "  got: `sk'"
            exit 198
        }
        local sk_enc = subinstr(`"`sk'"', " ", "%20", .)
        local q `"`q'&sk=`sk_enc'"'
    }

    // ----- (re)create the frame: rebuild, not append -----------------------
    //
    // A SEPARATE FRAME FROM THE LOCAL SCAN, AND THE NAME SAYS SO.
    //
    // Both halves of this command build a catalogue, but not the same one, and
    // not with the same shape: the scan at :380 creates 14 columns describing
    // directories that exist on disk, and this creates 19 -- the same 14 plus
    // idno, title, source, library and url -- describing records on a remote
    // deployment, with `path' empty because there is no local file.
    //
    // They used to share the name `dtlb_catalog'. Two things followed, both
    // silent. datalib_browse reuses whatever frame it finds
    // (datalib_browse.ado:48-52 rescans only when the frame is MISSING, or
    // rescan/library() was given), so one `nada list' left it rendering cloud
    // records as the user's archive, offering DATA/CODE/DOC links the local
    // loader must refuse. And the drop below runs BEFORE the first request, so
    // a failed fetch destroyed a completed local scan.
    //
    // Separate names close both by construction rather than by guard: browse
    // cannot see this frame, and a failed fetch can only cost the previous
    // remote result.
    capture frame drop dtlb_apicatalog
    frame create dtlb_apicatalog                                       ///
        str3 country     int year      str10 survey                 ///
        str3 version     str10 kind    str10 adaptation             ///
        str3 aversion    str244 path   byte has_yaml                ///
        str80 producer   str10 license str120 modules               ///
        str120 idno      str244 title  str12 source                 ///
        str32 library    str244 url

    // ----- page loop --------------------------------------------------------
    // START AT THE REQUESTED PAGE. Without startpage() the loop always began at
    // page 1, so there was no way to ask the catalogue for page 2 -- display
    // paging could only ever move around inside whatever the first fetch
    // happened to bring back.
    local page          = `startpage'
    local rows_returned = 0
    local pages_fetched = 0
    local rows_found    = .
    local pages_total   = .
    local last_status   = .
    local api_url_1     ""
    local keep_going    = 1

    while `keep_going' {
        __dtlb_api_read using `"`base'/catalog/search"', auth_type(`auth') ///
            query(`"`q'&page=`page'"')
        local status = r(status_code)
        local body   `"`r(body_path)'"'
        if `page' == 1 local api_url_1 `"`r(url)'"'
        local last_status = `status'

        if `status' == 0 {
            display as error `"cannot reach catalog '`short'' at `base' (transport failure, rc=`r(rc)')"'
            exit 677
        }
        if `status' == 404 {
            display as error `"search endpoint not found at `base' — wrong base_url or unsupported NADA version"'
            exit 601
        }
        if `status' >= 400 {
            display as error `"catalog '`short'' returned HTTP `status' for the search request"'
            exit 677
        }

        // total on the FIRST FETCH, not on page 1. With startpage() the loop may
        // legitimately begin at page 3, and keying this on `page'==1 meant
        // rows_found stayed missing for every page but the first -- which is
        // what made "Page 3/4" impossible to compute.
        if `pages_fetched' == 0 {
            // READ found AS A STRING, NOT AS A NUMBER. Deployments disagree
            // about whether their counts are quoted:
            //     ihsn   "found":13027     bare number
            //     erf    "found":"209"     quoted string
            //     fao, india               quoted too
            // -number- mode requires a digit straight after the colon, so on
            // three of the four registered catalogues it matched nothing,
            // rows_found stayed 0, and the pager computed one page for a
            // 1,748-record result. Reading as a string and converting handles
            // both, and is the same fix the study envelope already needed for
            // varcount.
            capture __dtlb_json scalar, file(`"`body'"') key(found)
            if _rc == 0 & r(found) == 1 local rows_found = real(`"`r(value)'"')
            if `rows_found' >= . local rows_found = 0
            local pages_total = max(1, ceil(`rows_found' / `ps'))
        }

        // split this page's rows and stream them into the frame
        tempfile objlist
        __dtlb_json split, file(`"`body'"') array(rows) saving(`"`objlist'"')
        local n_page = r(n)
        capture erase `"`body'"'

        if `n_page' > 0 {
            tempname fh
            file open `fh' using `"`objlist'"', read text
            file read `fh' line
            local eof = r(eof)
            while `eof' == 0 {
                local obj `"`macval(line)'"'
                if strtrim(`"`obj'"') != "" & `rows_returned' < `max_rows' {
                    // per-row fields (contract pinned by the api fixtures)
                    local _idno  ""
                    local _title ""
                    local _ystart .
                    if ustrregexm(`"`obj'"', `""idno"[ ]*:[ ]*"([^"]*)""') {
                        local _idno = ustrregexs(1)
                    }
                    // Titles can carry quotes and backticks; the backtick
                    // guard in __dtlb_json_body neutralises the fatal one before
                    // the response ever becomes a macro, so the simple pattern
                    // is safe again here.
                    if ustrregexm(`"`obj'"', `""title"[ ]*:[ ]*"([^"]*)""') {
                        local _title = ustrregexs(1)
                    }
                    if ustrregexm(`"`obj'"', `""year_start"[ ]*:[ ]*"?([0-9]+)"') {
                        local _ystart = real(ustrregexs(1))
                    }
                    // The catalogue's own web page for this record. Carried so
                    // the search display can link a row straight to it: the
                    // record page is where a user reaches the documentation and
                    // the data-access route, neither of which the REST API
                    // exposes.
                    local _url ""
                    if ustrregexm(`"`obj'"', `""url"[ ]*:[ ]*"([^"]*)""') {
                        local _url = ustrregexs(1)
                        local _url = subinstr(`"`_url'"', "\/", "/", .)
                    }
                    local _url = substr(`"`_url'"', 1, 244)

                    // structural fields via the single case-translation funnel
                    local _c ""
                    local _y = .
                    local _s ""
                    local _v ""
                    local _k ""
                    local _a ""
                    local _av ""
                    capture _dtlb_idno, parse(`"`_idno'"')
                    if _rc == 0 {
                        local _c  "`r(country)'"
                        local _y  = r(year)
                        local _s  "`r(survey)'"
                        local _v  "`r(version)'"
                        local _k  "`r(kind)'"
                        local _a  "`r(adaptation)'"
                        local _av "`r(aversion)'"
                        local _idno "`r(idno)'"
                    }
                    else {
                        // The full grammar did not match -- which is the COMMON
                        // case in a real catalogue, not the exception. But the
                        // leading CCC_YYYY is near-universal even when the tail
                        // is not (IRL_1971_PHC_v01_M_v7.5_A_IPUMS), so recover
                        // what is legible rather than showing an empty row and
                        // letting it read as a broken result.
                        if ustrregexm(`"`_idno'"', "^([A-Za-z][A-Za-z][A-Za-z])_([0-9][0-9][0-9][0-9])") {
                            local _c = upper(ustrregexs(1))
                            local _y = real(ustrregexs(2))
                        }
                        // third token, when there is one, is the survey code
                        if ustrregexm(`"`_idno'"', "^[A-Za-z]{3}_[0-9]{4}[^_]*_([A-Za-z0-9-]+)_") {
                            local _s = upper(ustrregexs(1))
                        }
                        if (`_y' >= . & `_ystart' < .) local _y = `_ystart'
                    }

                    // clamp to the frame's column widths (real catalog
                    // titles/idnos can exceed them; truncation beats abort)
                    local _idno  = substr(`"`_idno'"', 1, 120)
                    local _title = substr(`"`_title'"', 1, 244)
                    local _s     = substr("`_s'", 1, 10)

                    frame post dtlb_apicatalog ("`_c'") (`_y') ("`_s'")       ///
                        ("`_v'") ("`_k'") ("`_a'") ("`_av'")               ///
                        ("") (0) ("") ("") ("")                            ///
                        (`"`_idno'"') (`"`_title'"') ("`src_label'") ///
                        ("`src_label'") (`"`_url'"')
                    local ++rows_returned
                }
                file read `fh' line
                local eof = r(eof)
            }
            file close `fh'
        }

        local ++pages_fetched
        if "`all'" != "" & mod(`pages_fetched', 5) == 0 {
            display as text "  page `pages_fetched' / `pages_total', `rows_returned' rows so far"
        }

        // continue?
        local keep_going = 0
        if "`all'" != "" & `page' < `pages_total' & `rows_returned' < `max_rows' {
            local ++page
            local keep_going = 1
        }
    }

    frame dtlb_apicatalog: sort country year survey version kind aversion

    local more = (`pages_fetched' < `pages_total')
    if `more' & "`all'" == "" {
        display as text "note: `rows_found' rows match; page 1 (100 max) fetched — pass -all- for the rest"
    }
    if `more' & "`all'" != "" {
        display as text "note: stopped at max_rows(`max_rows') of `rows_found' matching rows"
    }
    display as text "Catalog '`short'': " as result `rows_returned' as text " rows in frame dtlb_apicatalog"

    return scalar rows_found           = `rows_found'
    return scalar rows_returned        = `rows_returned'
    return scalar pages_fetched        = `pages_fetched'
    return scalar more_pages_available = `more'
    return scalar status_code          = `last_status'
    return local  api_url              `"`api_url_1'"'
end


*===============================================================================
* _dtlb_catalog_files : NADA data_files endpoint for one survey (NA-6)
*
* Returns BOTH shapes (locked decision D-4): frame dtlb_files always holds
* the complete list (file_id, file_name, file_format, file_size,
* description, download_url); r() macros mirror the first <=5 files for the
* common "is there a Stata file and how big" check, plus summary scalars.
*===============================================================================
program define _dtlb_catalog_files, rclass
    version 16
    syntax , catalog(string) [country(string) year(integer 0) survey(string) ///
        version(string) adaptation(string) aversion(string) idno(string) ///
        registryhome(string) NOFETch]

    // ----- resolve the identifier through the case funnel (R-E) ------------
    if `"`idno'"' != "" {
        // PARSE IF POSSIBLE, DO NOT REQUIRE IT. Most identifiers in a real NADA
        // catalogue do not follow datalib's grammar --
        // IRL_1971_PHC_v01_M_v7.5_A_IPUMS, BRA_2003_ICS_v01_M_WB and
        // WLD_2016-2018_FBS-PUF_v01_M are all live records -- and _dtlb_idno
        // rejects every one of them. Requiring the parse made -files- fail with
        // "cannot parse study identifier" on the majority of the catalogue,
        // which also broke the idno link the search display emits.
        //
        // The parse buys the CASE FUNNEL and nothing else here: this endpoint
        // takes the identifier as a path segment. So use the canonical form when
        // the grammar recognises it, and the caller's own string when it does
        // not. An identifier the catalogue served back to us is by construction
        // one the catalogue accepts.
        capture _dtlb_idno, parse(`"`idno'"')
        if _rc == 0  local IDNO "`r(idno)'"
        else         local IDNO `"`idno'"'
    }
    else {
        if "`country'" == "" | `year' == 0 | "`survey'" == "" {
            display as error "files needs idno() or the country() year() survey() triple"
            exit 198
        }
        if "`version'" == "" {
            local version "v01"
            display as text "note: version() omitted — using v01 (most catalog records are v01_M)"
        }
        _dtlb_idno, country(`country') year(`year') survey(`survey') ///
            version(`version') adaptation(`adaptation') aversion(`aversion')
        local IDNO "`r(idno)'"
    }

    // ----- resolve the catalog + fetch --------------------------------------
    _dtlb_catalogregistry, get(`catalog') registryhome(`"`registryhome'"') `nofetch'
    local base  `"`r(base_url)'"'
    local auth  "`r(auth_type)'"
    local short "`r(short)'"

    // format=json for the same reason as the search path above: without it the
    // Accept: text/html that -copy- sends gets NADA's HTML view, not JSON.
    __dtlb_api_read using `"`base'/catalog/data_files/`IDNO'"', auth_type(`auth') ///
        query(format=json)
    local status = r(status_code)
    local body   `"`r(body_path)'"'
    local apiurl `"`r(url)'"'

    if `status' == 0 {
        display as error `"cannot reach catalog '`short'' at `base' (transport failure, rc=`r(rc)')"'
        exit 677
    }
    // 400 IS THIS API'S NOT-FOUND, not 404. Measured: an unknown identifier
    // returns HTTP 400 with {"status":"failed","message":"IDNO-NOT-FOUND"},
    // so mapping only 404 sent every mistyped idno to transport_failed (677)
    // -- an error that says the network broke when the record simply is not
    // there.
    if `status' == 404 | `status' == 400 {
        display as error `"survey `IDNO' not found in catalog '`short''"'
        exit 601
    }
    if `status' >= 400 {
        display as error `"catalog '`short'' returned HTTP `status' for data_files/`IDNO'"'
        exit 677
    }

    // ----- parse the file list ----------------------------------------------
    tempfile objlist
    __dtlb_json split, file(`"`body'"') array(datafiles) saving(`"`objlist'"')
    local n_files = r(n)
    capture erase `"`body'"'

    // FRAME SHAPE FOLLOWS THE REAL ENDPOINT, not the fixture that used to
    // define it. Measured 2026-08-16 against catalog.ihsn.org and
    // microdata.worldbank.org: a data_files member carries id, sid, file_id,
    // file_name, description, case_count, var_count -- and does NOT carry
    // file_format, file_size or download_url. The hand-authored fixture had
    // invented all three, so the suite certified a contract no server serves.
    //
    // file_id is a STRING ("F1"), not a number: it is NADA's within-record
    // handle. The numeric surrogate is `id', kept beside it.
    //
    // file_format / file_size / download_url are KEPT rather than removed:
    // they are absent from the two deployments probed, not forbidden by the
    // API, so a catalogue that does serve them still populates them. They are
    // empty otherwise, and the help says so -- an empty column that is
    // documented as conditional is honest; one documented as always-present
    // is not.
    capture frame drop dtlb_files
    frame create dtlb_files                                          ///
        str20 file_id    double id          double sid               ///
        str244 file_name str60 file_format  double file_size         ///
        str244 description str244 download_url                       ///
        double case_count double var_count

    local total_bytes = 0
    local has_stata   = 0
    local i = 0

    if `n_files' > 0 {
        tempname fh
        file open `fh' using `"`objlist'"', read text
        file read `fh' line
        local eof = r(eof)
        while `eof' == 0 {
            local obj `"`macval(line)'"'
            if strtrim(`"`obj'"') != "" {
                local ++i
                local _fid  ""
                local _id   = .
                local _sid  = .
                local _name ""
                local _fmt  ""
                local _size = .
                local _desc ""
                local _url  ""
                local _cc   = .
                local _vc   = .
                // file_id is quoted text ("F1"); the old numeric-only pattern
                // matched nothing on a real record.
                if ustrregexm(`"`obj'"', `""file_id"[ ]*:[ ]*"([^"]*)""')       local _fid  = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""id"[ ]*:[ ]*"?([0-9]+)"')           local _id   = real(ustrregexs(1))
                // sid is the STUDY id, and it is what the catalogue's own
                // data-dictionary page is keyed on -- so a file row can link to
                // the variables it contains without a second request.
                if ustrregexm(`"`obj'"', `""sid"[ ]*:[ ]*"?([0-9]+)"')          local _sid  = real(ustrregexs(1))
                if ustrregexm(`"`obj'"', `""file_name"[ ]*:[ ]*"([^"]*)""')     local _name = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""file_format"[ ]*:[ ]*"([^"]*)""')   local _fmt  = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""file_size"[ ]*:[ ]*"?([0-9]+)"')    local _size = real(ustrregexs(1))
                if ustrregexm(`"`obj'"', `""description"[ ]*:[ ]*"([^"]*)""')   local _desc = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""download_url"[ ]*:[ ]*"([^"]*)""')  local _url  = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""case_count"[ ]*:[ ]*"?([0-9]+)"')   local _cc   = real(ustrregexs(1))
                if ustrregexm(`"`obj'"', `""var_count"[ ]*:[ ]*"?([0-9]+)"')    local _vc   = real(ustrregexs(1))

                // clamp to the frame's column widths
                local _fid  = substr(`"`_fid'"', 1, 20)
                local _name = substr(`"`_name'"', 1, 244)
                local _fmt  = substr(`"`_fmt'"', 1, 60)
                local _desc = substr(`"`_desc'"', 1, 244)
                local _url  = substr(`"`_url'"', 1, 244)

                frame post dtlb_files (`"`_fid'"') (`_id') (`_sid')        ///
                    (`"`_name'"') (`"`_fmt'"') (`_size') (`"`_desc'"')     ///
                    (`"`_url'"') (`_cc') (`_vc')

                if `_size' < . local total_bytes = `total_bytes' + `_size'
                if strpos(lower(`"`_fmt'"'), "stata") > 0 local has_stata = 1
                if substr(lower(`"`_name'"'), -4, .) == ".dta" local has_stata = 1

                if `i' <= 5 {
                    local f`i'_name `"`_name'"'
                    local f`i'_fmt  `"`_fmt'"'
                    local f`i'_size = `_size'
                }
            }
            file read `fh' line
            local eof = r(eof)
        }
        file close `fh'
    }

    if `i' > 5 {
        display as text "note: `i' files — r() macros carry the first 5; the full list is in frame dtlb_files"
    }
    display as text "`IDNO': " as result `i' as text " file(s) in frame dtlb_files"

    // ----- both return shapes (D-4) -----------------------------------------
    // The web base, so a caller can build a record/dictionary link. The API
    // base ends in /api; the web routes do not use it.
    return local  web_base    `"`=subinstr(`"`base'"', "/api", "", .)'"'
    return local  frame       "dtlb_files"
    return local  idno        "`IDNO'"
    return scalar n_files     = `i'
    return scalar total_bytes = `total_bytes'
    return scalar has_stata   = `has_stata'
    return scalar status_code = `status'
    return local  api_url     `"`apiurl'"'
    forvalues k = 1/`=min(`i', 5)' {
        return local file_`k'_name   `"`f`k'_name'"'
        return local file_`k'_format `"`f`k'_fmt'"'
        return scalar file_`k'_size  = `f`k'_size'
    }
end


*===============================================================================
* _dtlb_catalog_study : the study record -- one survey's descriptive metadata
*
* GET /catalog/<idno>?format=json returns a single `dataset' object, not an
* array, so this reads scalars out of the body rather than splitting rows.
*
* FIRST-OCCURRENCE EXTRACTION IS SAFE HERE, and that is worth stating because
* it would not be in general: the response carries a nested `metadata' block
* that repeats several key names (title among them), but it is the LAST member
* of the object, and every field read below appears before it. Verified
* 2026-08-16 against catalog.ihsn.org.
*
* data_access_type is the field that matters most and the reason this verb
* exists: it is what says whether the microdata can be reached at all, or
* whether a licence stands between the user and the files that `files' lists.
*===============================================================================
program define _dtlb_catalog_study, rclass
    version 16
    syntax , catalog(string) [country(string) year(integer 0) survey(string) ///
        version(string) adaptation(string) aversion(string) idno(string) ///
        saving(string) metaformat(string) replace                        ///
        registryhome(string) NOFETch]

    if `"`idno'"' != "" {
        capture _dtlb_idno, parse(`"`idno'"')
        if _rc == 0  local IDNO "`r(idno)'"
        else         local IDNO `"`idno'"'
    }
    else {
        if "`country'" == "" | `year' == 0 | "`survey'" == "" {
            display as error "study needs idno(), or all three of country() year() survey()"
            exit 198
        }
        if "`version'" == "" local version "v01"
        _dtlb_idno, country(`country') year(`year') survey(`survey') ///
            version(`version') adaptation(`adaptation') aversion(`aversion')
        local IDNO "`r(idno)'"
    }

    _dtlb_catalogregistry, get(`catalog') registryhome(`"`registryhome'"') `nofetch'
    local base  `"`r(base_url)'"'
    local auth  "`r(auth_type)'"
    local short "`r(short)'"

    * ---- saving(): the survey's FULL metadata, as the archive standard -------
    *
    * Three export endpoints, all verified 2026-08-17 against catalog.ihsn.org
    * and all reachable by plain Stata -copy- (they answer the same under
    * Accept: text/html, which is what -copy- sends):
    *
    *   ddi   catalog/ddi/<idno>    114,796 bytes of DDI 2.5 <codeBook> XML --
    *                               the whole study description, every variable,
    *                               every value label. The archive standard NADA
    *                               is built on.
    *   json  catalog/json/<idno>   the same content as JSON
    *   rdf   catalog/rdf/<idno>    1,949 bytes of RDF/XML, for a catalogue
    *                               harvester rather than a reader
    *
    * This is METADATA, not data. It downloads freely even where
    * data_access_type says the microdata does not -- BRA_2025_WBES_v01_M is
    * "remote" and its DDI still comes down unauthenticated.
    if `"`saving'"' != "" {
        local mf = lower(strtrim(`"`metaformat'"'))
        if ("`mf'" == "") local mf "ddi"
        if !inlist("`mf'", "ddi", "json", "rdf") {
            display as error "metaformat() must be ddi, json or rdf; got '`mf''"
            exit 198
        }
        local dst `"`saving'"'
        * EACH FORMAT GETS ITS OWN NAME. ddi and rdf are both XML, so giving
        * both ".xml" meant the second download silently destroyed the first:
        * a 114,796-byte DDI replaced by a 1,949-byte RDF under one filename,
        * with nothing to say it had happened. The format goes in the name.
        if !regexm(`"`dst'"', "\.[A-Za-z0-9]+$") {
            if ("`mf'" == "json")     local dst `"`dst'.ddi.json"'
            else if ("`mf'" == "rdf") local dst `"`dst'.rdf.xml"'
            else                      local dst `"`dst'.ddi.xml"'
        }
        * ASK BEFORE OVERWRITING, and make saying yes one click.
        *
        * Stata's convention is to refuse and name -replace-, which is right;
        * what was wrong is that the fact sheet's own links carried -replace-
        * already, so a second click destroyed the first download without a
        * word. The links no longer do, which means this branch is now what a
        * repeat click reaches -- so it has to offer the way forward rather
        * than just the refusal.
        capture confirm file `"`dst'"'
        if (_rc == 0 & "`replace'" == "") {
            local again `"nada study, catalog(`catalog') idno(`IDNO') saving(`saving') metaformat(`mf') replace"'
            * BOTH LINES ON THE ERROR STREAM. -display in smcl as text- after a
            * -display as error- did not survive the failing path in batch: the
            * refusal printed and the way out did not, which is the half of the
            * message that matters. Errors render SMCL, so the link still works
            * in the console.
            display as error `"`dst' already exists -- not overwritten."'
            display as error `"  {stata "`again'":[Overwrite it]}   or give saving() another name."'
            exit 602
        }
        __dtlb_api_read using `"`base'/catalog/`mf'/`IDNO'"', auth_type(`auth') ///
            saving(`"`dst'"')
        local mstatus = r(status_code)
        if (`mstatus' == 404 | `mstatus' == 400) {
            display as error `"`mf' metadata not available for `IDNO' in '`short''"'
            exit 601
        }
        if (`mstatus' >= 400 | `mstatus' == 0) {
            display as error `"catalog '`short'' returned HTTP `mstatus' for `mf'/`IDNO'"'
            exit 677
        }
        * CONFIRM IT ARRIVED, and say how big it is. A 200 is not proof of a
        * file: the transport can report success and leave nothing, or leave an
        * empty shell, and a silent export is indistinguishable from a failed
        * one until someone runs -dir- and counts bytes.
        local nbytes = 0
        capture confirm file `"`dst'"'
        if (_rc != 0) {
            display as error `"`mf' export reported HTTP `mstatus' but wrote no file at `dst'"'
            exit 603
        }
        tempname mfh
        file open `mfh' using `"`dst'"', read binary
        file seek `mfh' eof
        file seek `mfh' query
        local nbytes = r(loc)
        file close `mfh'
        if (`nbytes' == 0) {
            display as error `"`mf' export wrote an EMPTY file at `dst'"'
            exit 603
        }
        return local  saved        `"`dst'"'
        return local  metaformat   "`mf'"
        return scalar saved_bytes  = `nbytes'
    }

    __dtlb_api_read using `"`base'/catalog/`IDNO'"', auth_type(`auth') ///
        query(format=json)
    local status = r(status_code)
    local body   `"`r(body_path)'"'
    local apiurl `"`r(url)'"'

    if `status' == 0 {
        display as error `"cannot reach catalog '`short'' at `base' (transport failure, rc=`r(rc)')"'
        exit 677
    }
    // 400 IS THIS API'S NOT-FOUND, not 404. Measured: an unknown identifier
    // returns HTTP 400 with {"status":"failed","message":"IDNO-NOT-FOUND"},
    // so mapping only 404 sent every mistyped idno to transport_failed (677)
    // -- an error that says the network broke when the record simply is not
    // there.
    if `status' == 404 | `status' == 400 {
        display as error `"survey `IDNO' not found in catalog '`short''"'
        exit 601
    }
    if `status' >= 400 {
        display as error `"catalog '`short'' returned HTTP `status' for `IDNO'"'
        exit 677
    }

    // data_kind / analysis_unit / universe / geog_coverage live in the nested
    // metadata.study_desc.study_info block and appear NOWHERE ELSE in the
    // envelope, so first-occurrence extraction reaches them safely. They are
    // the DDI fields that say what the data IS -- sample survey vs census, and
    // what a row represents -- which is the first thing a user needs and the
    // catalogue page shows prominently.
    foreach k in title nation authoring_entity data_access_type ///
                 remote_data_url doi url type data_class_title abstract ///
                 data_kind analysis_unit universe geog_coverage {
        capture __dtlb_json scalar, file(`"`body'"') key(`k')
        local s_`k' `"`r(value)'"'
        // JSON null arrives as the four-letter word, and printing "DOI null"
        // is worse than printing nothing.
        if (`"`s_`k''"' == "null") local s_`k' ""
        // NADA escapes every forward slash, so an unfixed remote_data_url
        // renders as https:\/\/www.example.org\/data
        local s_`k' = subinstr(`"`s_`k''"', "\/", "/", .)
        // ...and escapes newlines and tabs, which arrive as the LITERAL two
        // characters, printing mid-sentence as an escaped newline followed by
        // the next word ("agency." then "In the case of").
        // A study field is displayed as flowing text, so they become spaces.
        local s_`k' = subinstr(`"`s_`k''"', "\n", " ", .)
        local s_`k' = subinstr(`"`s_`k''"', "\t", " ", .)
        local s_`k' = subinstr(`"`s_`k''"', "\r", " ", .)
        * A DOUBLE QUOTE IN FREE TEXT IS FATAL TO THE DISPLAY, not to the parse.
        * BRA_2025_WBES_v01_M's universe carries two of them, and a compound-
        * quoted -display `"...`s_universe'..."'- closes early on the first, so
        * everything after it is read as a command: the sheet died with
        * "command In is unrecognized" -- In being the next word in the sentence.
        * Substituting an apostrophe is lossy and deliberate; a slightly altered
        * field beats an aborted fact sheet.
        local s_`k' = subinstr(`"`s_`k''"', char(34), "'", .)
        local s_`k' = subinstr(`"`s_`k''"', char(96), "'", .)
    }
    // Numeric fields are QUOTED in this envelope ("varcount":"339"), so the
    // -number- mode -- which requires a digit straight after the colon -- found
    // none of them and every count came back missing. Read them as strings and
    // convert.
    foreach k in year_start year_end varcount total_views total_downloads id {
        capture __dtlb_json scalar, file(`"`body'"') key(`k')
        local n_`k' = real(`"`r(value)'"')
    }
    capture erase `"`body'"'

    // The study envelope carries no `url', unlike a search row. Build the
    // record page from the numeric id so the fact sheet can still link to it;
    // the API base ends in /api, which the web route does not use.
    if (`"`s_url'"' == "" & `n_id' < .) {
        local webbase = subinstr(`"`base'"', "/api", "", .)
        local s_url `"`webbase'/catalog/`=string(`n_id', "%12.0f")'"'
        local s_url = subinstr(`"`s_url'"', " ", "", .)
    }

    // A macro must not end in a backslash; the next expansion eats the closing
    // delimiter. Cheap insurance on free text we did not author.
    foreach v in title nation authoring_entity abstract analysis_unit universe {
        while (substr(`"`s_`v''"', -1, 1) == "\") {
            local s_`v' = substr(`"`s_`v''"', 1, length(`"`s_`v''"') - 1)
        }
    }

    capture frame drop dtlb_study
    frame create dtlb_study                                          ///
        str120 idno       str244 title      str80 nation             ///
        str244 producer   int year_start    int year_end             ///
        double varcount   str60 access_type str244 remote_url        ///
        str120 doi        str244 url        double n_views           ///
        double n_downloads str2045 abstract                              ///
        str80 data_kind   str2045 analysis_unit str2045 universe        ///
        str120 geog_coverage
    frame post dtlb_study (`"`IDNO'"') (`"`s_title'"') (`"`s_nation'"')     ///
        (`"`s_authoring_entity'"') (`n_year_start') (`n_year_end')          ///
        (`n_varcount') (`"`s_data_access_type'"') (`"`s_remote_data_url'"') ///
        (`"`s_doi'"') (`"`s_url'"') (`n_total_views') (`n_total_downloads') ///
        (`"`s_abstract'"') (`"`s_data_kind'"') (`"`s_analysis_unit'"')      ///
        (`"`s_universe'"') (`"`s_geog_coverage'"')

    return local  frame            "dtlb_study"
    return local  idno             `"`IDNO'"'
    return local  title            `"`s_title'"'
    return local  nation           `"`s_nation'"'
    return local  authoring_entity `"`s_authoring_entity'"'
    return local  data_access_type `"`s_data_access_type'"'
    return local  remote_data_url  `"`s_remote_data_url'"'
    return local  doi              `"`s_doi'"'
    return local  url              `"`s_url'"'
    return local  abstract         `"`s_abstract'"'
    return local  data_kind        `"`s_data_kind'"'
    return local  analysis_unit    `"`s_analysis_unit'"'
    return local  universe         `"`s_universe'"'
    return local  geog_coverage    `"`s_geog_coverage'"'
    return local  web_base         `"`=subinstr(`"`base'"', "/api", "", .)'"'
    return scalar year_start       = `n_year_start'
    return scalar year_end         = `n_year_end'
    return scalar varcount         = `n_varcount'
    return scalar total_views      = `n_total_views'
    return scalar total_downloads  = `n_total_downloads'
    return scalar status_code      = `status'
    return local  api_url          `"`apiurl'"'
end


*===============================================================================
* _dtlb_catalog_variables : the data dictionary -- one row per variable
*
* GET /catalog/<idno>/variables?format=json
*   {"found":N,"total":N,"variables":[{uid,sid,fid,vid,name,labl}, ...]}
*
* fid IS FILTERED HERE, NOT AT THE SERVER, and that is measured rather than
* assumed. On 2026-08-16 every server-side form was tried against
* catalog.ihsn.org and the public API IGNORES them: ?fid=F1, ?file_id=F1 and
* ?fid=1 each returned the identical 3,310 rows spanning F1-F4, and the path
* form /variables/F1 returned HTTP 400. Server-side filtering exists only on
* the key-gated datasets/variables/<idno>/<file_id> route, which answers
* ACCESS-DENIED without a credential -- so PyNADA's list_variables_by_file
* cannot simply be copied.
*
* The cost of pulling the whole record is bounded and known: 3,310 variables
* is 413 KB against the ~600 KB a Stata macro holds, so about 4,800 variables
* is the practical ceiling. __dtlb_json_body already fails with a clear
* message beyond it.
*
* The catalogue disagrees with itself about counts, so trust this index rather
* than data_files: AZE_2004_HBS_v01_M reports var_count 2,700 for file F3
* while its whole variable index holds 500.
*===============================================================================
program define _dtlb_catalog_variables, rclass
    version 16
    syntax , catalog(string) [country(string) year(integer 0) survey(string) ///
        version(string) adaptation(string) aversion(string) idno(string) ///
        fid(string) registryhome(string) NOFETch]

    if `"`idno'"' != "" {
        capture _dtlb_idno, parse(`"`idno'"')
        if _rc == 0  local IDNO "`r(idno)'"
        else         local IDNO `"`idno'"'
    }
    else {
        if "`country'" == "" | `year' == 0 | "`survey'" == "" {
            display as error "variables needs idno(), or all three of country() year() survey()"
            exit 198
        }
        if "`version'" == "" local version "v01"
        _dtlb_idno, country(`country') year(`year') survey(`survey') ///
            version(`version') adaptation(`adaptation') aversion(`aversion')
        local IDNO "`r(idno)'"
    }

    _dtlb_catalogregistry, get(`catalog') registryhome(`"`registryhome'"') `nofetch'
    local base  `"`r(base_url)'"'
    local auth  "`r(auth_type)'"
    local short "`r(short)'"

    __dtlb_api_read using `"`base'/catalog/`IDNO'/variables"', auth_type(`auth') ///
        query(format=json)
    local status = r(status_code)
    local body   `"`r(body_path)'"'
    local apiurl `"`r(url)'"'

    if `status' == 0 {
        display as error `"cannot reach catalog '`short'' at `base'"'
        exit 677
    }
    if `status' == 404 | `status' == 400 {
        display as error `"survey `IDNO' not found in catalog '`short''"'
        exit 601
    }
    if `status' >= 400 {
        display as error `"catalog '`short'' returned HTTP `status' for variables/`IDNO'"'
        exit 677
    }

    // As a string, for the reason given at the search envelope above: erf,
    // fao and india quote their counts and -number- mode cannot match a
    // quoted value. real() handles both spellings.
    capture __dtlb_json scalar, file(`"`body'"') key(found)
    local n_found = real(`"`r(value)'"')
    if (`n_found' >= .) local n_found = 0

    tempfile objlist
    __dtlb_json split, file(`"`body'"') array(variables) saving(`"`objlist'"')
    local n_obj = r(n)
    capture erase `"`body'"'

    local FID = upper(strtrim(`"`fid'"'))

    capture frame drop dtlb_vars
    frame create dtlb_vars                                            ///
        str20 vid   str20 fid   double uid   double sid               ///
        str120 name str244 labl

    local i = 0
    local kept = 0
    if `n_obj' > 0 {
        tempname fh
        file open `fh' using `"`objlist'"', read text
        file read `fh' line
        local eof = r(eof)
        while `eof' == 0 {
            local obj `"`macval(line)'"'
            if strtrim(`"`obj'"') != "" {
                local ++i
                local _vid ""
                local _fid ""
                local _uid = .
                local _sid = .
                local _nm  ""
                local _lb  ""
                if ustrregexm(`"`obj'"', `""vid"[ ]*:[ ]*"([^"]*)""')   local _vid = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""fid"[ ]*:[ ]*"([^"]*)""')   local _fid = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""uid"[ ]*:[ ]*"?([0-9]+)"')  local _uid = real(ustrregexs(1))
                if ustrregexm(`"`obj'"', `""sid"[ ]*:[ ]*"?([0-9]+)"')  local _sid = real(ustrregexs(1))
                if ustrregexm(`"`obj'"', `""name"[ ]*:[ ]*"([^"]*)""')  local _nm  = ustrregexs(1)
                if ustrregexm(`"`obj'"', `""labl"[ ]*:[ ]*"([^"]*)""')  local _lb  = ustrregexs(1)

                if (`"`_lb'"' == "null") local _lb ""
                * Variable labels carry escaped slashes like every other NADA
                * string: "% Owned By Government\/State" printed with the
                * backslash until this ran.
                local _lb = subinstr(`"`_lb'"', "\/", "/", .)
                local _lb = subinstr(`"`_lb'"', char(34), "'", .)
                local _lb = subinstr(`"`_lb'"', char(96), "'", .)
                local _nm = subinstr(`"`_nm'"', "\/", "/", .)
                local _nm = substr(`"`_nm'"', 1, 120)
                local _lb = substr(`"`_lb'"', 1, 244)

                * The client-side fid filter the server refuses to do.
                if (`"`FID'"' == "" | upper(`"`_fid'"') == `"`FID'"') {
                    frame post dtlb_vars (`"`_vid'"') (`"`_fid'"') (`_uid') ///
                        (`_sid') (`"`_nm'"') (`"`_lb'"')
                    local ++kept
                }
            }
            file read `fh' line
            local eof = r(eof)
        }
        file close `fh'
    }

    * ---- the codes, returned ------------------------------------------------
    * vid is the seed -nada var- takes, so a script must be able to reach it
    * without re-reading a printed table -- rule 2 of the r() contract in
    * internal/nada_interactive_navigation_plan.md.
    *
    * Capped at 100. A filtered call is short (one file is tens of variables)
    * but an unfiltered one can be 3,310, and packing that many names into
    * macros is the pressure this parser already had to move to Mata to escape.
    * The FRAME always holds every row; the cap is on the convenience copy, and
    * r(n_returned) says how many made it so a caller can tell the difference.
    local ncap = min(`kept', 100)
    local vidlist ""
    local namelist ""
    if (`kept' > 0) {
        frame dtlb_vars {
            forvalues k = 1/`ncap' {
                local vidlist  `"`vidlist' `=vid[`k']'"'
                local namelist `"`namelist' `=name[`k']'"'
            }
        }
    }

    return local  frame        "dtlb_vars"
    return local  idno         `"`IDNO'"'
    return local  fid          `"`FID'"'
    return local  web_base     `"`=subinstr(`"`base'"', "/api", "", .)'"'
    return scalar n_vars       = `kept'
    return scalar n_total      = `i'
    return scalar found        = `n_found'
    return scalar n_returned   = `ncap'
    return local  vids         `"`=strtrim(`"`vidlist'"')'"'
    return local  names        `"`=strtrim(`"`namelist'"')'"'
    return scalar status_code  = `status'
    return local  api_url      `"`apiurl'"'
    if (`kept' > 0) {
        frame dtlb_vars {
            forvalues k = 1/`ncap' {
                return local var_`k'_vid   `"`=vid[`k']'"'
                return local var_`k'_name  `"`=name[`k']'"'
                return local var_`k'_label `"`=labl[`k']'"'
            }
        }
    }
end


*===============================================================================
* _dtlb_catalog_variable : one variable, in full -- the DDI detail
*
* Reached as -_dtlb_catalog, VARDETAIL-, not -variable-: declaring both
* VARiables and VARiable gives BOTH the minimum abbreviation `var', which makes
* the full word `variable' a legal abbreviation of `variables' as well. Stata
* resolved it to the wrong branch and the caller's vid() never arrived --
* "option vid() required" on a call that plainly supplied one.
*
* GET /catalog/<idno>/variable/<vid>?format=json  -- PUBLIC, no credential,
* about 635 bytes for a typical variable. This is what the list cannot carry:
* the question as it was asked, the value labels, the range, the summary
* statistics and the column position.
*
*   {"variable":{uid,sid,fid,vid,name,labl,qstn,catgry,
*                metadata:{var_intrvl,var_format,var_val_range,var_sumstat,
*                          loc_start_pos,loc_width,...},keywords}}
*
* Read as scalars, not split: it is a single object and the nested metadata
* block is addressed by key. var_sumstat is a list of {value,type} pairs, so
* each statistic is pulled by its type rather than by parsing the whole block.
*===============================================================================
program define _dtlb_catalog_variable, rclass
    version 16
    syntax , catalog(string) idno(string) vid(string) ///
        [registryhome(string) NOFETch]

    capture _dtlb_idno, parse(`"`idno'"')
    if _rc == 0  local IDNO "`r(idno)'"
    else         local IDNO `"`idno'"'
    local VID = upper(strtrim(`"`vid'"'))

    _dtlb_catalogregistry, get(`catalog') registryhome(`"`registryhome'"') `nofetch'
    local base  `"`r(base_url)'"'
    local auth  "`r(auth_type)'"
    local short "`r(short)'"

    __dtlb_api_read using `"`base'/catalog/`IDNO'/variable/`VID'"', ///
        auth_type(`auth') query(format=json)
    local status = r(status_code)
    local body   `"`r(body_path)'"'
    local apiurl `"`r(url)'"'

    if `status' == 0 {
        display as error `"cannot reach catalog '`short'' at `base'"'
        exit 677
    }
    if `status' == 404 | `status' == 400 {
        display as error `"variable `VID' not found on `IDNO' in catalog '`short''"'
        exit 601
    }
    if `status' >= 400 {
        display as error `"catalog '`short'' returned HTTP `status' for variable/`VID'"'
        exit 677
    }

    foreach k in name labl qstn fid var_intrvl var_format var_dcml {
        capture __dtlb_json scalar, file(`"`body'"') key(`k')
        local v_`k' `"`r(value)'"'
        if (`"`v_`k''"' == "null") local v_`k' ""
        local v_`k' = subinstr(`"`v_`k''"', "\/", "/", .)
        local v_`k' = subinstr(`"`v_`k''"', "\n", " ", .)
        local v_`k' = subinstr(`"`v_`k''"', "\t", " ", .)
        * Same hazard as the study free text: a question wording containing a
        * quote would close the display's compound quote.
        local v_`k' = subinstr(`"`v_`k''"', char(34), "'", .)
        local v_`k' = subinstr(`"`v_`k''"', char(96), "'", .)
    }

    * Summary statistics: a list of {"value":..,"type":..} pairs. Pull the ones
    * a reader wants by type rather than parsing the block.
    * Read the payload directly rather than through __dtlb_json_body: that is a
    * SUBPROGRAM of __dtlb_json.ado, and Stata autoloads only by filename, so it
    * does not exist until something has called __dtlb_json in this session --
    * "command __dtlb_json_body is unrecognized" on a first call. Safe to hold
    * in a macro here where it is not elsewhere: one variable is about 635
    * bytes, against the ~600 KB a whole variables list would be.
    local vbody = fileread(`"`body'"')
    local vbody = subinstr(`"`macval(vbody)'"', char(96), "'", .)
    foreach s in vald invd min max mean stdev {
        local st_`s' ""
        if ustrregexm(`"`vbody'"', `""value"[ ]*:[ ]*"([^"]*)"[ ]*,[ ]*"type"[ ]*:[ ]*"`s'""') {
            local st_`s' = ustrregexs(1)
        }
    }
    capture erase `"`body'"'

    capture frame drop dtlb_var
    frame create dtlb_var                                             ///
        str20 vid   str20 fid   str120 name  str244 labl              ///
        str2045 qstn str20 intrvl str60 format                        ///
        str20 n_valid str20 n_invalid str20 vmin str20 vmax           ///
        str20 vmean str20 vstdev
    frame post dtlb_var (`"`VID'"') (`"`v_fid'"') (`"`v_name'"')       ///
        (`"`v_labl'"') (`"`v_qstn'"') (`"`v_var_intrvl'"')            ///
        (`"`v_var_format'"') (`"`st_vald'"') (`"`st_invd'"')          ///
        (`"`st_min'"') (`"`st_max'"') (`"`st_mean'"') (`"`st_stdev'"')

    return local  frame       "dtlb_var"
    return local  idno        `"`IDNO'"'
    return local  vid         `"`VID'"'
    return local  fid         `"`v_fid'"'
    return local  name        `"`v_name'"'
    return local  label       `"`v_labl'"'
    return local  question    `"`v_qstn'"'
    return local  interval    `"`v_var_intrvl'"'
    return local  format      `"`v_var_format'"'
    return local  n_valid     `"`st_vald'"'
    return local  n_invalid   `"`st_invd'"'
    return local  min         `"`st_min'"'
    return local  max         `"`st_max'"'
    return local  mean        `"`st_mean'"'
    return local  stdev       `"`st_stdev'"'
    return local  web_base    `"`=subinstr(`"`base'"', "/api", "", .)'"'
    return scalar status_code = `status'
    return local  api_url     `"`apiurl'"'
end

*===============================================================================
* _dtlb_catalog_cachedirs : where the two copies of a catalogue live
*===============================================================================
* TWO COPIES, ONE AUTHORITY.
*
* The catalogue describes a LIBRARY, not a user, so the canonical copy belongs
* beside the library and every reader of that archive inherits one scan. The
* local copy is a mirror: it exists because reading the canonical one back over
* SMB costs 3.8 seconds on a 220 KB file -- measured on a Tailscale-mounted NAS
* -- and a command you run repeatedly should not pay that each time.
*
* The library copy is authoritative. The local copy records WHICH library scan
* it mirrors, so the two cannot silently disagree: a mismatch means re-read,
* never merge.
*
* The local file is named from the root, not hashed opaquely, so an operator
* can tell which cache belongs to which library by looking. The path column
* inside the catalogue is what actually decides identity, so a name collision
* is caught rather than believed.
*
* WHY CSV AND NOT .dta OR YAML
*
* The catalogue is read by Stata today and is meant to be read by R and Python
* next, so the format has to be one all three open without a bridge. Measured
* on the real 749-vintage catalogue:
*
*     CSV      79,125 bytes   read natively by all three
*     YAML    187,849 bytes   2.4x larger, ~9,737 keys, and yaml.ado is a
*                             line parser -- a rectangle is not what it is for
*     .dta    404,347 bytes   5.1x larger, and needs haven or read_stata
*
* CSV is both the smallest and the only one with no reader story to tell. A
* catalogue is a rectangle; YAML earns its cost on nested policy, not on rows.
*
* Files written per library, in <root>/.datalib/ -- the library's own
* dot-directory, beside its marker; __dtlb_libdir owns that layout:
*
*     catalog.csv   the rectangle, a header plus one row per vintage
*     scans.csv     the provenance log, described at _dtlb_catalog_save
*
* ONE DOT-DIRECTORY PER LIBRARY. 1.15.0 kept the cache in a sibling
* <root>/.datalib_cache/, because .datalib was then a marker FILE and a
* directory could not take its name. That named the shared copy after the
* per-user mirror -- the only thing that is a cache -- and the two were
* being confused, so the marker moved inside the directory instead (1.15.1)
* and everything datalib keeps about a library now lives in one place.
*
* The file-form marker is still recognised everywhere. It is converted only
* by datalib_makelib, which owns the library it is building; this command
* does not restructure an archive it did not create, so on such a library it
* writes the local mirror, says why the shared copy is missing, and stops
* there (see _dtlb_catalog_save).
*
* Earlier layouts are not read any more, and are not deleted either --
* erasing files from an archive somebody else curates is not this command's
* business: catalog.dta and catalog.info (before 1.15.0), the root dot-files
* .datalib_catalog.csv and .datalib_scans.csv, and .datalib_cache/ (1.15.0).
* They are inert and can be removed by hand.
*===============================================================================
program define _dtlb_catalog_cachedirs, rclass
    version 16
    syntax , root(string) [key(string)]

    * Resolved first, so nothing it returns can disturb the results below.
    _dtlb_catalog_cachehome
    local dir    `"`r(dir)'"'
    local dirsrc "`r(src)'"
    local odir   `"`r(olddir)'"'

    * ABSOLUTE, ALWAYS. A relative root is not a library -- it is a library
    * plus a working directory, and the second half is written down nowhere.
    * Two different folders both named "mydemo" derive the same cache name and
    * overwrite each other, and the registry then lists an entry that names
    * neither. Observed on a live machine: three rows reading "mydemo",
    * "dlxbrowse" and "dlxshow", none of which existed from where the report
    * was run.
    *
    * Separators are folded here as well, so a Windows-style path and a
    * forward-slash one are one library rather than two -- the same
    * normalisation the load-time identity check already applies.
    *
    * A LEADING SLASH IS ABSOLUTE (review of #206). The test was a drive
    * letter or //, so on macOS and Linux every root -- /Volumes/datalib,
    * /srv/datalib -- was taken as relative and given the working directory
    * in front: the copy beside the library and the per-user copy were then
    * looked for, and written, under <pwd>//Volumes/... Found by the Python
    * leg's tests on Linux; the Stata leg had it since 2.0.0. On Windows a
    * leading slash is the root of the current drive, absolute there too.
    local root = subinstr(`"`root'"', "\", "/", .)
    if !regexm(`"`root'"', "^([A-Za-z]:|/)") {
        local _pwd = subinstr(`"`c(pwd)'"', "\", "/", .)
        local root `"`_pwd'/`root'"'
    }
    return local root `"`root'"'

    * The library side: the library's own dot-directory. Spelled here rather
    * than asked of __dtlb_libdir because this routine must not touch the
    * disk -- the loader calls it on every read -- and the two are held to
    * agree by the test that scans through one and reads through the other.
    return local libdir  `"`root'/.datalib"'
    return local libcsv  `"`root'/.datalib/catalog.csv"'
    return local libinfo `"`root'/.datalib/scans.csv"'

    * The local side: the folder _dtlb_catalog_cachehome chose (2.2.0) --
    * datalib's per-user state folder by default, not ~/.config, which holds
    * configuration. Until 2.1 the copies went to <config dir>/datalib_cache;
    * that folder is returned as r(olddir) so a copy left there is still read,
    * and is moved by the next save of its library.

    * A filename made from the root: lowercased, every character that is not a
    * letter or a digit folded to an underscore, then the length appended so two
    * roots that differ only in punctuation do not collide.
    local safe = lower(`"`root'"')
    local safe = ustrregexra(`"`safe'"', "[^a-z0-9]", "_")
    if (length("`safe'") > 60) local safe = substr("`safe'", -60, .)
    local safe "`safe'_`=length(`"`root'"')'"

    * KEYED BY THE LIBRARY, NOT THE SPELLING (2.2.0). With key() -- "id:<uuid>"
    * from the marker, else "unc:<network address>" (_dtlb_catalog_libkey) --
    * the name is made from the key the same way, so every spelling of one
    * library reaches one cache. The root-derived name is still returned, as
    * r(legcsv)/r(leginfo): a mirror written before the key existed is read
    * from there once, and the next save removes it.
    local legsafe "`safe'"
    if (`"`key'"'!="") {
        local safe = lower(`"`key'"')
        local safe = ustrregexra(`"`safe'"', "[^a-z0-9]", "_")
        if (length("`safe'") > 60) local safe = substr("`safe'", -60, .)
        local safe "`safe'_`=length(`"`key'"')'"
    }

    return local locdir  `"`dir'"'
    return local locsrc  "`dirsrc'"
    return local loccsv  `"`dir'/`safe'.csv"'
    return local locinfo `"`dir'/`safe'.scans.csv"'
    return local legcsv  `"`dir'/`legsafe'.csv"'
    return local leginfo `"`dir'/`legsafe'.scans.csv"'
    return local olddir     `"`odir'"'
    if (`"`odir'"'!="") {
        return local oldcsv     `"`odir'/`safe'.csv"'
        return local oldinfo    `"`odir'/`safe'.scans.csv"'
        return local oldlegcsv  `"`odir'/`legsafe'.csv"'
        return local oldleginfo `"`odir'/`legsafe'.scans.csv"'
    }
end


*===============================================================================
* _dtlb_catalog_mkdirp : a folder and every missing parent (2.2.1, #214)
*===============================================================================
* Stata's -mkdir- makes one level. The per-user folder is two or three levels
* below the home folder (~/.datalib/catalog_cache, then index/<key> for the
* index), and on a machine that has never used ~/.datalib the first -mkdir-
* failed; -capture- hid it and the write that followed failed with r(603), so
* the per-user copy was never kept. Every prefix is tried in turn, shallowest
* first; one that exists (r(693)) or cannot be made (a drive, a UNC server)
* is passed over, and the write that follows reports any real failure.
*===============================================================================
program define _dtlb_catalog_mkdirp
    version 16
    args dir
    local dir = subinstr(`"`dir'"', "\", "/", .)
    local n = length(`"`dir'"')
    forvalues i = 2/`n' {
        if (substr(`"`dir'"', `i', 1)=="/") {
            capture mkdir `"`=substr(`"`dir'"', 1, `i'-1)'"'
        }
    }
    capture mkdir `"`dir'"'
end


*===============================================================================
* _dtlb_catalog_cachehome : the folder the per-user copies go to (2.2.0)
*===============================================================================
* In order:
*   1. ${datalib_catalog_cache}       this session only -- the QA gate points
*                                     it at the run's scratch folder
*   2. catalog_cache: in the user's block of datalib_config.yml
*   3. <datalib home>/catalog_cache   ~/.datalib/catalog_cache, beside the
*                                     registry cache and the audit log
*
* NOT ~/.config ANY MORE. Until 2.1 the copies went to ~/.config/datalib_cache,
* because the folder was resolved the way the configuration is. But they are
* state, not configuration: regenerable, machine-specific, and by the
* thousand once tests have run. DATALIB_CONFIG_DIR now moves the
* configuration only; the old folder is returned as r(olddir) so copies left
* there are still read (and moved on the next save), and clearcache empties it.
*
* The configuration is read ONCE per session, because the loader asks for this
* folder on every read and the file is on disk; the answer is kept in
* $DTLB_CC_READ / $DTLB_CC_CFG / $DTLB_CC_FILE, and -datalib config- and
* clearcache forget it, so an edited file is picked up there. cfgfile() reads
* the named file instead, every time, and remembers nothing -- for the tests.
*
* Read from datalib_config.yml only, like the libraries: block, and for the
* same reason: user_config.yml is shared with other tools and its reader sees
* five flat keys.
*===============================================================================
program define _dtlb_catalog_cachehome, rclass
    version 16
    syntax [, cfgfile(string)]

    local cdir : environment DATALIB_CONFIG_DIR
    local home : environment USERPROFILE
    if (`"`home'"'=="") local home : environment HOME
    local home = subinstr(`"`home'"', "\", "/", .)
    if (`"`cdir'"'=="") local cdir `"`home'/.config"'
    local cdir = subinstr(`"`cdir'"', "\", "/", .)
    local olddir `"`cdir'/datalib_cache"'
    * Test hook: the QA gate points this at its scratch folder, so no test run
    * can read from, move out of or clear the operator's real 2.1 folder.
    if (`"${DTLB_CC_OLDDIR}"'!="") local olddir = subinstr(`"${DTLB_CC_OLDDIR}"', "\", "/", .)

    local dir `"${datalib_catalog_cache}"'
    local src "session"
    local cfg ""
    if (`"`dir'"'=="") {
        if (`"`cfgfile'"'!="") {
            _dtlb_catalog_cfgcache, file(`"`cfgfile'"')
            local dir `"`r(dir)'"'
            local cfg `"`cfgfile'"'
        }
        else {
            if ("${DTLB_CC_READ}"!="1") {
                _dtlb_catalog_cfgcache, file(`"`cdir'/datalib_config.yml"')
                global DTLB_CC_CFG  `"`r(dir)'"'
                global DTLB_CC_FILE `"`cdir'/datalib_config.yml"'
                global DTLB_CC_READ 1
            }
            local dir `"${DTLB_CC_CFG}"'
            local cfg `"${DTLB_CC_FILE}"'
        }
        local src "config"
    }
    if (`"`dir'"'=="") {
        quietly __dtlb_userhome
        local dir `"`r(datalib_home)'/catalog_cache"'
        local src "default"
    }

    * One spelling: forward slashes, a leading ~ expanded, no trailing slash.
    local dir = subinstr(`"`dir'"', "\", "/", .)
    if (substr(`"`dir'"', 1, 2)=="~/" | `"`dir'"'=="~") {
        local dir `"`home'`=substr(`"`dir'"', 2, .)'"'
    }
    while (substr(`"`dir'"', -1, 1)=="/" & strlen(`"`dir'"')>3) {
        local dir = substr(`"`dir'"', 1, strlen(`"`dir'"')-1)
    }

    return local dir     `"`dir'"'
    return local src     "`src'"
    return local cfgfile `"`cfg'"'
    * The 2.1 folder, unless it is the folder in use (someone who set
    * catalog_cache to it keeps one folder, not two).
    if (lower(`"`olddir'"')!=lower(`"`dir'"')) return local olddir `"`olddir'"'
    else                                     return local olddir ""
end


*===============================================================================
* _dtlb_catalog_cfgcache : catalog_cache: from one datalib_config.yml
*===============================================================================
*     jpazevedo:
*       datalib: "L:/datalib"
*       catalog_cache: "D:/datalib_cache"
*
* A key of the user's block itself -- at the block's first indentation -- so a
* library alias that happens to be called catalog_cache, one level down under
* libraries:, is not taken for it. Quotes and a trailing comment are stripped
* the way _dtlb_cfglibs and getuserconfig strip them. Returns r(dir), empty
* when the file, the block or the key is absent.
*===============================================================================
program define _dtlb_catalog_cfgcache, rclass
    version 16
    syntax , file(string) [user(string)]
    if (`"`user'"'=="") local user "`c(username)'"
    return local dir ""
    return scalar nlibs = 0

    capture confirm file `"`file'"'
    if (_rc) exit
    tempname fh
    capture file open `fh' using `"`file'"', read text
    if (_rc) exit

    * The libraries: block is collected in the same pass (2.2.0): the reader
    * of a saved copy looks a library up there by name (plan section 6.2,
    * step 3.3), and the writer takes the name it records from it.
    local in_user 0
    local ulead   0
    local in_libs 0
    local nl      0
    local found   ""
    file read `fh' line
    while (r(eof)==0) {
        local raw = subinstr(`"`macval(line)'"', char(13), "", .)
        local raw = subinstr(`"`macval(raw)'"', uchar(65279), "", .)
        local trm = trim(`"`macval(raw)'"')
        if (`"`macval(trm)'"'!="" & substr(`"`macval(trm)'"',1,1)!="#") {
            local lead = strlen(`"`macval(raw)'"') - strlen(ltrim(`"`macval(raw)'"'))
            local cpos = strpos(`"`macval(trm)'"', ":")
            if (`cpos'>0) {
                local k = trim(substr(`"`macval(trm)'"', 1, `cpos'-1))
                local v = trim(substr(`"`macval(trm)'"', `cpos'+1, .))
                if (`lead'==0) {
                    local in_user = ("`k'"=="`user'")
                    local ulead 0
                    local in_libs 0
                }
                else if (`in_user') {
                    if (`ulead'==0) local ulead = `lead'
                    if (`lead'==`ulead') {
                        local in_libs = ("`k'"=="libraries" & `"`macval(v)'"'=="")
                        if ("`k'"=="catalog_cache") {
                            _dtlb_catalog_cfgval v `"`macval(v)'"'
                            local found `"`macval(v)'"'
                        }
                    }
                    else if (`lead'>`ulead' & `in_libs') {
                        _dtlb_catalog_cfgval v `"`macval(v)'"'
                        if (`"`macval(v)'"'!="") {
                            local ++nl
                            return local lib_alias`nl' `"`k'"'
                            return local lib_path`nl'  `"`macval(v)'"'
                        }
                    }
                }
            }
        }
        file read `fh' line
    }
    file close `fh'
    return local dir `"`found'"'
    return scalar nlibs = `nl'
end


*===============================================================================
* _dtlb_catalog_cfgval : a configuration value without its quotes or comment
*===============================================================================
* Quotes and a trailing comment are stripped the way _dtlb_cfglibs and
* getuserconfig strip them, so one file reads the same through any of them.
* Into the caller's local.
*===============================================================================
program define _dtlb_catalog_cfgval
    version 16
    args out val
    local v `"`macval(val)'"'
    local q = substr(`"`macval(v)'"', 1, 1)
    if (`"`macval(q)'"'==char(34) | `"`macval(q)'"'==char(39)) {
        local v = substr(`"`macval(v)'"', 2, .)
        local qp = strpos(`"`macval(v)'"', `"`macval(q)'"')
        if (`qp'>0) local v = substr(`"`macval(v)'"', 1, `qp'-1)
    }
    else if (strpos(`"`macval(v)'"', " #")>0) {
        local v = trim(substr(`"`macval(v)'"', 1, strpos(`"`macval(v)'"', " #")-1))
    }
    c_local `out' `"`macval(v)'"'
end


*===============================================================================
* _dtlb_catalog_libkey : what identifies a library, beyond how it is spelled
*===============================================================================
* In order (plan D1): the id in its marker, which survives any mount; else the
* network address of the drive it sits on, which needs no write and covers a
* read-only share such as L: from day one. Neither: no key, and the caches stay
* named by the root as before. Reads the marker, so it touches the library --
* as the loader already does when it reads the library's log.
*===============================================================================
program define _dtlb_catalog_libkey, rclass
    version 16
    syntax , root(string)
    local id ""
    capture __dtlb_libdir, root(`"`root'"')
    if (_rc==0) local id `"`r(id)'"'
    _dtlb_catalog_unc, root(`"`root'"')
    local unc `"`r(unc)'"'
    local key ""
    if (`"`id'"'!="")       local key `"id:`id'"'
    else if (`"`unc'"'!="") local key `"unc:`=lower(`"`unc'"')'"'
    return local id  `"`id'"'
    return local unc `"`unc'"'
    return local key `"`key'"'
end


*===============================================================================
* _dtlb_catalog_unc : the network address of a root, where one is known
*===============================================================================
* A root that is already a network path is its own address. A root on a mapped
* drive letter (Windows) is resolved once per drive per session and kept in
* ${DTLB_UNC_<letter>} ("-" for none):
*
*   1. the zDrive/zDriveUNC pair from the user's configuration, if it names
*      this drive -- explicit beats probed;
*   2. Windows' own answer, WNetGetConnectionW, through Stata's Python.
*      Measured on the laptop (13 Dec 2026): 0.25 s to start Python once, then
*      0.017 s a call; a local drive answers 2250, "not a network
*      connection". -shell net use- gives the same answer in 1.4 s, opens a
*      console window and is blocked on some machines, so it is not used.
*
* Neither: empty, and everything that uses it works without it. Forward
* slashes, no trailing slash, the rest of the root appended.
*===============================================================================
program define _dtlb_catalog_unc, rclass
    version 16
    syntax , root(string)
    return local unc ""
    local r = subinstr(`"`root'"', "\", "/", .)
    while (substr(`"`r'"', -1, 1)=="/" & strlen(`"`r'"')>2) {
        local r = substr(`"`r'"', 1, strlen(`"`r'"')-1)
    }
    if (substr(`"`r'"', 1, 2)=="//") {
        return local unc `"`r'"'
        exit
    }
    if (!regexm(`"`r'"', "^([A-Za-z]):(.*)$")) exit
    local drv  = upper(regexs(1))
    local rest = regexs(2)
    if ("`c(os)'"!="Windows") exit

    if (`"${DTLB_UNC_`drv'}"'=="") {
        local u ""
        local zd = upper(substr(trim(`"${zDrive}"'), 1, 1))
        if ("`zd'"=="`drv'" & substr(trim(`"${zDrive}"'), 2, 1)==":" & `"${zDriveUNC}"'!="") {
            local u `"${zDriveUNC}"'
        }
        if (`"`u'"'=="" & `"$DTLB_NOPYTHON"'=="") {
            local _unc ""
            local _uncrc ""
            capture python: import ctypes as _dlc, sfi as _dls; _dlb = _dlc.create_unicode_buffer(1024); _dln = _dlc.c_ulong(1024); _dlr = _dlc.windll.mpr.WNetGetConnectionW("`drv':", _dlb, _dlc.byref(_dln)); _dls.Macro.setLocal("_unc", _dlb.value if _dlr == 0 else ""); _dls.Macro.setLocal("_uncrc", str(_dlr))
            if (_rc==0 & "`_uncrc'"=="0") local u `"`_unc'"'
        }
        if (`"`u'"'=="") global DTLB_UNC_`drv' "-"
        else             global DTLB_UNC_`drv' `"`u'"'
    }
    local u `"${DTLB_UNC_`drv'}"'
    if (`"`u'"'=="-") exit
    local u = subinstr(`"`u'"', "\", "/", .)
    while (substr(`"`u'"', -1, 1)=="/") {
        local u = substr(`"`u'"', 1, strlen(`"`u'"')-1)
    }
    return local unc `"`u'`rest'"'
end


*===============================================================================
* _dtlb_catalog_mirrorok : does this per-user copy describe this library?
*===============================================================================
* Proof is the log naming this root, or this library's network address, or
* its id. The id needs a condition the other two do not: COPYING A LIBRARY
* FOLDER COPIES ITS MARKER, and with it the id, so two folders -- L: and a
* copy on a laptop, or a partial subset taken for travel -- can carry one id
* and describe different holdings. So the id proves the library only where the
* folder the log names is gone or cannot be reached: the library was moved,
* or is seen from here under a name the log does not record. Where that folder
* is still there and is still a library, this is a copy, not the same library
* (r(copyof) names it). _dl_islib asks, because it already knows not to probe
* a drive recorded unreachable, which can otherwise cost the operating
* system's timeout (over six minutes, measured).
*
* Returns r(ok), r(by) (root, unc or id), r(copyof), r(lroot) (the root as the
* log records it).
*===============================================================================
program define _dtlb_catalog_mirrorok, rclass
    version 16
    syntax , rn(string) [info(string) id(string) unc(string) ///
                         lroot(string) lunc(string) lid(string)]
    return scalar ok = 0
    return local  by ""
    return local  copyof ""
    * What the copy records comes from its scan log -- info() -- or, for a
    * saved index, from its sidecar, passed as lroot(), lunc() and lid()
    * (2.2.0). One rule either way.
    if (`"`info'"'!="") {
        _dtlb_catalog_readstamp, file(`"`info'"')
        local lroot `"`r(root)'"'
        local lunc  `"`r(root_unc)'"'
        local lid   `"`r(library_id)'"'
    }
    return local lroot `"`lroot'"'
    local lr = lower(subinstr(`"`lroot'"', "\", "/", .))
    if (substr(`"`lr'"', -1, 1)=="/") local lr = substr(`"`lr'"', 1, strlen(`"`lr'"')-1)
    local lu = lower(subinstr(`"`lunc'"', "\", "/", .))
    local li `"`lid'"'
    if (`"`lr'"'!="" & `"`lr'"'==`"`rn'"') {
        return scalar ok = 1
        return local  by "root"
        exit
    }
    if (`"`unc'"'!="" & `"`lu'"'==lower(subinstr(`"`unc'"', "\", "/", .))) {
        return scalar ok = 1
        return local  by "unc"
        exit
    }
    if (`"`id'"'!="" & `"`li'"'==`"`id'"') {
        if (`"`lroot'"'!="") {
            capture _dl_islib `"`lroot'"'
            if (_rc==0 & r(islib)==1) {
                return local copyof `"`lroot'"'
                exit
            }
        }
        return scalar ok = 1
        return local  by "id"
    }
end


*===============================================================================
* _dtlb_catalog_findmirror : the per-user copy whose log names this library
*===============================================================================
* For when neither name the loader can make exists: the copy is keyed by an id
* that cannot be read because the library cannot be reached. Every log in the
* cache directory is read for two lines, as the registry reads them, and the
* first whose root or network address is this library's is returned; the
* loader still proves it the usual way. Nothing found: both empty.
*===============================================================================
program define _dtlb_catalog_findmirror, rclass
    version 16
    syntax , dir(string) root(string) [unc(string)]
    return local info ""
    return local csv  ""
    local rn = lower(subinstr(`"`root'"', "\", "/", .))
    if (substr(`"`rn'"', -1, 1)=="/") local rn = substr(`"`rn'"', 1, strlen(`"`rn'"')-1)
    local un = lower(subinstr(`"`unc'"', "\", "/", .))
    capture local logs : dir `"`dir'"' files "*.scans.csv"
    if (_rc) exit
    foreach f of local logs {
        _dtlb_catalog_readstamp, file(`"`dir'/`f'"')
        if (`"`r(stamp)'"'=="") continue
        local lr = lower(subinstr(`"`r(root)'"', "\", "/", .))
        if (substr(`"`lr'"', -1, 1)=="/") local lr = substr(`"`lr'"', 1, strlen(`"`lr'"')-1)
        local lu = lower(subinstr(`"`r(root_unc)'"', "\", "/", .))
        * A bare -exit- inside a loop does not leave the program in Stata; it
        * continues the loop. So the match is kept and the loop broken.
        if ((`"`lr'"'!="" & `"`lr'"'==`"`rn'"') | (`"`un'"'!="" & `"`lu'"'==`"`un'"')) {
            local hit `"`f'"'
            continue, break
        }
    }
    if (`"`hit'"'!="") {
        local base = substr(`"`hit'"', 1, strlen(`"`hit'"') - strlen(".scans.csv"))
        return local info `"`dir'/`hit'"'
        return local csv  `"`dir'/`base'.csv"'
    }
end


*===============================================================================
* _dtlb_catalog_logrow : prepend one row to a cumulative CSV log
*===============================================================================
* Newest first, so the row describing the cache in force is the first data line
* of the file -- readable by eye without scrolling, and cheap to read back over
* SMB because the answer arrives in the first two lines rather than after
* seeking to the end.
*
* The cost of newest-first is that a prepend rewrites the file, so two people
* rescanning the same library in the same second can lose one entry. The log is
* a record, not a ledger -- the catalogue it describes is written the same way
* and carries the same race -- so that is accepted rather than locked against.
*
* The history is capped. An uncapped log on a shared archive grows without
* anyone owning it; keep() rows is a few thousand bytes, and several years of
* rescans at any plausible rate.
*
* OLD ROWS ARE CARRIED DOWN BY COLUMN NAME, NOT BY POSITION (#161). Up to
* 1.16.1 the old header was discarded and the old rows copied as they were.
* When the log had been written in an earlier layout, its rows then sat under
* a header with other columns: a format-1 row (9 fields, with "stata" where
* "platform" is now and no "root") read under the format-2 header put the
* vintage count in root and left seconds empty. Seen on a shared library
* after a rescan on 10 Dec 2026.
*
* So each old row is read under the old header when it has that header's
* number of fields, and under the format-1 layout when it has nine fields and
* says format 1 -- which also repairs a log that an earlier build already
* damaged, where format-1 rows sit under the format-2 header. Its values then
* go to the new columns of the same name; "stata" becomes "platform" as
* "Stata <n>", and a column the old layout did not have is left empty. A row
* that fits neither is dropped: a misaligned row is worse than a missing one,
* because every reader of the log takes its values at their word.
*===============================================================================
program define _dtlb_catalog_logrow, rclass
    version 16
    syntax , file(string) row(string) header(string) [keep(integer 200)]

    * The one earlier layout. Its rows identify themselves: format is 1.
    local fmt1 "scanned_at,user,host,os,stata,datalib,format,n_vintages,seconds"

    _dtlb_catalog_logsplit, line(`"`header'"')
    local nh = r(n)
    forvalues j = 1/`nh' {
        local h`j' `"`r(f`j')'"'
    }
    _dtlb_catalog_logsplit, line(`"`fmt1'"')
    local na = r(n)
    local afmt 0
    forvalues i = 1/`na' {
        local a`i' `"`r(f`i')'"'
        if (`"`a`i''"'=="format") local afmt `i'
    }

    tempfile newlog
    tempname wh rh

    capture file open `wh' using `"`newlog'"', write text replace
    if (_rc) {
        return scalar rc = _rc
        exit
    }

    file write `wh' `"`header'"' _n
    file write `wh' `"`row'"' _n

    local cr = char(13)
    capture confirm file `"`file'"'
    if (_rc==0) {
        capture file open `rh' using `"`file'"', read text
        if (_rc==0) {
            local cap = `keep' - 1
            local k = 0
            file read `rh' line
            local eof = r(eof)
            * The old header, kept this time: it names the old rows' columns.
            local line : subinstr local line "`cr'" "", all
            local same = (`"`macval(line)'"' == `"`header'"')
            _dtlb_catalog_logsplit, line(`"`macval(line)'"')
            local no = r(n)
            forvalues i = 1/`no' {
                local o`i' `"`r(f`i')'"'
            }
            if (`eof'==0) {
                file read `rh' line
                local eof = r(eof)
            }
            while (`eof'==0 & `k' < `cap') {
                local line : subinstr local line "`cr'" "", all
                if (trim(`"`macval(line)'"')!="") {
                    _dtlb_catalog_logsplit, line(`"`macval(line)'"')
                    local nf = r(n)
                    forvalues i = 1/`nf' {
                        local f`i' `"`r(f`i')'"'
                    }
                    local how ""
                    if (`nf'==`no') local how "o"
                    else if (`nf'==`na' & `afmt'>0) {
                        if (`"`f`afmt''"'=="1") local how "a"
                    }
                    if ("`how'"=="o" & `same') {
                        file write `wh' `"`macval(line)'"' _n
                        local k = `k' + 1
                    }
                    else if ("`how'"!="") {
                        local out ""
                        forvalues j = 1/`nh' {
                            local v ""
                            local fromstata ""
                            forvalues i = 1/`nf' {
                                if (`"``how'`i''"'==`"`h`j''"') local v `"`macval(f`i')'"'
                                if (`"``how'`i''"'=="stata") local fromstata `"`macval(f`i')'"'
                            }
                            if (`"`h`j''"'=="platform" & `"`v'"'=="" & `"`fromstata'"'!="") {
                                local v `"Stata `macval(fromstata)'"'
                            }
                            if (`j'==1) local out `"`macval(v)'"'
                            else        local out `"`macval(out)',`macval(v)'"'
                        }
                        file write `wh' `"`macval(out)'"' _n
                        local k = `k' + 1
                    }
                }
                file read `rh' line
                local eof = r(eof)
            }
            file close `rh'
        }
    }
    file close `wh'
    * RETRIED, AND REPORTED (2.2.0). On the NAS a file just written can refuse
    * to be replaced for a moment (rc 603/608, measured 13 Dec 2026); this
    * copy used to be captured and forgotten, so the log silently kept its old
    * first row while the catalogue beside it was new.
    capture _dtlb_catalog_try copy `"`newlog'"' `"`file'"', replace
    return scalar rc = _rc
end


*===============================================================================
* _dtlb_catalog_try : a file command, retried through a share's transient locks
*===============================================================================
* On the CORISCO NAS (SMB over Tailscale), Stata's own writes fail now and then
* right after a write or a copy: -copy, replace- and -export ..., replace- over
* an existing file with rc 603/608, -erase- of a file just copied from with
* 608, while the file is not read-only and the same call succeeds a moment
* later. Measured 13 Dec 2026, three runs each; never on local disk. So a write
* that replaces or removes a file is retried, at 0.2, 0.4 and 0.8 s, on those
* two codes only; anything else is returned at once. Creating a NEW file is not
* passed through here: a read-only library answers 603 to that every time, and
* waiting on it would only make the refusal slower.
*===============================================================================
program define _dtlb_catalog_try
    version 16
    local rc 0
    forvalues t = 0/3 {
        if (`t'>0) sleep `=100 * 2^`t''
        capture `0'
        local rc = _rc
        if (!inlist(`rc', 603, 608)) continue, break
    }
    exit `rc'
end


*===============================================================================
* _dtlb_catalog_replace : put a file in place of another
*===============================================================================
* Python's os.replace where Stata has Python: one rename on the server, which
* a reader sees as the old file or the new, and which did not fail once in the
* probe. Otherwise copy over the target and remove the source. Both retried.
*===============================================================================
program define _dtlb_catalog_replace
    version 16
    syntax , from(string) to(string)
    local rc 1
    if (`"$DTLB_NOPYTHON"'=="") {
        capture _dtlb_catalog_try python: import os as _dlo; _dlo.replace(r"`from'", r"`to'")
        local rc = _rc
    }
    if (`rc') {
        capture _dtlb_catalog_try copy `"`from'"' `"`to'"', replace
        local rc = _rc
        if (`rc'==0) capture _dtlb_catalog_try erase `"`from'"'
    }
    exit `rc'
end


*===============================================================================
* _dtlb_catalog_sha256 : a file's SHA-256, through Stata's Python
*===============================================================================
* The writer records it in the sidecar and the readers compare it (review of
* #200): bytes and rows alone pass an edit that keeps the length, such as v01
* turned into v02. Read in pieces of 1 MB, so an index of any size is hashed
* without being held whole. r(sha) is empty when Stata has no Python, or when
* $DTLB_NOPYTHON is set (the tests); the reader then checks bytes, rows and
* walk_id only. Measured on the laptop (Stata 17, 14 Dec 2026): 0.40 s for
* the first call of a session, which starts Python, then about 5 ms a call on
* a file of 190 KB.
*===============================================================================
program define _dtlb_catalog_sha256, rclass
    version 16
    syntax , file(string)
    local sha ""
    if (`"$DTLB_NOPYTHON"'=="") {
        capture python: import hashlib as _dlh, sfi as _dls; _dlx = _dlh.sha256(); _dlf = open(r"`file'", "rb"); [_dlx.update(_dlc) for _dlc in iter(lambda: _dlf.read(1048576), b"")]; _dlf.close(); _dls.Macro.setLocal("sha", _dlx.hexdigest())
        if (_rc) local sha ""
    }
    return local sha `"`sha'"'
end


*===============================================================================
* _dtlb_catalog_pairwrite : a CSV and its sidecar, written so a reader can trust them
*===============================================================================
* THE CSV AND ITS SIDECAR TRAVEL TOGETHER (2.2.0, plan section 4.3). The
* sidecar says what the CSV is -- which walk wrote it, from where, how many
* rows and bytes -- and the reader refuses a CSV whose sidecar does not
* describe it, so a copy that replaced one file but not the other fails
* loudly instead of being read as the other's.
*
* A WRITE IS NOT DONE UNTIL IT READS BACK (section 6.1). The NAS has reported
* successful writes of zero-filled files before. So: the CSV is exported to a
* local temporary file and measured there (bytes and Stata's CRC; SHA-256 too
* when Stata has Python); each file is copied to a temporary name beside its
* target, named by the walk so a leftover never collides; the copy is read
* back and must match; only then is it put in place, and the result read back
* again. A copy that does not match is removed and never renamed into place,
* so the file that was there before is left as it was.
*
* head() is a local file holding the sidecar down to its "file:" section; the
* section is written here, where the numbers are known. vars() limits the
* export, as the catalogue drops its in-memory path column.
*
* Returns r(rc) (0 or the code of the step that failed), r(step) (export,
* copy, readback, replace, verify, replace_yml, verify_yml), r(rows),
* r(bytes), r(sha256), r(yml). For the tests: global DTLB_TEST_BADCOPY
* truncates the copy; DTLB_TEST_NOREAD makes its read-back fail, and
* DTLB_TEST_BADVERIFY changes the CSV after it is put in place, each only for
* a target whose path contains the global's text.
*===============================================================================
program define _dtlb_catalog_pairwrite, rclass
    version 16
    syntax , frame(name) csv(string) walkid(string) head(string) [vars(string)]

    local yml = substr(`"`csv'"', 1, strlen(`"`csv'"') - 4) + ".yml"
    return local yml `"`yml'"'
    return local step ""
    return scalar rc = 0

    * ---- measured where it is cheap and nothing else can hold the file -------
    tempfile lc ly
    capture frame `frame': export delimited `vars' using `"`lc'"', replace
    if (_rc) {
        return scalar rc = _rc
        return local step "export"
        exit
    }
    frame `frame': local rows = _N
    capture quietly checksum `"`lc'"'
    if (_rc) {
        return scalar rc = _rc
        return local step "export"
        exit
    }
    local bytes = r(filelen)
    local crc   = r(checksum)
    _dtlb_catalog_sha256, file(`"`lc'"')
    local sha `"`r(sha)'"'
    frame `frame': quietly ds `vars'
    local _vl `"`r(varlist)'"'
    local cols ""
    foreach v of local _vl {
        if (`"`cols'"'!="") local cols `"`cols', "'
        local cols `"`cols'"`v'""'
    }
    local fname = substr(`"`csv'"', strrpos(subinstr(`"`csv'"', "\", "/", .), "/") + 1, .)

    capture copy `"`head'"' `"`ly'"', replace
    tempname yh
    file open `yh' using `"`ly'"', write text append
    file write `yh' "file:" _n
    file write `yh' `"  name: "`fname'""' _n
    file write `yh' "  rows: `rows'" _n
    file write `yh' "  bytes: `bytes'" _n
    file write `yh' `"  sha256: "`sha'""' _n
    file write `yh' `"  columns: [`cols']"' _n
    file close `yh'
    capture quietly checksum `"`ly'"'
    if (_rc) {
        return scalar rc = _rc
        return local step "export"
        exit
    }
    local ybytes = r(filelen)
    local ycrc   = r(checksum)

    return scalar rows  = `rows'
    return scalar bytes = `bytes'
    return local  sha256 `"`sha'"'

    * ---- beside the target, read back, then into place ---------------------
    *
    * A BARE -exit- INSIDE A LOOP DOES NOT LEAVE THE PROGRAM: it continues the
    * loop. Each failure therefore records its code and step and breaks, and
    * the program leaves after the loop -- measured: with -exit- in place, a
    * copy that failed to read back went on to the sidecar, and the code the
    * caller saw was that of a later, harmless step (601, not 693).
    *
    * EVERY READ-BACK IS CAPTURED (review of #195). The read can fail on the
    * NAS as the write can (601/603/608), and an uncaptured -checksum- there
    * left the program altogether: the caller, which runs the save under
    * -capture-, lost the per-user copy as well, and the temporary file stayed
    * in the library. A read that fails is a copy that did not read back.
    *
    * THE STEP SAYS WHICH FILE (review of #195), because the consequence
    * differs: up to "readback" nothing has been replaced and the old pair
    * stands; "replace" and "verify" are the CSV, "replace_yml" and
    * "verify_yml" its sidecar. The note is worded from it (savenote).
    local tc `"`csv'.`walkid'.tmp"'
    local ty `"`yml'.`walkid'.tmp"'
    local frc 0
    local fstep ""
    foreach pair in "lc tc bytes crc" "ly ty ybytes ycrc" {
        tokenize `pair'
        capture copy `"``1''"' `"``2''"', replace
        if (_rc) {
            local frc = _rc
            local fstep "copy"
            continue, break
        }
        if (`"$DTLB_TEST_BADCOPY"'!="" & "`1'"=="lc") {
            tempname bh
            file open `bh' using `"``2''"', write text replace
            file write `bh' "truncated" _n
            file close `bh'
        }
        local _cf `"``2''"'
        if (`"$DTLB_TEST_NOREAD"'!="" & strpos(`"`csv'"', `"$DTLB_TEST_NOREAD"')) local _cf `"``2''.unreadable"'
        capture quietly checksum `"`_cf'"'
        if (_rc | r(filelen)!=``3'' | r(checksum)!=``4'') {
            local frc 693
            local fstep "readback"
            continue, break
        }
    }
    if (`frc') {
        capture _dtlb_catalog_try erase `"`tc'"'
        capture _dtlb_catalog_try erase `"`ty'"'
        return scalar rc = `frc'
        return local step "`fstep'"
        exit
    }
    * The CSV first, then its sidecar. Between the two a reader finds a new CSV
    * under an old sidecar, which the pairing rule refuses: a moment's rescan,
    * never a wrong answer.
    foreach pair in "tc csv bytes crc" "ty yml ybytes ycrc" {
        tokenize `pair'
        local _sfx = cond("`1'"=="ty", "_yml", "")
        capture _dtlb_catalog_replace, from(`"``1''"') to(`"``2''"')
        if (_rc) {
            local frc = _rc
            local fstep "replace`_sfx'"
            continue, break
        }
        if (`"$DTLB_TEST_BADVERIFY"'!="" & "`1'"=="tc" & strpos(`"`csv'"', `"$DTLB_TEST_BADVERIFY"')) {
            tempname vh
            file open `vh' using `"``2''"', write text replace
            file write `vh' "changed after it was put in place" _n
            file close `vh'
        }
        capture quietly checksum `"``2''"'
        if (_rc | r(filelen)!=``3'' | r(checksum)!=``4'') {
            local frc 693
            local fstep "verify`_sfx'"
            continue, break
        }
    }
    if (`frc') {
        capture _dtlb_catalog_try erase `"`tc'"'
        capture _dtlb_catalog_try erase `"`ty'"'
        return scalar rc = `frc'
        return local step "`fstep'"
    }
end


*===============================================================================
* _dtlb_catalog_sidecar : read a sidecar, without the yaml package
*===============================================================================
* The format is fixed and written by pairwrite, so it is read by hand: two
* levels of "key: value", values in double quotes unless numbers or booleans.
* Measured on a sidecar of this size: 20 reads in 0.03 s by hand, against
* 0.10 s with yaml's fastread and 0.39 s without it -- and yaml is an optional
* dependency, which nothing may need in order to work.
*
* Returns r(found), and each field by its path with "_" between levels:
* r(walk_id), r(kind), r(format), r(library_id), r(library_root),
* r(library_root_unc), r(file_name), r(file_rows), r(file_bytes),
* r(file_sha256), r(walk_complete), ...
*===============================================================================
program define _dtlb_catalog_sidecar, rclass
    version 16
    syntax , file(string)
    return scalar found = 0
    tempname fh
    capture file open `fh' using `"`file'"', read text
    if (_rc) exit
    local sect ""
    file read `fh' l
    while (r(eof)==0) {
        local l = subinstr(`"`macval(l)'"', char(13), "", .)
        local t = trim(`"`macval(l)'"')
        local c = strpos(`"`macval(t)'"', ":")
        if (`c'>1 & substr(`"`macval(t)'"', 1, 1)!="#") {
            local ind = (substr(`"`macval(l)'"', 1, 1)==" ")
            local k = substr(`"`macval(t)'"', 1, `c'-1)
            local v = trim(substr(`"`macval(t)'"', `c'+1, .))
            if (!`ind' & `"`macval(v)'"'=="") local sect "`k'_"
            else {
                if (!`ind') local sect ""
                if (substr(`"`macval(v)'"', 1, 1)==char(34) & substr(`"`macval(v)'"', -1, 1)==char(34)) {
                    local v = substr(`"`macval(v)'"', 2, strlen(`"`macval(v)'"') - 2)
                    local v = subinstr(`"`macval(v)'"', "\" + char(34), char(34), .)
                    local v = subinstr(`"`macval(v)'"', "\\", "\", .)
                }
                return local `sect'`k' `"`macval(v)'"'
            }
        }
        file read `fh' l
    }
    file close `fh'
    return scalar found = 1
end


*===============================================================================
* _dtlb_catalog_yq : a value as a double-quoted YAML string
*===============================================================================
* Every string in a sidecar is quoted (plan D5): unquoted, YAML reads no, on,
* off and yes as booleans and 1.10 as the number 1.1, so a survey code, a host
* or a version could come back as something else.
*===============================================================================
program define _dtlb_catalog_yq
    version 16
    args out val
    * macval() AT EVERY USE (review of #197): a value holding $ or ` -- a
    * path can, //server/data$ is an admin share -- is written as it came in,
    * not expanded as a macro. Measured in Stata 17 with global dtlbqa set:
    * with macval() on the first line only, C:/lib$dtlbqa/x was written as
    * "C:/libEXPANDED/x", because the second and third lines expanded it
    * again. Callers pass the value with macval() too.
    local v = subinstr(`"`macval(val)'"', "\", "\\", .)
    local v = subinstr(`"`macval(v)'"', char(34), "\" + char(34), .)
    c_local `out' `"`=char(34)'`macval(v)'`=char(34)'"'
end


*===============================================================================
* _dtlb_catalog_logsplit : split one line of a scan log into its fields
*===============================================================================
* The log is written unquoted, so a split on every comma is exact; empty fields
* are kept ("a,,b" is three fields, and "a," two). r(n) is the field count,
* r(f1) ... r(f<n>) the fields.
*===============================================================================
program define _dtlb_catalog_logsplit, rclass
    version 16
    syntax , [line(string)]

    local rest `"`macval(line)'"'
    local n 0
    local more 1
    while (`more') {
        local n = `n' + 1
        local p = strpos(`"`macval(rest)'"', ",")
        if (`p'==0) {
            return local f`n' `"`macval(rest)'"'
            local more 0
        }
        else {
            return local f`n' = substr(`"`macval(rest)'"', 1, `p' - 1)
            local rest = substr(`"`macval(rest)'"', `p' + 1, .)
        }
    }
    return scalar n = `n'
end


*===============================================================================
* _dtlb_catalog_save : persist the catalogue beside the library and locally
*===============================================================================
* Called only from the scan, so the clock resets exactly when the library was
* actually re-read. A save that fails is NOT an error: a curated archive is
* often read-only for the people reading it, and refusing to list a library you
* cannot write to would be a worse failure than not caching it.
*
* WHAT THE SIDECAR RECORDS, AND WHY IT IS NOT A NUMBER
*
* Through 1.14.x this file held one integer, a Stata day number. That is not
* portable, and the failure is silent rather than loud: 24352 means 03 Sep 2026
* to Stata, whose epoch is 1960-01-01, and 03 Sep 2036 to R and Python, whose
* epoch is 1970-01-01. Ten years wrong, no error, and a cache-age check built
* on it in either language would call every catalogue fresh forever. The 3,653
* days between the two epochs are exactly the bug.
*
* It is now ISO 8601 local time, which all three read without being told an
* epoch. These three are MEASURED, not assumed -- each was run against a file
* this code wrote:
*
*     Stata   date(substr(scanned_at,1,10), "YMD")
*     Python  datetime.fromisoformat(scanned_at)          -- stdlib, no args
*     R       as.Date(substr(scanned_at, 1, 10))
*             as.POSIXct(scanned_at, format="%Y-%m-%dT%H:%M:%S")   for the time
*
* NOT the obvious R spelling. A bare as.POSIXct(scanned_at) LOOKS right and is
* wrong twice over: R does not parse the T separator, so it silently drops the
* time and keeps midnight, and as.Date() on a POSIXct then converts through
* UTC, moving a CEST morning back to the PREVIOUS DAY. Measured: a stamp
* written at 11:05 on 03 Sep read back as 02 Sep, with no warning. That is the
* same off-by-one-day class of error, and the same silence, that made the
* Stata day number unusable -- so it is written down rather than rediscovered.
*
* The rest of the row answers "who last scanned this, from where, and how big
* was the result" -- the question anyone sharing an archive asks first when a
* catalogue looks wrong. All of it comes from c() and costs nothing to collect.
*===============================================================================
*===============================================================================
* _dtlb_catalog_savenote -- say what happened to the two copies of a scan
*
* One routine for every caller, so a direct -_dtlb_catalog, scan- and a scan
* run under -capture- by datalib or datalib list print the same words. Takes
* the facts the scan returned in r(); prints nothing when both copies were
* written to a library.
*
* The recovery is part of the message, not a separate page: when no copy was
* saved, the catalogue was kept in frame dtlb_catalog_unsaved, and the note
* gives the one line that writes it to a folder the user CAN write to. A user
* on a read-only share is the person most likely to need that line, and least
* likely to know frames exist.
*
* WARNING OR NOTE (#235). A write that failed is a Warning, whichever copy it
* was, naming the copy and where it was to go. A copy not written on purpose
* -- a folder that is not a library, a marker left as a file, a walk that
* found nothing over a catalogue that lists vintages -- is a Note, or for the
* refused walk a Warning that says nothing was replaced. The export line is
* printed only when no copy was saved: with one in place, nothing is lost.
*===============================================================================
program define _dtlb_catalog_savenote
    version 16
    syntax , [root(string) savedlib(integer 1) savedlocal(integer 1)       ///
              markerfile(integer 0) notalib(integer 0) saverc(integer 0)   ///
              librc(integer 0) locrc(integer 0) libcsv(string)             ///
              loccsv(string) unsaved(string) sharedwith(string)            ///
              libstep(string) locstep(string) refused(integer 0)           ///
              keptn(integer 0) savefail(integer 0)]

    * A WALK THAT FOUND NOTHING, OVER A CATALOGUE THAT LISTS VINTAGES (#231):
    * nothing was written, so this is the whole story. The files are named
    * so that a library that really was emptied can be recorded as such.
    if (`refused') {
        local _v = cond(`keptn'==1, "vintage", "vintages")
        display as error `"{p}Warning: the scan of {bf:`root'} found no vintages, but the catalogue saved for it lists `keptn' `_v'. Nothing was saved, so that catalogue stays as it was: a library that reads as empty is more often unreachable for a moment, or the wrong folder, than emptied.{p_end}"'
        display as text `"{p}If the library really is empty now, delete the saved catalogue and scan again. Its files are:{p_end}"'
        if (`"`libcsv'"'!="") _dtlb_catalog_showpath, path(`"`libcsv'"')
        if (`"`loccsv'"'!="") _dtlb_catalog_showpath, path(`"`loccsv'"')
        exit
    }

    * The writer itself failed (rc from the call, not from an export): no
    * copy is known to exist, and the paths may be empty.
    if (`saverc') {
        display as error `"{p}Warning: the catalogue of {bf:`root'} could not be saved (error r(`saverc')).{p_end}"'
    }
    else if (`markerfile') {
        local own = cond(`savedlocal', " Your own copy is still cached.", "")
        display as text `"{p}Note: {bf:`root'} keeps its marker as a FILE named {bf:.datalib}, so the shared catalogue cannot be written beside it.`own' To share one, convert the marker to a folder: move its contents into {bf:.datalib/marker} and remove the file.{p_end}"'
    }
    else if (`notalib') {
        local own = cond(`savedlocal', " Your own copy is cached, so the result is still readable.", "")
        display as text `"{p}Note: {bf:`root'} does not look like a datalib library -- it is not named {bf:datalib}, carries no {bf:.datalib} marker, and holds no {bf:<CCC>/<CCC>_*} folders. Nothing was written into it: a scan records what an archive holds and never makes one.`own' If this is the wrong path, that is what the message is for.{p_end}"'
    }
    * PATHS GO ON THEIR OWN LINE, outside the {p} paragraph. A path has no
    * spaces for SMCL to break at, and the per-user cache name runs past 100
    * characters; inside {p} the line holding it was cut at the line width
    * and the words after it were lost -- measured in the 2.1.1 test log,
    * where "so datalib on this computer still uses this scan" never printed.
    * A plain -display- line is cut too (batch logs, at c(linesize)), so the
    * path is split across lines by _dtlb_catalog_showpath at the line width.
    * WORDED FROM THE STEP THAT FAILED (review of #195). r(693) used to say
    * "the copy that was there is unchanged" whatever the step, but a verify
    * that fails comes after the CSV was put in place, and a sidecar that
    * could not be replaced leaves a new CSV under the old sidecar. Readers
    * are safe either way -- the pairing rule refuses the pair -- but the
    * words have to say what is on the disk.
    else if (!`savedlib') {
        if ("`libstep'"=="readback") display as error `"{p}Warning: the shared catalogue was written to a temporary file beside the library but did not read back as written (error r(`librc')), so it was not put in place; the copy that was there is unchanged. It was to be written to:{p_end}"'
        else if ("`libstep'"=="replace") display as error `"{p}Warning: the shared catalogue could not be put in place (error r(`librc')); the copy that was there is unchanged. It was to be written to:{p_end}"'
        else if ("`libstep'"=="replace_yml") display as error `"{p}Warning: the shared catalogue was put in place, but its sidecar could not be (error r(`librc')). Until the next scan, readers will refuse the shared copy and scan again. It is at:{p_end}"'
        else if (inlist("`libstep'", "verify", "verify_yml")) display as error `"{p}Warning: the shared catalogue was put in place but did not read back as written (error r(`librc')). Readers will refuse it and scan again until the next scan writes it again. It is at:{p_end}"'
        else if ("`libstep'"=="log") display as error `"{p}Warning: the shared catalogue was written, but the history beside it ({bf:scans.csv}) could not be updated (error r(`librc')). It is at:{p_end}"'
        else display as error `"{p}Warning: the shared catalogue could not be written (error r(`librc')). The drive may be read-only, or you may not have write access to it. It was to be written to:{p_end}"'
        _dtlb_catalog_showpath, path(`"`libcsv'"')
        if (`savedlocal') {
            display as text `"{p}Your own copy was saved, so datalib on this computer still uses this scan. It is at:{p_end}"'
            _dtlb_catalog_showpath, path(`"`loccsv'"')
        }
    }

    * Said separately, and as a warning: losing the local copy costs the
    * user a full rescan on the next call, which on a large share is an hour.
    * WORDED FROM THE STEP, as the library's note is (review of #197): after
    * "verify" or "replace_yml" the CSV is already in place and "could not be
    * written" was untrue; and with the library's copy saved, the next call
    * reads that one rather than scanning again.
    if (!`saverc' & !`savedlocal') {
        if (`savedlib') local _then "datalib on this computer reads the copy beside the library instead"
        else            local _then "the next call will scan the library again"
        if ("`locstep'"=="replace_yml") display as error `"{p}Warning: your own copy of the catalogue was put in place, but its sidecar could not be (error r(`locrc')), so it will be refused and `_then'. It is at:{p_end}"'
        else if (inlist("`locstep'", "verify", "verify_yml")) display as error `"{p}Warning: your own copy of the catalogue was put in place but did not read back as written (error r(`locrc')), so it will be refused and `_then'. It is at:{p_end}"'
        else if ("`locstep'"=="log") display as error `"{p}Warning: your own copy of the catalogue was written, but its history ({bf:scans.csv}) could not be updated (error r(`locrc')), so `_then'. It is at:{p_end}"'
        else {
            local either = cond(`savedlib', "", " either")
            display as error `"{p}Warning: your own copy of the catalogue could not be written`either' (error r(`locrc')), so `_then'. It was to be written to:{p_end}"'
        }
        _dtlb_catalog_showpath, path(`"`loccsv'"')
        display as text `"{p}To keep your copies in a folder you can write to, add {bf:catalog_cache:} {it:folder} to your block in datalib_config.yml, or for this session type {bf:global datalib_catalog_cache} {it:folder}. Type {bf:datalib config, list} to see the folder in use.{p_end}"'
    }

    * Only when no copy was saved (#235): with one in place, the advice
    * suggested a loss that had not happened.
    if (`savefail') {
        display as error `"{p}No copy of the catalogue of {bf:`root'} was saved, so the command stops with an error.{p_end}"'
    }
    if (`"`unsaved'"' != "") {
        display as text `"{p}The catalogue is still in memory, in frame {bf:`unsaved'}. To save it to a folder you can write to, type:{p_end}"'
        display as text `"{p 4 4 2}{cmd:frame `unsaved': export delimited using "}{it:folder}{cmd:/catalog.csv", replace}{p_end}"'
    }

    * TWO FOLDERS, ONE ID (review of #191): said whatever else happened, since
    * it is about the library, not about this save. Paths on their own lines,
    * for the reason given above.
    if (`"`sharedwith'"' != "") {
        display as text `"{p}Note: this library carries the same library id as another library folder, so the two share one cached catalogue on this computer and each scan of one replaces the other's. Copying a library folder copies its id. The other folder is:{p_end}"'
        _dtlb_catalog_showpath, path(`"`sharedwith'"')
        display as text `"{p}If this folder is a copy, give it an id of its own:{p_end}"'
        display as text `"{p 4 4 2}{cmd:datalib config, libraryid new root(}{it:this folder}{cmd:)}{p_end}"'
    }
end


*===============================================================================
* _dtlb_catalog_keptrows : how many vintages the saved copies of a library list
*===============================================================================
* Asked only when a walk found none (#231), so the cost -- reading a CSV back
* over SMB -- is paid on the rare path. Counts the data lines, every
* non-empty line but the header, of the shared copy and of this user's own
* (by key, and by the root-derived name a copy from before the key carries),
* and returns the largest: any one of them listing vintages is a catalogue an
* empty walk must not replace. r(n) is missing when none of the files exists.
* The path column holds no line breaks (rows are relative paths, 2.1.2), so a
* line is a row. Counted in Mata (_dtlb_catalog_datarows, at the end of this
* file), so no CSV line is ever expanded as a Stata macro.
*
* r(libcsv) and r(loccsv) name the files that exist, for the note: the
* per-user copy by key, else the one named by the root.
*
* A PER-USER COPY COUNTS ONLY WHERE IT DESCRIBES THIS LIBRARY, by the rule
* the loader serves it by (_dtlb_catalog_mirrorok): its scan log names this
* root, this network address, or this id with no other library at the root
* it records. Copying a library folder copies its id, and with it the key
* of the per-user copy, so a near-empty copy of a library found the
* original's catalogue under its own key and was refused a save it needed
* (TEST 16c). The shared copy is read from inside the root, which is proof.
*===============================================================================
program define _dtlb_catalog_keptrows, rclass
    version 16
    syntax , root(string)
    _dtlb_catalog_libkey, root(`"`root'"')
    local libid  `"`r(id)'"'
    local libunc `"`r(unc)'"'
    _dtlb_catalog_cachedirs, root(`"`root'"') key(`"`r(key)'"')
    local libcsv  `"`r(libcsv)'"'
    local loccsv  `"`r(loccsv)'"'
    local locinfo `"`r(locinfo)'"'
    local legcsv  `"`r(legcsv)'"'
    local leginfo `"`r(leginfo)'"'
    local _rn = lower(subinstr(`"`root'"', "\", "/", .))
    if (substr(`"`_rn'"', -1, 1)=="/") local _rn = substr(`"`_rn'"', 1, strlen(`"`_rn'"')-1)
    local n = .
    foreach f in libcsv loccsv legcsv {
        if ("`f'"!="libcsv") {
            if ("`f'"=="loccsv") local _inf `"`locinfo'"'
            else                 local _inf `"`leginfo'"'
            capture confirm file `"`_inf'"'
            if (_rc) {
                local `f' ""
                continue
            }
            _dtlb_catalog_mirrorok, info(`"`_inf'"') rn(`"`_rn'"') ///
                id(`"`libid'"') unc(`"`libunc'"')
            if (r(ok)!=1) {
                local `f' ""
                continue
            }
        }
        mata: st_local("_k", strofreal(_dtlb_catalog_datarows(st_local("`f'"))))
        if (missing(`_k')) local `f' ""
        else local n = max(`n', `_k')
    }
    if (`"`loccsv'"'=="") local loccsv `"`legcsv'"'
    return scalar n = `n'
    return local libcsv `"`libcsv'"'
    return local loccsv `"`loccsv'"'
end


* Print a path indented, split into pieces that fit the line. A path has no
* spaces, so neither SMCL {p} nor a plain -display- will break it: both cut
* the line at c(linesize) and the rest is lost (measured in batch Stata).
program define _dtlb_catalog_showpath
    version 16
    syntax , path(string)
    local w = max(20, c(linesize) - 6)
    local s `"`path'"'
    while (ustrlen(`"`s'"') > 0) {
        display as result "    " usubstr(`"`s'"', 1, `w')
        local s = usubstr(`"`s'"', `w' + 1, .)
    }
end


program define _dtlb_catalog_save, rclass
    version 16
    syntax , root(string) [n_versions(integer 0) seconds(string)]

    return scalar saved_lib   = 0
    return scalar saved_local = 0

    capture frame dtlb_catalog: describe, short
    if (_rc) exit

    * The library's identity (2.2.0): names the per-user copy, and goes into
    * the log so a reader can prove the copy describes this library.
    _dtlb_catalog_libkey, root(`"`root'"')
    local libid  `"`r(id)'"'
    local libunc `"`r(unc)'"'
    local libkey `"`r(key)'"'
    * The name this user's libraries: block gives it, recorded so another
    * machine can find the library by that name (plan section 6.2, step 3.3).
    _dtlb_catalog_libname, root(`"`root'"')
    local libname `"`r(name)'"'

    _dtlb_catalog_cachedirs, root(`"`root'"') key(`"`libkey'"')
    local legcsv  `"`r(legcsv)'"'
    local leginfo `"`r(leginfo)'"'
    local root    `"`r(root)'"'
    local libdir  `"`r(libdir)'"'
    local libcsv  `"`r(libcsv)'"'
    local libinfo `"`r(libinfo)'"'
    local locdir  `"`r(locdir)'"'
    local loccsv  `"`r(loccsv)'"'
    local locinfo `"`r(locinfo)'"'
    local oldcsv     `"`r(oldcsv)'"'
    local oldinfo    `"`r(oldinfo)'"'
    local oldlegcsv  `"`r(oldlegcsv)'"'
    local oldleginfo `"`r(oldleginfo)'"'

    * The stamp and the walk_id that names this scan in the log and in every
    * row it wrote (2.1.2): _dtlb_catalog_walkstamp, shared with the index.
    _dtlb_catalog_walkstamp
    local stamp   `"`r(stamp)'"'
    local walk_id `"`r(walk_id)'"'
    capture frame dtlb_catalog: confirm variable walk_id
    if (_rc) capture frame dtlb_catalog: gen strL walk_id = ""
    capture frame dtlb_catalog: replace walk_id = "`walk_id'"

    local n = `n_versions'
    if (`n'==0) {
        capture frame dtlb_catalog: quietly count
        if (_rc==0) local n = r(N)
    }

    * FORMAT is the catalogue schema version, not the package version. A reader
    * needs to know whether it can parse the file; the package version is here
    * for the audit trail: the datalib release that wrote the scan, not the
    * stamp of this file (#226).
    *
    * READ, NOT TYPED (#161): _dtlb_catalog_pkgver.
    * 3 (2.1.2): rows carry relpath and walk_id, and no absolute path.
    local fmt 3
    _dtlb_catalog_pkgver
    local pkg `"`r(pkg)'"'

    * PLATFORM, not "stata". This file is a contract, not a Stata artefact:
    * an R or Python client that rescans a library writes the same log, and a
    * column named stata forces it to either lie or leave the field blank.
    * Name and version together, because "which R" matters as much as "R".
    *
    * ROOT is carried so the log identifies the library it describes without
    * being opened alongside the catalogue. That is what lets datalib config
    * enumerate every library this installation has ever scanned by reading
    * two lines per cache file, rather than parsing filenames that were
    * lowercased and punctuation-folded on the way in and cannot be reversed.
    local platform "Stata `c(stata_version)'"
    * ROOT_UNC AND WALK_ID, appended (2.1.2). root_unc is the network address
    * of the root where one is known -- empty until the library-identity work
    * fills it -- so a reader elsewhere can tell it is the same library under
    * another drive letter. Appended, so older rows are carried down under
    * their own names by _dtlb_catalog_logrow and simply leave both empty.
    * LIBRARY_ID, appended (2.2.0): the id in the marker when there is one.
    * root_unc is filled from 2.2.0 too. Together they let the loader accept
    * the per-user copy under any spelling of the library (_dtlb_catalog_load).
    local root_unc `"`libunc'"'
    * REPLACES, appended (review of #197): the stamp the library's own log
    * carried when this scan was saved -- the scan this one replaces. When
    * the library's copy then cannot be written (a read-only share), the
    * library keeps that stamp and this user's copy, which is newer, names
    * it; the loader serves this user's copy while the library still carries
    * the stamp it names, and the library's again once anyone rescans it. It
    * used to serve the library's older copy, while the note said this scan
    * was the one in use. A stamp compared with a stamp, never with a clock:
    * the stamps are local times, and the machines may not share a zone.
    _dtlb_catalog_readstamp, file(`"`libinfo'"')
    local replaces `"`r(stamp)'"'
    local header "scanned_at,user,host,os,platform,datalib,format,root,n_vintages,seconds,root_unc,walk_id,library_id,replaces"
    local row "`stamp',`c(username)',`c(hostname)',`c(os)',`platform',`pkg',`fmt',`root',`n',`seconds',`root_unc',`walk_id',`libid',`replaces'"

    * Create it if it is not there. A library that has never been scanned has
    * no .datalib yet, and one whose folder was removed by hand should get it
    * back on the next scan rather than silently stop recording.
    *
    * THE ONE CASE THAT CANNOT WORK, and must therefore be said out loud: on a
    * library whose .datalib is still the legacy marker FILE, a directory of
    * that name cannot be created. mkdir fails, every write below fails with
    * it, and the only sign would be a library that never grows a catalogue.
    * So it is detected, recorded in r(marker_file), and the local mirror
    * still gets written -- the reader keeps a working cache.
    *
    * RECORDED HERE, SAID BY THE CALLER. This routine runs under -capture-,
    * which suppresses its output entirely, so a display here is written for
    * nobody; _dtlb_catalog reads the flag back and prints the note. See the
    * comment at that call.
    * WRITING A CATALOGUE MUST NOT CREATE A LIBRARY. Creating <root>/.datalib
    * is precisely what makes _dl_islib call a directory a library, so doing
    * it unconditionally meant a scan PROMOTED whatever it was pointed at --
    * permanently, and silently. Measured on a folder holding one text file:
    * r(islib) was 0 before the scan and 1 after it, and the mirror the scan
    * also leaves kept the directory in -datalib config, list- as a library
    * from then on. A mistyped path did not merely fail; it changed what the
    * directory WAS. (Found on a live machine: C:/Users/<user>/.config was
    * listed as a library, state "ok", because something had once scanned it.)
    *
    * So the folder is created only for a root that is ALREADY a library by
    * some other test -- named datalib, carrying a marker, or holding the
    * <CCC>/<CCC>_* structure. A scan records what an archive contains; it
    * never decides that a directory is one.
    *
    * Three shapes, three answers. A dot-DIRECTORY is already there and needs
    * nothing. A marker FILE cannot become a directory, and that case is
    * reported rather than converted, because a library this command did not
    * create is not its to restructure. Anything else is checked before a
    * folder is written into it.
    return scalar marker_file   = 0
    return scalar not_a_library = 0
    capture __dtlb_libdir, root(`"`root'"')
    local _layout = cond(_rc, "none", `"`r(layout)'"')
    if ("`_layout'"=="file") {
        return scalar marker_file = 1
    }
    else if ("`_layout'"!="dir") {
        capture _dl_islib `"`root'"'
        if (_rc | r(islib)!=1) return scalar not_a_library = 1
        else capture mkdir `"`libdir'"'
    }
    * THE PATHS AND THE ERROR CODES GO BACK WITH THE FLAGS (2.1.1). A note
    * that says "could not be written" without saying where, or why, leaves
    * the user to guess which of two copies failed and whether it was a
    * permission or a missing drive. Codes are recorded per copy; a log row
    * that could not be confirmed counts as a failed save with the code of
    * that check, since the reader needs both files.
    return local libcsv `"`libcsv'"'
    return local loccsv `"`loccsv'"'
    return scalar lib_rc = 0
    return scalar loc_rc = 0
    return local  lib_step ""
    return local  loc_step ""

    * THE SIDECAR (2.2.0, plan section 4.3): what each CSV is -- the walk that
    * wrote it, from which machine and library, how many rows and bytes -- so a
    * reader can refuse a CSV its sidecar does not describe. The head is the
    * same for both copies; pairwrite adds the file: section, where the numbers
    * are known. Every string quoted (_dtlb_catalog_yq).
    tempfile shead
    tempname sh
    local _sec = cond(`"`seconds'"'=="", "-1", `"`seconds'"')
    foreach k in walk_id stamp host user os platform pkg libid libname root libunc {
        if ("`k'"=="host")      local _v `"`c(hostname)'"'
        else if ("`k'"=="user") local _v `"`c(username)'"'
        else if ("`k'"=="os")   local _v `"`c(os)'"'
        else                    local _v `"`macval(`k')'"'
        _dtlb_catalog_yq q_`k' `"`macval(_v)'"'
    }
    file open `sh' using `"`shead'"', write text replace
    file write `sh' "format: 1" _n
    file write `sh' `"kind: "catalog""' _n
    file write `sh' `"walk_id: `q_walk_id'"' _n
    file write `sh' `"created: `q_stamp'"' _n
    file write `sh' `"host: `q_host'"' _n
    file write `sh' `"user: `q_user'"' _n
    file write `sh' `"os: `q_os'"' _n
    file write `sh' `"platform: `q_platform'"' _n
    file write `sh' `"datalib: `q_pkg'"' _n
    file write `sh' "library:" _n
    file write `sh' `"  id: `q_libid'"' _n
    file write `sh' `"  name: `q_libname'"' _n
    file write `sh' `"  root: `q_root'"' _n
    file write `sh' `"  root_unc: `q_libunc'"' _n
    file write `sh' "walk:" _n
    file write `sh' "  complete: true" _n
    file write `sh' "  n_vintages: `n'" _n
    file write `sh' "  seconds: `_sec'" _n
    file close `sh'

    * NO ABSOLUTE PATH IN EITHER FILE (2.1.2). The shared copy is read on
    * machines that reach the library by other drive letters; the per-user
    * copy is written the same way so the two stay one format, and the loader
    * rebuilds path from the root it was asked about.
    *
    * WRITTEN AS A PAIR, READ BACK, THEN PUT IN PLACE (2.2.0, plan section
    * 6.1): _dtlb_catalog_pairwrite. A copy that does not read back is never
    * renamed into place, so the catalogue that was there stays. The log row
    * comes last, and a log row that could not be written is a failed save
    * with its own code -- it used to be captured and forgotten.
    capture frame dtlb_catalog: ds path, not
    local _expvars `"`r(varlist)'"'
    _dtlb_catalog_pairwrite, frame(dtlb_catalog) csv(`"`libcsv'"') ///
        walkid(`"`walk_id'"') head(`"`shead'"') vars(`_expvars')
    local _erc = r(rc)
    return local lib_step `"`r(step)'"'
    if (`_erc'==0) {
        _dtlb_catalog_logrow, file(`"`libinfo'"') row(`"`row'"') header(`"`header'"')
        local _erc = cond(missing(r(rc)), 0, r(rc))
        if (`_erc') return local lib_step "log"
        if (`_erc'==0) {
            capture confirm file `"`libinfo'"'
            local _erc = _rc
        }
        if (`_erc'==0) return scalar saved_lib = 1
    }
    return scalar lib_rc = `_erc'

    * TWO FOLDERS, ONE ID (review of #191). Copying a library folder copies
    * its marker, id included, so the per-user copy named by that id may hold
    * the other folder's catalogue. The loader already refuses it for this
    * root (_dtlb_catalog_mirrorok); this save would now replace it, and the
    * next scan of the other folder replace this one -- each still correct,
    * because each is proved before it is served, but every load of either
    * would cost a rescan. So it is said, with the command that gives this
    * folder an id of its own. Only where the other root is still a library:
    * a library that was moved leaves its old root behind, and that is the
    * same library, not a copy.
    return local shared_with ""
    if (`"`libid'"'!="") {
        capture confirm file `"`locinfo'"'
        if (_rc==0) {
            _dtlb_catalog_readstamp, file(`"`locinfo'"')
            local _pr  `"`r(root)'"'
            local _pri `"`r(library_id)'"'
            * The same network address is the same library under another
            * drive letter, not a copy.
            local _pru = lower(subinstr(`"`r(root_unc)'"', "\", "/", .))
            if (`"`libunc'"'!="" & `"`_pru'"'==lower(subinstr(`"`libunc'"', "\", "/", .))) local _pri ""
            local _prn = lower(subinstr(`"`_pr'"', "\", "/", .))
            if (substr(`"`_prn'"', -1, 1)=="/") local _prn = substr(`"`_prn'"', 1, strlen(`"`_prn'"')-1)
            local _myn = lower(subinstr(`"`root'"', "\", "/", .))
            if (substr(`"`_myn'"', -1, 1)=="/") local _myn = substr(`"`_myn'"', 1, strlen(`"`_myn'"')-1)
            if (`"`_prn'"'!="" & `"`_prn'"'!=`"`_myn'"' & `"`_pri'"'==`"`libid'"') {
                * And still carries this id: a copy already given its own
                * (datalib config, libraryid new) shares nothing any more,
                * though the log still names it until this save.
                capture _dl_islib `"`_pr'"'
                if (_rc==0 & r(islib)==1) {
                    capture __dtlb_libdir, root(`"`_pr'"')
                    if (_rc==0 & `"`r(id)'"'==`"`libid'"') return local shared_with `"`_pr'"'
                }
            }
        }
    }

    _dtlb_catalog_mkdirp `"`locdir'"'
    * THE FIRST SAVE UNDER A KEY (2.2.0) takes over the copy that was named by
    * the root: its log is carried into the keyed one, so the history of this
    * library on this machine survives the rename, and the old pair is removed
    * once the new one is written -- only when its log names this root, since
    * a derived name can belong to another library.
    *
    * THE FIRST SAVE AFTER 2.2.0 likewise moves this library's copy out of the
    * 2.1 folder (<config dir>/datalib_cache), under either name: under the key
    * it is this library's by construction; under the root, only when its log
    * says so, as above. One library per save, so nothing is moved in bulk and
    * a copy that is never saved again stays where clearcache can still reach.
    local _myr = lower(subinstr(`"`root'"', "\", "/", .))
    local _nc 0
    if (`"`loccsv'"'!=`"`legcsv'"') {
        local ++_nc
        local _cc`_nc' `"`legcsv'"'
        local _ci`_nc' `"`leginfo'"'
        local _ck`_nc' "root"
    }
    if (`"`oldcsv'"'!="") {
        local ++_nc
        local _cc`_nc' `"`oldcsv'"'
        local _ci`_nc' `"`oldinfo'"'
        local _ck`_nc' = cond(`"`libkey'"'!="", "key", "root")
        if (`"`oldlegcsv'"'!=`"`oldcsv'"') {
            local ++_nc
            local _cc`_nc' `"`oldlegcsv'"'
            local _ci`_nc' `"`oldleginfo'"'
            local _ck`_nc' "root"
        }
    }
    forvalues _j = 1/`_nc' {
        local _take`_j' 0
        capture confirm file `"`_ci`_j''"'
        if (_rc) continue
        if ("`_ck`_j''"=="root") {
            _dtlb_catalog_readstamp, file(`"`_ci`_j''"')
            local _lgr = lower(subinstr(`"`r(root)'"', "\", "/", .))
            if (`"`_lgr'"'=="" | `"`_lgr'"'!=`"`_myr'"') continue
        }
        local _take`_j' 1
        capture confirm file `"`locinfo'"'
        if (_rc) capture copy `"`_ci`_j''"' `"`locinfo'"'
    }
    _dtlb_catalog_pairwrite, frame(dtlb_catalog) csv(`"`loccsv'"') ///
        walkid(`"`walk_id'"') head(`"`shead'"') vars(`_expvars')
    local _erc = r(rc)
    return local loc_step `"`r(step)'"'
    if (`_erc'==0) {
        _dtlb_catalog_logrow, file(`"`locinfo'"') row(`"`row'"') header(`"`header'"')
        local _erc = cond(missing(r(rc)), 0, r(rc))
        if (`_erc') return local loc_step "log"
        if (`_erc'==0) {
            capture confirm file `"`locinfo'"'
            local _erc = _rc
        }
        if (`_erc'==0) return scalar saved_local = 1
    }
    return scalar loc_rc = `_erc'
    if (`_erc'==0) {
        forvalues _j = 1/`_nc' {
            if (`_take`_j'') {
                capture erase `"`_cc`_j''"'
                capture erase `"`_ci`_j''"'
                * and its sidecar (2.2.0), if the copy taken over had one
                capture erase `"`=substr(`"`_cc`_j''"', 1, strlen(`"`_cc`_j''"') - 4)'.yml"'
            }
        }
    }

    return local stamp `"`stamp'"'
end


*===============================================================================
* _dtlb_catalog_pkgver : the datalib PACKAGE version that is running
*===============================================================================
* What the sidecars and scans.csv record as "datalib". One routine for the
* catalogue and the index (2.2.0), so the two cannot disagree.
*
* READ, NOT TYPED (#161). The catalogue's log carried the constant "1.15.1"
* while the code moved on: a rescan with 1.16.1 logged 1.15.1.
*
* THE PACKAGE, NOT THIS FILE (#226). #161 read the stamp of _dtlb_catalog.ado
* instead, and a stamp is the version of one file: each PR raises the stamp of
* the files it touches. A library scanned with 2.2.1 installed therefore
* recorded datalib: "2.2.6", the last change to this file, while a reader took
* it for the release that wrote the catalogue. The version is now read the
* way -datalib config, list- reads it, by __dtlb_pkgversion: stata.trk for an
* install, VERSION for a checkout; "unknown" when neither says. Never the
* stamp as a fallback -- one field, one meaning. Captured, so that a scan is
* never stopped by the audit line it writes.
*===============================================================================
program define _dtlb_catalog_pkgver, rclass
    version 16
    local pkg "unknown"
    capture __dtlb_pkgversion
    if (_rc==0) {
        if (`"`r(version)'"'!="") local pkg `"`r(version)'"'
    }
    return local pkg `"`pkg'"'
end


*===============================================================================
* _dtlb_catalog_walkstamp : when a walk was saved, and the id that names it
*===============================================================================
* ISO 8601, seconds precision, local time. No timezone suffix: the clock is
* only ever differenced against today on the machine reading it, and a wrong
* offset would be worse than an absent one.
*
* WALK_ID names the walk in its log and in every row it wrote, so a row can be
* traced to the walk that produced it, wherever the file travels (2.1.2). The
* stamp plus the machine: two walks of one tree from one machine in the same
* second are not a case worth a random draw, and a random draw here would move
* the caller's RNG state. Punctuation is folded because the log is written
* unquoted.
*===============================================================================
program define _dtlb_catalog_walkstamp, rclass
    version 16
    local _d = string(date("`c(current_date)'", "DMY"), "%tdCCYY-NN-DD")
    local _t = substr("`c(current_time)'", 1, 8)
    local stamp "`_d'T`_t'"
    local _host = ustrregexra(`"`c(hostname)'"', "[^A-Za-z0-9-]", "-")
    local walk_id = subinstr(subinstr("`stamp'", ":", "", .), "-", "", .) + "_" + "`_host'"
    return local stamp   "`stamp'"
    return local walk_id "`walk_id'"
end


*===============================================================================
* _dtlb_catalog_indexdirs : where the index of a tree is kept
*===============================================================================
* 2.2.0, plan section 4.1. Beside a library, in <root>/.datalib/index/; per
* user, in <cache>/index/<key>/, where <cache> and <key> are the catalogue's
* own (_dtlb_catalog_cachedirs: the library id, else the network address,
* else the root), so one setting moves both and every spelling of a library
* reaches one index. A subfolder, not files beside the catalogue's: clearing
* the catalogue cache removes the files in that folder only, and an index
* walk can cost an hour and a half that a cleared catalogue does not.
*
* Touches the library only to read its marker (_dtlb_catalog_libkey).
*===============================================================================
program define _dtlb_catalog_indexdirs, rclass
    version 16
    syntax , root(string)
    _dtlb_catalog_libkey, root(`"`root'"')
    return local id  `"`r(id)'"'
    return local unc `"`r(unc)'"'
    local key `"`r(key)'"'
    return local key `"`key'"'
    _dtlb_catalog_cachedirs, root(`"`root'"') key(`"`key'"')
    return local root   `"`r(root)'"'
    return local libdir `"`r(libdir)'"'
    return local locdir `"`r(locdir)'"'
    local _lc = subinstr(`"`r(loccsv)'"', "\", "/", .)
    local _lc = substr(`"`_lc'"', strrpos(`"`_lc'"', "/") + 1, .)
    local lockey = substr(`"`_lc'"', 1, strlen(`"`_lc'"') - 4)
    return local lockey `"`lockey'"'
    return local idxlib `"`r(libdir)'/index"'
    return local idxloc `"`r(locdir)'/index/`lockey'"'
end


*===============================================================================
* _dtlb_catalog_indexslug : the file name of a subtree's index
*===============================================================================
* A walk of path() is kept as index__<slug>.csv (plan section 4.1). The slug
* is the path made safe for a file name and cut to 60 characters, plus a hash
* of the whole path, so two paths that fold to the same text, or share their
* first 60 characters, do not overwrite each other. Lowercased, path and hash
* both: the shares this is for do not tell ARG from arg, so neither does the
* name.
*===============================================================================
program define _dtlb_catalog_indexslug, rclass
    version 16
    syntax , path(string)
    local p = lower(subinstr(`"`path'"', "\", "/", .))
    local s = ustrregexra(`"`p'"', "[^a-z0-9_-]+", "_")
    if (ustrlen(`"`s'"') > 60) local s = usubstr(`"`s'"', 1, 60)
    mata: st_local("h", inbase(16, hash1(st_local("p"))))
    return local slug `"`s'_`h'"'
end


*===============================================================================
* _dtlb_catalog_indexlast : how fast the last walk of this tree went
*===============================================================================
* For the opening estimate of a walk (plan section 6.1, step 1): the seconds
* per folder of the newest walk of the same path that covered at least 25
* folders, from the per-user history, else from the library's; failing that,
* the newest walk of the path at all. A walk of two or three folders times
* the start-up, not the folders: the first smoke run took its rate from a
* 3-folder Break and promised a 5000-folder cap in 8 seconds. r(found) 0
* when neither history has the path. r(from) is "local" or "library": the
* library's history may have been written on another computer.
*===============================================================================
program define _dtlb_catalog_indexlast, rclass
    version 16
    syntax , root(string) [path(string)]
    return scalar found = 0
    _dtlb_catalog_indexdirs, root(`"`root'"')
    local hloc `"`r(idxloc)'/scans.csv"'
    local hlib `"`r(idxlib)'/scans.csv"'
    local want = lower(subinstr(subinstr(`"`path'"', "\", "/", .), ",", ";", .))
    local cr = char(13)
    local fb_n 0
    foreach f in hloc hlib {
        capture confirm file `"``f''"'
        if (_rc) continue
        tempname fh
        capture file open `fh' using `"``f''"', read text
        if (_rc) continue
        file read `fh' line
        local line : subinstr local line "`cr'" "", all
        _dtlb_catalog_logsplit, line(`"`macval(line)'"')
        local nh = r(n)
        foreach c in walked_at path nodes seconds {
            local i_`c' 0
        }
        forvalues j = 1/`nh' {
            foreach c in walked_at path nodes seconds {
                if (`"`r(f`j')'"'=="`c'") local i_`c' `j'
            }
        }
        local hit 0
        if (`i_path'>0 & `i_nodes'>0 & `i_seconds'>0) {
            * r(eof) is copied at once: the split below is rclass and
            * replaces r().
            local k 0
            file read `fh' line
            local eof = r(eof)
            while (`eof'==0 & `k' < 200 & !`hit') {
                local ++k
                local line : subinstr local line "`cr'" "", all
                _dtlb_catalog_logsplit, line(`"`macval(line)'"')
                if (r(n)==`nh') {
                    local _p = lower(`"`r(f`i_path')'"')
                    local _n = real(`"`r(f`i_nodes')'"')
                    local _s = real(`"`r(f`i_seconds')'"')
                    local _w ""
                    if (`i_walked_at'>0) local _w `"`r(f`i_walked_at')'"'
                    if (`"`_p'"'==`"`want'"' & `_n'>0 & `_n'<. & `_s'>0 & `_s'<.) {
                        if (`_n'>=25) local hit 1
                        if (`_n'>=25 | `fb_n'==0) {
                            local fb_n `_n'
                            local fb_s `_s'
                            local fb_w `"`_w'"'
                            local fb_f `"``f''"'
                            local fb_k "`f'"
                        }
                    }
                }
                if (!`hit') {
                    file read `fh' line
                    local eof = r(eof)
                }
            }
        }
        file close `fh'
        if (`hit') continue, break
    }
    if (`fb_n'>0) {
        return scalar found   = 1
        return scalar nodes   = `fb_n'
        return scalar seconds = `fb_s'
        return scalar rate    = `fb_s'/`fb_n'
        return local  walked_at `"`fb_w'"'
        return local  file      `"`fb_f'"'
        return local  from      = cond("`fb_k'"=="hloc", "local", "library")
    }
end


*===============================================================================
* _dtlb_catalog_indexsave : the index a walk just made, kept where it is found
*===============================================================================
* 2.2.0, plan phase D (sections 4.1, 6.1). The data in memory is the index
* datalib_index just built; this writes it, with walk_id first in every row,
* as a CSV and its sidecar -- through _dtlb_catalog_pairwrite, so a copy that
* does not read back is never put in place -- beside the library and per user,
* each followed by a row in that folder's history (scans.csv). Prints where
* each copy went, and why one did not.
*
* THE TREE MUST ALREADY BE A LIBRARY for anything to be written into it -- the
* rule the catalogue follows (_dtlb_catalog_save): writing a description of a
* folder must not make it one. Most trees an index is made for are not
* libraries (a staging area, a download folder), and they get the per-user
* copy only.
*
* A WALK THAT DID NOT COVER THE TREE IS LABELLED PARTIAL, AND NEVER REPLACES
* ONE THAT DID. Stopped by the maxnodes() cap or by Break, or narrowed by
* pattern() or maxdepth(): it is written as <name>.partial.csv, and the
* complete index of the same path, if there is one, is left as it was. The
* plan let -replace- put a partial in its place; -replace- already means
* "overwrite the saving() file", so a routine saving(x) replace with the
* default cap of 400 folders would have replaced a complete index of the whole
* library. A walk that did cover the tree replaces the index of that path and
* removes any partial of it, which it supersedes.
*
* saving(<file>.csv) writes one more pair there; the history row is the
* per-user one. Returns where each copy went and with what code:
* r(libcsv) r(loccsv) r(csvfile) r(lib_rc) r(loc_rc) r(csv_rc) r(lib_step)
* r(loc_step) r(saved_lib) r(saved_local) r(saved_csv) r(partial)
* r(not_a_library) r(marker_file) r(walk_id) r(name).
*===============================================================================
program define _dtlb_catalog_indexsave, rclass
    version 16
    syntax , root(string) [path(string) maxdepth(integer 0) maxnodes(integer 0) ///
             pattern(string) sizes(integer 0) dirs(integer 0)                  ///
             complete(integer 1) stoppedby(string) nnodes(integer 0)            ///
             nfiles(integer 0) ndirs(integer 0) bytes(real -1)                 ///
             seconds(string) saving(string) replace]

    foreach s in saved_lib saved_local saved_csv partial not_a_library ///
                 marker_file lib_rc loc_rc csv_rc {
        return scalar `s' = 0
    }
    if (`"`pattern'"'=="") local pattern "*"
    local _sec = cond(`"`seconds'"'=="", "-1", `"`seconds'"')

    _dtlb_catalog_indexdirs, root(`"`root'"')
    local libid  `"`r(id)'"'
    local libunc `"`r(unc)'"'
    local root   `"`r(root)'"'
    local libdir `"`r(libdir)'"'
    local locdir `"`r(locdir)'"'
    local idxlib `"`r(idxlib)'"'
    local idxloc `"`r(idxloc)'"'
    _dtlb_catalog_libname, root(`"`root'"')
    local libname `"`r(name)'"'

    local base "index"
    if (`"`path'"'!="") {
        _dtlb_catalog_indexslug, path(`"`path'"')
        local base `"index__`r(slug)'"'
    }
    local full = (`complete' & `"`pattern'"'=="*" & `maxdepth'==0)
    local name `"`base'"'
    if (!`full') {
        local name `"`base'.partial"'
        return scalar partial = 1
    }
    return local name `"`name'.csv"'

    _dtlb_catalog_walkstamp
    local stamp   `"`r(stamp)'"'
    local walk_id `"`r(walk_id)'"'
    return local walk_id `"`walk_id'"'
    _dtlb_catalog_pkgver
    local pkg `"`r(pkg)'"'
    local platform "Stata `c(stata_version)'"

    * ---- the rows: what is in memory, walk_id first --------------------------
    tempname fr
    frame copy `c(frame)' `fr'
    frame `fr' {
        quietly gen str`=max(1, strlen("`walk_id'"))' walk_id = "`walk_id'"
        order walk_id
    }

    * ---- the sidecar, down to its file: section (pairwrite adds that) -------
    tempfile shead
    tempname sh
    * macval() at the call, as in _dtlb_catalog_save (review of #197): a
    * value holding $ or ` -- a pattern() can -- is quoted as it came in.
    foreach k in walk_id stamp host user os platform pkg libid libname root libunc pattern stoppedby {
        if ("`k'"=="host")      local _v `"`c(hostname)'"'
        else if ("`k'"=="user") local _v `"`c(username)'"'
        else if ("`k'"=="os")   local _v `"`c(os)'"'
        else                    local _v `"`macval(`k')'"'
        _dtlb_catalog_yq q_`k' `"`macval(_v)'"'
    }
    local b_sizes    = cond(`sizes', "true", "false")
    local b_dirs     = cond(`dirs', "true", "false")
    * COMPLETE MEANS THE WHOLE TREE (review of #198). A walk narrowed by
    * pattern() or maxdepth() runs to its end but does not cover the tree, so
    * it is saved as a partial; its sidecar and history said complete: true
    * all the same, and the reader ranks a complete index first -- a narrowed
    * walk could then be served as the whole tree. Both now carry `full', the
    * test that names the file; stopped_by still says why a walk ended early.
    local b_complete = cond(`full', "true", "false")
    local _p = cond(`"`path'"'=="", ".", `"`path'"')
    _dtlb_catalog_yq q_path `"`macval(_p)'"'
    quietly file open `sh' using `"`shead'"', write text replace
    file write `sh' "format: 1" _n
    file write `sh' `"kind: "index""' _n
    file write `sh' `"walk_id: `q_walk_id'"' _n
    file write `sh' `"created: `q_stamp'"' _n
    file write `sh' `"host: `q_host'"' _n
    file write `sh' `"user: `q_user'"' _n
    file write `sh' `"os: `q_os'"' _n
    file write `sh' `"platform: `q_platform'"' _n
    file write `sh' `"datalib: `q_pkg'"' _n
    file write `sh' "library:" _n
    file write `sh' `"  id: `q_libid'"' _n
    file write `sh' `"  name: `q_libname'"' _n
    file write `sh' `"  root: `q_root'"' _n
    file write `sh' `"  root_unc: `q_libunc'"' _n
    file write `sh' "walk:" _n
    file write `sh' `"  path: `q_path'"' _n
    file write `sh' "  maxdepth: `maxdepth'" _n
    file write `sh' "  maxnodes: `maxnodes'" _n
    file write `sh' `"  pattern: `q_pattern'"' _n
    file write `sh' "  sizes: `b_sizes'" _n
    file write `sh' "  dirs: `b_dirs'" _n
    file write `sh' "  complete: `b_complete'" _n
    file write `sh' `"  stopped_by: `q_stoppedby'"' _n
    file write `sh' "  nodes: `nnodes'" _n
    file write `sh' "  n_files: `nfiles'" _n
    file write `sh' "  n_dirs: `ndirs'" _n
    file write `sh' "  bytes: `=cond(missing(`bytes'), -1, `bytes')'" _n
    file write `sh' "  seconds: `_sec'" _n
    file close `sh'

    * ---- the history row ----------------------------------------------------
    * Unquoted, like the catalogue's log, so a comma in a path or a pattern is
    * written as ";" here; the sidecar keeps the value as it was.
    local header "walked_at,user,host,os,platform,datalib,format,root,path,maxdepth,maxnodes,pattern,sizes,dirs,complete,stopped_by,nodes,n_files,n_dirs,bytes,seconds,root_unc,walk_id,library_id,file"
    foreach k in root path pattern libunc {
        local l_`k' = subinstr(`"``k''"', ",", ";", .)
    }
    local row "`stamp',`c(username)',`c(hostname)',`c(os)',`platform',`pkg',1,`l_root',`l_path',`maxdepth',`maxnodes',`l_pattern',`sizes',`dirs',`full',`stoppedby',`nnodes',`nfiles',`ndirs',`=cond(missing(`bytes'), -1, `bytes')',`_sec',`l_libunc',`walk_id',`libid',`name'.csv"

    * ---- beside the library, if the tree is one -----------------------------
    capture __dtlb_libdir, root(`"`root'"')
    local _layout = cond(_rc, "none", `"`r(layout)'"')
    local _canlib 1
    if ("`_layout'"=="file") {
        return scalar marker_file = 1
        local _canlib 0
    }
    else if ("`_layout'"!="dir") {
        capture _dl_islib `"`root'"'
        if (_rc | r(islib)!=1) {
            return scalar not_a_library = 1
            local _canlib 0
        }
        else capture mkdir `"`libdir'"'
    }
    local libcsv ""
    if (`_canlib') {
        local libcsv `"`idxlib'/`name'.csv"'
        capture mkdir `"`idxlib'"'
        _dtlb_catalog_indexput, frame(`fr') csv(`"`libcsv'"') walkid(`"`walk_id'"') ///
            head(`"`shead'"') log(`"`idxlib'/scans.csv"') row(`"`row'"')         ///
            header(`"`header'"') full(`full') base(`"`idxlib'/`base'"')
        return scalar lib_rc    = r(rc)
        return local  lib_step  `"`r(step)'"'
        return scalar saved_lib = (r(rc)==0)
    }
    return local libcsv `"`libcsv'"'

    * ---- per user, always ---------------------------------------------------
    local loccsv `"`idxloc'/`name'.csv"'
    _dtlb_catalog_mkdirp `"`idxloc'"'
    _dtlb_catalog_indexput, frame(`fr') csv(`"`loccsv'"') walkid(`"`walk_id'"') ///
        head(`"`shead'"') log(`"`idxloc'/scans.csv"') row(`"`row'"')         ///
        header(`"`header'"') full(`full') base(`"`idxloc'/`base'"')
    return scalar loc_rc      = r(rc)
    return local  loc_step    `"`r(step)'"'
    return scalar saved_local = (r(rc)==0)
    return local  loccsv `"`loccsv'"'

    * ---- saving(<file>.csv): one more pair, where the user asked -----------
    return local csvfile `"`saving'"'
    if (`"`saving'"'!="") {
        local _crc 0
        * THE SIDECAR COUNTS (review of #198): without replace an existing
        * <file>.yml was overwritten while an existing <file>.csv was kept.
        if ("`replace'"=="") {
            local _sy = substr(`"`saving'"', 1, strlen(`"`saving'"') - 4) + ".yml"
            capture confirm file `"`saving'"'
            if (_rc==0) local _crc 602
            capture confirm file `"`_sy'"'
            if (_rc==0) local _crc 602
        }
        if (`_crc'==0) {
            _dtlb_catalog_pairwrite, frame(`fr') csv(`"`saving'"') ///
                walkid(`"`walk_id'"') head(`"`shead'"')
            local _crc = r(rc)
        }
        return scalar csv_rc    = `_crc'
        return scalar saved_csv = (`_crc'==0)
    }
end


*===============================================================================
* _dtlb_catalog_indexput : one copy of an index -- the pair, then its history
*===============================================================================
* The pair through _dtlb_catalog_pairwrite, then the history row, which is
* last, so a history row always names a file that was put in place. A
* complete walk then removes the partial of the same path, which it
* supersedes. r(rc), r(step) as pairwrite's, with step "log" for the history.
*===============================================================================
program define _dtlb_catalog_indexput, rclass
    version 16
    syntax , frame(name) csv(string) walkid(string) head(string) log(string) ///
             row(string) header(string) full(integer) base(string)
    _dtlb_catalog_pairwrite, frame(`frame') csv(`"`csv'"') walkid(`"`walkid'"') ///
        head(`"`head'"')
    local rc = r(rc)
    local step `"`r(step)'"'
    local paired = (`rc'==0)
    if (`rc'==0) {
        _dtlb_catalog_logrow, file(`"`log'"') row(`"`row'"') header(`"`header'"')
        local rc = cond(missing(r(rc)), 0, r(rc))
        if (`rc') local step "log"
    }
    * THE PAIR SUPERSEDES THE PARTIAL, NOT THE HISTORY ROW (review of #198):
    * with the complete pair in place the partial is out of date whether or
    * not its history could be written, and it used to be left behind.
    if (`paired' & `full') {
        capture _dtlb_catalog_try erase `"`base'.partial.csv"'
        capture _dtlb_catalog_try erase `"`base'.partial.yml"'
    }
    return scalar rc = `rc'
    return local step `"`step'"'
end


*===============================================================================
* _dtlb_catalog_indexnote : say where the index went, and why a copy did not
*===============================================================================
* Takes the facts indexsave returned. Unlike the catalogue's note, this one
* also speaks when everything worked: an index is saved by a command people
* run to get data in memory, and the saved copies are new in 2.2.0 -- the
* first anyone hears of them should not be a full drive.
*===============================================================================
program define _dtlb_catalog_indexnote
    version 16
    syntax , root(string) [libcsv(string) loccsv(string) csvfile(string)   ///
              savedlib(integer 0) savedlocal(integer 0) savedcsv(integer 0) ///
              librc(integer 0) locrc(integer 0) csvrc(integer 0)           ///
              notalib(integer 0) markerfile(integer 0) partial(integer 0)  ///
              stoppedby(string) name(string) libstep(string) locstep(string)]

    if (`partial') {
        if ("`stoppedby'"=="maxnodes")   local why "it stopped at the {bf:maxnodes()} cap"
        else if ("`stoppedby'"=="break") local why "it was stopped with Break"
        else                             local why "{bf:pattern()} or {bf:maxdepth()} narrowed it"
        display as text `"{p}This walk did not cover the whole tree -- `why' -- so it was saved as {bf:`name'}. A complete index of the same folder, if there is one, is left as it was.{p_end}"'
    }
    if (`savedlib') {
        display as text "  index saved beside the library:"
        _dtlb_catalog_showpath, path(`"`libcsv'"')
    }
    else if (`markerfile') {
        display as text `"{p}Note: {bf:`root'} keeps its marker as a FILE named {bf:.datalib}, so the index cannot be written beside it. To share one, convert the marker to a folder: move its contents into {bf:.datalib/marker} and remove the file.{p_end}"'
    }
    else if (`notalib') {
        display as text `"{p}Not written into {bf:`root'}: it is not a datalib library, and an index never makes one. The walk is kept in your own copy.{p_end}"'
    }
    * Worded from the step that failed, as the catalogue's note is
    * (_dtlb_catalog_savenote): after "readback" nothing was replaced; a
    * "verify" or "replace_yml" failure has already changed the file.
    else if (`"`libcsv'"'!="") {
        if ("`libstep'"=="readback") display as text `"{p}Note: the index was written to a temporary file beside the library but did not read back as written (error r(`librc')), so it was not put in place; the copy that was there is unchanged. It was to be written to:{p_end}"'
        else if ("`libstep'"=="replace") display as text `"{p}Note: the index could not be put in place beside the library (error r(`librc')); the copy that was there is unchanged. It was to be written to:{p_end}"'
        else if ("`libstep'"=="replace_yml") display as text `"{p}Note: the index was put in place beside the library, but its sidecar could not be (error r(`librc')), so readers will refuse it until the next walk. It is at:{p_end}"'
        else if (inlist("`libstep'", "verify", "verify_yml")) display as text `"{p}Note: the index was put in place beside the library but did not read back as written (error r(`librc')); readers will refuse it until the next walk. It is at:{p_end}"'
        else if ("`libstep'"=="log") display as text `"{p}Note: the index was written beside the library, but the history beside it ({bf:scans.csv}) could not be updated (error r(`librc')). It is at:{p_end}"'
        else display as text `"{p}Note: the index could not be written beside the library (error r(`librc')). The drive may be read-only, or you may not have write access to it. It was to be written to:{p_end}"'
        _dtlb_catalog_showpath, path(`"`libcsv'"')
    }
    if (`savedlocal') {
        display as text "  your own copy:"
        _dtlb_catalog_showpath, path(`"`loccsv'"')
    }
    * Worded from the step, as the library's note above (review of #198):
    * after "verify" or "replace_yml" the CSV is already in place.
    else {
        if ("`locstep'"=="replace_yml") display as error `"{p}Warning: your own copy of the index was put in place, but its sidecar could not be (error r(`locrc')), so readers will refuse it until the next walk. It is at:{p_end}"'
        else if (inlist("`locstep'", "verify", "verify_yml")) display as error `"{p}Warning: your own copy of the index was put in place but did not read back as written (error r(`locrc')), so readers will refuse it until the next walk. It is at:{p_end}"'
        else if ("`locstep'"=="log") display as error `"{p}Warning: your own copy of the index was written, but its history ({bf:scans.csv}) could not be updated (error r(`locrc')). It is at:{p_end}"'
        else display as error `"{p}Warning: your own copy of the index could not be written (error r(`locrc')). It was to be written to:{p_end}"'
        _dtlb_catalog_showpath, path(`"`loccsv'"')
    }
    if (`"`csvfile'"'!="") {
        if (`savedcsv') {
            display as text "  saved to:"
            _dtlb_catalog_showpath, path(`"`csvfile'"')
        }
        else if (`csvrc'==602) {
            * the CSV, else its sidecar: whichever was there
            capture confirm file `"`csvfile'"'
            if (_rc==0) local _ex `"`csvfile'"'
            else        local _ex = substr(`"`csvfile'"', 1, strlen(`"`csvfile'"') - 4) + ".yml"
            display as error `"{p}{bf:`_ex'} already exists; add {bf:replace} to overwrite it. The index is in memory.{p_end}"'
        }
        else {
            display as error `"{p}Warning: the index could not be saved to {bf:saving()} (error r(`csvrc')). It was to be written to:{p_end}"'
            _dtlb_catalog_showpath, path(`"`csvfile'"')
        }
    }
end


*===============================================================================
* _dtlb_catalog_readstamp : first data row of a scan log, or missing
*===============================================================================
* Reads two lines and stops. On a network share that is the difference between
* one round trip and reading the whole log back.
*===============================================================================
program define _dtlb_catalog_readstamp, rclass
    version 16
    syntax , file(string)

    return local  stamp ""
    return local  root  ""
    return local  root_unc   ""
    return local  library_id ""
    return local  replaces   ""
    return scalar day = .

    capture confirm file `"`file'"'
    if (_rc) exit

    tempname fh
    capture file open `fh' using `"`file'"', read text
    if (_rc) exit
    file read `fh' line
    local eof = r(eof)
    local hdr `"`macval(line)'"'
    if (`eof'==0) {
        file read `fh' line
        local eof = r(eof)
    }
    file close `fh'
    if (`eof') exit

    * THE ROOT THE LOG RECORDS, found by its column name in this log's own
    * header (2.1.2): the per-user copy is proved to describe this library by
    * it, now that rows no longer carry absolute paths. Empty for a log whose
    * layout has no root column (format 1), which the loader treats as
    * unproven.
    local cr = char(13)
    local hdr  : subinstr local hdr  "`cr'" "", all
    local line : subinstr local line "`cr'" "", all
    * root_unc and library_id the same way (2.2.0): the other two things the
    * loader accepts as proof.
    _dtlb_catalog_logsplit, line(`"`macval(hdr)'"')
    local _nh = r(n)
    local _ir 0
    local _iu 0
    local _ii 0
    local _ip 0
    forvalues j = 1/`_nh' {
        if (`"`r(f`j')'"'=="root")       local _ir `j'
        if (`"`r(f`j')'"'=="root_unc")   local _iu `j'
        if (`"`r(f`j')'"'=="library_id") local _ii `j'
        if (`"`r(f`j')'"'=="replaces")   local _ip `j'
    }
    * replaces (review of #197): the library stamp this scan replaced, read
    * by the loader to tell a newer per-user copy from an older one.
    if (`_ir'>0 | `_iu'>0 | `_ii'>0 | `_ip'>0) {
        _dtlb_catalog_logsplit, line(`"`macval(line)'"')
        local _nf = r(n)
        if (`_ir'>0 & `_nf'>=`_ir') return local root       `"`r(f`_ir')'"'
        if (`_iu'>0 & `_nf'>=`_iu') return local root_unc   `"`r(f`_iu')'"'
        if (`_ii'>0 & `_nf'>=`_ii') return local library_id `"`r(f`_ii')'"'
        if (`_ip'>0 & `_nf'>=`_ip') return local replaces   `"`r(f`_ip')'"'
    }

    * First field, up to the first comma. Plain assignment, never an inline
    * evaluation -- inline evaluation is terminated by the first closing quote
    * it meets and returns the leftover text at rc 0, which is how a name
    * containing an apostrophe cost a day earlier in this package.
    local _c = strpos(`"`macval(line)'"', ",")
    if (`_c'>0) local _first = substr(`"`macval(line)'"', 1, `_c'-1)
    else        local _first `"`macval(line)'"'
    local _first = trim(`"`_first'"')
    if (`"`_first'"'=="") exit

    local _day = date(substr(`"`_first'"', 1, 10), "YMD")
    if (`_day'>=.) exit

    return local  stamp `"`_first'"'
    return scalar day = `_day'
end


*===============================================================================
* _dtlb_catalog_load : serve a persisted catalogue, newest authority first
*===============================================================================
* ORDER OF TRUST
*
*   1. the library copy is authoritative -- it describes the archive and every
*      reader of that archive shares it
*   2. the local copy is a mirror, used only when it mirrors the SAME scan
*   3. neither: the caller scans
*
* Only the library LOG is read to decide, never the library catalogue. That is
* the whole point of the two tiers: the answer arrives in two lines, on a share
* where reading the catalogue back costs 3.8 seconds, measured.
*
* Mirror freshness is compared on the FULL ISO timestamp rather than on a day
* number, so two scans on the same day are distinguishable. Under 1.14.x they
* were not, and a mirror written in the morning would be served against an
* afternoon rescan of the library.
*
* THE MIRROR IS VERIFIED, NOT TRUSTED. Its filename is derived from the root,
* and a derived name can collide. Until 2.1.2 the first row's absolute path was
* checked against the root; rows are relative now, so the root recorded in the
* mirror's own scan log is checked instead. A mismatch is discarded rather than
* shown. The library copy needs no such proof: it is read from inside the root
* it describes (see the check in the body).
*===============================================================================
program define _dtlb_catalog_load, rclass
    version 16
    syntax , root(string)

    return scalar loaded   = 0
    return scalar age_days = .
    return local  source   ""
    return local  stamp    ""

    * The per-user copy is named by the library's key when it has one (2.2.0),
    * so every spelling of the library finds it. A copy written before the key
    * existed is still named by the root, and is read from there until the
    * next save takes it over.
    _dtlb_catalog_libkey, root(`"`root'"')
    local libid  `"`r(id)'"'
    local libunc `"`r(unc)'"'
    _dtlb_catalog_cachedirs, root(`"`root'"') key(`"`r(key)'"')
    local libcsv  `"`r(libcsv)'"'
    local libinfo `"`r(libinfo)'"'
    local loccsv  `"`r(loccsv)'"'
    local locinfo `"`r(locinfo)'"'
    local _locdir  `"`r(locdir)'"'
    local _legcsv  `"`r(legcsv)'"'
    local _leginfo `"`r(leginfo)'"'
    local _olddir     `"`r(olddir)'"'
    local _oldcsv     `"`r(oldcsv)'"'
    local _oldinfo    `"`r(oldinfo)'"'
    local _oldlegcsv  `"`r(oldlegcsv)'"'
    local _oldleginfo `"`r(oldleginfo)'"'
    capture confirm file `"`locinfo'"'
    if (_rc) {
        local loccsv  `"`_legcsv'"'
        local locinfo `"`_leginfo'"'
    }
    * The 2.1 folder (2.2.0), under the key, then under the root. Read only:
    * the next save of this library moves the copy (_dtlb_catalog_save).
    if (`"`_olddir'"'!="") {
        capture confirm file `"`locinfo'"'
        if (_rc) {
            capture confirm file `"`_oldinfo'"'
            if (_rc==0) {
                local loccsv  `"`_oldcsv'"'
                local locinfo `"`_oldinfo'"'
            }
        }
        capture confirm file `"`locinfo'"'
        if (_rc) {
            capture confirm file `"`_oldleginfo'"'
            if (_rc==0) {
                local loccsv  `"`_oldlegcsv'"'
                local locinfo `"`_oldleginfo'"'
            }
        }
    }
    * NEITHER NAME: look for it by what its log says. The case is a library
    * with an id that cannot be reached -- its marker unreadable, so the id,
    * and the name made from it, unknown -- which is exactly when the per-user
    * copy matters. Local files only, two lines each.
    capture confirm file `"`locinfo'"'
    if (_rc) {
        _dtlb_catalog_findmirror, dir(`"`_locdir'"') root(`"`root'"') unc(`"`libunc'"')
        if (`"`r(info)'"'!="") {
            local loccsv  `"`r(csv)'"'
            local locinfo `"`r(info)'"'
        }
    }
    capture confirm file `"`locinfo'"'
    if (_rc & `"`_olddir'"'!="") {
        _dtlb_catalog_findmirror, dir(`"`_olddir'"') root(`"`root'"') unc(`"`libunc'"')
        if (`"`r(info)'"'!="") {
            local loccsv  `"`r(csv)'"'
            local locinfo `"`r(info)'"'
        }
    }

    _dtlb_catalog_readstamp, file(`"`libinfo'"')
    local lib_stamp `"`r(stamp)'"'
    local lib_day = r(day)

    _dtlb_catalog_readstamp, file(`"`locinfo'"')
    local loc_stamp `"`r(stamp)'"'
    local loc_day = r(day)
    local loc_replaces `"`r(replaces)'"'

    local want ""
    local from ""
    local stamp ""
    local day = .
    if (`"`lib_stamp'"'!="" & `"`loc_stamp'"'!="" & `"`loc_stamp'"'==`"`lib_stamp'"') {
        local want `"`loccsv'"'
        local from "local mirror"
        local stamp `"`loc_stamp'"'
        local day = `loc_day'
    }
    * A NEWER PER-USER COPY (review of #197): this user's last scan could not
    * write the library's copy, so the library still carries the stamp that
    * scan replaced -- which this user's log names. Served until anyone
    * rescans the library, whose stamp then moves on and wins again.
    else if (`"`lib_stamp'"'!="" & `"`loc_stamp'"'!="" & `"`loc_replaces'"'==`"`lib_stamp'"') {
        local want `"`loccsv'"'
        local from "local mirror (newer than the library copy)"
        local stamp `"`loc_stamp'"'
        local day = `loc_day'
    }
    else if (`"`lib_stamp'"'!="") {
        local want `"`libcsv'"'
        local from "library"
        local stamp `"`lib_stamp'"'
        local day = `lib_day'
    }
    else if (`"`loc_stamp'"'!="") {
        * A mirror exists but the library carries no log. Serve it and let the
        * caller say how old it is: a stated age is honest, a silent stale
        * answer is not.
        *
        * WHY THE TWO CASES ARE SEPARATED. They read identically from here --
        * no log either way -- but they mean opposite things to the reader. An
        * unreachable library means the answer describes an archive nobody can
        * currently see. A reachable library with no log just means nobody who
        * scanned it could write to it, and the answer is about an archive that
        * is right there. Reporting the second as the first is a false alarm,
        * and it fired on every cold scan of a healthy library.
        local want `"`loccsv'"'
        mata: st_local("_rootok", strofreal(direxists(st_local("root"))))
        if ("`_rootok'"=="1") local from "local mirror (library holds no catalogue)"
        else                  local from "local mirror (library not reachable)"
        local stamp `"`loc_stamp'"'
        local day = `loc_day'
    }
    if (`"`want'"'=="") exit

    * Equal stamps chose the per-user copy; if its CSV is gone, the library's
    * is the same scan (review of #195: this used to give up and rescan).
    capture confirm file `"`want'"'
    local _wrc = _rc
    local _lmir = inlist(`"`from'"', "local mirror", "local mirror (newer than the library copy)")
    if (`_wrc' & `_lmir') {
        local want  `"`libcsv'"'
        local from  "library"
        local stamp `"`lib_stamp'"'
        local day   = `lib_day'
        capture confirm file `"`want'"'
        local _wrc = _rc
    }
    if (`_wrc') exit

    * ---- read it, and check it against its sidecar --------------------------
    * _dtlb_catalog_readpair imports the CSV into frame dtlb_catalog and checks
    * it against its sidecar (2.2.0). A LIBRARY COPY ITS SIDECAR DOES NOT
    * DESCRIBE falls back to this user's own copy where there is one: the
    * common cause is a release before 2.2.0 rescanning the library, which
    * rewrites the CSV and leaves the sidecar, and without the fallback a user
    * who cannot write to the library would rescan on every call. The copy
    * served instead still has to prove itself below, and says what it is.
    return local refused_csv ""
    return local refused_yml ""
    return local refused_why ""
    * The root as this machine spells it, normalised for comparison: case and
    * separators mean nothing to Windows, and c(pwd) hands back backslashes
    * where the scan stored forward slashes (the reason the old check was
    * normalised too).
    local _rn = lower(subinstr(`"`root'"', "\", "/", .))
    if (substr(`"`_rn'"', -1, 1)=="/") local _rn = substr(`"`_rn'"', 1, strlen(`"`_rn'"')-1)

    _dtlb_catalog_readpair, csv(`"`want'"') rn(`"`_rn'"')
    if (r(ok)!=1 & `"`r(why)'"'!="") {
        local _rfc `"`want'"'
        local _rfy `"`r(yml)'"'
        local _rfw `"`r(why)'"'
        * AND THE OTHER WAY ROUND (review of #195): with equal stamps the
        * per-user copy is chosen, and when its sidecar refuses it the library
        * pair, which may be sound, is the one to try before a rescan.
        local _alt ""
        if (`"`from'"'=="library" & `"`loc_stamp'"'!="") {
            local _alt     `"`loccsv'"'
            local _altfrom "local mirror (library copy refused)"
            local _altst   `"`loc_stamp'"'
            local _altday  = `loc_day'
        }
        else if (`_lmir' & `"`lib_stamp'"'!="") {
            local _alt     `"`libcsv'"'
            local _altfrom "library (local mirror refused)"
            local _altst   `"`lib_stamp'"'
            local _altday  = `lib_day'
        }
        if (`"`_alt'"'!="") {
            capture confirm file `"`_alt'"'
            if (_rc==0) {
                local want  `"`_alt'"'
                local from  "`_altfrom'"
                local stamp `"`_altst'"'
                local day   = `_altday'
                _dtlb_catalog_readpair, csv(`"`want'"') rn(`"`_rn'"')
                if (r(ok)!=1 & `"`r(why)'"'!="") {
                    local _rfc `"`want'"'
                    local _rfy `"`r(yml)'"'
                    local _rfw `"`r(why)'"'
                }
            }
        }
    }
    if (r(ok)!=1) {
        capture frame drop dtlb_catalog
        return local refused_csv `"`_rfc'"'
        return local refused_yml `"`_rfy'"'
        return local refused_why `"`_rfw'"'
        exit
    }

    * THE CATALOGUE IS A KNOWN RECTANGLE. Keep its own columns and nothing
    * else, so a CSV carrying an extra one cannot put it into the frame.
    *
    * This is not hypothetical. Every frame downstream is copied from this one,
    * and the country table builds _tagsvy and _one BY FIXED NAME -- so a
    * catalogue carrying either stops it with rc 110, "variable already
    * defined", which datalib_countries catches and answers with a tally where
    * the table should be. Measured: planting a _tagsvy column in the cached
    * CSV reproduces it exactly.
    *
    * A missing column is a different failure and is treated as one: the
    * catalogue is discarded rather than half-used, and the caller rescans.
    * relpath and walk_id since 2.1.2, in place of the absolute path.
    local _cols country year survey version kind adaptation aversion relpath ///
               has_yaml producer license modules library walk_id

    capture frame dtlb_catalog: keep `_cols'
    if (_rc) {
        capture frame drop dtlb_catalog
        exit
    }

    * ---- prove it describes the library it claims to ----------------------
    * THE LIBRARY COPY PROVES IT BY WHERE IT IS: it was read from inside this
    * root's own .datalib. Whoever wrote it, under whatever drive letter, it
    * describes the archive it sits in -- which is exactly the case the old
    * path-prefix test got wrong for every machine but the last scanner's.
    *
    * THE PER-USER COPY MUST STILL PROVE IT. Its name is derived from the root
    * and a derived name can collide, so the root recorded in its own scan log
    * has to be this root. Rows can no longer prove it -- they are relative --
    * and a log with no root column (format 1) proves nothing.
    *
    * WHAT COUNTS AS PROOF (2.2.0): the log names this library's id, or its
    * network address, or this root as typed. Any one suffices -- the first two
    * are what let a copy written under L:/datalib serve the same library
    * reached as //server/datalib, or through another mount carrying the same
    * marker. A log that names none of them proves nothing.
    *
    * THE ID ALONE IS WEAKER (review of #191): copying a library folder copies
    * its id, so a log naming the id but another root that is still a library
    * describes the other folder, and is refused here; the caller rescans.
    * _dtlb_catalog_mirrorok holds the rule.
    *
    * PROVED BY ID OR ADDRESS UNDER ANOTHER ROOT: served, and r(source) says
    * which root the catalogue was scanned as, so the reader is told the rows
    * were found under another name for this library.
    if (strpos(`"`from'"', "local mirror")==1) {
        _dtlb_catalog_mirrorok, info(`"`locinfo'"') rn(`"`_rn'"') ///
            id(`"`libid'"') unc(`"`libunc'"')
        if (r(ok)!=1) {
            capture frame drop dtlb_catalog
            exit
        }
        if (`"`r(by)'"'!="root" & `"`r(lroot)'"'!="") {
            if (`"`from'"'=="local mirror") local from `"local mirror (scanned as `r(lroot)')"'
            else local from `"`from' (scanned as `r(lroot)')"'
        }
    }

    * ---- this machine's path, rebuilt -------------------------------------
    * Spelled exactly as the scan spells it -- the root with its backslashes
    * turned to forward slashes (_dtlb_catalog_scan does the same before it
    * builds a single path), then "/", then relpath -- so a loaded catalogue
    * and a fresh scan of the same root agree row for row. Measured: with the
    * root as given, TEST 13's round trip failed on the separators alone.
    local _rs = subinstr(`"`root'"', "\", "/", .)
    capture frame dtlb_catalog {
        gen strL path = `"`_rs'"' + "/" + relpath
        order path, before(relpath)
    }
    if (_rc) {
        capture frame drop dtlb_catalog
        exit
    }

    return scalar loaded   = 1
    * Plainly, not as an inline expression. Stata has no C-style ternary, so
    * the first attempt at this parsed as something else and reported an age of
    * 1 day for a catalogue written seconds earlier.
    local _today = date("`c(current_date)'", "DMY")
    return scalar age_days = `_today' - `day'
    return local  source   "`from'"
    return local  stamp    `"`stamp'"'
    * The file served, for a reader that also wants its sidecar (2.2.0).
    return local  csv      `"`want'"'
end


*===============================================================================
* _dtlb_catalog_readpair : import a saved catalogue, checked against its sidecar
*===============================================================================
* THE PAIRING RULE (2.2.0, plan sections 4.3 and 6.2): the walk_id in the
* sidecar and in every row, and the sidecar's rows, bytes and SHA-256
* matching the CSV. A mismatch means one of the two was replaced without the
* other -- a copy taken half-way, a writer that died between the two, or a
* release before 2.2.0 rescanning beside a newer sidecar -- or the CSV was
* edited by hand, and the CSV is refused, not read as the other's. No
* sidecar: a catalogue from 2.1.2 or earlier, read as before. Bytes and the
* hash are checked before the import, which they make unnecessary when they
* disagree. The hash is compared when the sidecar records one and Stata has
* Python to compute it (_dtlb_catalog_sha256); without either, an edit that
* keeps the length passes, as it did before.
*
* Leaves frame dtlb_catalog holding the rows, with relpath (converted from
* an older absolute path when every row lies under rn()) and walk_id.
* Returns r(ok); when the sidecar refused it, r(yml) and r(why). Any other
* failure (unreadable, an older file under another root) is r(ok) 0 with
* r(why) empty, and the frame dropped.
*===============================================================================
program define _dtlb_catalog_readpair, rclass
    version 16
    * rn() empty: a file read by using() with no root named -- an older file,
    * which carries absolute paths, then has no root to be found under.
    syntax , csv(string) [rn(string)]
    local want `"`csv'"'
    local _rn  `"`rn'"'
    return scalar ok = 0
    return local yml ""
    return local why ""
    capture frame drop dtlb_catalog
    capture confirm file `"`want'"'
    if (_rc) exit

    local _wyml = substr(`"`want'"', 1, strlen(`"`want'"') - 4) + ".yml"
    * A SIDECAR THAT IS THERE BUT CANNOT BE READ, OR IS NOT A CATALOGUE'S, IS
    * A REFUSAL, not an absent sidecar (review of #195): read as absent, it
    * served the CSV unchecked. Format 1 and kind "catalog" are what this
    * reader knows.
    local _sc 0
    capture confirm file `"`_wyml'"'
    if (_rc==0) {
        _dtlb_catalog_sidecar, file(`"`_wyml'"')
        local _why ""
        if (r(found)!=1)                        local _why "the sidecar could not be read"
        else if (`"`r(format)'"'!="1")          local _why `"the sidecar is format `r(format)', and this reader knows format 1"'
        else if (`"`r(kind)'"'!="catalog")      local _why `"the sidecar describes a `r(kind)', not a catalogue"'
        if (`"`_why'"'!="") {
            return local yml `"`_wyml'"'
            return local why `"`_why'"'
            exit
        }
        local _sc 1
        local _sc_walk  `"`r(walk_id)'"'
        local _sc_rows  = real(`"`r(file_rows)'"')
        local _sc_bytes = real(`"`r(file_bytes)'"')
        local _sc_sha   = lower(`"`r(file_sha256)'"')
    }
    if (`_sc') {
        capture quietly checksum `"`want'"'
        if (_rc) exit
        if (r(filelen)!=`_sc_bytes') {
            return local yml `"`_wyml'"'
            return local why "the CSV is `r(filelen)' bytes, the sidecar says `_sc_bytes'"
            exit
        }
        if (`"`_sc_sha'"'!="") {
            _dtlb_catalog_sha256, file(`"`want'"')
            if (`"`r(sha)'"'!="" & `"`r(sha)'"'!=`"`_sc_sha'"') {
                return local yml `"`_wyml'"'
                return local why "the CSV's SHA-256 is not the one the sidecar records: it was changed after it was saved"
                exit
            }
        }
    }

    capture frame drop dtlb_catalog
    capture frame create dtlb_catalog
    * Every column as text, then the two genuinely numeric ones converted back.
    * Letting import guess would strip a leading zero from a version or a
    * country code, and encoding() is explicit because this package has already
    * shipped mojibake once by inheriting the Windows code page.
    capture frame dtlb_catalog: import delimited using `"`want'"', ///
        clear varnames(1) stringcols(_all) bindquote(strict)       ///
        encoding("utf-8") case(preserve)
    if (_rc) {
        capture frame drop dtlb_catalog
        exit
    }
    capture frame dtlb_catalog: destring year has_yaml, replace

    * AN OLDER FILE (format 2: absolute path, no relpath) is still served
    * where its paths lie under this root -- the same test the loader applied
    * before 2.1.2, now to every row rather than the first -- and converted
    * to relpath on the way in. A read-only library scanned by an older
    * version therefore keeps its fast path here until someone who can write
    * to it rescans. Under another root it is discarded and the caller
    * rescans, as before.
    capture frame dtlb_catalog: confirm variable relpath
    if (_rc) {
        local _oldok = 0
        capture frame dtlb_catalog {
            confirm variable path
            gen strL relpath = subinstr(path, "\", "/", .)
            quietly count if strpos(lower(relpath), `"`_rn'/"') != 1
            if (r(N)==0) {
                replace relpath = substr(relpath, strlen(`"`_rn'"') + 2, .)
                local _oldok = 1
            }
        }
        if (!`_oldok') {
            capture frame drop dtlb_catalog
            exit
        }
    }
    capture frame dtlb_catalog: confirm variable walk_id
    if (_rc) capture frame dtlb_catalog: gen strL walk_id = ""

    if (`_sc') {
        local _why ""
        frame dtlb_catalog: quietly count
        if (r(N)!=`_sc_rows') local _why "the CSV has `r(N)' rows, the sidecar says `_sc_rows'"
        else {
            frame dtlb_catalog: quietly count if walk_id != `"`_sc_walk'"'
            if (r(N)>0) local _why "`r(N)' rows carry another walk_id than the sidecar's `_sc_walk'"
        }
        if (`"`_why'"'!="") {
            capture frame drop dtlb_catalog
            return local yml `"`_wyml'"'
            return local why `"`_why'"'
            exit
        }
    }
    return scalar ok = 1
end


*===============================================================================
* _dtlb_catalog_rnorm : a root spelled one way, for comparing two spellings
*===============================================================================
* Lower case, forward slashes, no trailing slash: case and separators mean
* nothing to Windows, and every comparison of roots in this file folds both
* (_dtlb_catalog_mirrorok, _dtlb_catalog_load). Into the caller's local.
*===============================================================================
program define _dtlb_catalog_rnorm
    version 16
    args out val
    local v = lower(subinstr(`"`macval(val)'"', "\", "/", .))
    while (substr(`"`v'"', -1, 1)=="/" & strlen(`"`v'"')>1) {
        local v = substr(`"`v'"', 1, strlen(`"`v'"')-1)
    }
    c_local `out' `"`v'"'
end


*===============================================================================
* _dtlb_catalog_cfgfile : the datalib_config.yml this session reads
*===============================================================================
* DATALIB_CONFIG_DIR, else ~/.config, as _dtlb_catalog_cachehome finds it.
* Test hook: $DTLB_TEST_CFGFILE names the file instead, so a test can declare
* libraries: without touching the operator's configuration (Stata cannot set
* an environment variable).
*===============================================================================
program define _dtlb_catalog_cfgfile, rclass
    version 16
    local f `"${DTLB_TEST_CFGFILE}"'
    if (`"`f'"'=="") {
        local cdir : environment DATALIB_CONFIG_DIR
        if (`"`cdir'"'=="") {
            local home : environment USERPROFILE
            if (`"`home'"'=="") local home : environment HOME
            local cdir `"`home'/.config"'
        }
        local f `"`cdir'/datalib_config.yml"'
    }
    local f = subinstr(`"`f'"', "\", "/", .)
    return local file `"`f'"'
end


*===============================================================================
* _dtlb_catalog_libname : the name this user's configuration gives a library
*===============================================================================
* The alias of the libraries: entry whose path is this root, spelled either
* way (plan section 4.3, library.name). Empty when no entry names it. Paths
* are compared as written, not by the id in each entry's marker: reading the
* markers would touch every library the user declared, some of them shares,
* to save one walk.
*===============================================================================
program define _dtlb_catalog_libname, rclass
    version 16
    syntax , root(string)
    _dtlb_catalog_rnorm rn `"`root'"'
    _dtlb_catalog_cfgfile
    _dtlb_catalog_cfgcache, file(`"`r(file)'"')
    local nl = r(nlibs)
    forvalues i = 1/`nl' {
        local _a`i' `"`r(lib_alias`i')'"'
        local _p`i' `"`r(lib_path`i')'"'
    }
    local hit ""
    forvalues i = 1/`nl' {
        _dtlb_catalog_rnorm pn `"`_p`i''"'
        if (`"`pn'"'==`"`rn'"') {
            local hit `"`_a`i''"'
            continue, break
        }
    }
    return local name `"`hit'"'
end


*===============================================================================
* _dtlb_catalog_reroot : this machine's root for a copy made elsewhere
*===============================================================================
* Plan section 6.2, step 3, for a copy whose place does not say which library
* it describes (a file named by using()). In order:
*
*   0. the root the caller named (given(), from root()): it holds the same
*      library -- the same id in its marker or, when the copy records no id,
*      the same network address -- or the copy records neither, so nothing in
*      it contradicts the caller, and three of its rows are then looked for
*      there. FIRST, so a root the caller names is never passed over for the
*      one the copy records (review of #200: C:/lib copied to C:/lib_copy,
*      then root(C:/lib_copy), was read under C:/lib);
*   1. it was made on this computer, and the root it records is still there;
*   2. the root this session is pointed at -- $datalib, else DATALIB_ROOT --
*      holds the same library, by id or, with no id, by network address;
*   3. an entry of this user's libraries: block names it (library.name), or
*      holds a marker with its id;
*   4. the network address it records can be reached.
*
* A FOLDER THAT IS THERE IS NOT YET THE LIBRARY (review of #200). Rules 1, 3
* and 4 take a folder only when the copy records no id or the folder's marker
* holds the same id (_dtlb_catalog_sameid): a root that now holds another
* library, or none, is passed over. Before, rules 1 and 4 took any folder
* that existed, and rule 3 took a named folder whose marker held no id.
*
* None of them: r(ok) 0, and the caller stops (rc 601) with what the copy
* records. Never a guess (plan section 3, principle 3): a root is used only
* when one of these says it is the library.
*
* Returns r(ok), r(root), r(by): id, unc or given (rule 0 or 2), host, name,
* libid, address.
*===============================================================================
program define _dtlb_catalog_reroot, rclass
    version 16
    syntax , [host(string) lroot(string) unc(string) id(string) ///
              name(string) given(string)]
    return scalar ok = 0
    return local root ""
    return local by   ""
    local res ""
    local by  ""
    _dtlb_catalog_rnorm _un `"`unc'"'

    * 0. the root the caller named
    if (`"`given'"'!="") {
        _dtlb_catalog_rerootat, root(`"`given'"') id(`"`id'"') un(`"`_un'"') named
        if ("`r(by)'"!="") {
            local res `"`given'"'
            local by  "`r(by)'"
        }
    }

    * 1. this computer, and its own root, still this library
    if (`"`res'"'=="" & `"`lroot'"'!="" & lower(`"`host'"')==lower(`"`c(hostname)'"')) {
        mata: st_local("_e", strofreal(direxists(st_local("lroot"))))
        if ("`_e'"=="1") {
            _dtlb_catalog_sameid, root(`"`lroot'"') id(`"`id'"')
            if (r(same)==1) {
                local res `"`lroot'"'
                local by  "host"
            }
        }
    }

    * 2. the root this session is pointed at
    if (`"`res'"'=="") {
        local g `"${datalib}"'
        if (`"`g'"'=="") local g : environment DATALIB_ROOT
        if (`"`g'"'!="") {
            _dtlb_catalog_rerootat, root(`"`g'"') id(`"`id'"') un(`"`_un'"')
            if ("`r(by)'"!="") {
                local res `"`g'"'
                local by  "`r(by)'"
            }
        }
    }

    * 3. this user's libraries: block, by name, then by the id in a marker
    if (`"`res'"'=="") {
        _dtlb_catalog_cfgfile
        _dtlb_catalog_cfgcache, file(`"`r(file)'"')
        local nl = r(nlibs)
        forvalues i = 1/`nl' {
            local _a`i' `"`r(lib_alias`i')'"'
            local _p`i' `"`r(lib_path`i')'"'
        }
        if (`"`name'"'!="") {
            forvalues i = 1/`nl' {
                if (`"`_a`i''"'==`"`name'"') {
                    local _pp `"`_p`i''"'
                    mata: st_local("_e", strofreal(direxists(st_local("_pp"))))
                    if ("`_e'"=="1") {
                        * A name is the user's word for a library; an id in
                        * the folder that says otherwise outranks it, and a
                        * folder with no id cannot confirm one the copy has.
                        _dtlb_catalog_sameid, root(`"`_pp'"') id(`"`id'"')
                        if (r(same)==1) {
                            local res `"`_pp'"'
                            local by  "name"
                            continue, break
                        }
                    }
                }
            }
        }
        if (`"`res'"'=="" & `"`id'"'!="") {
            forvalues i = 1/`nl' {
                local _pp `"`_p`i''"'
                mata: st_local("_e", strofreal(direxists(st_local("_pp"))))
                if ("`_e'"=="1") {
                    capture __dtlb_libdir, root(`"`_pp'"')
                    if (_rc==0 & `"`r(id)'"'==`"`id'"') {
                        local res `"`_pp'"'
                        local by  "libid"
                        continue, break
                    }
                }
            }
        }
    }

    * 4. the network address the copy records, still this library
    if (`"`res'"'=="" & `"`unc'"'!="") {
        mata: st_local("_e", strofreal(direxists(st_local("unc"))))
        if ("`_e'"=="1") {
            _dtlb_catalog_sameid, root(`"`unc'"') id(`"`id'"')
            if (r(same)==1) {
                local res `"`unc'"'
                local by  "address"
            }
        }
    }

    if (`"`res'"'!="") {
        return scalar ok = 1
        return local root `"`res'"'
        return local by   "`by'"
    }
end


*===============================================================================
* _dtlb_catalog_rerootat : does this root hold the library a copy records?
*===============================================================================
* Rules 0 and 2 of _dtlb_catalog_reroot. The same id in its marker; else, when
* the copy records no id, the same network address; else, for a root the
* caller named (named), the copy records neither. r(by) is id, unc or given,
* or empty when the root is not there or holds another library.
*===============================================================================
program define _dtlb_catalog_rerootat, rclass
    version 16
    syntax , root(string) [id(string) un(string) named]
    return local by ""
    mata: st_local("_e", strofreal(direxists(st_local("root"))))
    if ("`_e'"!="1") exit
    _dtlb_catalog_libkey, root(`"`root'"')
    local gid `"`r(id)'"'
    _dtlb_catalog_rnorm _gu `"`r(unc)'"'
    local by ""
    if (`"`id'"'!="") {
        if (`"`gid'"'==`"`id'"') local by "id"
    }
    else if (`"`un'"'!="" & `"`_gu'"'!="") {
        if (`"`_gu'"'==`"`un'"') local by "unc"
    }
    else if ("`named'"!="") local by "given"
    return local by "`by'"
end


*===============================================================================
* _dtlb_catalog_sameid : may a folder that is there be the library a copy names?
*===============================================================================
* Rules 1, 3 and 4 of _dtlb_catalog_reroot. r(same) is 1 when the copy records
* no id -- there is nothing to compare -- or the folder's marker holds that
* id; 0 when the marker holds another id, or none.
*===============================================================================
program define _dtlb_catalog_sameid, rclass
    version 16
    syntax , root(string) [id(string)]
    if (`"`id'"'=="") {
        return scalar same = 1
        exit
    }
    local pid ""
    capture __dtlb_libdir, root(`"`root'"')
    if (_rc==0) local pid `"`r(id)'"'
    return scalar same = (`"`pid'"'==`"`id'"')
end


*===============================================================================
* _dtlb_catalog_spot : are three of the rows in memory where they say?
*===============================================================================
* Plan section 6.2, step 4: the first, middle and last relpath looked for
* under root(). A miss is reported, not fatal -- a library can lose a folder,
* and a catalogue that is mostly right is still worth having. isdir() names
* a 0/1 variable for rows that may be files (the index); without it every row
* is a folder (the catalogue). Returns r(nchk), r(nmiss), r(miss1) ...
*===============================================================================
program define _dtlb_catalog_spot, rclass
    version 16
    syntax , root(string) [isdir(string)]
    return scalar nmiss = 0
    return scalar nchk  = 0
    local N = _N
    if (`N'==0) exit
    local rs = subinstr(`"`root'"', "\", "/", .)
    while (substr(`"`rs'"', -1, 1)=="/" & strlen(`"`rs'"')>1) {
        local rs = substr(`"`rs'"', 1, strlen(`"`rs'"')-1)
    }
    local rows 1 `=ceil(`N'/2)' `N'
    local rows : list uniq rows
    local nm 0
    local nc 0
    foreach i of local rows {
        local rp = relpath[`i']
        local p `"`rs'/`rp'"'
        local d 1
        if ("`isdir'"!="") local d = `isdir'[`i']
        if (`d'==1) {
            mata: st_local("_e", strofreal(direxists(st_local("p"))))
        }
        else {
            capture confirm file `"`p'"'
            local _e = (_rc==0)
        }
        local ++nc
        if ("`_e'"!="1") {
            local ++nm
            return local miss`nm' `"`rp'"'
        }
    }
    return scalar nmiss = `nm'
    return scalar nchk  = `nc'
end


*===============================================================================
* _dtlb_catalog_days : days from a stamp's date to today
*===============================================================================
program define _dtlb_catalog_days, rclass
    version 16
    args stamp
    local d = date(substr(`"`stamp'"', 1, 10), "YMD")
    local t = date("`c(current_date)'", "DMY")
    if (`d'>=.) return scalar days = .
    else        return scalar days = `t' - `d'
end


*===============================================================================
* _dtlb_catalog_read : the saved catalogue as the data in memory (2.2.0)
*===============================================================================
* Plan section 6.2, for -datalib catalog-. Three sources, one result:
*
*   default    the copy the loader serves for root() -- beside the library, or
*              this user's own, proved as _dtlb_catalog_load proves it -- for
*              which root() is this machine's root by construction;
*   using()    a catalogue file named by the caller: checked against its
*              sidecar, then re-rooted (_dtlb_catalog_reroot), because where
*              a file sits says nothing about which library it describes;
*   scanned    the frame a scan has just built (-refresh-).
*
* Then three rows are looked for under the root (a miss is a warning), and
* the rows go into memory in the columns -datalib catalog- has always had --
* country year survey kind master_version adaptation_version collection
* survey_folder vintage_folder -- followed by relpath, abspath (this machine's
* folder, never written to disk) and the catalogue's has_yaml, producer,
* license and modules. The data in memory is replaced only when there is a
* catalogue to replace it with.
*
* Says nothing: -datalib catalog- words the result. r(found) 0 and nothing
* refused: no saved copy. r(refused_*): the copy its sidecar refused.
* r(noroot) 1: a file whose library this machine cannot place, with what the
* file records in r(host), r(recorded_root) and r(root_unc).
*===============================================================================
program define _dtlb_catalog_read, rclass
    version 16
    syntax , [root(string) using(string) country(string) scanned]

    return scalar found  = 0
    return scalar noroot = 0
    return local refused_csv ""
    return local refused_yml ""
    return local refused_why ""

    local _cols country year survey version kind adaptation aversion relpath ///
               has_yaml producer license modules library walk_id
    local _sk walk_id created host user datalib library_id library_name ///
              library_root library_root_unc
    foreach k of local _sk {
        local s_`k' ""
    }
    local src ""
    local csv ""
    local yml ""
    local age = .
    local by  ""
    local used `"`root'"'

    if ("`scanned'"!="") {
        * ---- the frame a scan has just built -----------------------------
        capture frame dtlb_catalog: confirm variable relpath path
        if (_rc) exit
        local src "scan"
        local by  "scan"
        local age = 0
        _dtlb_catalog_walkstamp
        local s_created `"`r(stamp)'"'
        capture frame dtlb_catalog: confirm variable walk_id
        if (_rc==0) {
            frame dtlb_catalog: local s_walk_id = walk_id[1]
        }
        local s_host `"`c(hostname)'"'
        local s_user `"`c(username)'"'
        _dtlb_catalog_pkgver
        local s_datalib `"`r(pkg)'"'
        _dtlb_catalog_libkey, root(`"`root'"')
        local s_library_id       `"`r(id)'"'
        local s_library_root_unc `"`r(unc)'"'
        local s_library_root     `"`root'"'
        _dtlb_catalog_libname, root(`"`root'"')
        local s_library_name `"`r(name)'"'
    }
    else if (`"`using'"'!="") {
        * ---- a file the caller named ------------------------------------
        local csv = subinstr(`"`using'"', "\", "/", .)
        capture confirm file `"`csv'"'
        if (_rc) exit
        local src "file"
        _dtlb_catalog_rnorm _rn `"`root'"'
        _dtlb_catalog_readpair, csv(`"`csv'"') rn(`"`_rn'"')
        if (r(ok)!=1) {
            local _why `"`r(why)'"'
            if (`"`_why'"'=="") local _why "it could not be read as a catalogue"
            return local refused_csv `"`csv'"'
            return local refused_yml `"`r(yml)'"'
            return local refused_why `"`_why'"'
            capture frame drop dtlb_catalog
            exit
        }
        capture frame dtlb_catalog: keep `_cols'
        if (_rc) {
            capture frame drop dtlb_catalog
            return local refused_csv `"`csv'"'
            return local refused_why "a column of the catalogue is missing"
            exit
        }
        local yml = substr(`"`csv'"', 1, strlen(`"`csv'"') - 4) + ".yml"
        capture confirm file `"`yml'"'
        if (_rc==0) {
            _dtlb_catalog_sidecar, file(`"`yml'"')
            foreach k of local _sk {
                local s_`k' `"`r(`k')'"'
            }
        }
        else local yml ""
        _dtlb_catalog_reroot, host(`"`s_host'"') lroot(`"`s_library_root'"') ///
            unc(`"`s_library_root_unc'"') id(`"`s_library_id'"')           ///
            name(`"`s_library_name'"') given(`"`root'"')
        if (r(ok)!=1) {
            capture frame drop dtlb_catalog
            return scalar noroot = 1
            return local host          `"`s_host'"'
            return local recorded_root `"`s_library_root'"'
            return local root_unc      `"`s_library_root_unc'"'
            return local csv           `"`csv'"'
            exit
        }
        local used `"`r(root)'"'
        local by   "`r(by)'"
        _dtlb_catalog_days `"`s_created'"'
        local age = r(days)
        local _us = subinstr(`"`used'"', "\", "/", .)
        frame dtlb_catalog: gen strL path = `"`_us'"' + "/" + relpath
    }
    else {
        * ---- the copy the loader serves for this root --------------------
        _dtlb_catalog_load, root(`"`root'"')
        local _ld = r(loaded)
        local src `"`r(source)'"'
        local csv `"`r(csv)'"'
        local age = r(age_days)
        local _rfc `"`r(refused_csv)'"'
        local _rfy `"`r(refused_yml)'"'
        local _rfw `"`r(refused_why)'"'
        if (`_ld'!=1) {
            return local refused_csv `"`_rfc'"'
            return local refused_yml `"`_rfy'"'
            return local refused_why `"`_rfw'"'
            exit
        }
        local by = cond(strpos(`"`src'"', "library")==1, "library", "mirror")
        local yml = substr(`"`csv'"', 1, strlen(`"`csv'"') - 4) + ".yml"
        capture confirm file `"`yml'"'
        if (_rc==0) {
            _dtlb_catalog_sidecar, file(`"`yml'"')
            foreach k of local _sk {
                local s_`k' `"`r(`k')'"'
            }
        }
        else local yml ""
    }

    * ---- three rows, looked for under this machine's root --------------------
    local reach 0
    if (`"`used'"'!="") {
        mata: st_local("reach", strofreal(direxists(st_local("used"))))
    }
    local nmiss 0
    local nchk  0
    if ("`reach'"=="1") {
        frame dtlb_catalog: _dtlb_catalog_spot, root(`"`used'"')
        local nmiss = r(nmiss)
        local nchk  = r(nchk)
        forvalues i = 1/`nmiss' {
            local miss`i' `"`r(miss`i')'"'
        }
    }

    * ---- the columns datalib catalog has always had, then the rest ----------
    tempfile out
    capture frame drop dtlb_catrd
    frame copy dtlb_catalog dtlb_catrd
    capture frame drop dtlb_catalog
    local cu = upper(trim(`"`country'"'))
    frame dtlb_catrd {
        quietly {
            if (`"`cu'"'!="") keep if country==`"`cu'"'
            gen byte master_version     = real(substr(version, 2, .))
            gen byte adaptation_version = real(substr(aversion, 2, .))
            gen collection = adaptation
            gen strL _rest = substr(relpath, strpos(relpath, "/") + 1, .)
            gen survey_folder  = upper(substr(_rest, 1, strpos(_rest, "/") - 1))
            gen vintage_folder = upper(substr(_rest, strpos(_rest, "/") + 1, .))
            rename path abspath
            local _keep country year survey kind master_version            ///
                adaptation_version collection survey_folder vintage_folder ///
                relpath abspath has_yaml producer license modules
            keep  `_keep'
            order `_keep'
            sort country year survey kind collection master_version adaptation_version
            compress
            label variable relpath "folder relative to the library root"
            label variable abspath "folder on this machine"
            save `"`out'"', replace
        }
    }
    frame drop dtlb_catrd
    quietly use `"`out'"', clear

    * ---- where it came from (plan section 6.4) -------------------------------
    local now = string(date("`c(current_date)'", "DMY"), "%tdCCYY-NN-DD") + ///
        "T" + substr("`c(current_time)'", 1, 8)
    char _dta[datalib_kind]          "catalog"
    char _dta[datalib_walk_id]       `"`s_walk_id'"'
    char _dta[datalib_created]       `"`s_created'"'
    char _dta[datalib_host]          `"`s_host'"'
    char _dta[datalib_library_id]    `"`s_library_id'"'
    char _dta[datalib_library_name]  `"`s_library_name'"'
    char _dta[datalib_recorded_root] `"`s_library_root'"'
    char _dta[datalib_root_unc]      `"`s_library_root_unc'"'
    char _dta[datalib_root_used]     `"`used'"'
    char _dta[datalib_read_from]     `"`csv'"'
    char _dta[datalib_read_at]       `"`now'"'

    return scalar found     = 1
    return scalar n         = _N
    return scalar age_days  = `age'
    return scalar reachable = ("`reach'"=="1")
    return scalar nchk      = `nchk'
    return scalar nmiss     = `nmiss'
    forvalues i = 1/`nmiss' {
        return local miss`i' `"`miss`i''"'
    }
    return local source        `"`src'"'
    return local by            "`by'"
    return local csv           `"`csv'"'
    return local yml           `"`yml'"'
    return local root          `"`used'"'
    return local walk_id       `"`s_walk_id'"'
    return local created       `"`s_created'"'
    return local host          `"`s_host'"'
    return local user          `"`s_user'"'
    return local library_id    `"`s_library_id'"'
    return local library_name  `"`s_library_name'"'
    return local recorded_root `"`s_library_root'"'
    return local root_unc      `"`s_library_root_unc'"'
end


*===============================================================================
* _dtlb_catalog_readidx : import a saved index, checked against its sidecar
*===============================================================================
* The pairing rule of the catalogue (_dtlb_catalog_readpair), for the index:
* a sidecar of kind "index" beside the CSV, its bytes, rows and SHA-256 (when
* recorded, and Stata has Python) matching, and its walk_id in every row.
* Every index file is 2.2.0 or later, so a missing sidecar is a refusal, not
* an older format. Leaves frame dtlb_idxrd with the rows in the types a walk
* gives them. Returns r(ok), r(yml), r(why).
*===============================================================================
program define _dtlb_catalog_readidx, rclass
    version 16
    syntax , csv(string)
    return scalar ok = 0
    capture frame drop dtlb_idxrd
    local yml = substr(`"`csv'"', 1, strlen(`"`csv'"') - 4) + ".yml"
    return local yml `"`yml'"'
    return local why ""
    capture confirm file `"`csv'"'
    if (_rc) {
        return local why "the CSV is not there"
        exit
    }
    capture confirm file `"`yml'"'
    if (_rc) {
        return local why "it has no sidecar beside it"
        exit
    }
    _dtlb_catalog_sidecar, file(`"`yml'"')
    local why ""
    if (r(found)!=1)                   local why "the sidecar could not be read"
    else if (`"`r(format)'"'!="1")     local why `"the sidecar is format `r(format)', and this reader knows format 1"'
    else if (`"`r(kind)'"'!="index")   local why `"the sidecar describes a `r(kind)', not an index"'
    if (`"`why'"'!="") {
        return local why `"`why'"'
        exit
    }
    local sw `"`r(walk_id)'"'
    local sr = real(`"`r(file_rows)'"')
    local sb = real(`"`r(file_bytes)'"')
    local ss = lower(`"`r(file_sha256)'"')
    capture quietly checksum `"`csv'"'
    if (_rc) {
        return local why "the CSV could not be read"
        exit
    }
    if (r(filelen)!=`sb') {
        return local why "the CSV is `r(filelen)' bytes, the sidecar says `sb'"
        exit
    }
    if (`"`ss'"'!="") {
        _dtlb_catalog_sha256, file(`"`csv'"')
        if (`"`r(sha)'"'!="" & `"`r(sha)'"'!=`"`ss'"') {
            return local why "the CSV's SHA-256 is not the one the sidecar records: it was changed after it was saved"
            exit
        }
    }
    frame create dtlb_idxrd
    capture frame dtlb_idxrd: import delimited using `"`csv'"', ///
        clear varnames(1) stringcols(_all) bindquote(strict)     ///
        encoding("utf-8") case(preserve)
    if (_rc) {
        capture frame drop dtlb_idxrd
        return local why "the CSV could not be read"
        exit
    }
    local _cols walk_id relpath parent name ext depth is_dir bytes looks_grammar
    capture frame dtlb_idxrd: confirm variable `_cols'
    if (_rc) {
        capture frame drop dtlb_idxrd
        return local why "a column of the index is missing"
        exit
    }
    frame dtlb_idxrd: quietly count
    if (r(N)!=`sr') local why "the CSV has `r(N)' rows, the sidecar says `sr'"
    else {
        frame dtlb_idxrd: quietly count if walk_id != `"`sw'"'
        if (r(N)>0) local why "`r(N)' rows carry another walk_id than the sidecar's `sw'"
    }
    if (`"`why'"'!="") {
        capture frame drop dtlb_idxrd
        return local why `"`why'"'
        exit
    }
    * The types a walk gives them (datalib_index's postfile), so a read and a
    * walk of the same tree are the same data.
    capture frame dtlb_idxrd {
        quietly {
            keep `_cols'
            destring depth is_dir bytes looks_grammar, replace
            recast int    depth
            recast byte   is_dir looks_grammar
            recast double bytes
        }
    }
    if (_rc) {
        capture frame drop dtlb_idxrd
        return local why "a column of the index that holds numbers does not"
        exit
    }
    return scalar ok = 1
end


*===============================================================================
* _dtlb_catalog_indexread : a saved index as the data in memory (2.2.0)
*===============================================================================
* Plan section 6.2, for -datalib, index use-. Finds the copies of this tree's
* index -- index.csv, or index__<slug>.csv for path(), each also as .partial
* -- beside the library and in this user's folder, and serves the newest
* complete one; a partial only when no complete copy is there, and then said
* to be one. A copy its sidecar refuses is passed over for the next. This
* user's copy must still describe this tree (_dtlb_catalog_mirrorok, from
* what its sidecar records). using() reads one named file and re-roots it as
* _dtlb_catalog_read does.
*
* Then three rows are looked for under the root, abspath is added, and the
* data in memory is replaced by the rows in the variables a walk gives. It
* also says whether the library's catalogue has been scanned since the walk
* (r(catalog_newer)): folders added since are in the one and not the other.
*===============================================================================
program define _dtlb_catalog_indexread, rclass
    version 16
    syntax , [root(string) path(string) using(string)]
    return scalar found    = 0
    return scalar noroot   = 0
    return scalar nrefused = 0
    return scalar complete_refused = 0
    return scalar ndropped = 0

    local _sk walk_id created host user datalib library_id library_name ///
              library_root library_root_unc walk_path walk_complete      ///
              walk_stopped_by walk_nodes walk_maxnodes walk_maxdepth walk_pattern
    local nc 0
    local libid  ""
    local libunc ""
    if (`"`using'"'!="") {
        local u = subinstr(`"`using'"', "\", "/", .)
        capture confirm file `"`u'"'
        if (_rc) exit
        local ++nc
        local c`nc' `"`u'"'
        local w`nc' "file"
    }
    else {
        _dtlb_catalog_indexdirs, root(`"`root'"')
        local idxlib `"`r(idxlib)'"'
        local idxloc `"`r(idxloc)'"'
        local locdir `"`r(locdir)'"'
        local libid  `"`r(id)'"'
        local libunc `"`r(unc)'"'
        local base "index"
        if (`"`path'"'!="") {
            _dtlb_catalog_indexslug, path(`"`path'"')
            local base `"index__`r(slug)'"'
        }
        foreach f in "`base'" "`base'.partial" {
            local ++nc
            local c`nc' `"`idxloc'/`f'.csv"'
            local w`nc' "loc"
            local ++nc
            local c`nc' `"`idxlib'/`f'.csv"'
            local w`nc' "lib"
        }
        * THIS USER'S COPY UNDER ANOTHER KEY. The key is the library's id when
        * its marker can be read; a library that cannot be reached right now
        * has no readable id, so the copy made under it is looked for in the
        * other folders of this user's index, and still has to prove itself.
        local _any 0
        foreach f in "`base'" "`base'.partial" {
            capture confirm file `"`idxloc'/`f'.yml"'
            if (_rc==0) local _any 1
        }
        if (!`_any') {
            * -capture-: before the first walk the folder is not there, and
            * -dir- of a missing folder is an error, not an empty list.
            local _subs ""
            capture local _subs : dir `"`locdir'/index"' dirs "*"
            foreach d of local _subs {
                foreach f in "`base'" "`base'.partial" {
                    local _cf `"`locdir'/index/`d'/`f'.csv"'
                    if (`"`_cf'"'!=`"`idxloc'/`f'.csv"') {
                        capture confirm file `"`_cf'"'
                        if (_rc==0) {
                            local ++nc
                            local c`nc' `"`_cf'"'
                            local w`nc' "loc"
                            * a probe: most of these are other libraries'
                            local p`nc' 1
                        }
                    }
                }
            }
        }
    }

    * ---- newest complete first; on a tie, this user's copy -------------------
    local left ""
    forvalues i = 1/`nc' {
        local k`i' ""
        local _y = substr(`"`c`i''"', 1, strlen(`"`c`i''"') - 4) + ".yml"
        capture confirm file `"`c`i''"'
        local _hc = (_rc==0)
        capture confirm file `"`_y'"'
        if (`_hc' & _rc==0) {
            _dtlb_catalog_sidecar, file(`"`_y'"')
            local _cm = (`"`r(walk_complete)'"'=="true")
            local k`i' `"`_cm'`r(created)'`=("`w`i''"!="lib")'"'
            local left `left' `i'
        }
        else if (`_hc') {
            * A CSV with no sidecar: offered, so that it is reported as refused
            * rather than passed over in silence.
            local k`i' "0"
            local left `left' `i'
        }
    }
    local order ""
    while ("`left'"!="") {
        local best ""
        foreach i of local left {
            if ("`best'"=="") local best `i'
            else if (`"`k`i''"' > `"`k`best''"') local best `i'
        }
        local order `order' `best'
        local left : list left - best
    }

    * REFUSED AND PASSED OVER ARE COUNTED, AND NAMED (review of #200). A copy
    * its sidecar refuses is r(refused_*), whether or not another is served,
    * and r(complete_refused) counts those that were complete walks, so a
    * partial served after them is not said to be all there is. A copy of
    * this user's, kept under this library's key, that describes another
    * folder (_dtlb_catalog_mirrorok: a copy of the library, say) is
    * r(dropped_*); it was passed over without a word before. The copies
    * looked for under other keys, when this library's has none, are probes,
    * nearly all of other libraries, and are passed over without a word.
    _dtlb_catalog_rnorm _rn `"`root'"'
    local got 0
    local nref 0
    local ncref 0
    local ndrop 0
    foreach i of local order {
        _dtlb_catalog_readidx, csv(`"`c`i''"')
        local _ok  = r(ok)
        local _yml `"`r(yml)'"'
        local _why `"`r(why)'"'
        if (`_ok'!=1) {
            local ++nref
            local rf`nref' `"`c`i''"'
            local ry`nref' `"`_yml'"'
            local rw`nref' `"`_why'"'
            if (substr(`"`k`i''"', 1, 1)=="1") local ++ncref
            continue
        }
        _dtlb_catalog_sidecar, file(`"`_yml'"')
        foreach k of local _sk {
            local s_`k' `"`r(`k')'"'
        }
        if ("`w`i''"=="loc") {
            _dtlb_catalog_mirrorok, rn(`"`_rn'"') id(`"`libid'"') unc(`"`libunc'"') ///
                lroot(`"`s_library_root'"') lunc(`"`s_library_root_unc'"')        ///
                lid(`"`s_library_id'"')
            if (r(ok)!=1) {
                if ("`p`i''"!="1") {
                    local ++ndrop
                    local df`ndrop' `"`c`i''"'
                    if (`"`r(copyof)'"'!="") local dw`ndrop' `"it was walked under `r(copyof)', which carries this library's id: one of the two is a copy of the other"'
                    else local dw`ndrop' `"it describes another folder, walked under `s_library_root'"'
                }
                capture frame drop dtlb_idxrd
                continue
            }
        }
        local got `i'
        continue, break
    }
    return scalar nrefused = `nref'
    forvalues j = 1/`nref' {
        return local refused_csv`j' `"`rf`j''"'
        return local refused_yml`j' `"`ry`j''"'
        return local refused_why`j' `"`rw`j''"'
    }
    return scalar complete_refused = `ncref'
    return scalar ndropped = `ndrop'
    forvalues j = 1/`ndrop' {
        return local dropped_csv`j' `"`df`j''"'
        return local dropped_why`j' `"`dw`j''"'
    }
    if (`got'==0) exit

    local csv `"`c`got''"'
    local yml = substr(`"`csv'"', 1, strlen(`"`csv'"') - 4) + ".yml"
    local src "`w`got''"
    local used `"`root'"'
    local by = cond("`src'"=="lib", "library", "mirror")
    if ("`src'"=="file") {
        _dtlb_catalog_reroot, host(`"`s_host'"') lroot(`"`s_library_root'"') ///
            unc(`"`s_library_root_unc'"') id(`"`s_library_id'"')           ///
            name(`"`s_library_name'"') given(`"`root'"')
        if (r(ok)!=1) {
            capture frame drop dtlb_idxrd
            return scalar noroot = 1
            return local host          `"`s_host'"'
            return local recorded_root `"`s_library_root'"'
            return local root_unc      `"`s_library_root_unc'"'
            return local csv           `"`csv'"'
            exit
        }
        local used `"`r(root)'"'
        local by   "`r(by)'"
    }
    _dtlb_catalog_days `"`s_created'"'
    local age = r(days)

    * ---- three rows, looked for under this machine's root --------------------
    local reach 0
    if (`"`used'"'!="") {
        mata: st_local("reach", strofreal(direxists(st_local("used"))))
    }
    local nmiss 0
    local nchk  0
    if ("`reach'"=="1") {
        frame dtlb_idxrd: _dtlb_catalog_spot, root(`"`used'"') isdir(is_dir)
        local nmiss = r(nmiss)
        local nchk  = r(nchk)
        forvalues i = 1/`nmiss' {
            local miss`i' `"`r(miss`i')'"'
        }
    }

    * ---- has the catalogue been scanned since the walk? ---------------------
    local catst ""
    local catnew 0
    if (`"`used'"'!="") {
        _dtlb_catalog_libkey, root(`"`used'"')
        _dtlb_catalog_cachedirs, root(`"`used'"') key(`"`r(key)'"')
        local _li `"`r(libinfo)'"'
        local _lo `"`r(locinfo)'"'
        foreach _f in "`_li'" "`_lo'" {
            _dtlb_catalog_readstamp, file(`"`_f'"')
            if (`"`r(stamp)'"' > `"`catst'"') local catst `"`r(stamp)'"'
        }
        if (`"`catst'"'!="" & `"`s_created'"'!="" & `"`catst'"' > `"`s_created'"') {
            local catnew 1
        }
    }

    * ---- into memory, in the variables a walk gives --------------------------
    tempfile out
    local _us = subinstr(`"`used'"', "\", "/", .)
    while (substr(`"`_us'"', -1, 1)=="/" & strlen(`"`_us'"')>1) {
        local _us = substr(`"`_us'"', 1, strlen(`"`_us'"')-1)
    }
    frame dtlb_idxrd {
        quietly {
            drop walk_id
            gen strL abspath = `"`_us'"' + "/" + relpath
            label variable relpath       "path relative to root"
            label variable parent        "containing folder"
            label variable name          "final component"
            label variable ext           "extension, lowercased"
            label variable depth         "1 = child of the starting node"
            label variable is_dir        "1 folder, 0 file"
            label variable bytes         "size in bytes (missing = not measured)"
            label variable looks_grammar "name parses as CCC_YYYY_SURVEY"
            label variable abspath       "path on this machine"
            save `"`out'"', replace
        }
    }
    frame drop dtlb_idxrd
    quietly use `"`out'"', clear

    local now = string(date("`c(current_date)'", "DMY"), "%tdCCYY-NN-DD") + ///
        "T" + substr("`c(current_time)'", 1, 8)
    local partial = (`"`s_walk_complete'"'!="true")
    char _dta[datalib_kind]          "index"
    char _dta[datalib_walk_id]       `"`s_walk_id'"'
    char _dta[datalib_created]       `"`s_created'"'
    char _dta[datalib_host]          `"`s_host'"'
    char _dta[datalib_library_id]    `"`s_library_id'"'
    char _dta[datalib_library_name]  `"`s_library_name'"'
    char _dta[datalib_recorded_root] `"`s_library_root'"'
    char _dta[datalib_root_unc]      `"`s_library_root_unc'"'
    char _dta[datalib_root_used]     `"`used'"'
    char _dta[datalib_walk_path]     `"`s_walk_path'"'
    char _dta[datalib_complete]      `"`s_walk_complete'"'
    char _dta[datalib_read_from]     `"`csv'"'
    char _dta[datalib_read_at]       `"`now'"'

    return scalar found         = 1
    return scalar n             = _N
    return scalar partial       = `partial'
    return scalar age_days      = `age'
    return scalar reachable     = ("`reach'"=="1")
    return scalar nchk          = `nchk'
    return scalar nmiss         = `nmiss'
    return scalar catalog_newer = `catnew'
    forvalues i = 1/`nmiss' {
        return local miss`i' `"`miss`i''"'
    }
    return local catalog_stamp `"`catst'"'
    return local source        "`src'"
    return local by            "`by'"
    return local csv           `"`csv'"'
    return local yml           `"`yml'"'
    return local root          `"`used'"'
    return local walk_id       `"`s_walk_id'"'
    return local created       `"`s_created'"'
    return local host          `"`s_host'"'
    return local user          `"`s_user'"'
    return local library_id    `"`s_library_id'"'
    return local library_name  `"`s_library_name'"'
    return local recorded_root `"`s_library_root'"'
    return local root_unc      `"`s_library_root_unc'"'
    return local walk_path     `"`s_walk_path'"'
    return local stopped_by    `"`s_walk_stopped_by'"'
    return local nodes         `"`s_walk_nodes'"'
end


*===============================================================================
* _dtlb_catalog_registry : every library this installation has ever scanned
*===============================================================================
* THE CACHE DIRECTORY IS ALREADY THE REGISTRY. Every library scanned from this
* machine leaves a mirror there, so the set of files IS the set of libraries --
* no second list to write, and none to fall out of step with reality.
*
* Read from the LOCAL mirror, never from the libraries themselves. A status
* command that probes six network shares to tell you what it knows would hang
* on the first dead one, which is the failure _dtlb_config_state already exists
* to avoid. Everything here is a local read of two lines per library.
*
* The root cannot come from the FILENAME: names are lowercased and
* punctuation-folded on the way in, and that does not reverse. It comes from
* the root column inside the log, which is why format 2 records it. A mirror
* written by format 1 has no root column and is skipped rather than guessed at.
*
* Builds a frame rather than returning parallel r() macros: the caller wants to
* sort and count these, which is what a frame is for.
*===============================================================================
program define _dtlb_catalog_registry, rclass
    version 16

    _dtlb_catalog_cachedirs, root("x")
    local locdir0 `"`r(locdir)'"'
    local olddir  `"`r(olddir)'"'
    return local dir    `"`locdir0'"'
    return local olddir `"`olddir'"'
    return scalar n_libs  = 0
    return scalar n_files = 0
    return scalar n_oldfiles = 0

    capture frame drop dtlb_registry
    frame create dtlb_registry str244 root str19 scanned_at long n_vintages ///
        str64 user str64 host str32 platform str16 dlversion

    * TWO FOLDERS SINCE 2.2.0: the one in use, then the 2.1 folder, whose
    * copies are still read until a save moves them. A library with a copy in
    * both is listed once, from the folder in use, which is read first.
    local n 0
    local nf 0
    local seen "|"
    foreach locdir in `"`locdir0'"' `"`olddir'"' {
    if (`"`locdir'"'=="") continue
    capture local logs : dir `"`locdir'"' files "*.scans.csv"
    if (_rc) continue
    capture local allf : dir `"`locdir'"' files "*"
    local _nf : list sizeof allf
    if (`"`locdir'"'==`"`locdir0'"') local nf = `_nf'
    else return scalar n_oldfiles = `_nf'

    foreach f of local logs {
        tempname fh
        capture file open `fh' using `"`locdir'/`f'"', read text
        if (_rc) continue
        file read `fh' hdr
        local eof = r(eof)
        if (`eof'==0) {
            file read `fh' row
            local eof = r(eof)
        }
        file close `fh'
        if (`eof') continue

        * Locate columns BY NAME. A reader that counts commas breaks the moment
        * a column is added, and this format has already gained two.
        local iroot 0
        local istamp 0
        local invin 0
        local iuser 0
        local ihost 0
        local iplat 0
        local iver 0
        local k 0
        local rest `"`macval(hdr)'"'
        while (`"`rest'"'!="") {
            local ++k
            local c = strpos(`"`rest'"', ",")
            if (`c'>0) {
                local nm = substr(`"`rest'"', 1, `c'-1)
                local rest = substr(`"`rest'"', `c'+1, .)
            }
            else {
                local nm `"`rest'"'
                local rest ""
            }
            local nm = trim(`"`nm'"')
            if ("`nm'"=="root")       local iroot  = `k'
            if ("`nm'"=="scanned_at") local istamp = `k'
            if ("`nm'"=="n_vintages") local invin  = `k'
            if ("`nm'"=="user")       local iuser  = `k'
            if ("`nm'"=="host")       local ihost  = `k'
            if ("`nm'"=="platform")   local iplat  = `k'
            if ("`nm'"=="datalib")    local iver   = `k'
        }
        * NO ROOT COLUMN MEANS A FORMAT-1 MIRROR, written before the library
        * was recorded. It is still identifiable: the catalogue beside it
        * carries fully qualified paths, and every one sits exactly three
        * segments below the root -- <root>/<ccc>/<ccc>_<year>_<survey>/
        * <vintage> -- so the root is that path with three segments removed.
        *
        * Recovered rather than skipped, because a library silently ABSENT from
        * the report is worse than one shown as stale: Z:/datalib vanished with
        * nothing to say why, and the reason was a format change made hours
        * earlier on this branch.
        local recovered 0
        if (`iroot'==0) {
            local _cat = subinstr(`"`locdir'/`f'"', ".scans.csv", ".csv", 1)
            capture confirm file `"`_cat'"'
            if (_rc) continue
            tempname ch
            capture file open `ch' using `"`_cat'"', read text
            if (_rc) continue
            file read `ch' chdr
            local ceof = r(eof)
            if (`ceof'==0) {
                file read `ch' crow
                local ceof = r(eof)
            }
            file close `ch'
            if (`ceof') continue
            * path is the eighth column, and the only field that can hold a
            * separator, so it is taken by position rather than by search.
            local _p ""
            local k 0
            local rest `"`macval(crow)'"'
            while (`"`rest'"'!="" & `k' < 8) {
                local ++k
                local c = strpos(`"`rest'"', ",")
                if (`c'>0) {
                    local _p = substr(`"`rest'"', 1, `c'-1)
                    local rest = substr(`"`rest'"', `c'+1, .)
                }
                else {
                    local _p `"`rest'"'
                    local rest ""
                }
            }
            if (`k' < 8) continue
            if (`"`_p'"'=="") continue
            forvalues _s = 1/3 {
                local _sl = strrpos(`"`_p'"', "/")
                if (`_sl' > 0) local _p = substr(`"`_p'"', 1, `_sl'-1)
            }
            if (`"`_p'"'=="") continue
            local recovered 1
            local rroot `"`_p'"'
        }

        local vroot ""
        local vstamp ""
        local vnvin ""
        local vuser ""
        local vhost ""
        local vplat ""
        local vver ""
        local k 0
        local rest `"`macval(row)'"'
        while (`"`rest'"'!="") {
            local ++k
            local c = strpos(`"`rest'"', ",")
            if (`c'>0) {
                local val = substr(`"`rest'"', 1, `c'-1)
                local rest = substr(`"`rest'"', `c'+1, .)
            }
            else {
                local val `"`rest'"'
                local rest ""
            }
            if (`k'==`iroot')  local vroot  `"`val'"'
            if (`k'==`istamp') local vstamp `"`val'"'
            if (`k'==`invin')  local vnvin  `"`val'"'
            if (`k'==`iuser')  local vuser  `"`val'"'
            if (`k'==`ihost')  local vhost  `"`val'"'
            if (`k'==`iplat')  local vplat  `"`val'"'
            if (`k'==`iver')   local vver   `"`val'"'
        }
        if (`"`vroot'"'=="" & `recovered') local vroot `"`rroot'"'
        if (`"`vroot'"'=="") continue
        * By delimited substring, not -list in-: a root may hold spaces.
        local _vk = lower(subinstr(`"`vroot'"', "\", "/", .))
        if (strpos(`"`seen'"', `"|`_vk'|"')) continue
        local seen `"`seen'|`_vk'|"'

        local ++n
        frame dtlb_registry {
            local N = _N + 1
            set obs `N'
            replace root       = `"`vroot'"'  in `N'
            replace scanned_at = `"`vstamp'"' in `N'
            replace n_vintages = real(`"`vnvin'"') in `N'
            replace user       = `"`vuser'"'  in `N'
            replace host       = `"`vhost'"'  in `N'
            replace platform   = `"`vplat'"'  in `N'
            replace dlversion  = `"`vver'"'   in `N'
        }
    }
    }
    frame dtlb_registry: sort root
    return scalar n_files = `nf'
    return scalar n_libs = `n'
end


*===============================================================================
* _dtlb_catalog_clearcache : erase the local mirrors, and only those
*===============================================================================
* SCOPED DELIBERATELY NARROW. It removes files from the datalib cache directory
* and nothing else: not the catalogues beside the libraries, which are shared
* and are not this machine to discard, and not anything outside that one
* directory. Every file it removes is regenerable by one rescan, which is what
* makes erasing them a safe thing for a command to offer at all.
*===============================================================================
program define _dtlb_catalog_clearcache, rclass
    version 16

    _dtlb_catalog_cachedirs, root("x")
    local locdir `"`r(locdir)'"'
    local olddir `"`r(olddir)'"'
    return local  dir      `"`locdir'"'
    return local  olddir   `"`olddir'"'
    return scalar n_erased = 0

    * Both folders since 2.2.0 -- the one in use and the 2.1 one -- and in each
    * only the files directly inside it: a subfolder (the per-user index lives
    * in <folder>/index/) is not this command's to remove.
    local n 0
    foreach _d in `"`locdir'"' `"`olddir'"' {
        if (`"`_d'"'=="") continue
        capture local allf : dir `"`_d'"' files "*"
        if (_rc) continue
        foreach f of local allf {
            capture erase `"`_d'/`f'"'
            if (_rc==0) local ++n
        }
    }
    * An edited catalog_cache: is read again on the next call.
    global DTLB_CC_READ
    * The in-memory catalogue described one of the files just erased, so leaving
    * it loaded would answer from a cache the user asked to be rid of.
    capture frame drop dtlb_catalog
    global dtlb_list_root  ""
    global dtlb_list_stamp ""
    global dtlb_list_src   ""
    * The network address of each drive letter is remembered for the session
    * (_dtlb_catalog_unc). A drive remapped since is exactly what someone who
    * clears the cache may be recovering from, so the memo goes with it
    * (review of #191).
    foreach _d in A B C D E F G H I J K L M N O P Q R S T U V W X Y Z {
        global DTLB_UNC_`_d'
    }
    return scalar n_erased = `n'
end


*===============================================================================
* _dtlb_catalog_datarows : data lines of a saved catalogue (#231)
*===============================================================================
* Non-empty lines less the header; missing when the file is absent or cannot
* be opened. Read in Mata, not with -file read-, so no line of the CSV is
* ever expanded as a Stata macro: a value holding a quote followed by an
* apostrophe would end a compound quote. For _dtlb_catalog_keptrows.
*===============================================================================
version 16
mata:
real scalar _dtlb_catalog_datarows(string scalar f)
{
    real scalar fh, n
    string matrix line
    string matrix eofmark

    if (f == "") return(.)
    if (!fileexists(f)) return(.)
    fh = _fopen(f, "r")
    if (fh < 0) return(.)
    n = 0
    eofmark = J(0, 0, "")
    while ((line = fget(fh)) != eofmark) {
        if (strtrim(subinstr(line, char(13), "", .)) != "") n++
    }
    fclose(fh)
    return(max((n - 1, 0)))
}
end
