*******************************************************
** datalib
* Joao Pedro Azevedo
* Co-author: Minh Cong Nguyen (World Bank)
*! v2.3.0 15Dec2026  a partial specification reads the saved catalogue first and walks only when there is none (#231); no copy saved stops with r(603) after the note (#235)
* v2.3.0 15Dec2026  help only: internals point to each helper's own help; saved results say what is passed on (no code change)
* v2.2.3 14Dec2026  comment: -datalib load- is master-first, as this command is
* v2.2.2 14Dec2026  -datalib, index use- reads the saved index back; using() names a file
* v2.2.1 13Dec2026  the save note says at which step a copy failed
* v2.2.0 13Dec2026  a scan that finds another folder with the same library id says so
* v2.1.1 12Dec2026  a scan whose catalogue could not be saved says so, and how to keep it
* v2.1.0 12Dec2026  -datalib get-, -datalib put-, -datalib check-: the three verbs
* v2.0.0 10Dec2026  release 2.0.0: registry contract 2; IPUMS keys and defaults
* v1.17.0 10Dec2026  help: an IPUMS adaptation loads hh and hl by default
* v1.15.0 25Nov2026  -datalib clone- dispatches to datalib_clone
*******************************************************
* Library resolution: library() names the archive for a call, and the
* resolution preamble below is ported from
* unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6) stata/src/d/datalib.ado
* :123-157, verbatim except for the delegate name (_dtlb_load here, _dlw there).
*
* Ported rather than reinvented on purpose. This repository's naming rule is
* verbatim public names, so a script written against either package resolves its
* library the same way and the two repositories stay diffable.
*
* Upstream's -explorer- and -index- option-modes ARE now carried (14Aug2026);
* its -update-/-install-/-force-/-netsource- self-management options are not --
* excluded from the v1.1.0 backport scope, and under the surface classifier
* they are verbs, so if they ever arrive they arrive as subcommands.
*******************************************************

capture program drop datalib
program define datalib, rclass

    version 15

    *---------------------------------------------------------------------------
    * Subcommand dispatch: -datalib <subcmd> ...- runs -datalib_<subcmd> ...-
    * Exact lowercase match only; anything else falls through to the option
    * surface below (whose calls always start with a comma or are bare).
    *
    * Ported from unicef-drp/datalib-unicef-dev stata/src/d/datalib.ado:26,
    * MINUS -map_drive-: upstream ships datalib_map_drive and this package does
    * not, so carrying the name verbatim would answer -datalib map_drive- with
    * Stata's bare "command not found" instead of the dispatch guard below.
    *
    * A name enters this list only in the PR that ships its datalib_<name>.ado
    * target -- that is the whole rule for extending the surface.
    *---------------------------------------------------------------------------
    gettoken sub rest : 0, parse(" ,")
    local subcmds resolve load catalog countries surveys vintages ///
                  adaptations files create config root browse     ///
                  makelib whence study list clone

    *---------------------------------------------------------------------------
    * THE THREE VERBS: get, put, check (2.1.0). The package's story is read,
    * deposit, validate, and these put it on the command line -- decided in
    * subcommand_redesign_plan.md 3.6 ("put and check move together"), and done
    * without new files: -net install- caps a package at 100 and this one is
    * at the cap, so they route to code that already ships.
    *
    *   get    IS the front door: -datalib get ...- is exactly -datalib ...-,
    *          options, defaults, answers and r() alike. NOT -datalib load-,
    *          which takes the contract names (kind(), master_version(), ...);
    *          it too loads the master unless a collection() or kind(adaptation)
    *          is named. -datalib resolve- is the one that defaults to an HLT
    *          adaptation (3.8's asymmetry note). The rest of the command line
    *          becomes this call's own and falls through to the code below, so
    *          there is one path, not two that could drift.
    *   put    _dtlb_put, the deposit command (R datalib_put, Python
    *          datalib.put).
    *   check  _dtlb_check, the validator (R datalib_check, Python
    *          datalib.check).
    *
    * The _dtlb_ names stay callable: scripts written against them keep working.
    *---------------------------------------------------------------------------
    local verbs get put check
    if ("`sub'"=="put") | ("`sub'"=="check") {
        _dtlb_`sub' `rest'
        return add
        exit
    }
    if ("`sub'"=="get") {
        * A bare word after -get- would otherwise reach the dispatch below and
        * run, say, -datalib load- under a -get- the reader typed. -get- takes
        * the front door's options and nothing else.
        gettoken _next : rest, parse(" ,")
        if (`"`_next'"'!="") & (substr(`"`_next'"',1,1)!=",") {
            di as err `"{p}{bf:datalib get} takes the front door's options, not {bf:`_next'}: type {bf:datalib get, country(}{it:...}{bf:) year(}{it:...}{bf:) survey(}{it:...}{bf:)}.{p_end}"'
            exit 198
        }
        local 0 `"`rest'"'
        local sub ""
    }
    * Guard the empty token: -:list "" in subcmds- is true (an empty list is
    * contained in any list), which would dispatch a bare -datalib- to -datalib_-.
    if ("`sub'"!="") & (`:list sub in subcmds') {
        datalib_`sub' `rest'
        return add
        exit
    }
    * A first token that is neither a subcommand nor the start of an option list
    * would otherwise reach -syntax- and be reported as an unrecognised varlist,
    * naming the wrong problem. The varlist is gone (see below), so this is the
    * only place that can say what actually happened.
    if ("`sub'"!="") & (substr(`"`sub'"',1,1)!=",") {
        * -explorer- and -index- are option-modes, not subcommands (they run
        * before the library gate). Someone typing them as subcommands has the
        * right instrument and the wrong spelling, so say which -- otherwise the
        * generic list below sends them looking for a command that will never
        * exist.
        if ("`sub'"=="explorer") | ("`sub'"=="index") {
            di as err `"{p}{bf:`sub'} is an option, not a subcommand: type {bf:datalib, `sub'}.{p_end}"'
            di as err `"{p}It walks any folder tree, so it runs outside the library grammar -- which is why it is spelled as an option. See {help datalib_`sub'}.{p_end}"'
            exit 199
        }
        di as err `"{p}{bf:`sub'} is not a datalib subcommand.{p_end}"'
        di as err `"{p}Available: `verbs' `subcmds'. See {help datalib}.{p_end}"'
        exit 199
    }

    * ------------------------------------------------------------------------
    * NO SUBCOMMAND MEANS -list-. (author, 2026-08-20.)
    *
    * Bare -datalib- already runs -datalib list, survey-. The other half of that
    * promise was missing: -datalib, country- answered "option country
    * incorrectly specified" and -datalib, countries- answered "option countries
    * not allowed", because this program declares country(string) and neither
    * bare word can be an option name beside it.
    *
    * Stata cannot declare `country' and `country()' in one syntax, and the
    * front door genuinely needs country() -- it is how a load is specified. So
    * the routing happens BEFORE -syntax-, by looking at the option tokens: if
    * any of them belongs to -datalib list- and cannot belong here, the whole
    * call is handed to datalib_list unchanged.
    *
    * PLACED AFTER THE SUBCOMMAND DISPATCH, and that is not cosmetic. The first
    * version ran before it and stole `datalib countries' -- a real subcommand --
    * from datalib_countries, which was the only thing that could have set
    * r(countries). VIEW-42g caught it, which is the check added at Copilot's
    * suggestion on #141 precisely because the ones beside it could be satisfied
    * by the delegate.
    *
    * Deliberately narrow. It matches the two VIEW words and the filters that
    * exist only on list; it does NOT claim page() or limit(), which the
    * explorer option-mode also uses, because a token both commands accept is
    * not evidence of which one was meant.
    * ------------------------------------------------------------------------
    * THE SCAN COPY HAS ITS QUOTES REMOVED FIRST. An option token can carry
    * them -- library("c:/GitHub/myados/datalib-dev/qa/...") does -- and feeding
    * that into inlist() ends the string literal early, leaving Stata to
    * evaluate the remainder as an expression. Measured: `datalib, index
    * library("...datalib-dev/...")' answered "dev not found", rc 111, and took
    * CONFIG and DISPATCH red with it. The quotes carry no meaning for this
    * question, so they go before it is asked.
    *
    * `: list ... in ...' rather than inlist() for the same reason: it compares
    * macro contents instead of building an expression out of them.
    * The plurals a reader reaches for, plus the two deeper tables. Only the
    * PLURALS for those two: a bare "vintage" cannot be told apart from the
    * vintage() filter one word later, and guessing between them would be a
    * silent wrong table rather than an error.
    local _views country countries survey surveys products vintages
    local _tolist 0
    local _after = substr(`"`0'"', strpos(`"`0'"', ",") + 1, .)
    local _scan : subinstr local _after `"""' "", all
    foreach _w of local _scan {
        local _wl = lower(`"`_w'"')
        local _hit : list _wl in _views
        if (`_hit') local _tolist 1
        foreach _o in countrycode surveycode vintage kind region income unicefregion {
            if (strpos(`"`_wl'"', "`_o'(") == 1) local _tolist 1
        }
    }
    if (`_tolist') {
        * `countries' and `surveys' are the plurals a reader reaches for; they
        * are not option names on datalib_list, so they are translated rather
        * than passed through to fail there.
        local _fwd `"`_after'"'
        local _fwd : subinstr local _fwd "countries" "country", word all
        local _fwd : subinstr local _fwd "surveys" "survey", word all
        datalib_list , `_fwd'
        return add
        return local verb "list"
        exit
    }

    * No [varlist] [in] [if]: they were declared but never referenced (measured
    * -- -datalib mpg weight, year(2015)- was accepted and the varlist silently
    * discarded), and the first token position is now the subcommand slot, so a
    * dataset variable named -load- or -root- must not be swallowed there.
    * Upstream removed them for the same reason when it added the dispatcher.
    syntax  [,                           ///
                subfoldr(string)         ///
                country(string)          ///
                year(string)             ///
                survey(string)           ///
                MODule(string)           ///
                filename(string)         ///
                MASter                   ///
                adaptation               ///
                LATest                   ///
                collection(string)       ///
                harmonization(string)    ///
                VM(string)               ///
                VA(string)               ///
                debug                    ///
                data                     ///   
                doc                      ///
                programs                 ///
                NOMerge                  ///
                cross(string)            ///
                WRK                      ///
                clear                    ///
                path(string)         ///
                LIBrary(string)          ///
                NOWARNing                ///
                nav                      ///
                explorer                 ///
                NOFILES                  ///
                files                    ///
                sizes                    ///
                MAXitems(integer 400)    ///
                PERpage(integer 0)       ///
                PAGE(integer 1)          ///
                index                    ///
                dirs                     ///
                MAXDepth(integer 0)      ///
                MAXNodes(integer 400)    ///
                pattern(string)          ///
                saving(string)           ///
                replace                  ///
                use                      ///
                using(string)            ///
            ]

    *---------------------------------------------------------------------------
    * The two grammar-free regimes, dispatched BEFORE library resolution.
    *
    * Deliberately before: -explorer- and -index- walk ARBITRARY trees, and
    * datalib_root would apply _dl_islib -- the very gate these options exist to
    * bypass. root() falls back to ${datalib} inside each command, so the common
    * case still needs no argument.
    *
    * They are options rather than subcommands for exactly that reason: a
    * subcommand says "perform an archive verb" and runs inside the gate; an
    * option-mode says "run datalib itself under different rules". Ported from
    * upstream datalib.ado:101-127.
    *---------------------------------------------------------------------------
    if ("`explorer'"!="") {
        datalib_explorer, path(`"`path'"') root(`"`library'"') `files' `nofiles' `sizes' ///
            maxitems(`maxitems') perpage(`perpage') page(`page')
        return add
        exit
    }

    * Note -index- REPLACES the data in memory -- that is why `clear' is passed
    * through rather than assumed.
    *
    * -use- reads the saved index back instead of walking (2.2.0); using() names
    * a saved index file to read. Both go to datalib_index, which refuses them
    * beside the walk's own options. using() is forwarded only when given, so a
    * walk never sees an empty using() it would have to tell from a missing one.
    if ("`index'"!="") {
        local _idxuse
        if (`"`using'"'!="") local _idxuse `"using(`"`using'"')"'
        datalib_index, path(`"`path'"') root(`"`library'"') `dirs' `sizes' `clear' ///
            maxdepth(`maxdepth') maxnodes(`maxnodes') ///
            pattern(`"`pattern'"') saving(`"`saving'"') `replace' `use' `_idxuse'
        return add
        exit
    }

    *---------------------------------------------------------------------------
    * Library root, resolved in -find- mode: library() outranks the config chain
    * (${datalib}, which getuserconfig fills from the user_config datalib: key,
    * then DATALIB_ROOT); a candidate may name the library or the place holding
    * it; and with nothing configured a library named "datalib" is discovered.
    * datalib_root stops with an actionable error naming library() rather than
    * letting _foldernav/_dtlb_load fail later with a bare -directory not found-.
    *
    * The resolved root is published to ${datalib} because the clickable
    * navigation links _foldernav writes carry no library() option -- they must
    * find the same library on the next call.
    *---------------------------------------------------------------------------
    * The interactive navigation carries its click-state in r(subfoldr) from one
    * call to the next, and datalib_root is rclass -- resolving here would wipe
    * it and break the DATA / DOC / PROGRAMS links. So hold r() across the
    * resolution, and skip it entirely once this session has already validated
    * the library (which also keeps a slow network share from being probed on
    * every single call).
    capture _return drop _dl_rhold
    capture _return hold _dl_rhold
    local _dl_held = (_rc==0)

    if (`"`library'"'!="") {
        datalib_root, root(`"`library'"') find set
        global datalib_checked `"${datalib}"'
    }
    else if !((`"`path'"'!="") & (`"`subfoldr'"'!="")) {
        if ("${datalib}"=="") capture getuserconfig
        if (`"${datalib}"'!=`"${datalib_checked}"') {
            datalib_root, find set
            global datalib_checked `"${datalib}"'
        }
    }

    if (`_dl_held') capture _return restore _dl_rhold

    quietly {

        * THE CONSUMED-OPTIONS INVARIANT (3.12), CHECKED BEFORE DISPATCH.
        *
        * The LOAD options are only meaningful when all three of country(),
        * year() and survey() are given. Carrying one without them is not a
        * decorated search or a decorated browse -- it is a load request that is
        * missing something, and answering it with anything else discards what
        * the caller asked for.
        *
        * Checked HERE rather than inside the search branch, which is where it
        * first went. Measured: -datalib, vm(01)- and -datalib, filename(x.dta)-
        * name no country, year or survey, so they fell to bare navigation and
        * opened the browser with rc 0, silently dropping the option -- exactly
        * the defect the invariant exists to prevent, one branch away from where
        * it was being enforced. An invariant checked on one path is not an
        * invariant.
        *
        * The list is 3.12's, verbatim. `latest' is absent deliberately: it is
        * an axis selector, so -country(XAA) latest- scopes rather than errors.
        * path() is absent too -- it carries navigation click-state, is consumed
        * everywhere, and erroring on it would break every generated link.
        local dl_full = ("`country'"!="") & ("`year'"!="") & ("`survey'"!="")
        if (!`dl_full') & ("`subfoldr'"=="") {
            local loadonly ""
            foreach o in vm va module filename cross {
                if (`"``o''"'!="") local loadonly `"`loadonly' `o'()"'
            }
            foreach f in wrk data doc programs nomerge clear {
                if ("``f''"!="") local loadonly `"`loadonly' `f'"'
            }
            local loadonly = trim(`"`loadonly'"')

            * -nav- is subject to the same rule as everything else, and the
            * first version of this exempted it by forgetting it. Navigation
             * scopes by COUNTRY and nothing finer -- _foldernav takes country()
            * and no year or survey -- so -nav- is meaningful only with a
            * country and nothing beyond it. Anywhere else it would be accepted
            * and dropped, which is the discard this invariant exists to refuse.
            * (Copilot, #108.)
            if ("`nav'"!="") {
                * BARE -datalib, nav- IS NOW THE WAY TO NAVIGATE FROM THE TOP.
                * This used to refuse it, on the true-at-the-time grounds that
                * bare -datalib- already did that. It no longer does (see the
                * branch below), so refusing here would leave the top-level
                * navigator unreachable -- and the refusal's own message would
                * be telling the reader to use a behaviour that had been taken
                * away. Measured: `datalib, nav' answered rc 198.
                *
                * `nav' with a country still scopes to it; with year() or
                * survey() it is still refused, because _foldernav scopes by
                * country and nothing finer and those options would be dropped.
                if ("`country'"=="") & ("`year'"=="") & ("`survey'"=="") {
                    * bare nav: fall through to the navigator below
                }
                else if ("`country'"=="") {
                    di as err `"{p}{bf:nav} scopes by country. Give {bf:country()}, or use {bf:datalib, nav} alone to navigate from the top.{p_end}"'
                    exit 198
                }
                if ("`year'"!="") | ("`survey'"!="") {
                    di as err `"{p}{bf:nav} scopes by country only, so {bf:year()} and {bf:survey()} would be dropped.{p_end}"'
                    di as err `"{p}Drop them to browse {bf:`country'}, or drop {bf:nav} to search what you named.{p_end}"'
                    exit 198
                }
            }

            if (`"`loadonly'"'!="") {
                local missing ""
                if ("`country'"=="") local missing `"`missing' country()"'
                if ("`year'"=="")    local missing `"`missing' year()"'
                if ("`survey'"=="")  local missing `"`missing' survey()"'
                local missing = trim(`"`missing'"')
                local isare = cond(wordcount(`"`missing'"')==1, "is", "are")

                di as err `"{p}{bf:`loadonly'} only applies to a load, and this is not a complete specification.{p_end}"'
                di as err `"{p}Did you mean to load? {bf:`missing'} `isare' missing.{p_end}"'
                di as err `"{p}Or drop {bf:`loadonly'} to see what is available.{p_end}"'
                exit 198
            }
        }

        * NAVIGATION IS NOW OPT-IN FOR A SCOPED CALL; SEARCH IS THE DEFAULT.
        * (author, 2026-08-15.)
        *
        * -datalib, country(XAA)- used to open interactive navigation scoped to
        * XAA. Under 3.7 a partial specification is a question, and D1 answers
        * it with a table whose every row loads on click -- strictly more useful
        * than a folder list for "what is in XAA". So that call now searches.
        *
        * The old behaviour is not lost, it is named: -nav- asks for it. Both
        * readings of -datalib, country(XAA)- were defensible ("take me into
        * XAA" vs "tell me what is in XAA"), which is exactly why the second is
        * the default and the first has a word.
        *
        * BARE -datalib- NOW LISTS. (author, 2026-08-20.)
        *
        * It used to open the folder navigator, which answered "what is in this
        * library" with a column of ISO codes and nothing else -- no names, no
        * counts, no years, and a click needed for every question after the
        * first. -datalib list, survey- answers the same question with the
        * table the reader was going to build anyway.
        *
        * This finishes the move begun on 2026-08-15 for SCOPED calls, where
        * navigation became opt-in and search the default (see the note above).
        * The reasoning is identical and the bare call was simply left behind:
        * both readings were defensible, so the more useful one is the default
        * and the other one has a word.
        *
        * The word is -nav-, which already meant this for a scoped call.
        if ("`country'"=="") & ("`year'"=="") & ("`survey'"=="") & ("`subfoldr'"=="") ///
            & ("`master'"=="") & ("`adaptation'"=="") {
            if ("`nav'"!="") {
                noi _foldernav
                return local verb "navigate"
            }
            else {
                * THE COUNTRY VIEW IS THE STARTING POINT. It answers "what is
                * in here" -- one row per country, with how many surveys, how
                * many vintages and how recent -- which is where a reader
                * begins. The survey view answers "which vintages exactly",
                * which is where they go next, one click away on any country
                * code.
                *
                * -datalib list- already defaulted to the country view
                * (VIEW-40b). The front door did not, so the same question
                * asked two ways gave two different tables, and the bare word
                * -- the one a newcomer types first -- gave the long one.
                noi datalib_list, library("${datalib}")
                return add
                return local verb "list"
            }
        }
        else if ("`nav'"!="") & ("`country'"!="") & ("`subfoldr'"=="") {
            noi _foldernav, country(`country')
            return add
            return local verb "navigate"
        }
        else if ("`subfoldr'" != "") {
            noi _foldernav, subfoldr("`subfoldr'") path("`path'")
            return add   
        }
        else if ("`country'" != "") & ("`year'" != "") & ("`survey'" != "")  & ("`subfoldr'" == "") {
            * Load and process data using the _dtlb_load program
            * -noisily-: datalib.ado wraps its dispatch in -quietly- (above),
            * and _dtlb_load wraps its body in another. The merge report is
            * written for the user, so it has to survive both -- otherwise the
            * cost of producing it is paid and none of the benefit reaches
            * anyone. Found by running the command and seeing nothing.
            noisily _dtlb_load                           ///
                ,                                  ///
                    country(`country')             ///
                    year(`year')                   ///
                    survey(`survey')               ///
                    module(`module')               ///
                    `nowarning'                    ///
                    filename("`filename'")         ///
                    `master'                       ///
                    `adaptation'                   ///
                    `latest'                       ///
                    collection(`collection')       ///
                    harmonization(`harmonization') ///
                    va(`va')                       ///
                    vm(`vm')                       ///
                    `debug'                        ///
                    `nomerge'                      ///
                    cross(`cross')                 ///
                    `wrk'                          ///
                    `clear'                        ///
                    `data'                         ///   
                    `doc'                          ///
                    `programs'

            return add
        }
        else {
            * A PARTIAL SPECIFICATION IS A QUESTION, AND THIS ANSWERS IT.
            * (subcommand_redesign_plan.md 3.7.)
            *
            * -datalib, year(2015)- once matched none of the four branches above
            * and returned rc 0 with no output, so a forgotten country() looked
            * like a successful call. PR-1 made that an error, which was right
            * as far as it went: silence is the one behaviour that is certainly
            * wrong. But an error is not the answer either -- the user named
            * part of a survey because they do not know the rest, and the
            * library knows it.
            *
            * So: scan, filter by whatever WAS given, and show what exists. The
            * scan goes to a frame, never to the data in memory -- asking what
            * is available must not cost the caller their dataset.
            local vsearch = 1


            * THE SAVED CATALOGUE FIRST (#231), as datalib list reads it. This
            * walked the library on every call, and each walk rewrote the
            * shared catalogue and added a row to its scan log: on a
            * 1,080-vintage network library, five minutes and a write to a
            * file every reader uses, for -datalib, year(2015)-. The library
            * is walked only when no catalogue is saved, and that walk saves
            * one. The age is said, as datalib list says it, so a reused
            * answer is never a silently stale one.
            *
            * Canonical root, as datalib list makes it, so both find the same
            * saved copy under every spelling of the library.
            local _croot = subinstr(`"${datalib}"', "\", "/", .)
            capture _dl_islib `"`_croot'"'
            if (_rc==0) local _croot `"`r(path)'"'
            local _loaded 0
            local _age ""
            capture _dtlb_catalog, load path(`"`_croot'"')
            if (_rc==0 & r(loaded)==1) {
                local _loaded 1
                local _age = r(age_days)
            }
            if (!`_loaded') {
                * -quietly-: the scan's per-folder progress is a report about
                * the machine, not an answer to the question asked. The user
                * gets the table. -deferfail- (#235): an unsaved catalogue
                * comes back as r(save_failed), not as an rc this branch would
                * read as a library it could not read.
                capture quietly _dtlb_catalog, scan path(`"`_croot'"') deferfail
                if (_rc) {
                    di as err `"{p}Could not read the library at {bf:${datalib}}.{p_end}"'
                    exit 601
                }
                local _sfail = (r(save_failed)==1)
                * -quietly- also silenced the scan's note on where its
                * catalogue went. That one is an answer the user can act on,
                * not a report about the machine, so it is reprinted from r()
                * (2.1.1). The frame it points to survives the -frame drop-
                * below.
                if (r(save_note)==1) {
                    noi _dtlb_catalog, savenote path(`"`r(path)'"')           ///
                        savedlib(`r(saved_lib)') savedlocal(`r(saved_local)') ///
                        markerfile(`r(marker_file)') notalib(`r(not_a_library)') ///
                        saverc(`r(save_rc)') librc(`r(lib_rc)') locrc(`r(loc_rc)') ///
                        libcsv(`"`r(libcsv)'"') loccsv(`"`r(loccsv)'"')       ///
                        unsaved(`"`r(unsaved)'"')               ///
                        sharedwith(`"`r(shared_with)'"')      ///
                        libstep(`"`r(lib_step)'"') locstep(`"`r(loc_step)'"') ///
                        refused(`r(save_refused)') keptn(`r(kept_n)')      ///
                        savefail(`r(save_failed)')
                }
                * NO COPY SAVED (#235): said above, and the command stops.
                if (`_sfail') {
                    capture frame drop dtlb_catalog
                    exit 603
                }
            }
            else {
                if (`_age'==0)      local _agew "scanned today"
                else if (`_age'==1) local _agew "1 day old"
                else if (`_age'<.)  local _agew "`_age' days old"
                else                local _agew "of unknown age"
                noi di as text "  Inventory: " as result "`_agew'" as text "  --  " ///
                    `"{stata "datalib list, rescan":datalib list, rescan}"' as text " reads the library again"
            }

            * Filter in the frame. -year- is numeric there and a string here,
            * so it is compared as a number; the rest are uppercased at the
            * boundary the same way the resolver uppercases them.
            local scope ""
            if ("`country'"!="") {
                local C = upper(trim("`country'"))
                frame dtlb_catalog: quietly drop if country != "`C'"
                local scope "`C'"
            }
            if ("`year'"!="") {
                frame dtlb_catalog: quietly drop if year != `year'
                local scope = trim("`scope' `year'")
            }
            if ("`survey'"!="") {
                local S = upper(trim("`survey'"))
                frame dtlb_catalog: quietly drop if survey != "`S'"
                local scope = trim("`scope' `S'")
            }

            * The kind flags scope the view rather than selecting a load: with
            * an incomplete specification there is nothing to load, so -master-
            * and -adaptation- mean "show me only these".
            if ("`master'"!="") & ("`adaptation'"=="") {
                frame dtlb_catalog: quietly drop if kind != "master"
            }
            if ("`adaptation'"!="") & ("`master'"=="") {
                frame dtlb_catalog: quietly drop if kind != "adaptation"
            }

            * root() is passed so every generated link carries library(): a
            * link that relies on ${datalib} being unchanged at CLICK time is a
            * link that breaks the moment the user points elsewhere, and the
            * whole point of the row is that it still works later. (Copilot,
            * #108 -- the option existed and was not being used.)
            noi __dtlb_showrows, frame(dtlb_catalog) scope(`"`scope'"') root(`"${datalib}"')
            local nfound = r(n)

            capture frame drop dtlb_catalog

            return local verb   "search"
            return scalar n     = `nfound'
        }
    }

end

*******************************************************
* __dtlb_showrows was stata/src/_/__dtlb_showrows.ado until v1.12.5. Moved here
* verbatim because `net install` accepts at most 100 files per package
* (measured by bisection: 100 parse, 101 give rc 640) and the manifest stood at
* 95 when this was written, with the education providers still to come. datalib
* is its only caller -- the search branch above, at the -noi __dtlb_showrows-
* call -- so a file of its own bought nothing and cost one of the hundred. The
* count is a point-in-time measurement, not a live figure: read it off
* `datalib.pkg` rather than trusting this line, which records only why the fold
* happened.
*
* Sole-caller is the whole precondition: Stata autoloads by FILENAME, so a
* program defined inside another file exists only once that file has run. A
* second caller would hit "command not found" depending on call order -- the
* defect qa/verify_install.do:322-330 exists to catch, and the reason
* _foldernav was extracted rather than left inline.
*
* __dtlb_regname, called below at the scope-enrichment step, deliberately did
* NOT move with it. It locates the shipped registries relative to its OWN
* filename (-findfile __dtlb_regname.ado-, then an anchor on "/stata/src/_/"),
* so folding it into a file in stata/src/d/ would not be a move -- it would
* silently disable the source-checkout fallback, for developers only, with no
* test covering it. It stays its own file.
*******************************************************

* --- internal: render catalog-shaped rows as a search result ----------------
* Render catalog-shaped rows as the result of a search, one row per vintage,
* with a clickable -load- on each that runs that row's exact command.
*
* WHY A LINK PER ROW (author, D1, 2026-08-15)
*
* Chosen from three mocks built on real rows -- a compact table, this, and prose
* with one copy-ready command. The console is the only interactive surface this
* package has and it already carries navigation links, so a result you can act
* on beats one you must retype. Turning a partial specification into a search
* exists to answer "what is available"; answering it in a form the user can then
* use is the rest of the job.
*
* Two costs, accepted rather than argued away:
*   - a column of width;
*   - the link is inert in a log file. That is why vintage and collection stay
*     as COLUMNS instead of being folded into the link text: a log reader must
*     still see what was there.
*
* DOUBLE UNDERSCORE, deliberately. The plan said `_dtlb_*`, which this package
* documents as "stable utilities user code may call". A display formatter is
* precisely the thing that gets reworked -- column widths, wording, what earns a
* row -- so promising stability here would be a promise made to be broken.
*
* THE FRAME IS READ, NEVER THE DATA IN MEMORY. A search is a question, and
* answering a question must not cost the user their dataset. datalib_catalog
* replaces the data in memory by contract; this reads a frame instead, so the
* search path can answer without clearing anything.
*
* SYNTAX
*   __dtlb_showrows, frame(name) [ scope(string) root(string) ]
*
*   frame()  a frame shaped like _dtlb_catalog's: country year survey version
*            kind adaptation aversion  (version and aversion are strings
*            already carrying the v prefix; adaptation holds the collection)
*   scope()  what the user asked for, echoed in the header ("XAA", "XAA 2015")
*   root()   library root. Carried into the generated command as library(),
*            NOT root(): -datalib- has no root() option, and a link built with
*            one fails the moment it is clicked -- which a test that only reads
*            the printed text would never notice.
*
* RETURNS
*   r(n)     rows shown
capture program drop __dtlb_showrows
program define __dtlb_showrows, rclass

    version 15

    syntax , FRame(name) [ scope(string) root(string) ]

    quietly {

        capture frame `frame': describe, short
        if _rc {
            di as err "{p}__dtlb_showrows: frame {bf:`frame'} does not exist.{p_end}"
            exit 111
        }

        local nrows = 0
        frame `frame': local nrows = _N

        if (`nrows'==0) {
            noi di as txt "{p}Nothing found`=cond(`"`scope'"'!="", " for {bf:`scope'}", "")'.{p_end}"
            return scalar n = 0
            exit
        }

        * ---- header -------------------------------------------------------
        local nsvy = 0
        frame `frame': quietly {
            tempvar tag
            egen `tag' = tag(country year survey)
            count if `tag'
            local nsvy = r(N)
        }
        local vword = cond(`nrows'==1, "vintage", "vintages")
        local sword = cond(`nsvy'==1,  "survey",  "surveys")

        * Enrich the scope with a country name when one is registered. ENRICH,
        * NEVER GATE: an unregistered code prints exactly as it did before, so
        * the demo library -- whose XAA/XBB/ZZA are synthetic and in no registry
        * -- renders unchanged, and every PR-3 QA case still passes. That is the
        * degradation contract, and it is why this is additive rather than a
        * behaviour change.
        local scopeshow `"`scope'"'
        if (`"`scope'"'!="") {
            local firstw : word 1 of `scope'
            capture __dtlb_regname, kind(country) code(`"`firstw'"')
            if (_rc==0) & (`"`r(name)'"'!="") {
                local scopeshow = subinstr(`"`scope'"', `"`firstw'"', `"`firstw' (`r(name)')"', 1)
            }
        }

        noi di as txt ""
        if (`"`scope'"'!="") {
            noi di as res "  `scopeshow'" as txt " -- `nrows' `vword' across `nsvy' `sword'"
        }
        else {
            noi di as txt "  `nrows' `vword' across `nsvy' `sword'"
        }
        noi di as txt "  " "{hline 66}"
        noi di as txt "  " %-6s "year" %-8s "survey" %-12s "kind" %-19s "vintage" %-11s "collection"

        * ---- rows ---------------------------------------------------------
        * Built row by row rather than with -list-, because every row carries a
        * command that only this loop knows how to spell.
        forvalues i = 1/`nrows' {
            frame `frame' {
                local c  = country[`i']
                local y  = year[`i']
                local s  = survey[`i']
                local k  = kind[`i']
                local v  = version[`i']
                local co = adaptation[`i']
                local av = aversion[`i']
            }

            * -latest- is a fact about THIS RESULT SET, not about the library: it
            * marks the highest master seen here for that survey, so a scoped
            * search never claims something it did not look at.
            *
            * String comparison is safe because the grammar zero-pads to two
            * digits -- "v01" < "v02" < "v10" lexically. It would break at v100,
            * which the folder convention does not allow.
            local islatest = 0
            if ("`k'"=="master") {
                frame `frame': quietly count if country=="`c'" & year==`y' ///
                    & survey=="`s'" & kind=="master" & version > "`v'"
                if (r(N)==0) local islatest = 1
            }

            if ("`k'"=="master") {
                local vshow "`v'"
                if (`islatest') local vshow "`v'  (latest)"
                local colshow ""
                local kopt ""
            }
            else {
                local vshow "`av' of master `v'"
                local colshow "`co'"
                local kopt " collection(`co') va(`av')"
            }

            local ropt = cond(`"`root'"'!="", `" library("`root'")"', "")
            local cmd `"datalib, country(`c') year(`y') survey(`s') vm(`v')`kopt'`ropt' clear"'

            noi di as txt "  " %-6s "`y'" %-8s "`s'" %-12s "`k'" %-19s "`vshow'" %-11s "`colshow'" ///
                `"{stata `"`cmd'"':load}"'
        }

        noi di as txt "  " "{hline 66}"

        * ---- what to do next ----------------------------------------------
        * Named options rather than "refine your search": a user who has just
        * been shown four rows wants the word to type, not the idea of typing.
        noi di as txt "  `nrows' `vword'. Narrow with {bf:year()} or {bf:survey()}, or name a vintage with {bf:vm()}."
        noi di as txt ""

        return scalar n = `nrows'
    }

end
