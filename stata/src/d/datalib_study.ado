*******************************************************
* datalib_study: what one vintage is, and what can be done with it
* Author: Joao Pedro Azevedo
*! Version: 2.3.0       Date: <2026-12-17>  Doc and Programs are counted with their sub-folders (#242)
* Version: 2.3.0       Date: <2026-12-16>  a module is a file named <idno>_<module>.dta, as the loader reads it; any other .dta is listed by name, with a Load link that opens it (#241)
* Version: 2.1.0       Date: <2026-12-12>
* The local mirror of -nada study-: same screen, different source. Reads the
* folder grammar, datalib.yaml and the module declarations. Touches no data.
*******************************************************
*
* WHY THIS EXISTS
*
* nada study answers "what is this study" for a remote catalogue. Nothing
* answered it for a local library: browse showed which folders exist, whence
* reports where the data ALREADY IN MEMORY came from, and neither describes a
* vintage you have not opened yet. See internal/console_feedback_plan.md B.
*
* EMPTY FIELDS ARE PRINTED, NOT HIDDEN
*
* nada_report_study guards most rows and skips a field the API did not send.
* This does the opposite, deliberately: a visible empty `Title' is a standing
* prompt to fill it in at deposit time, and a hidden one is a silent gap. It is
* the same argument this package makes for stating what a filter hid.
*
* HAND-PARSED, NOT yaml_read
*
* yaml became an OPTIONAL dependency when the package hit Stata's 100-file
* net install ceiling (config/surface.yml, not_shipped_dirs). A verb that
* needed it would work on some installs and not others, silently.
* __dtlb_regname and _dtlb_modspec both set this precedent and both say so.
* The parse is deliberately narrow: datalib.yaml has one shape at the top
* level -- `key: value' at column 1 -- and that is the only question asked
* here. Anything nested (module_schema) is left to _dtlb_modspec, which
* already owns it and already falls back to dataset characteristics when
* there is no yaml at all.
*******************************************************

capture program drop datalib_study
program define datalib_study, rclass

    version 15

    syntax , country(string) year(string) survey(string)   ///
        [                                                  ///
            VM(string)                                     ///
            VA(string)                                     ///
            collection(string)                             ///
            MASter                                         ///
            adaptation                                     ///
            root(string)                                   ///
            LIBrary(string)                                ///
        ]

    quietly {

        * ------------------------------------------------------------------
        * ROOT. library() is accepted as well as root() because that is what
        * the front door calls it -- `datalib, library()' -- while every
        * sibling verb spells it root(). A reader who learned one spelling
        * should not be told it is not a thing here.
        * ------------------------------------------------------------------
        if (`"`library'"'!="") local root `"`library'"'
        if (`"`root'"'=="") local root "${datalib}"
        if (`"`root'"'=="") local root : environment DATALIB_ROOT
        if (`"`root'"'=="") {
            di as err "datalib root not set: pass root() or library(), set global datalib, or set DATALIB_ROOT."
            exit 198
        }
        local root = subinstr(`"`root'"', "\", "/", .)

        local ctry = upper(trim("`country'"))
        local svy  = upper(trim("`survey'"))
        local yr   = trim("`year'")
        local svyfld "`ctry'_`yr'_`svy'"

        mata: st_local("_ok", strofreal(direxists(st_local("root"))))
        if ("`_ok'"!="1") {
            di as err "datalib library root not found: `root'."
            exit 601
        }

        * ------------------------------------------------------------------
        * WHICH VINTAGE. Delegated rather than re-derived: datalib_vintages
        * already parses the folder grammar and already knows that "latest"
        * is the numeric maximum and not listing order. -quietly- because it
        * prints its own receipt, and this command is going to print a fuller
        * one in a moment.
        * ------------------------------------------------------------------
        * NOT -noisily-: datalib_vintages prints its own receipt, and its `noi'
        * escapes exactly one level of quietly -- its own. The outer quietly
        * here is what holds it back, so adding -noisily- would hand the user
        * two receipts for one question. Measured: it printed
        * "XAA_2015_XHS: 2 masters (latest v02), 1 adaptation" above the study.
        * -nolist-: since 1.16.3 datalib_vintages also lists every vintage
        * with its file counts, work this screen would throw away.
        capture datalib_vintages, country("`ctry'") year("`yr'") survey("`svy'") root("`root'") nolist
        if (_rc) {
            * Re-run in the open so the caller sees WHY, not just a code.
            noi datalib_vintages, country("`ctry'") year("`yr'") survey("`svy'") root("`root'") nolist
            exit _rc
        }
        local masters   "`r(masters)'"
        local adapts    "`r(adaptations)'"
        local mlatest   "`r(latest_master)'"

        * vm(): accept 01, v01 and 1 alike, as _dtlb_idno does.
        local vmnum = real(subinstr(lower(trim("`vm'")), "v", "", 1))
        if ("`vm'"=="") local vmnum = real("`mlatest'")
        if (`vmnum'>=.) {
            di as err "No master vintage found for `svyfld'."
            _dl_slink, cmd(`"datalib vintages, country(`ctry') year(`yr') survey(`svy') root(`root')"') label(datalib vintages)
            di as err `"Run `s(link)' to see what is there."'
            exit 198
        }
        local vmlab = "v" + string(`vmnum', "%02.0f")

        * A section is an adaptation if anything about it was asked for. The
        * `master' flag settles the ambiguous case in favour of the master.
        local isadapt = 0
        if ("`adaptation'"!="") | ("`va'"!="") | ("`collection'"!="") local isadapt = 1
        if ("`master'"!="") local isadapt = 0

        if (`isadapt') {
            local vanum = real(subinstr(lower(trim("`va'")), "v", "", 1))
            local clct  = upper(trim("`collection'"))
            if (`vanum'>=.) | ("`clct'"=="") {
                di as err "An adaptation needs both va() and collection()."
                di as err "Available here: `adapts' (collection:vm:va)."
                exit 198
            }
            local valab = "v" + string(`vanum', "%02.0f")
            local vfld "`svyfld'_`vmlab'_M_`valab'_A_`clct'"
        }
        else {
            local vfld "`svyfld'_`vmlab'_M"
        }

        local vdir "`root'/`ctry'/`svyfld'/`vfld'"
        mata: st_local("_ok", strofreal(direxists(st_local("vdir"))))
        if ("`_ok'"!="1") {
            di as err "Vintage not found: `vfld'"
            di as err "under `root'/`ctry'/`svyfld'."
            _dl_slink, cmd(`"datalib vintages, country(`ctry') year(`yr') survey(`svy') root(`root')"') label(See which vintages exist)
            di as err `"`s(link)'"'
            exit 198
        }

        * ------------------------------------------------------------------
        * THE METADATA. Absent keys stay empty and are printed empty.
        * ------------------------------------------------------------------
        local y_producer  ""
        local y_license   ""
        local y_modules   ""
        local y_title     ""
        local y_synthetic ""
        local has_yaml 0
        capture confirm file "`vdir'/datalib.yaml"
        if (_rc==0) {
            local has_yaml 1
            tempname yfh
            file open `yfh' using "`vdir'/datalib.yaml", read text
            file read `yfh' yline
            while r(eof)==0 {
                * Column 1 only. An indented `key:' belongs to module_schema,
                * which _dtlb_modspec owns; reading it here would mistake a
                * module's `level:' for a top-level field.
                local L = subinstr(`"`macval(yline)'"', char(13), "", .)
                if (substr(`"`L'"',1,1)!=" ") & (substr(`"`L'"',1,1)!="#") {
                    local _c = strpos(`"`L'"', ":")
                    if (`_c'>1) {
                        local _k = lower(trim(substr(`"`L'"', 1, `_c'-1)))
                        local _v = trim(substr(`"`L'"', `_c'+1, .))
                        if ("`_k'"=="producer")  local y_producer  `"`_v'"'
                        if ("`_k'"=="license")   local y_license   `"`_v'"'
                        if ("`_k'"=="modules")   local y_modules   `"`_v'"'
                        if ("`_k'"=="title")     local y_title     `"`_v'"'
                        if ("`_k'"=="synthetic") local y_synthetic `"`_v'"'
                    }
                }
                file read `yfh' yline
            }
            file close `yfh'
        }

        * ------------------------------------------------------------------
        * WHAT IS ON DISK. Counted, because "Doc: 0 files" and "no Doc folder"
        * are different facts and the user acts on them differently.
        * ------------------------------------------------------------------
        * dat is Data/dat, the fixed-width originals of an IPUMS MICS extract
        * (section data-dat of -datalib files-). Shown only where it exists:
        * most vintages have none, and a row saying so on every screen is noise.
        foreach s in Stata Original dat {
            local d_`s' -1
            mata: st_local("_ok", strofreal(direxists(st_local("vdir")+"/Data/`s'")))
            if ("`_ok'"=="1") {
                local _f : dir "`vdir'/Data/`s'" files "*"
                * Provenance sidecars (<file>.provenance.json) are not
                * files the user holds: counted, every file would count
                * twice. Dropped by suffix, case-insensitively; compound
                * quotes keep a name with spaces one token.
                local _pj ""
                foreach _x of local _f {
                    if (strlower(substr(`"`_x'"', -16, .))==".provenance.json") local _pj `"`_pj' "`_x'""'
                }
                local _f : list _f - _pj
                local d_`s' : word count `_f'
            }
        }
        * DOC AND PROGRAMS WITH THEIR SUB-FOLDERS (#242). -datalib create-
        * files documents in Doc/Questionnaires, Doc/Reports and Doc/Technical,
        * and the folder convention allows sub-folders in Programs, so a count
        * of the top level said "Doc 0 file(s)" for a vintage laid out the
        * standard way. _dl_lstree counts the whole tree, sidecars left out --
        * the same walk -datalib files, section(doc)- and -datalib, doc- list,
        * so the count and what its link opens agree.
        foreach s in Doc Programs {
            _dl_lstree "`vdir'/`s'"
            local n_`s' = cond("`r(dir_exists)'"=="1", `r(n)', -1)
        }

        * Modules: what the yaml declares, else what the Stata folder holds.
        *
        * THE LOADER'S RULE, NOT A LOOSER ONE (#241). Every .dta used to be a
        * module: the stem was removed wherever it occurred, and a name
        * without it became a module whole. But -datalib, module(m)- opens
        * <idno>_<m>.dta and nothing else, and with no module() and no such
        * file it opens <idno>.dta (#201). So a master filed as received --
        * producer_file.dta, AFHR70FL.DTA -- and a vintage deposited as one
        * <idno>.dta were offered Load links that stopped with r(601). Now a
        * module is what the loader takes for one: a name that STARTS with
        * <idno>_ (_dtlb_load.ado, the -_ondisk- list). Every other .dta is
        * listed under its own name, with a link that opens it by that name.
        *
        * ONLY WHEN THE FOLDER EXISTS (1.16.3). `: dir' on a missing
        * directory is Stata's own rc 601, so a vintage with no Data/Stata
        * and no declared modules stopped the whole screen (found on #164).
        * Such a vintage has nothing to infer from: it shows no modules, and
        * Contents says there is no Data/Stata.
        local _dta ""
        if (`d_Stata' >= 0) local _dta : dir "`vdir'/Data/Stata" files "*.dta"
        * `: dir' answers in the filesystem's case -- lowercase on Windows,
        * measured -- while `vfld' is upper, so both sides are lowered.
        local _stem = lower("`vfld'") + "_"
        local _ls = strlen("`_stem'")
        local _inf ""
        * whole: <idno>.dta. othf: every other .dta not named as a module,
        * as listed, each in double quotes so a name with spaces stays one.
        local whole ""
        local othf ""
        foreach f of local _dta {
            local fl = lower(`"`f'"')
            if (substr(`"`fl'"', 1, `_ls')=="`_stem'") {
                local b = substr(`"`fl'"', `_ls'+1, strlen(`"`fl'"')-`_ls'-4)
                if (`"`b'"'!="") local _inf `"`_inf' `b'"'
            }
            else if (`"`fl'"'==lower("`vfld'")+".dta") local whole `"`f'"'
            else local othf `"`othf' "`f'""'
        }
        local _inf = trim(`"`_inf'"')
        local mods `"`y_modules'"'
        local modsrc "declared"
        if (`"`mods'"'=="") {
            local modsrc "inferred from Data/Stata"
            local mods `"`_inf'"'
        }

        * ------------------------------------------------------------------
        * THE SCREEN. Laid out as nada_report_study lays one out, so that the
        * two commands read as one package: a rule, the identifier, a rule,
        * left-aligned labels with values in a fixed column, then the blocks,
        * then the actions. Widths match what -nada study- prints.
        * ------------------------------------------------------------------
        local W 92
        noi di ""
        noi di as text "  {hline `W'}"
        noi di as text "  Study: " as result "`vfld'"
        noi di as text "  {hline `W'}"

        local kindlab = cond(`isadapt', "adaptation", "master")
        local vlab = cond(`isadapt', "`vmlab' -> `valab' `clct'", "`vmlab'")

        * An empty row is a prompt; with no datalib.yaml at all, the prompt
        * also says where the answer would go. Producer and License stay empty
        * below, as the doctrine above has them: the note is said once.
        if (`has_yaml') noi di as text "  Title" _col(18) as result `"`y_title'"'
        else noi di as text "  Title" _col(18) "(no datalib.yaml in this vintage: title, producer and license not recorded)"
        noi di as text "  Country" _col(18) as result "`ctry'" _continue
        capture __dtlb_regname, kind(country) code("`ctry'")
        if (_rc==0) & (`"`r(name)'"'!="") noi di as text "  (`r(name)')"
        else noi di ""
        noi di as text "  Years" _col(18) as result "`yr'"
        noi di as text "  Survey" _col(18) as result "`svy'"
        noi di as text "  Kind of data" _col(18) as result "`kindlab'" as text "  `vlab'"
        noi di as text "  Producer" _col(18) as result `"`y_producer'"'
        noi di as text "  License" _col(18) as result `"`y_license'"'
        * THE ONE CONDITIONAL ROW, and the exception proves the rule. The
        * empty-field doctrine exists to PROMPT: a blank `Producer' says
        * "nobody recorded this yet", and showing it is how the gap gets
        * filled. `synthetic:' is not that kind of field. It is a marker whose
        * ABSENCE IS ITSELF THE ANSWER -- a vintage without it is real data,
        * which is a complete fact, not a missing one. Printing an empty
        * Synthetic row on every genuine survey would prompt a depositor to
        * declare something they should never declare.
        *
        * Unknown-when-absent gets a row; false-when-absent does not.
        if (`"`y_synthetic'"'!="") ///
            noi di as text "  Synthetic" _col(18) as result `"`y_synthetic'"'
        noi di as text "  Access" _col(18) as result "local" as text "  (no request or licence stands in the way)"
        noi di as text "  Data at" _col(18) as result "`vdir'"
        noi di as text "  {hline `W'}"

        * ---- modules -----------------------------------------------------
        * THE REGISTRY SPEAKS FOR AN UNDECLARED ADAPTATION. _dtlb_modspec
        * answers from datalib.yaml, the .dta chars and the legacy table; it
        * leaves the collection registry to the loader, which joins an HLT or
        * IPUMS adaptation that declares nothing on the registry's keys. Asked
        * per module only, this screen showed "level" and "keys" with nothing
        * after them for every module of an IPUMS adaptation (BLR_2019_MICS
        * v04 IPUMS on Z:, 10 Dec 2026), although the loader knew both. So a
        * module that declares nothing, or only matches the legacy table, of a
        * registered collection takes the registry's level and keys, and the
        * heading says so: the registry is a claim about the collection, not a
        * declaration by this vintage.
        *
        * EACH MODULE'S OWN KEYS (1.16.4). 1.16.3 printed keys_hh or
        * keys_person and nothing else, so bh, a birth-level module, showed
        * the person keys without linenobh -- keys it is not unique on -- and
        * no module said that line_number is a name the loader gives it: on
        * disk the column is linech, linewm or lineno. A reader merging by
        * hand needs both facts. So the keys are those of the module's level
        * (keys_birth for birth), and where the registry names a line
        * variable the row says which raw column becomes line_number.
        local reg 0
        if (`isadapt') {
            capture _dtlb_modspec, collection("`clct'")
            if (_rc==0) {
                if ("`r(registered)'"=="1") {
                    local reg 1
                    local reg_khh "`r(keys_hh)'"
                    local reg_kps "`r(keys_person)'"
                    local reg_kbi "`r(keys_birth)'"
                    local reg_mods = lower("`r(modules)'")
                    foreach _rm of local reg_mods {
                        local reg_lv_`_rm' "`r(level_`_rm')'"
                        local reg_lx_`_rm' "`r(linevar_`_rm')'"
                    }
                }
            }
        }
        local nmod : word count `mods'
        local any_reg 0
        local _i 0
        foreach m of local mods {
            local ++_i
            capture _dtlb_modspec, dir("`vdir'") module("`m'")
            if (_rc==0) {
                local _lv "`r(level)'"
                local _ky "`r(keys)'"
                local _pa "`r(parent)'"
                local _sr "`r(source)'"
            }
            else {
                local _lv ""
                local _ky ""
                local _pa ""
                local _sr "none"
            }
            local _ml = lower("`m'")
            local _lx ""
            if (`reg') & inlist("`_sr'", "none", "legacy") & ("`reg_lv_`_ml''"!="") {
                local _lv "`reg_lv_`_ml''"
                if ("`_lv'"=="hh")         local _ky "`reg_khh'"
                else if ("`_lv'"=="birth") local _ky "`reg_kbi'"
                else                       local _ky "`reg_kps'"
                * The line variable is named only where line_number is one of
                * the keys shown: an hh module has neither.
                local _ln : list posof "line_number" in _ky
                if (`_ln') local _lx "`reg_lx_`_ml''"
                local _pa ""
                local _sr "registry"
                local any_reg 1
            }
            local mlv_`_i' "`_lv'"
            local mky_`_i' "`_ky'"
            local mpa_`_i' "`_pa'"
            local mlx_`_i' "`_lx'"
            local msr_`_i' = ("`_sr'"=="registry")
        }
        if (`any_reg') local modsrc "`modsrc'; level and keys from the `clct' registry"

        noi di ""
        noi di as text "  Modules" as text " (`modsrc')"
        if (`nmod'==0) {
            if (`d_Stata' < 0)          noi di as text "      none declared, and there is no Data/Stata folder"
            else if (`"`_dta'"'=="")    noi di as text "      none declared, and Data/Stata holds no .dta"
            else noi di as text "      none: no .dta in Data/Stata is named " ///
                as result "`vfld'_" as text "<module>" as result ".dta"
        }
        local _i 0
        foreach m of local mods {
            local ++_i
            * A REGISTRY ROW IS BUILT, MEASURED AND WRAPPED. Same columns as a
            * declared row -- name, level at 28, keys at 50 -- so the block
            * reads as one table, and the keys are the registry's list
            * verbatim, so they can be copied into a merge. The line variable
            * follows the list as "(line_number from linech)", not "(from
            * linech)" and not inside it: on bh line_number is not the last
            * key, and "linenobh (from linewm)" would name the wrong one.
            * The row is one -display- line, so it obeys the two limits of the
            * Load line below: closed before 780 characters of SMCL and before
            * c(linesize)-1 visible, continuing with the same 12-space indent.
            * Under the suite's linesize 240 nothing wraps; at 80 a person row
            * does. No link here, so the 253-character command limit does not
            * arise.
            if (`msr_`_i'') {
                local _lvv "`mlv_`_i''"
                local line `"      {res}`m'{txt}{col 28}level {res}`_lvv'{txt}{col 50}keys "'
                local raw = strlen(`"`line'"')
                local vis = max(27, 6 + strlen("`m'")) + 6 + strlen("`_lvv'")
                local vis = max(49, `vis') + 5
                local _np : word count `mky_`_i''
                if ("`mlx_`_i''"!="") local ++_np
                local onl 0
                forvalues _k = 1/`_np' {
                    local _w : word `_k' of `mky_`_i''
                    if ("`_w'"!="") {
                        local piece "{res}`_w' "
                        local pv = strlen("`_w'")
                    }
                    else {
                        local piece "{txt}(line_number from {res}`mlx_`_i''{txt})"
                        local pv = strlen("(line_number from `mlx_`_i'')")
                    }
                    local pr = strlen(`"`piece'"')
                    if (`onl'>0) & ((`raw' + `pr' > 780) | (`vis' + `pv' > c(linesize) - 1)) {
                        noi di as text `"`=rtrim(`"`line'"')'"'
                        local line "            "
                        local raw 12
                        local vis 12
                        local onl 0
                    }
                    local line `"`line'`piece'"'
                    local raw = `raw' + `pr'
                    local vis = `vis' + `pv' + 1
                    local ++onl
                }
                * rtrim: each key carries the space before the next one, and
                * the last one's would be a trailing blank on every hh row.
                noi di as text `"`=rtrim(`"`line'"')'"'
                continue
            }
            * _col(), not %-Ns: a value longer than its field makes %-Ns
            * stop padding and the next column runs into it -- measured, on
            * the inferred module names before the case fix above.
            noi di as text "      " as result "`m'" _continue
            * Nothing to show is SAID, not left as two bare labels: "level"
            * and "keys" with nothing after them read as a rendering fault.
            if ("`mlv_`_i''"=="" & "`mky_`_i''"=="") {
                noi di as text _col(28) "no level or keys declared"
                continue
            }
            noi di as text _col(28) "level " as result "`mlv_`_i''" _continue
            noi di as text _col(50) "keys " as result "`mky_`_i''" _continue
            if ("`mpa_`_i''"!="") noi di as text _col(76) "parent " as result "`mpa_`_i''"
            else                  noi di ""
        }

        * ---- the other .dta files (#241) -----------------------------------
        * Not modules, so -module()- cannot open them; each opens by its own
        * name. <idno>.dta is the vintage's data when no module file sits
        * beside it: the call with no module() opens it, as the loader does.
        if (`"`whole'`othf'"'!="") {
            noi di ""
            noi di as text "  Other data files" as text " (in Data/Stata, not named as modules)"
            if (`"`whole'"'!="") {
                if (`"`_inf'"'=="") noi di as text "      " as result `"`whole'"' ///
                    as text "   the vintage's data: opened when no module() is given"
                else                noi di as text "      " as result `"`whole'"'
            }
            foreach f of local othf {
                noi di as text "      " as result `"`f'"'
            }
        }

        * ---- links -------------------------------------------------------
        * Every link replays the coordinates that got us here, so a click is a
        * complete command rather than one depending on session state.
        * THE ROOT TRAVELS WITH THE LINK. A study run against library(S:/datalib)
        * that offered links without it would send the reader to whatever
        * ${datalib} happens to hold -- a different archive, silently. This is
        * the same principle as replaying the coordinates: a click is a complete
        * command, not one that depends on session state.
        local coord "country(`ctry') year(`yr') survey(`svy') vm(`vmlab')"
        if (`isadapt') local coord "`coord' va(`valab') collection(`clct') adaptation"
        local coord "`coord' library(`root')"

        * The verbs spell the root root() and take master_version()/
        * adaptation_version(); the front door spells it library() and takes
        * vm()/va(). Two vocabularies, so two link prefixes.
        local vcoord "country(`ctry') year(`yr') survey(`svy') root(`root')"
        * kind() IS NOT OPTIONAL HERE, though it looks it. -datalib files-
        * resolves through datalib_resolve, which defaults to
        * kind(adaptation) collection(HLT) -- so a link that named only the
        * master vintage went looking for an HLT adaptation and answered
        * rc 198. Measured: "No HLT adaptation found under XAA_2015_XHS for
        * master v01." The defaults are deliberate and documented; a link that
        * knows which kind it is describing should not lean on them.
        *
        * section() takes the SECTION vocabulary -- data, data-original,
        * data-r, data-other, data-dat, doc, programs -- not the folder name. This link
        * needed three corrections in a row (vm->master_version, add kind,
        * Stata->data) and every one of them was invisible until VIEW-12 ran
        * it. A link is untested text until something presses it.
        local fcoord "`vcoord' master_version(`vmlab') kind(`kindlab')"
        if (`isadapt') local fcoord "`fcoord' adaptation_version(`valab') collection(`clct')"

        * ---- what is beside the data --------------------------------------
        noi di ""
        noi di as text "  Contents"
        * EVERY COUNT ABOVE ZERO IS A LINK to the files it counts (1.16.2).
        * "2 file(s)" said there was something to open and gave no way to open
        * it. The link is -datalib files- on that section, which lists the
        * names, each a click that opens the file. A zero or a missing folder
        * has nothing behind it, so it stays plain text: a link that lists
        * nothing is the dead link this screen keeps removing. A link whose
        * line would pass 780 characters is printed plain too -- the SMCL
        * ceiling of VIEW-60, reachable here only through a very long root.
        local c_n 4
        local c1 "Data/Stata|`d_Stata'|data"
        local c2 "Data/Original|`d_Original'|data-original"
        local c3 "Doc|`n_Doc'|doc"
        local c4 "Programs|`n_Programs'|programs"
        if (`d_dat' >= 0) {
            local c_n 5
            local c5 "Data/dat|`d_dat'|data-dat"
        }
        forvalues k = 1/`c_n' {
            gettoken _lab _r : c`k', parse("|")
            gettoken _bar _r : _r, parse("|")
            gettoken _cnt _r : _r, parse("|")
            gettoken _bar _sec : _r, parse("|")
            if (`_cnt' < 0) local _val "no `_lab' folder"
            else            local _val "`_cnt' file(s)"
            if (`_cnt' > 0) {
                _dl_slink, cmd(`"datalib files, `fcoord' section(`_sec')"') label(`"`_val'"')
                local _lnk `"`s(link)'"'
                if (strlen(`"`_lnk'"') + 40 <= 780) local _val `"`_lnk'"'
            }
            noi di as text "      `_lab'" _col(26) as result `"`_val'"'
        }

        * ---- actions ------------------------------------------------------
        noi di as text "  {hline `W'}"
        * -datalib files- has no vm(): it spells that master_version(). The
        * first draft used vm() here and the link answered rc 198 when clicked
        * -- a dead link that nothing would have caught, since a link is only
        * text until someone presses it. VIEW-12 now runs these.
        *
        * ONE OUTPUT LINE HOLDS A FEW LINKS, NOT ALL OF THEM. -display- stops
        * reading SMCL once one line of source passes 825 characters and prints
        * the rest literally (measured for datalib_list; VIEW-60). Every link
        * here replays the full command, ~150 characters for one visible
        * "[wm]", so six modules made an 876-character Load line and the sixth
        * link printed as raw text (BLR_2019_MICS v04 IPUMS on Z:, 10 Dec
        * 2026). -_continue- does not help: the pieces are still one line.
        * So a line is closed before it would pass 780 characters, the margin
        * datalib_list keeps, or the screen width, and the rest continue on
        * the next line, indented.
        *
        * A SECTION LINK ONLY WHERE THE SECTION HAS FILES (1.16.2). Offered
        * always, [Documentation] on a vintage without a Doc folder opened a
        * screen saying there was none -- a click spent to learn what the
        * Contents block above already said. [Other vintages] is about the
        * survey, not this vintage, so it is always offered.
        local ex_n 0
        if (`d_Stata' > 0) {
            local ++ex_n
            _dl_slink, cmd(`"datalib files, `fcoord' section(data)"') label([Data files])
            local ex`ex_n' `"`s(link)'"'
            local exv`ex_n' "[Data files]"
        }
        if (`n_Doc' > 0) {
            local ++ex_n
            _dl_slink, cmd(`"datalib, `coord' doc"') label([Documentation])
            local ex`ex_n' `"`s(link)'"'
            local exv`ex_n' "[Documentation]"
        }
        if (`n_Programs' > 0) {
            local ++ex_n
            _dl_slink, cmd(`"datalib, `coord' programs"') label([Programs])
            local ex`ex_n' `"`s(link)'"'
            local exv`ex_n' "[Programs]"
        }
        local ++ex_n
        _dl_slink, cmd(`"datalib vintages, `vcoord'"') label([Other vintages])
        local ex`ex_n' `"`s(link)'"'
        local exv`ex_n' "[Other vintages]"
        local ld_n 0
        foreach m of local mods {
            local ++ld_n
            _dl_slink, cmd(`"datalib, `coord' module(`m') clear"') label([`m'])
            local ld`ld_n' `"`s(link)'"'
            local ldv`ld_n' "[`m']"
        }
        * A FILE THAT IS NOT A MODULE OPENS BY ITS NAME (#241): filename()
        * with data, which the loader reads from Data/Stata as named. Its
        * label is the file name, so it does not pass for a module. The one
        * exception is <idno>.dta with no module file beside it: the call with
        * no module() opens it, so that is the link.
        if (`"`whole'"'!="") {
            local ++ld_n
            if (`"`_inf'"'=="") _dl_slink, cmd(`"datalib, `coord' clear"') label([`whole'])
            else _dl_slink, cmd(`"datalib, `coord' filename(`whole') data clear"') label([`whole'])
            local ld`ld_n' `"`s(link)'"'
            local ldv`ld_n' "[`whole']"
        }
        foreach f of local othf {
            local ++ld_n
            _dl_slink, cmd(`"datalib, `coord' filename(`f') data clear"') label([`f'])
            local ld`ld_n' `"`s(link)'"'
            local ldv`ld_n' "[`f']"
        }
        foreach grp in ex ld {
            if (``grp'_n'==0) continue
            local line = cond("`grp'"=="ex", "  Explore:  ", "  Load:     ")
            local raw = strlen(`"`line'"')
            local vis = `raw'
            local onl 0
            forvalues i = 1/``grp'_n' {
                local piece `"``grp'`i''"'
                local pr = strlen(`"`piece'"') + 2
                local pv = strlen("``grp'v`i''") + 2
                if (`onl'>0) & ((`raw' + `pr' > 780) | (`vis' + `pv' > c(linesize) - 1)) {
                    noi di as text `"`line'"'
                    local line "            "
                    local raw 12
                    local vis 12
                    local onl 0
                }
                local line `"`line'`piece'  "'
                local raw = `raw' + `pr'
                local vis = `vis' + `pv'
                local ++onl
            }
            noi di as text `"`line'"'
        }
        noi di as text "  {hline `W'}"

        * ------------------------------------------------------------------
        * THE MACHINE-READABLE HALF. A study is a fact sheet, so a caller
        * scripting against it needs the facts and not the screen.
        * ------------------------------------------------------------------
        return local idno       "`vfld'"
        return local dir        "`vdir'"
        return local root       "`root'"
        return local country    "`ctry'"
        return local year       "`yr'"
        return local survey     "`svy'"
        return local kind       "`kindlab'"
        return local vm         "`vmlab'"
        if (`isadapt') {
            return local va         "`valab'"
            return local collection "`clct'"
        }
        return local title      `"`y_title'"'
        return local producer   `"`y_producer'"'
        return local license    `"`y_license'"'
        return local modules    `"`mods'"'
        return local n_modules  "`nmod'"
        * The .dta files that are not modules (#241): <idno>.dta first.
        local _oth `"`othf'"'
        if (`"`whole'"'!="") local _oth `""`whole'" `othf'"'
        local _oth = trim(`"`_oth'"')
        local _noth : word count `_oth'
        return local other_files   `"`_oth'"'
        return local n_other_files "`_noth'"
        return local has_yaml   "`has_yaml'"
        return local n_data     "`d_Stata'"
        return local n_original "`d_Original'"
        return local n_doc      "`n_Doc'"
        return local n_programs "`n_Programs'"
    }

end

*******************************************************
* _dl_slink (private to this file): a {stata} link, or its bare label where
* the link cannot render. {stata "cmd":label} renders only while the quoted
* command is at most 253 characters; at 254 the whole directive prints as raw
* markup, whatever the label and however short the line (measured on Stata
* 17 while writing VIEW-65). Every link datalib builds replays the library
* root, so a long root reaches it. This returns the link when it can render
* and the label alone when it cannot. It never shortens or rewrites the
* command: a link that runs something other than what it says would be worse
* than no link.
*
* Kept as a subprogram in datalib_study.ado and datalib_list.ado, identical
* in both, rather than as its own .ado: -net install- accepts at most 100
* files in a package and datalib.pkg is at that cap (2.0.1).
*
*   _dl_slink , cmd(<command>) label(<label>)
*   s(link)   the SMCL to print: the link, or the bare label
*   s(plain)  1 when the label came back bare, 0 when it is a link
* (sclass, so the caller's r() survives)
*******************************************************
program define _dl_slink, sclass
    version 15
    syntax , cmd(string) label(string)
    sreturn clear
    if (strlen(`"`cmd'"') > 253) {
        sreturn local link  `"`label'"'
        sreturn local plain "1"
    }
    else {
        sreturn local link  `"{stata "`cmd'":`label'}"'
        sreturn local plain "0"
    }
end
