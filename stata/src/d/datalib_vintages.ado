*******************************************************
* datalib_vintages: contract v1 vintage enumerator for a survey (pure r())
* Author: Joao Pedro Azevedo
*! Version: 2.3.0       Date: <2026-12-17>  [doc] and [programs] count the files of their sub-folders too (#242)
* Version: 1.16.3       Date: <2026-12-10>
* Returns integer master vintages and collection:vm:va adaptation triples;
* "latest" is the numeric maximum, never listing order. Since 1.16.3 it also
* SHOWS them: one row per vintage, each a link to -datalib study-.
*******************************************************

capture program drop datalib_vintages
program define datalib_vintages, rclass

    version 15

    * library() beside root() (1.16.3), as -datalib study- and -datalib list-
    * accept it: the front door spells the root library(), and a reader who
    * learned that spelling should not be told it is not a thing here.
    * -nolist- keeps the one-line receipt alone, as it does for -datalib
    * files-; -datalib adaptations- uses it so its screen does not change.
    syntax , country(string) year(string) survey(string) ///
        [ root(string) LIBrary(string) NOLIST ]

    quietly {
        if (`"`library'"'!="") local root `"`library'"'
        if ("`root'"=="") local root "${datalib}"
        if ("`root'"=="") local root : environment DATALIB_ROOT
        if ("`root'"=="") {
            di as err "datalib root not set: pass root() or library(), set global datalib, or set DATALIB_ROOT."
            exit 198
        }
        local country = upper(trim("`country'"))
        local survey  = upper(trim("`survey'"))
        local svyfld "`country'_`year'_`survey'"


        * The root must EXIST before it is listed. A bare `: dir' on a missing
        * directory raises Stata's own rc 601 with an internal message, so the
        * only 601 a caller could observe was an unguarded leak. Contract error
        * not_found legitimately reaches 601 when the library itself is absent
        * (config/grammar.md section 6); this makes that deliberate.
        mata: st_local("_dlok", strofreal(direxists(st_local("root"))))
        if ("`_dlok'"!="1") {
            di as err "datalib library root not found: `root'."
            exit 601
        }
        mata: st_local("_dlok", strofreal(direxists(st_local("root")+"/"+st_local("country"))))
        if ("`_dlok'"!="1") {
            di as err "Country `country' not found in datalib (`root')."
            exit 198
        }
        local hit : dir "`root'/`country'" dirs "`svyfld'"
        if (`"`hit'"'=="") {
            di as err "Survey folder `svyfld' not found."
            exit 198
        }

        local vdirs : dir "`root'/`country'/`svyfld'" dirs "`svyfld'_*"
        local masters ""
        local adapts ""
        local mmax = -1
        * The rows of the listing, as sortable keys: masters first by vM, then
        * each collection by vM and vA. Numbers are zero-padded so a string
        * sort is a numeric one (v10 after v09, not after v01). The folder name
        * as listed rides at the end, to count its files by.
        local rows ""
        foreach d in `vdirs' {
            local D = upper("`d'")
            local toks = subinstr("`D'","_"," ",.)
            local wc = wordcount("`toks'")
            if (`wc'==5) & (word("`toks'",5)=="M") {
                local n = real(substr(word("`toks'",4),2,.))
                local masters "`masters' `=string(`n')'"
                if (`n'<.) & (`n'>`mmax') local mmax = `n'
                if (`n'<.) local rows "`rows' 0|`=string(`n',"%05.0f")'|`d'"
            }
            else if (`wc'==8) {
                local vm = real(substr(word("`toks'",4),2,.))
                local va = real(substr(word("`toks'",6),2,.))
                local cl = word("`toks'",8)
                local adapts "`adapts' `cl':`=string(`vm')':`=string(`va')'"
                * LATEST PER COLLECTION: the highest master version, then the
                * highest adaptation version on it -- the newest deliverable
                * of that line, as the product table of -datalib list- takes
                * it. vA alone would rank v01_M_v03_A over v02_M_v01_A, which
                * adapts an older master.
                if (`vm'<.) & (`va'<.) {
                    local rows "`rows' 1|`cl'|`=string(`vm',"%05.0f")'|`=string(`va',"%05.0f")'|`d'"
                    local _ck = strtoname("`cl'")
                    local _sc = `vm'*100000 + `va'
                    if ("`_best_`_ck''"=="") local _best_`_ck' = `_sc'
                    else if (`_sc' > `_best_`_ck'') local _best_`_ck' = `_sc'
                }
            }
        }
        return local masters       = trim("`masters'")
        return local n_masters     = wordcount("`masters'")
        if (`mmax'>=0) return local latest_master "`mmax'"
        return local adaptations   = trim("`adapts'")
        return local n_adaptations = wordcount("`adapts'")
        return local has_master     = cond(wordcount("`masters'")>0, "1", "0")
        return local has_adaptation = cond(wordcount("`adapts'")>0, "1", "0")
        return local survey_folder "`svyfld'"
        return local root "`root'"

        * ------------------------------------------------------------------
        * SAY WHAT WAS FOUND -- internal/console_feedback_plan.md section 1.
        * `noi' escapes exactly ONE level of quietly (measured), so a caller
        * writing `quietly datalib <verb>' still gets silence and no option is
        * needed. NOT `as input': measured to be echoed even under -quietly-.
        * The action goes on its own line -- a long root wraps, and a pointer
        * appended to it loses its tail.
        * ------------------------------------------------------------------
        local _nm = wordcount("`masters'")
        local _na = wordcount("`adapts'")
        if ((`_nm' + `_na') == 0) {
            noi di as text "  " as result "`svyfld'" as text " holds no vintage folders."
            noi di as text "    Expected CCC_YYYY_SURVEY_vNN_M folders."
        }
        else {
            local _ms = cond(`_nm'==1, "master", "masters")
            local _as = cond(`_na'==1, "adaptation", "adaptations")
            local _lm ""
            * `mmax' is the local; `latest_master' exists ONLY as an r() name,
            * so this clause tested an always-empty macro and the "(latest vNN)"
            * never printed -- r() was right and the receipt was silent about it.
            * datalib_surveys.ado:84 records the same trap. Padded to two digits
            * because that is how the folder spells it (v01, v02), and computed
            * into a plain local first: a nested double quote inside an inline
            * expression inside a quoted string does not survive.
            if (`mmax'>=0) {
                local _mv = string(`mmax', "%02.0f")
                local _lm " (latest v`_mv')"
            }
            noi di as text "  " as result "`svyfld'" as text ": " ///
                as result "`_nm'" as text " `_ms'`_lm', " ///
                as result "`_na'" as text " `_as'"
        }

        * ------------------------------------------------------------------
        * ONE ROW PER VINTAGE (1.16.3). The receipt above said how many and
        * gave no way to open any of them. Each name is a link to -datalib
        * study- on that vintage; after it, [files] [doc] [programs] list
        * Data/Stata, Doc and Programs through -datalib files-, each offered
        * only when that section holds files -- a link that lists nothing is
        * the dead link the study screen removed in 1.16.2.
        *
        * "latest" is written out, not a symbol: it reads without a legend,
        * survives a text log, and is the word the receipt already uses. It
        * marks the highest master and, per collection, the adaptation with
        * the highest vM and then the highest vA on it.
        *
        * TWO SMCL CEILINGS. Every link replays the full command, root
        * included, so a long root fills a row fast.
        *  - One line: -display- stops reading SMCL past 825 characters of
        *    source (VIEW-60). A row is kept under 780, the margin
        *    datalib_list keeps, and within c(linesize) on screen, by dropping
        *    links from the right: [programs], then [doc], then [files].
        *  - One link: {stata "cmd":label} renders only while the quoted
        *    command is at most 253 characters; at 254 the whole directive
        *    prints as text, whatever the label (measured on Stata 17 while
        *    writing VIEW-65). A section link past that is dropped with every
        *    link to its right, so the order above still holds. The name link
        *    is always the shortest command on its row; if even it is past
        *    the limit (a root of some 160 to 185 characters, by kind) the
        *    name is printed as plain text rather than as raw markup.
        * ------------------------------------------------------------------
        if ("`nolist'"=="" & `"`rows'"'!="") {
            local rows : list sort rows
            * Links carry the root with forward slashes, as study's do.
            local lroot = subinstr(`"`root'"', "\", "/", .)
            local yr = trim("`year'")
            local W 0
            local i 0
            foreach r of local rows {
                local ++i
                local t = subinstr("`r'", "|", " ", .)
                if (word("`t'",1)=="0") {
                    local _vm = real(word("`t'",2))
                    local vmlab = "v" + string(`_vm', "%02.0f")
                    local nm_`i' "`svyfld'_`vmlab'_M"
                    local fd_`i' = word("`t'",3)
                    local sc_`i' "vm(`vmlab')"
                    local fc_`i' "master_version(`vmlab') kind(master)"
                    local lt_`i' = (`_vm'==`mmax')
                }
                else {
                    local cl = word("`t'",2)
                    local _vm = real(word("`t'",3))
                    local _va = real(word("`t'",4))
                    local vmlab = "v" + string(`_vm', "%02.0f")
                    local valab = "v" + string(`_va', "%02.0f")
                    local nm_`i' "`svyfld'_`vmlab'_M_`valab'_A_`cl'"
                    local fd_`i' = word("`t'",5)
                    local sc_`i' "vm(`vmlab') va(`valab') collection(`cl')"
                    local fc_`i' "master_version(`vmlab') kind(adaptation) adaptation_version(`valab') collection(`cl')"
                    local _ck = strtoname("`cl'")
                    local lt_`i' = (`_vm'*100000 + `_va' == `_best_`_ck'')
                }
                local W = max(`W', strlen("`nm_`i''"))
            }
            local nrow `i'
            local SMAX 253
            local scoord "country(`country') year(`yr') survey(`survey')"
            forvalues i = 1/`nrow' {
                * The same three sections study counts, sidecars excluded
                * (<file>.provenance.json is machinery, not a file held).
                local vdir "`root'/`country'/`svyfld'/`fd_`i''"
                local nl 0
                local cut 0
                foreach s in "Data/Stata|data|[files]" "Doc|doc|[doc]" "Programs|programs|[programs]" {
                    local t = subinstr("`s'", "|", " ", .)
                    local sub = word("`t'",1)
                    * Computed into plain locals first: a double quote nested
                    * in an inline expression inside a quoted string does not
                    * survive (the receipt above records the same trap).
                    local sec = word("`t'",2)
                    local lab = word("`t'",3)
                    local _n 0
                    * Doc and Programs with their sub-folders (#242), as
                    * study counts them and the link lists them: a vintage
                    * whose documents are all in Doc/Reports used to get no
                    * [doc] link. Data/Stata is flat by rule.
                    if ("`sub'"!="Data/Stata") {
                        _dl_lstree "`vdir'/`sub'"
                        local _n = `r(n)'
                    }
                    else {
                        mata: st_local("_ok", strofreal(direxists(st_local("vdir")+"/`sub'")))
                        if ("`_ok'"=="1") {
                            local _f : dir "`vdir'/`sub'" files "*"
                            local _pj ""
                            foreach _x of local _f {
                                if (strlower(substr(`"`_x'"', -16, .))==".provenance.json") local _pj `"`_pj' "`_x'""'
                            }
                            local _f : list _f - _pj
                            local _n : word count `_f'
                        }
                    }
                    if (`_n' > 0) & (!`cut') {
                        * -datalib files- link exactly as study's Contents
                        * builds it: root(), kind() always, section vocabulary.
                        local _cmd "datalib files, `scoord' root(`lroot') `fc_`i'' section(`sec')"
                        if (strlen(`"`_cmd'"') > `SMAX') local cut 1
                        else {
                            local ++nl
                            local lk`nl' `"{stata "`_cmd'":`lab'}"'
                            local lv`nl' = strlen("`lab'")
                        }
                    }
                }
                local _cmd "datalib study, `scoord' `sc_`i'' library(`lroot')"
                local nmlink `"{stata "`_cmd'":`nm_`i''}"'
                if (strlen(`"`_cmd'"') > `SMAX') local nmlink "`nm_`i''"
                * {space} rather than literal blanks: padding a name to the
                * widest one is a column, and SMCL says so in a few bytes.
                local pad = `W' - strlen("`nm_`i''") + 2
                local mark "{space 8}"
                if (`lt_`i'') local mark "{res}latest{txt}{space 2}"
                * Drop from the right until the row fits both budgets.
                local keep `nl'
                while (1) {
                    local line `"    `nmlink'{space `pad'}`mark'"'
                    local vis = 4 + `W' + 2 + 8
                    forvalues k = 1/`keep' {
                        local line `"`line' `lk`k''"'
                        local vis = `vis' + 1 + `lv`k''
                    }
                    if (`keep'==0) continue, break
                    if (strlen(`"`line'"') < 780) & (`vis' <= c(linesize) - 1) continue, break
                    local --keep
                }
                if (strlen(`"`line'"') >= 780) {
                    local line `"    `nm_`i''{space `pad'}`mark'"'
                }
                noi di as text `"`line'"'
            }
        }
    }

end
