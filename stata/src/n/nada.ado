*******************************************************************************
* nada
*! v2.1.0 12Dec2026  naming: help and messages say datalib <verb>
*! v1.13.7  07Sep2026                by Joao Pedro Azevedo (UNICEF)
*!                                   and Minh Cong Nguyen (World Bank)
* The NADA catalogue client: search a remote IHSN/NADA catalogue and list the
* files a survey record carries. ALWAYS goes to the cloud.
*
* Verbs:
*   list   : NADA REST search -> frame `dtlb_apicatalog` (capped pagination)
*   files  : NADA data_files endpoint for one survey -> frame `dtlb_files`
*   docs   : NADA resources endpoint -> frame `dtlb_docs`. The attached
*            documentation, and the ONLY endpoint in the API whose rows carry
*            a working, unauthenticated download URL.
*
* WHY THIS COMMAND EXISTS, AND WHAT IT MUST NEVER DO (D2, decided 2026-08-15,
* internal/subcommand_redesign_plan.md section 5)
*
* `nada` is the catalogue client and that is all it is. `datalib nada` is the
* archive manager. The two take the SAME grammar and differ by WHERE THE DATA
* COMES FROM:
*
* Written as they are actually typed. The design note's shorthand
* (`nada, ctry() year()`) is NOT a runnable form: a verb is required, and
* every verb requires catalog().
*
*   nada list, catalog(ihsn) ctry(BRA) year(2015)
*       -> the cloud, every time
*   datalib nada, catalog(ihsn) ctry(BRA) year(2015)              (PR-6)
*       -> the archive first, the cloud on a miss, then a deposit
*
* So this command resolves no ${datalib}, calls no datalib_root and no
* getuserconfig, creates no folder, and writes no provenance. That is not
* tidiness: a catalogue client that wrote into a shared consolidated archive
* would be editing other people's reference data as a side effect of a SEARCH,
* and it would erase the distinction the whole subcommand redesign is
* justified on -- if `nada` writes, `datalib nada` buys nothing.
*
* The property is stated as an INVARIANCE and tested as one in qa/test_nada.do:
* the same call under an unset ${datalib}, a single ordinary library, and a
* consolidated multi-library tree returns identical output, identical r() and
* identical rc, and leaves every library tree byte-identical.
*
* GRAMMAR. datalib's spelling wins over the engine's, because a user who knows
* one form must know the other: `collection()` not the engine's `adaptation()`,
* `vm()`/`va()` not `version()`/`aversion()`. The translation happens here, in
* one place, rather than teaching users two vocabularies for one archive.
*
* `scan` is deliberately NOT a nada verb. It is the LOCAL half of
* _dtlb_catalog -- a filesystem walk of ${datalib} -- so exposing it under the
* command whose definition is "touches no local library" would contradict the
* name. It stays on _dtlb_catalog.
*
* Section 5 of internal/subcommand_redesign_plan.md; PR-5 of
* internal/subcommand_implementation_plan.md.
*******************************************************************************

capture program drop nada
program define nada, rclass
    version 16

    local orig `"`0'"'
    gettoken verb rest : 0, parse(" ,")

    * NO VERB MEANS -list-, because searching is what a catalogue client is for
    * and it is the only verb that needs no identifier. So -nada, catalog(ihsn)
    * ctry(BRA)- works, and bare -nada- reaches the catalog() message rather
    * than a lecture about verbs.
    *
    * The empty-token test stays load-bearing regardless, and is the documented
    * Stata gotcha the datalib dispatcher carries too: `:list "" in verbs' is
    * TRUE -- an empty list is contained in any list -- so without it a bare
    * call would pass the membership test below and dispatch nothing. A leading
    * comma lands here for the same reason: -nada, ctry(XAA)- puts "," in
    * `verb', and the whole original line has to go back for -syntax- to parse.
    if ("`verb'"=="" | substr("`verb'",1,1)==",") {
        local verb "list"
        local rest `"`orig'"'
    }

    local verbs list files docs study vars var

    * `scan` and `clear` are named explicitly rather than falling into the
    * generic unknown-verb message, because a user reaching for them has a
    * correct intention and the wrong command -- telling them where the verb
    * actually lives beats telling them it does not exist.
    if ("`verb'"=="scan") {
        display as error "nada has no -scan- verb: scan walks the LOCAL archive at \${datalib},"
        display as error "  and nada by definition consults no local library."
        display as error "  Use:  _dtlb_catalog, scan   (or  datalib catalog)"
        exit 198
    }
    if ("`verb'"=="clear") {
        display as error "nada has no -clear- verb: it manages no frames of its own."
        display as error "  Use:  _dtlb_catalog, clear"
        exit 198
    }
    if !(`:list verb in verbs') {
        display as error "'`verb'' is not a nada verb; expected one of: `verbs'"
        exit 199
    }

    * -syntax- parses the local `0', so the remainder has to be installed there
    * before it runs. Compound-quoted: `rest' opens with the comma and may carry
    * quoted values.
    local 0 `"`rest'"'

    syntax [,                       ///
                catalog(string)     ///
                CTRY(string)        ///
                country(string)     ///
                year(integer 0)     ///
                survey(string)      ///
                collection(string)  ///
                vm(string)          ///
                va(string)          ///
                idno(string)        ///
                fid(string)         ///
                vid(string)         ///
                saving(string)      ///
                metaformat(string)  ///
                replace             ///
                sk(string)          ///
                ALL                 ///
                max_rows(integer -1) ///
                LIMit(integer 20)   ///
                PAGE(integer 1)     ///
                registryhome(string) ///
                NOFETch             ///
            ]

    * max_rows() is declared with a sentinel rather than its real default,
    * because the consumed-options check below has to tell "the caller asked
    * for 5000" from "the caller said nothing" -- and a declared default of
    * 5000 makes those two indistinguishable. The real default is applied
    * after the check, at the point of use.
    local max_rows_given = (`max_rows' != -1)
    if (`max_rows' == -1) local max_rows = 5000

    * ---- grammar translation ------------------------------------------------
    * ctry() is the spelling section 5 of the design note uses; country() is the
    * spelling `datalib' itself declares. Both are accepted because both are in
    * circulation, and disagreeing values are an error rather than a silent
    * precedence rule -- a caller who typed both meant something by each.
    if (`"`ctry'"'!="" & `"`country'"'!="") {
        if (upper(strtrim(`"`ctry'"'))!=upper(strtrim(`"`country'"'))) {
            display as error "ctry() and country() were both given and disagree: '`ctry'' vs '`country''"
            exit 198
        }
    }
    if (`"`country'"'=="") local country `"`ctry'"'

    * ---- the cloud-only guard ------------------------------------------------
    * -_dtlb_catalog, list- WITHOUT catalog() reads the LOCAL frame built by a
    * filesystem scan. Reaching that branch through `nada' would make the
    * catalogue client answer from local state, which is exactly the conflation
    * D2 exists to prevent -- so catalog() is required, not defaulted. There is
    * no sensible default anyway: naming the catalogue is naming the source.
    if (`"`catalog'"'=="") {
        display as error "nada `verb' requires catalog(<short>) -- it queries a remote NADA catalogue."
        display as error "  nada always goes to the cloud; it never reads a local archive."
        display as error "  Registered catalogues: see {help _dtlb_catalogregistry}."
        exit 198
    }

    * ---- the consumed-options invariant --------------------------------------
    * EVERY VERB DECLARES THE OPTIONS IT CONSUMES, AND AN OPTION THE RESOLVED
    * VERB DOES NOT CONSUME IS AN ERROR, NEVER A SILENT DISCARD. That is the
    * rule section 3.12 of the redesign plan states for `datalib', and it binds
    * here for the same reason: one -syntax- block serves both verbs, so
    * without this check `nada list, vm(v01)' and `nada files, all' would parse
    * cleanly, drop the option on the floor, and return rc 0. Silently ignoring
    * an option the caller deliberately typed is the defect class the article
    * found in path() and this release spent itself removing.
    *
    * Raised by Copilot on PR #116, and correct: the superset parse was exactly
    * that hole.
    local badopts ""
    if ("`verb'"=="list") {
        * pagination is the search's; the record verbs have nothing to page
        if (`"`vm'"'!="")         local badopts "`badopts' vm()"
        if (`"`va'"'!="")         local badopts "`badopts' va()"
        if (`"`collection'"'!="") local badopts "`badopts' collection()"
        if (`"`idno'"'!="")       local badopts "`badopts' idno()"
        * The record verbs' own options. This half of the table was missing, and
        * the omission is not symmetric with the branch below: there, each entry
        * is written as "reject unless the one verb that consumes it", so an
        * option nobody in that family consumes still lands somewhere. Here a
        * missing line is simply a silent discard, which is what -nada list,
        * saving(x)- and -nada list, fid(F1)- both were -- rc 0, nothing saved,
        * nothing filtered.
        if (`"`fid'"'!="")        local badopts "`badopts' fid()"
        if (`"`vid'"'!="")        local badopts "`badopts' vid()"
        if (`"`saving'"'!="")     local badopts "`badopts' saving()"
        if (`"`metaformat'"'!="") local badopts "`badopts' metaformat()"
        local otherverb "files"
    }
    else if ("`verb'"=="files" | "`verb'"=="docs" | "`verb'"=="study" ///
             | "`verb'"=="vars" | "`verb'"=="var") {
        * files, docs and study each address ONE record, so there is nothing to
        * search or page through
        if (`"`sk'"'!="")      local badopts "`badopts' sk()"
        if ("`all'"!="")       local badopts "`badopts' all"
        if (`max_rows_given') local badopts "`badopts' max_rows()"
        * vars paginates its own long list, so limit()/page() are legitimate
        * there and nowhere else in this family.
        if ("`verb'"!="vars") {
            if (`limit' != 20) local badopts "`badopts' limit()"
            if (`page' != 1)   local badopts "`badopts' page()"
        }
        if (`"`fid'"'!="" & "`verb'"!="vars") local badopts "`badopts' fid()"
        if (`"`saving'"'!="" & "`verb'"!="study")    local badopts "`badopts' saving()"
        if (`"`metaformat'"'!="" & "`verb'"!="study") local badopts "`badopts' metaformat()"
        if (`"`vid'"'!="" & "`verb'"!="var")  local badopts "`badopts' vid()"
        local otherverb "list"
    }
    if (`"`badopts'"'!="") {
        display as error "nada `verb' does not consume:`badopts'"
        display as error "  Those options belong to -nada `otherverb'-. Rather than ignore them"
        display as error "  silently, this is an error: an option you typed must do something."
        exit 198
    }

    * -replace- gets its own refusal rather than a line in the table above,
    * because it belongs to no other verb: it authorises overwriting the file
    * saving() names, and alone it authorises nothing. Accepting it silently is
    * the worse half of a silent discard -- a caller who typed it believes the
    * overwrite is permitted, which is exactly the belief that cost a
    * 114,796-byte DDI when the fact-sheet links carried replace of their own.
    if ("`replace'"!="" & `"`saving'"'=="") {
        display as error "nada `verb': replace has no effect without saving()"
        display as error "  replace authorises overwriting the file saving() names."
        exit 198
    }

    * ---- run the engine QUIETLY, then present the result ourselves ----------
    * -quietly- is not noise-suppression for its own sake. Two reasons:
    *
    *   1. The engine's own report is "Catalog 'ihsn': 9 rows in frame
    *      dtlb_apicatalog" and nothing else, so a user who searched a catalogue is
    *      told a number and left to discover -frame dtlb_apicatalog: list- for
    *      themselves. A result you can act on beats one you must go and find.
    *   2. The live http path leaks a stray "(file ST_nnnn.tmp not found)" from
    *      a helper's tempfile bookkeeping, which reads to a user as an error
    *      when the call in fact succeeded.
    *
    * Everything the engine would have said that MATTERS -- the pagination cap
    * especially -- is re-emitted below from r(), so nothing is lost.
    * ---- DISPLAY PAGE == CATALOGUE PAGE -------------------------------------
    * Without -all-, one page of exactly limit() rows is fetched, and page() is
    * the CATALOGUE's page number. So paging walks the whole result set instead
    * of shuffling around inside the first 100 rows.
    *
    * This is what fixes the reported wall: a 179-record search reported "100
    * record(s) of 179 matching" and then "Page 2/2", because the fetch stopped
    * at one 100-row page and the display paged over that buffer. The buffer was
    * the limit, not the catalogue.
    *
    * It also fixes the re-fetch defect: [Next] now costs ONE page of limit()
    * rows, not a re-run of the entire search. Under -all- the old behaviour is
    * kept deliberately -- the caller has asked for the whole result set in the
    * frame, so the display pages over what is already in memory and no further
    * request is made.
    if ("`verb'"=="list") {
        * limit() IS ALSO THE REQUEST SIZE, so it is bounded by what the pure
        * Stata JSON parser can hold, not by taste. A response is read into one
        * macro, and 500 records overflowed it:
        *     limit(500) -> r(920) macro substitution results in line that is
        *                   too long (645,216 char ceiling)
        * 100 is the largest page measured to parse comfortably. Refusing with
        * a reason beats a Stata internal error the caller cannot act on.
        if (`limit' > 100) {
            display as error "limit() cannot exceed 100: a page is parsed in one macro,"
            display as error "  and larger responses overflow Stata's line limit (r 920)."
            display as error "  For the whole result set at once use:  all max_rows(#)"
            exit 198
        }
        if (`limit' < 1) {
            display as error "limit() must be at least 1"
            exit 198
        }
        local fetch_ps    = `limit'
        local fetch_start = `page'
        if ("`all'"!="") {
            * bulk: keep the 100-row streaming loop from page 1
            local fetch_ps    = 100
            local fetch_start = 1
        }
        quietly _dtlb_catalog, list catalog(`catalog') country(`"`country'"') ///
            year(`year') survey(`"`survey'"') sk(`"`sk'"') `all'          ///
            max_rows(`max_rows') ps(`fetch_ps') startpage(`fetch_start')  ///
            registryhome(`"`registryhome'"') `nofetch'
        * Read what the report needs BEFORE anything else can touch r(), then
        * -return add- to post it. The report runs afterwards and cannot disturb
        * what nada returns, because -return add- has already copied it into the
        * pending return list.
        local rep_n     = r(rows_returned)
        local rep_found = r(rows_found)
        local rep_more  = r(more_pages_available)
        return add
        nada_report_list, catalog(`catalog') n(`rep_n')                  ///
            found(`rep_found') more(`rep_more')                          ///
            limit(`limit') page(`page')                                  ///
            ctry(`"`country'"') year(`year') survey(`"`survey'"')         ///
            sk(`"`sk'"') `all'
    }
    else if ("`verb'"=="files") {
        quietly _dtlb_catalog, files catalog(`catalog') country(`"`country'"') ///
            year(`year') survey(`"`survey'"') version(`"`vm'"')           ///
            adaptation(`"`collection'"') aversion(`"`va'"')               ///
            idno(`"`idno'"') registryhome(`"`registryhome'"') `nofetch'
        local rep_idno `"`r(idno)'"'
        local rep_nf = r(n_files)
        local rep_wb `"`r(web_base)'"'
        return add
        local dweb ""
        if (`"`rep_wb'"'!="") {
            frame dtlb_files {
                if (_N > 0) {
                    local dsid = sid[1]
                    if (`dsid' < .) {
                        local dweb `"`rep_wb'/catalog/`=string(`dsid', "%12.0f")'/data-dictionary"'
                        local dweb = subinstr(`"`dweb'"', " ", "", .)
                    }
                }
            }
        }
        nada_report_files, catalog(`catalog') idno(`"`rep_idno'"') n(`rep_nf') ///
            web(`"`dweb'"')
    }
    else if ("`verb'"=="study") {
        quietly _dtlb_catalog, study catalog(`catalog') country(`"`country'"') ///
            year(`year') survey(`"`survey'"') version(`"`vm'"')           ///
            adaptation(`"`collection'"') aversion(`"`va'"')               ///
            idno(`"`idno'"') saving(`"`saving'"')                         ///
            metaformat(`"`metaformat'"') `replace'                        ///
            registryhome(`"`registryhome'"') `nofetch'
        local rep_saved `"`r(saved)'"'
        local rep_mf    `"`r(metaformat)'"'
        local rep_bytes = r(saved_bytes)
        return add
        nada_report_study, catalog(`catalog')
        * SAID LAST, not first. Printed before the fact sheet it scrolled off
        * the top and the caller was left unsure whether the export had
        * happened at all -- which is the one thing a download must never
        * leave in doubt.
        if (`"`rep_saved'"'!="") {
            display as text ""
            display as result "  saved" as text ": `rep_mf' metadata, " ///
                as result `=string(`rep_bytes', "%12.0fc")' as text " bytes"
            display as text "    " as result `"`rep_saved'"'
        }
    }
    else if ("`verb'"=="vars") {
        quietly _dtlb_catalog, variables catalog(`catalog') country(`"`country'"') ///
            year(`year') survey(`"`survey'"') version(`"`vm'"')           ///
            adaptation(`"`collection'"') aversion(`"`va'"')               ///
            idno(`"`idno'"') fid(`"`fid'"')                               ///
            registryhome(`"`registryhome'"') `nofetch'
        local rep_idno `"`r(idno)'"'
        local rep_fid  `"`r(fid)'"'
        local rep_n  = r(n_vars)
        local rep_t  = r(n_total)
        local rep_wb `"`r(web_base)'"'
        return add
        * The catalogue's own dictionary page, which shows the same variables
        * with their categories rendered.
        local dweb ""
        if (`"`rep_wb'"'!="") {
            frame dtlb_vars {
                if (_N > 0) {
                    local dsid = sid[1]
                    if (`dsid' < .) {
                        local dweb `"`rep_wb'/catalog/`=string(`dsid', "%12.0f")'/data-dictionary"'
                        local dweb = subinstr(`"`dweb'"', " ", "", .)
                        if (`"`rep_fid'"'!="") local dweb `"`dweb'/`rep_fid'"'
                    }
                }
            }
        }
        nada_report_vars, catalog(`catalog') idno(`"`rep_idno'"') n(`rep_n') ///
            fid(`"`rep_fid'"') total(`rep_t') limit(`limit') page(`page')    ///
            web(`"`dweb'"')
    }
    else if ("`verb'"=="var") {
        if (`"`vid'"'=="") {
            display as error "nada var requires vid() -- the variable id, e.g. vid(V1)"
            display as error "  Variable ids come from:  nada vars, catalog(`catalog') idno(<IDNO>)"
            exit 198
        }
        quietly _dtlb_catalog, vardetail catalog(`catalog') idno(`"`idno'"') ///
            vid(`"`vid'"') registryhome(`"`registryhome'"') `nofetch'
        local rep_idno `"`r(idno)'"'
        local rep_vid  `"`r(vid)'"'
        local rep_fid  `"`r(fid)'"'
        return add
        nada_report_var, catalog(`catalog') idno(`"`rep_idno'"') ///
            vid(`"`rep_vid'"') fid(`"`rep_fid'"')
    }
    else if ("`verb'"=="docs") {
        quietly _dtlb_catalog, resources catalog(`catalog') country(`"`country'"') ///
            year(`year') survey(`"`survey'"') version(`"`vm'"')           ///
            adaptation(`"`collection'"') aversion(`"`va'"')               ///
            idno(`"`idno'"') registryhome(`"`registryhome'"') `nofetch'
        local rep_idno `"`r(idno)'"'
        local rep_nr = r(n_resources)
        local rep_tb = r(total_bytes)
        return add
        nada_report_docs, catalog(`catalog') idno(`"`rep_idno'"') ///
            n(`rep_nr') bytes(`rep_tb')
    }
end


*===============================================================================
* nada_report_docs : the Download tab, with working download links
*
* The filename is a {browse} link and it is a REAL DOWNLOAD, not a link to a
* record page. Verified 2026-08-16: the url the API serves returns HTTP 200
* with content-disposition: attachment and exactly the declared byte count,
* unauthenticated, and plain Stata -copy- fetches it intact (magic bytes %PDF).
* This is the only endpoint in the API for which that is true.
*===============================================================================
program define nada_report_docs
    version 16
    syntax , catalog(string) idno(string) n(integer) [bytes(string)]

    if (`n' == 0) {
        display as text "`idno': the catalogue lists no documentation for this record."
        display as text "  Resources are per-record and many carry none."
        exit
    }

    local lw = c(linesize)
    if (`lw' < 80)  local lw = 80
    if (`lw' > 200) local lw = 200
    local rule = `lw' - 4
    local tcol = 34
    local twid = `lw' - `tcol' - 1
    if (`twid' < 20) local twid = 20

    display as text ""
    display as text "`idno'" as text " -- " as result "`n'" as text " document(s)" _continue
    if (`"`bytes'"'!="" & `"`bytes'"'!="." & real(`"`bytes'"')>0) {
        display as text ", " as result `=round(real("`bytes'")/1048576, .1)' as text " MB total" _continue
    }
    display as text ""
    display as text ""
    display as text "  {hline `rule'}"
    display as text "  kind{col 24}size{col `tcol'}file  {it:(click to download)}"
    display as text "  {hline `rule'}"

    frame dtlb_docs {
        forvalues r = 1/`n' {
            local d_typ = dctype[`r']
            local d_fmt = dcformat[`r']
            local d_sz  = filesize[`r']
            local d_fn  = filename[`r']
            local d_url = url[`r']

            * dctype reads "Document, Questionnaire [doc/qst]" -- the bracketed
            * code is the compact form and is what fits a column.
            local kind "`d_typ'"
            if ustrregexm(`"`d_typ'"', "\[([^]]*)\]") local kind = ustrregexs(1)
            local kind = substr("`kind'", 1, 18)

            if (`d_sz' < .) local szd = string(round(`d_sz'/1024)) + "K"
            else            local szd "?"

            local fn_d = substr(`"`d_fn'"', 1, `twid')
            local row `"  {txt}`kind'{col 24}`szd'{col `tcol'}"'
            if (`"`d_url'"' != "") local row `"`row'{browse "`d_url'":`fn_d'}"'
            else                   local row `"`row'{err}`fn_d' (no url)"'
            display in smcl `"`row'"'
        }
    }
    display as text "  {hline `rule'}"

    * Say what the links are, because "clickable" and "actually downloads the
    * file" are different promises and only one of them is true elsewhere in
    * this command.
    display as text "  filenames are live download links (no login required)"
    display as text "  every filename is also in " as input "r(filenames)" ///
        as text " and " as input "r(res_#_filename)"
end


*===============================================================================
* nada_report_list : show the search result, in the command's own vocabulary
*
* THE COLUMNS ARE THE NAVIGATION PARAMETERS. country/year/survey/vm are exactly
* the options that name a record to -nada files- (and, when it lands, to
* -datalib nada-), and idno is the single-option way to say the same thing. So
* reading a row tells you what to type next without deriving anything: the
* output IS the input to the next call.
*
* _dtlb_catalog already parses those fields out of each idno through _dtlb_idno,
* so this displays columns that exist rather than recomputing them.
*===============================================================================
program define nada_report_list
    version 16
    syntax , catalog(string) n(integer) [found(string) more(string)  ///
        limit(integer 20) page(integer 1)                            ///
        ctry(string) year(integer 0) survey(string) sk(string) ALL]

    if (`n' == 0) {
        display as text "Catalog '`catalog'': no records match."
        display as text "  Widen the search: drop year(), or use sk() for free text."
        exit
    }

    * ---- the call that reproduces this search, minus page() -------------------
    * Every navigation link re-issues the user's own command with a different
    * page(), which is how wbopendata's search pagination works and is why the
    * links keep the filters: a [Next] that dropped ctry() would silently show a
    * different result set.
    local base `"nada list, catalog(`catalog')"'
    if (`"`ctry'"'!="")   local base `"`base' ctry(`ctry')"'
    if (`year'!=0)        local base `"`base' year(`year')"'
    if (`"`survey'"'!="") local base `"`base' survey(`survey')"'
    if (`"`sk'"'!="")     local base `"`base' sk(`sk')"'
    if ("`all'"!="")      local base `"`base' all"'
    local base `"`base' limit(`limit')"'

    * PAGE COUNT COMES FROM THE CATALOGUE, NOT THE BUFFER.
    *
    * This is the whole of the reported bug. A 179-record search fetched one
    * 100-row page and then paged over THAT, so it announced "100 record(s) of
    * 179 matching" and, two lines later, "Page 2/2" -- the display was telling
    * the user both that 79 more existed and that there was nowhere left to go.
    * The buffer was being mistaken for the result set.
    *
    * Without -all-, one page of limit() rows is fetched per call and page() is
    * the catalogue's own page number, so the arithmetic is the catalogue's:
    * total pages = ceil(found / limit), and this page shows rows
    * (page-1)*limit + 1 .. + however many came back.
    *
    * With -all- the frame really does hold everything requested, so the buffer
    * IS the result set and paging over it is correct.
    local nfound = `n'
    if (`"`found'"'!="" & `"`found'"'!="." & real(`"`found'"')>0) {
        local nfound = real(`"`found'"')
    }

    if ("`all'"!="") {
        local totalpages = max(1, ceil(`n' / `limit'))
        if (`page' > `totalpages') local page = `totalpages'
        if (`page' < 1)            local page = 1
        local first = (`page' - 1) * `limit' + 1
        local last  = min(`page' * `limit', `n')
        local shown_of = `n'
    }
    else {
        local totalpages = max(1, ceil(`nfound' / `limit'))
        if (`page' < 1) local page = 1
        local first = (`page' - 1) * `limit' + 1
        local last  = `first' + `n' - 1
        local shown_of = `nfound'
    }

    display as text ""
    display as text "Catalog '`catalog''" as result " `nfound'" as text " record(s) match" _continue
    if ("`all'"!="" & `n' < `nfound') {
        display as text "; " as result "`n'" as text " retrieved" _continue
    }
    display as text ""
    display as text ""

    * ONE LINE PER RECORD, hand-formatted rather than left to -list-.
    * -list country year survey version idno title- wraps: the six columns exceed
    * the line width, so Stata breaks each record across a second block and a
    * 33-row search becomes 200 lines of boxes. A search result is read by
    * scanning, so it has to stay one row per row.
    *
    * idno is the column that earns the width: it is the single option that names
    * a record to the next call, so it is what a reader copies. country/year/
    * survey/vm say the same thing in the grammar's spelling and are parsed into
    * the frame for anyone who wants to filter on them.
    * TWO LINES PER RECORD, the shape wbopendata's detail view uses.
    *
    * One line cannot carry ctry/year/survey/vm, a 35-character idno AND a title
    * inside 80 columns without truncating the title to uselessness, and -list-
    * wrapping them into boxes was worse. So the grammar fields and the
    * identifier lead, and the title sits indented beneath them.
    *
    * SMCL {col #} rather than %-Ns formats: a {stata ...} link is markup, and a
    * %-38s format counts the markup characters, so every column after the first
    * link would drift. {col #} positions on the RENDERED line, which is what the
    * reader sees.
    * ONE LINE PER RECORD, widths derived from the actual console.
    *
    * A record needs ctry/year/survey/vm, a 35-character idno and a title. That
    * does not fit 80 columns, and the two-line form it forced was 20 records of
    * alternating stripes -- more clutter than content. So the title takes
    * whatever the console actually offers: at linesize 80 it is a stub, at 120
    * it is readable, and the layout stops fighting a width nobody has to accept.
    local lw = c(linesize)
    if (`lw' < 80)  local lw = 80
    if (`lw' > 200) local lw = 200
    local tcol  = 66
    local twid  = `lw' - `tcol' - 1
    if (`twid' < 12) local twid = 12
    local rule = `lw' - 4

    display as text "  {hline `rule'}"
    display as text "  ctry{col 9}year{col 18}survey{col 27}vm{col 32}idno{col `tcol'}title"
    display as text "  {hline `rule'}"

    * ITERATE THE FRAME, LABEL THE CATALOGUE.
    *
    * Without -all- the frame holds ONLY this page -- rows 1..n -- while `first'
    * and `last' are the catalogue-relative numbers shown in the footer
    * (101-150 on page 3). Indexing the frame with those walked off the end and
    * produced fifty blank rows whose empty links printed as raw SMCL.
    * So the loop is over what the frame actually holds; the range is only a
    * label.
    local r_lo = 1
    local r_hi = `n'
    if ("`all'"!="") {
        local r_lo = `first'
        local r_hi = `last'
    }

    local first_idno ""
    frame dtlb_apicatalog {
        forvalues r = `r_lo'/`r_hi' {
            local rid  = idno[`r']
            local rti  = title[`r']
            local rurl = url[`r']
            local rc3  = country[`r']
            local ry   = year[`r']
            local rs   = survey[`r']
            local rv   = version[`r']
            if ("`first_idno'"=="") local first_idno "`rid'"

            * THE IDNO IS THE ACTIVE LINE. Clicking it runs the files call for
            * that record -- the next level of the catalogue -- so a search
            * result is navigated rather than transcribed.
            * THE IDNO OPENS THE STUDY, not the file list. A fact sheet is
            * what a reader wants after a search -- what the survey is, who
            * made it, whether the data can be had at all -- and it carries
            * links onward to files and docs. Going straight to files skipped
            * the question every user asks first.
            local fcmd `"nada study, catalog(`catalog') idno(`rid')"'
            local rid_d = substr("`rid'", 1, `=`tcol'-33')
            if (`ry' >= .) local ry_d ""
            else           local ry_d "`ry'"
            local rs_d  = substr("`rs'", 1, 10)
            local rti_d = substr(`"`rti'"', 1, `twid')

            * Two links on one line. The idno runs -nada files- for this record
            * -- the next level down. The title opens the catalogue's own record
            * page, which is where the documentation, questionnaires, programs
            * and data-access route live; none of that is in the REST API, so
            * the title link is the only route to it.
            local row `"  {res}`rc3'{col 9}`ry_d'{col 18}`rs_d'{col 27}`rv'{col 32}{stata "`fcmd'":`rid_d'}{col `tcol'}"'
            if (`"`rurl'"' != "") local row `"`row'{browse "`rurl'":`rti_d'}"'
            else                  local row `"`row'{txt}`rti_d'"'
            display in smcl as text `"`row'"'
        }
    }
    display as text "  {hline `rule'}"

    * ---- pagination, clickable ----------------------------------------------
    * One status line, not three. The per-page and frame hints only appear when
    * they are actionable: telling a user about limit() on a nine-row result is
    * noise, and noise in a footer is read once and then never again.
    if (`totalpages' <= 1) {
        display as text "  " as result "`n'" as text " record(s)" _continue
        if (`"`more'"'=="1") {
            display as text " -- more match at the catalogue; add " ///
                as input "all" as text " to retrieve them" _continue
        }
        display as text ""
    }
    if (`totalpages' > 1) {
        if (`page' > 1) {
            local pv = `page' - 1
            local prev_link `"{stata "`base' page(`pv')":[Prev]}"'
        }
        else local prev_link "[Prev]"
        if (`page' < `totalpages') {
            local nx = `page' + 1
            local next_link `"{stata "`base' page(`nx')":[Next]}"'
        }
        else local next_link "[Next]"

        * A window, not the whole range. 1,303 pages cannot be listed, and
        * printing only the current page (the previous behaviour) gave a reader
        * nothing to aim at. Same shape wbopendata uses: the ends, a window
        * around where you are, and ellipses for the gaps.
        local plist ""
        local lo = max(1, `page' - 2)
        local hi = min(`totalpages', `page' + 2)
        forvalues p = 1/`totalpages' {
            local show = 0
            if (`totalpages' <= 12)                      local show = 1
            else if (`p' <= 2 | `p' > `totalpages' - 2)  local show = 1
            else if (`p' >= `lo' & `p' <= `hi')          local show = 1
            if (`show') {
                if (`p' == `page') local plist `"`plist' [`p']"'
                else               local plist `"`plist' {stata "`base' page(`p')":[`p']}"'
            }
            else if (`p' == 3 & `lo' > 3)                     local plist `"`plist' .."'
            else if (`p' == `hi' + 1 & `hi' < `totalpages' - 2) local plist `"`plist' .."'
        }
        display in smcl as text ///
            `"  `first'-`last' of `shown_of'   `prev_link' {res}Page `page'/`totalpages'{txt} `next_link'  `plist'"'
        display as text "  " as input "limit(#)" as text " per page" _continue
        * Do NOT say "add -all- to see more" here. Paging now reaches every
        * record in the catalogue one page at a time, so that hint sent users to
        * a 131-page bulk download to see something [Next] already gives them.
        * -all- is for getting the whole result set INTO THE FRAME at once,
        * which is a different want, so that is what it now says.
        if (`totalpages' > 1) {
            display as text "   --   " as input "all" ///
                as text " puts every matching record in the frame at once" _continue
        }
        display as text ""
    }
end


*===============================================================================
* nada_report_files : show the file list, and be honest about the download step
*===============================================================================
program define nada_report_files
    version 16
    syntax , catalog(string) idno(string) n(integer) [web(string)]

    if (`n' == 0) {
        display as text "`idno': the catalogue lists no files for this record."
        display in smcl as text ///
            `"  {stata "nada study, catalog(`catalog') idno(`idno')":[Study]}"' ///
            `"  {stata "nada docs, catalog(`catalog') idno(`idno')":[Documentation]}"'
        exit
    }

    * THE HOUSE TABLE, not -list-. This view was the last one still boxed, and
    * a 31-file record showed exactly why: -list- broke it into five-row blocks
    * with a repeated separator between each, so the reader scanned furniture
    * instead of files. One line per file, widths from the console.
    local lw = c(linesize)
    if (`lw' < 80)  local lw = 80
    if (`lw' > 200) local lw = 200
    local rule = `lw' - 4
    local ncol = 32
    local nwid = `lw' - `ncol' - 1
    if (`nwid' < 20) local nwid = 20

    display as text ""
    display as text "`idno'" as text " -- " as result "`n'" as text " data file(s)"
    display as text ""
    display as text "  {hline `rule'}"
    display as text "  file{col 10}cases{col 21}vars{col `ncol'}name  {it:(click for its variables)}"
    display as text "  {hline `rule'}"

    frame dtlb_files {
        forvalues r = 1/`n' {
            local f_id = file_id[`r']
            local f_nm = file_name[`r']
            local f_cc = case_count[`r']
            local f_vc = var_count[`r']

            if (`f_cc' < .) local cc_d = string(`f_cc', "%12.0fc")
            else            local cc_d "?"
            if (`f_vc' < .) local vc_d = string(`f_vc', "%12.0fc")
            else            local vc_d "?"
            local cc_d = strtrim("`cc_d'")
            local vc_d = strtrim("`vc_d'")

            * The file name opens the variables IN THAT FILE -- the next level
            * down, and the reason fid exists.
            local vcmd `"nada vars, catalog(`catalog') idno(`idno') fid(`f_id')"'
            local nm_d = substr(`"`f_nm'"', 1, `nwid')
            display in smcl as text ///
                `"  {res}`f_id'{col 10}{txt}`cc_d'{col 21}`vc_d'{col `ncol'}{stata "`vcmd'":`nm_d'}"'
        }
    }
    display as text "  {hline `rule'}"

    * case_count is not reliable and saying so costs one line. ATG_2005_SLCHBS
    * reports 0 cases for both its files while listing 173 and 227 variables,
    * and AZE_2004_HBS claims 2,700 variables for a file whose variable index
    * holds 500 in total. The index is what exists.
    display as text "  counts are the catalogue's own and are not always complete"
    display in smcl as text ///
        `"  {stata "nada study, catalog(`catalog') idno(`idno')":[Study]}"' ///
        `"  {stata "nada vars, catalog(`catalog') idno(`idno')":[All variables]}"' ///
        `"  {stata "nada docs, catalog(`catalog') idno(`idno')":[Documentation]}"' _continue
    if (`"`web'"'!="") {
        display in smcl as text `"  {browse "`web'":[Dictionary on the web]}"'
    }
    else display as text ""

    * Said once, at the bottom, because it is the question a reader asks next
    * and the answer is a property of the API rather than of this command.
    display as text "  the NADA API serves no download URL for microdata;"
    display as text "  acquiring it follows the producer's own request or licence route"
end


*===============================================================================
* nada_report_study : the record's fact sheet
*
* Modelled on the info() pages of `unicefdata' and `wbopendata': labelled
* fields, then a wrapped free-text block, then a row of ACTIONS. A fact sheet
* is read, not scanned, so this is the one place in `nada' that does not use
* the one-line table -- there is a single record and the fields are of wildly
* different lengths.
*
* The Access line is deliberately prominent. data_access_type is what decides
* whether the files -nada files- just listed can be obtained at all, and a
* user who reads it first is spared discovering it after choosing a survey.
*===============================================================================
program define nada_report_study
    version 16
    syntax , catalog(string)

    if (_N == 0 & 0) exit          // placeholder: frame is read below

    local lw = c(linesize)
    if (`lw' < 80)  local lw = 80
    if (`lw' > 200) local lw = 200
    local rule = `lw' - 4

    frame dtlb_study {
        local s_idno   = idno[1]
        local s_title  = title[1]
        local s_nation = nation[1]
        local s_prod   = producer[1]
        local s_acc    = access_type[1]
        local s_rurl   = remote_url[1]
        local s_doi    = doi[1]
        local s_url    = url[1]
        local s_abs    = abstract[1]
        local n_ys     = year_start[1]
        local n_ye     = year_end[1]
        local n_vc     = varcount[1]
        local n_dl     = n_downloads[1]
        local s_kind   = data_kind[1]
        local s_unit   = analysis_unit[1]
        local s_univ   = universe[1]
        local s_geo    = geog_coverage[1]
    }

    display as text ""
    display as text "  {hline `rule'}"
    display as text "  Study: " as result "`s_idno'"
    display as text "  {hline `rule'}"
    display as text "  Title{col 18}" as result `"`s_title'"'
    if (`"`s_nation'"'!="")  display as text "  Country{col 18}" as result `"`s_nation'"'
    if (`"`s_prod'"'!="")    display as text "  Producer{col 18}" as result `"`s_prod'"'
    if (`n_ys' < .) {
        local yrs "`n_ys'"
        if (`n_ye' < . & `n_ye' != `n_ys') local yrs "`n_ys' - `n_ye'"
        display as text "  Years{col 18}" as result "`yrs'"
    }
    * THE DDI FIELDS THAT SAY WHAT THE DATA IS. Kind of data separates a census
    * from a sample survey from administrative records; unit of analysis says
    * what one row represents. Both are on the catalogue's own page and both
    * change how the data may be used, so they belong above the abstract rather
    * than buried in r().
    if (`"`s_kind'"'!="") display as text "  Kind of data{col 18}" as result `"`s_kind'"'
    if (`"`s_geo'"'!="")  display as text "  Coverage{col 18}" as result `"`s_geo'"'
    if (`n_vc' < . & `n_vc' > 0) display as text "  Variables{col 18}" as result `n_vc'
    if (`n_dl' < . & `n_dl' > 0) display as text "  Downloads{col 18}" as result `n_dl'
    if (`"`s_doi'"'!="")     display as text "  DOI{col 18}" as result `"`s_doi'"'

    * ACCESS, said plainly. "open" and "licensed" mean very different things to
    * anyone planning to use the data, and the API states it here and nowhere
    * else.
    if (`"`s_acc'"'!="") {
        display as text "  Access{col 18}" as result `"`s_acc'"' _continue
        if (lower(`"`s_acc'"')=="open" | lower(`"`s_acc'"')=="direct") {
            display as text "   (data downloadable from the producer)"
        }
        else {
            display as text "   (a request or licence stands in the way)"
        }
    }
    if (`"`s_rurl'"'!="") {
        display in smcl as text `"  Data at{col 18}{browse "`s_rurl'":`s_rurl'}"'
    }

    * ABSTRACT FIRST. It is the summary of the whole study; unit of analysis and
    * universe are qualifications OF it. Printing them above meant a reader met
    * two long technical paragraphs before learning what the survey was.
    * FREE TEXT GETS ITS OWN BAND, one rule above it rather than a rule per
    * field: three separators in eight lines read as noise, not structure.
    * Each block is a heading plus an indented paragraph, and the indent
    * matches the field column above so the eye keeps one left edge.
    if (`"`s_abs'"'!="" | `"`s_unit'"'!="" | `"`s_univ'"'!="") {
        display as text "  {hline `rule'}"
    }
    if (`"`s_abs'"'!="") {
        display as text "  Abstract"
        display in smcl as text `"{p 6 6 6}{txt}`s_abs'{p_end}"'
    }
    if (`"`s_unit'"'!="") {
        display as text ""
        display as text "  Unit of analysis"
        display in smcl as text `"{p 6 6 6}{txt}`s_unit'{p_end}"'
    }
    if (`"`s_univ'"'!="") {
        display as text ""
        display as text "  Universe"
        display in smcl as text `"{p 6 6 6}{txt}`s_univ'{p_end}"'
    }

    * THE ACTION ROW, which is the point of a fact sheet in a console: the next
    * three things a reader can want, each one click away and each carrying the
    * identifier so nothing has to be retyped.
    display as text "  {hline `rule'}"
    display in smcl as text ///
        `"  Explore:   {stata "nada files, catalog(`catalog') idno(`s_idno')":[Data files]}"' ///
        `"  {stata "nada vars, catalog(`catalog') idno(`s_idno')":[Variables]}"' ///
        `"  {stata "nada docs, catalog(`catalog') idno(`s_idno')":[Documentation]}"' _continue
    if (`"`s_url'"'!="") {
        display in smcl as text `"  {browse "`s_url'":[Catalogue page]}"'
    }
    else display as text ""

    * THE METADATA IS DOWNLOADABLE FROM HERE, and each link names its own file
    * so a click is predictable: the record's idno in the current directory,
    * with the extension the content actually has. -replace- is included
    * because the obvious second click is the same click.
    *
    * These stay separate from Explore: those move you around the catalogue,
    * these write a file to your disk, and a row that mixed the two would make
    * a reader guess which was which.
    local ddicmd `"nada study, catalog(`catalog') idno(`s_idno') saving(`s_idno') metaformat(ddi)"'
    local jsncmd `"nada study, catalog(`catalog') idno(`s_idno') saving(`s_idno') metaformat(json)"'
    local rdfcmd `"nada study, catalog(`catalog') idno(`s_idno') saving(`s_idno') metaformat(rdf)"'
    display in smcl as text ///
        `"  Metadata:  {stata "`ddicmd'":[DDI xml]}"' ///
        `"  {stata "`jsncmd'":[JSON]}"' ///
        `"  {stata "`rdfcmd'":[RDF]}"'
    * The destination on its own line: the working directory is often long
    * enough to push the link row off the edge, and a truncated path is worse
    * than no path.
    display as text "             -> " as input "`s_idno'.ddi.xml" as text " / " ///
        as input "`s_idno'.ddi.json" as text " / " as input "`s_idno'.rdf.xml"
    display as text "  {hline `rule'}"
end


*===============================================================================
* nada_report_vars : the data dictionary, one line per variable
*
* Every row is a link to the full DDI record for that variable, which is where
* the question text, the value labels and the summary statistics live. The
* list carries only name and label because that is all the index endpoint
* serves -- everything else costs a request per variable.
*===============================================================================
program define nada_report_vars
    version 16
    syntax , catalog(string) idno(string) n(integer) ///
        [fid(string) total(integer 0) limit(integer 20) page(integer 1) web(string)]

    if (`n' == 0) {
        if (`"`fid'"'!="") {
            display as text "`idno' `fid': no variables listed for that file."
            display as text "  File ids come from " as input "nada files, catalog(`catalog') idno(`idno')"
        }
        else display as text "`idno': the catalogue lists no variables for this record."
        exit
    }

    local lw = c(linesize)
    if (`lw' < 80)  local lw = 80
    if (`lw' > 200) local lw = 200
    local rule = `lw' - 4
    local lcol = 40
    local lwid = `lw' - `lcol' - 1
    if (`lwid' < 20) local lwid = 20

    local totalpages = max(1, ceil(`n' / `limit'))
    if (`page' > `totalpages') local page = `totalpages'
    if (`page' < 1)            local page = 1
    local first = (`page' - 1) * `limit' + 1
    local last  = min(`page' * `limit', `n')

    display as text ""
    display as text "`idno'" _continue
    if (`"`fid'"'!="") display as text " file " as result "`fid'" _continue
    display as text " -- " as result "`n'" as text " variable(s)" _continue
    if (`total' > `n') display as text " of " as result "`total'" as text " in the record" _continue
    display as text ""
    display as text ""
    display as text "  {hline `rule'}"
    display as text "  vid{col 10}file{col 18}name{col `lcol'}label"
    display as text "  {hline `rule'}"

    frame dtlb_vars {
        forvalues r = `first'/`last' {
            local v_vid = vid[`r']
            local v_fid = fid[`r']
            local v_nm  = name[`r']
            local v_lb  = labl[`r']
            local vcmd `"nada var, catalog(`catalog') idno(`idno') vid(`v_vid')"'
            local nm_d = substr(`"`v_nm'"', 1, `=`lcol'-19')
            local lb_d = substr(`"`v_lb'"', 1, `lwid')
            display in smcl as text ///
                `"  {res}`v_vid'{col 10}{txt}`v_fid'{col 18}{stata "`vcmd'":`nm_d'}{col `lcol'}{txt}`lb_d'"'
        }
    }
    display as text "  {hline `rule'}"

    local base `"nada vars, catalog(`catalog') idno(`idno')"'
    if (`"`fid'"'!="") local base `"`base' fid(`fid')"'
    local base `"`base' limit(`limit')"'
    if (`totalpages' > 1) {
        if (`page' > 1) {
            local pv = `page' - 1
            local prev `"{stata "`base' page(`pv')":[Prev]}"'
        }
        else local prev "[Prev]"
        if (`page' < `totalpages') {
            local nx = `page' + 1
            local next `"{stata "`base' page(`nx')":[Next]}"'
        }
        else local next "[Next]"
        display in smcl as text ///
            `"  `first'-`last' of `n'   `prev' {res}Page `page'/`totalpages'{txt} `next'"'
    }

    * Back up the tree, and out to the catalogue's own dictionary page.
    display in smcl as text ///
        `"  {stata "nada files, catalog(`catalog') idno(`idno')":[Data files]}"' ///
        `"  {stata "nada study, catalog(`catalog') idno(`idno')":[Study]}"' _continue
    if (`"`web'"'!="") {
        display in smcl as text `"  {browse "`web'":[Dictionary on the web]}"'
    }
    else display as text ""
end


*===============================================================================
* nada_report_var : one variable, in full
*
* The bottom of the drill-down, and the reason the rest of it exists: the
* question as it was asked, the storage type, the range and the summary
* statistics. Laid out as a fact sheet for the same reason `study' is -- one
* record, fields of wildly different lengths.
*===============================================================================
program define nada_report_var
    version 16
    syntax , catalog(string) idno(string) vid(string) [fid(string) web(string)]

    local lw = c(linesize)
    if (`lw' < 80)  local lw = 80
    if (`lw' > 200) local lw = 200
    local rule = `lw' - 4

    frame dtlb_var {
        local v_nm  = name[1]
        local v_lb  = labl[1]
        local v_q   = qstn[1]
        local v_iv  = intrvl[1]
        local v_fm  = format[1]
        local v_nv  = n_valid[1]
        local v_ni  = n_invalid[1]
        local v_mn  = vmin[1]
        local v_mx  = vmax[1]
        local v_av  = vmean[1]
        local v_sd  = vstdev[1]
    }

    display as text ""
    display as text "  {hline `rule'}"
    display as text "  Variable: " as result "`v_nm'" as text "   (`vid'" _continue
    if (`"`fid'"'!="") display as text ", file `fid'" _continue
    display as text ")"
    display as text "  {hline `rule'}"
    if (`"`v_lb'"'!="") display as text "  Label{col 18}" as result `"`v_lb'"'
    if (`"`v_iv'"'!="") display as text "  Type{col 18}" as result `"`v_iv'"' _continue
    if (`"`v_fm'"'!="") display as text "   (`v_fm')"
    else if (`"`v_iv'"'!="") display as text ""
    if (`"`v_nv'"'!="") {
        display as text "  Valid{col 18}" as result `"`v_nv'"' _continue
        if (`"`v_ni'"'!="") display as text as text "   invalid " as result `"`v_ni'"'
        else display as text ""
    }
    if (`"`v_mn'"'!="" | `"`v_mx'"'!="") {
        display as text "  Range{col 18}" as result `"`v_mn'"' as text " to " as result `"`v_mx'"' _continue
        if (`"`v_av'"'!="") display as text "   mean " as result `"`v_av'"' _continue
        if (`"`v_sd'"'!="") display as text "   sd " as result `"`v_sd'"' _continue
        display as text ""
    }
    if (`"`v_q'"'!="") {
        display as text "  {hline `rule'}"
        display as text "  Question asked:"
        display in smcl as text `"{p 4 4 4}{txt}`v_q'{p_end}"'
    }
    display as text "  {hline `rule'}"
    local vback `"nada vars, catalog(`catalog') idno(`idno')"'
    if (`"`fid'"'!="") local vback `"`vback' fid(`fid')"'
    display in smcl as text ///
        `"  {stata "`vback'":[All variables]}"' ///
        `"  {stata "nada study, catalog(`catalog') idno(`idno')":[Study]}"' _continue
    if (`"`web'"'!="") {
        display in smcl as text `"  {browse "`web'":[Variable on the web]}"'
    }
    else display as text ""
    display as text "  {hline `rule'}"
end
