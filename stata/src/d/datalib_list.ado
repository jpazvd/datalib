*******************************************************
* datalib_list: the library as a table -- four grains, countries by default
* Author: Joao Pedro Azevedo
*! Version: 2.3.0       Date: <2026-12-16>  "just scanned" only on the call that scanned; later calls give the age and the rescan link (#237)
* Version: 2.3.0       Date: <2026-12-15>  an empty result is not kept, and the frame names its library (#231); no copy saved stops with r(603) after the note (#235); survey view with no rows; rescan links carry library()
* Version: 2.3.0       Date: <2026-12-15>  help only: names ~/.datalib/catalog_cache (no code change)
* Version: 2.2.2       Date: <2026-12-13>
* Four views over one scan, with nada's navigation vocabulary: limit(), page(),
* all. Reads a frame; never touches the caller's data.
*******************************************************
*
* WHY FOUR VIEWS
*
* "What is in this library" has four honest answers at four grains, and the
* archive has all four whether or not the command shows them:
*
*     country    104   which countries have data
*     survey     267   which surveys for this country
*     products   465   what can I load for this survey
*     vintages   749   which exact versions exist
*
* (counts from a real archive, and they are the reason the levels are separate
* rather than a matter of taste.)
*
* The country table is the default because it is the question asked first, and
* the one browse answered with a bare list of codes. Each view below it is one
* click deeper: a count in a row opens the table that count summarises.
*
* A PRODUCT is the level that is easy to miss and the one that matters most.
* It is a survey plus a deliverable line -- its master, or one named adaptation
* -- and it is what `datalib load' takes, via vm() and va(). A VINTAGE is one
* version of a product. Successive versions are the same deliverable revised,
* so the product table shows the newest and counts the rest.
*
* Listing every version as a peer row is what made the archive look 61% larger
* than the set of things anyone can actually choose between: 749 rows for 465
* loadable products, because 41.5% of products carry more than one version.
* Master versus adaptation is a real choice and stays a row; v01 versus v03 of
* one adaptation is not, and becomes a number.
*
* The vintage table is laid out as `nada list' lays out a catalogue, because
* that is the same question asked of a remote archive.
*
* WHY THE COUNTRY TABLE CARRIES REGION AND INCOME
*
* A bare list of 104 ISO codes is not navigable: nobody holds the mapping from
* XKX to a place in their head, and "show me the low-income countries in
* Sub-Saharan Africa" is a question a library of survey microdata exists to
* answer. countries.yaml has carried region, income_level and unicef_region
* since it was written; nothing exposed them until now.
*
* NOT LENDING CATEGORY. It was asked for and it is not here, because
* countries.yaml does not carry it. Deriving it from income_level would be
* wrong -- IDA/IBRD/Blend and LIC/LMC/UMC/HIC classify different things and
* disagree for a good number of countries. Adding it means adding the column to
* the registry, at which point this displays it.
*
* ENRICHMENT NEVER GATES, EXCEPT WHEN IT IS THE FILTER
*
* An unregistered code has no region and no income. It still LISTS -- the
* filesystem decides what exists, not the registry. But a region() filter
* cannot include what it cannot classify, so the footer says how many rows were
* dropped for want of a registry entry rather than letting them vanish quietly.
*
* This used to be most of a real archive: the registry carried 24 entries
* against 104 countries. scripts/update_countries_registry.py took it to 222
* from the UNICEF Country and Region Metadata API, so the case is now rare --
* but it is not gone, and a library holding a reserved or provisional code
* still needs the footer to explain the gap.
*******************************************************

capture program drop datalib_list
program define datalib_list, rclass

    version 16

    * THE OPTIONS AS TYPED, before -syntax- consumes them. Parsing turns
    * them into named locals and throws the ORDER away -- and the order is
    * the one thing an undo button needs, because "the last filter" is not
    * a property of any filter, only of the sequence they were added in.
    local _raw0 `"`0'"'

    syntax ,                                               ///
        [                                                  ///
            country                                        ///
            survey                                         ///
            PRODucts                                       ///
            VINTAGES                                       ///
            COUNTRYCode(string)                            ///
            SURVEYCode(string)                             ///
            year(string)                                   ///
            VINTage(string)                                ///
            KINd(string)                                   ///
            MASter                                         ///
            adaptation                                     ///
            region(string)                                 ///
            income(string)                                 ///
            UNICEFregion(string)                           ///
            LIMit(integer 20)                              ///
            PAGE(integer 1)                                ///
            ALL                                            ///
            root(string)                                   ///
            LIBrary(string)                                ///
            REscan                                         ///
        ]

    quietly {

        if (`"`library'"'!="") local root `"`library'"'
        if (`"`root'"'=="") local root "${datalib}"
        if (`"`root'"'=="") local root : environment DATALIB_ROOT
        if (`"`root'"'=="") {
            di as err "datalib root not set: pass root() or library(), set global datalib, or set DATALIB_ROOT."
            exit 198
        }
        * CANONICAL, not merely backslash-normalised. The cache is keyed on this
        * string, so two spellings of one library must produce one key or the
        * catalogue is rebuilt for nothing -- "S:/datalib" against "S:/datalib/"
        * cost a full rescan each time they alternated. _dl_islib already does
        * this normalisation and returns the result, so use it rather than
        * writing a second one that can disagree with the first.
        local root = subinstr(`"`root'"', "\", "/", .)
        capture _dl_islib `"`root'"'
        if (_rc==0) local root `"`r(path)'"'

        if (`limit' < 1) {
            di as err "limit() must be 1 or more."
            exit 198
        }
        if (`page' < 1) {
            di as err "page() must be 1 or more."
            exit 198
        }

        * ------------------------------------------------------------------
        * THE SCAN, and when it is REUSED.
        * ------------------------------------------------------------------
        * NOT "library() was given". That forced a rescan whenever the option
        * was NAMED, same archive or not -- and datalib.ado:362 hard-codes
        * library("${datalib}") into the bare front door, so the cache could
        * never be hit through it at all. On a 749-vintage library over SMB
        * that was 155 seconds on EVERY call, measured.
        *
        * The root comparison below is the test the comment above always
        * described: rescan when the library named is a DIFFERENT one.
        *
        * THE FRAME SAYS WHICH LIBRARY IT HOLDS, AND IT MUST HOLD SOMETHING
        * (#231). $dtlb_list_root alone named the library, but dtlb_catalog is
        * filled by more than this command -- datalib catalog walks into it,
        * the datalib search filters it -- and none of them touched the key,
        * so a frame describing another library, or nothing, was taken as this
        * one's. And a result with no rows was kept like any other: once a
        * call found nothing, every later call in the session reused the
        * empty frame and never looked at the saved catalogue again (15 Dec
        * 2026, L:/datalib: "No vintages found" in one session, 1,080 vintages
        * loaded by a fresh one). So the root is also written on the frame,
        * as characteristic dtlb_list_root, by this command and by browse
        * only; a frame without it, or with no rows, is read again.
        local need_scan 0
        * Set only below, by a walk of the library in THIS call (#237).
        local _justscanned 0
        capture frame dtlb_catalog: describe, short
        if (_rc) local need_scan 1
        else {
            frame dtlb_catalog: local _froot : char _dta[dtlb_list_root]
            if (`"`_froot'"'!=`"`root'"') local need_scan 1
            frame dtlb_catalog: quietly count
            if (r(N)==0) local need_scan 1
        }
        if ("`rescan'"!="") local need_scan 1
        if ("${dtlb_list_root}"!="`root'") local need_scan 1
        if (`need_scan') {
            * TRY THE PERSISTED CATALOGUE BEFORE WALKING THE LIBRARY. A scan of
            * 749 vintages over SMB took 155 seconds; loading the catalogue a
            * previous scan left behind takes a fraction of that, and one scan
            * then serves every reader of the archive rather than each of them
            * repeating it.
            *
            * Skipped when the caller asked for a rescan, which is the whole
            * point of asking.
            local _loaded 0
            if ("`rescan'"=="") {
                capture _dtlb_catalog, load path("`root'")
                if (_rc==0 & r(loaded)==1) {
                    local _loaded 1
                    global dtlb_list_stamp `"`r(stamp)'"'
                    global dtlb_list_src   `"`r(source)'"'
                }
                * A SAVED CATALOGUE ITS SIDECAR DOES NOT DESCRIBE (2.2.0) is
                * refused, and the rescan below replaces both. Said, naming
                * both files, so a copy that keeps going wrong can be found.
                else if (_rc==0 & `"`r(refused_csv)'"'!="") {
                    local _rfc `"`r(refused_csv)'"'
                    local _rfy `"`r(refused_yml)'"'
                    local _rfw `"`r(refused_why)'"'
                    noi di as text `"{p}Note: the saved catalogue does not match its sidecar (`_rfw'), so the library is scanned again. The two files:{p_end}"'
                    noi di as result `"    `_rfc'"'
                    noi di as result `"    `_rfy'"'
                }
            }
            if (!`_loaded') {
                * path(), not root(): _dtlb_catalog spells the library root
                * path() -- measured, rc 198 on the first run. Its scan block
                * defaults it to ${datalib} at :359, which is why -datalib browse-
                * can call it bare.
                * -deferfail- (#235): a scan whose catalogue no copy could hold
                * returns rc 0 and r(save_failed), so the -capture- here reads
                * a nonzero rc only as a walk that failed. Without it, the 603
                * of an unsaved scan came here and was run again to show it,
                * reading the whole library a second time.
                capture _dtlb_catalog, scan path("`root'") deferfail
                if (_rc) {
                    noi _dtlb_catalog, scan path("`root'") deferfail
                    exit _rc
                }
                local _sfail = (r(save_failed)==1)
                * -capture- above swallowed the scan's own note about where its
                * catalogue went, which is how a read-only library printed
                * "just scanned" while neither copy had been written (2.1.1).
                * r() survives -capture-; the scan's words are reprinted here.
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
                * NO COPY SAVED (#235): said above; stop, and keep nothing for
                * the session, so the next call tries again.
                if (`_sfail') {
                    global dtlb_list_root ""
                    capture frame dtlb_catalog: char _dta[dtlb_list_root]
                    exit 603
                }
                * A scan just read the library, so the clock is zero by
                * definition -- not "unknown".
                * Stored as the same ISO stamp the scan log carries, so a
                * session left open overnight ages the answer instead of
                * insisting it is still fresh.
                local _d = string(date("`c(current_date)'", "DMY"), "%tdCCYY-NN-DD")
                local _tm = substr("`c(current_time)'", 1, 8)
                global dtlb_list_stamp "`_d'T`_tm'"
                global dtlb_list_src   "scan"
                local _justscanned 1
            }
            global dtlb_list_root "`root'"
            frame dtlb_catalog: char _dta[dtlb_list_root] `"`root'"'
        }

        capture frame drop dtlb_list
        frame copy dtlb_catalog dtlb_list

        * TWO NUMBERS, NOT ONE. A vintage is a deposit; a survey is the thing
        * that was run. Ten vintages of one survey and ten separate surveys are
        * both "10" if only rows are counted, and they mean opposite things
        * about what a library holds. tag(country year survey) is the same
        * definition the country table already collapses on, so the totals here
        * and the per-country column cannot disagree.
        local nall 0
        local nall_s 0
        frame dtlb_list {
            count
            local nall = r(N)
            if (_N > 0) {
                tempvar _tgall
                egen byte `_tgall' = tag(country year survey)
                count if `_tgall'
                local nall_s = r(N)
                drop `_tgall'
            }
        }
        if (`nall'==0) {
            * NOT KEPT (#231): the next call loads or reads the library again,
            * so a library that was unreachable for a moment is seen as soon
            * as it is back. And the way to read it now is offered, carrying
            * the library, as every link here does.
            global dtlb_list_root ""
            capture frame dtlb_catalog: char _dta[dtlb_list_root]
            local _rsc "datalib list, rescan"
            if (`"`root'"'!=`"${datalib}"') local _rsc "datalib list, library(`root') rescan"
            noi di as text "  No vintages found under " as result "`root'" as text "."
            noi di as text "    Expected CCC/CCC_YYYY_SURVEY/CCC_YYYY_SURVEY_vNN_M folders."
            noi di as text "    If the library was unreachable or has changed since it was read: " `"{stata "`_rsc'":`_rsc'}"'
            noi di as text "    To make a demo library: " `"{stata "datalib makelib, families(demo)":datalib makelib, families(demo)}"'
            return local n = 0
            return local root "`root'"
            exit
        }

        * ------------------------------------------------------------------
        * FILTERS. Each records what it removed: a table that silently shows
        * less than the library holds is the defect this package keeps fixing.
        * ------------------------------------------------------------------
        * ONE RULE FOR THE WHOLE COMMAND: the bare word is the VIEW, the
        * ...code() form is the FILTER. `country' and `survey' say which table
        * to draw; countrycode() and surveycode() say which rows to keep.
        *
        * The alternative was country() for the filter and some other word for
        * the view, which is how this shipped for a day. It cannot be both --
        * Stata has no way to declare `country' and `country()' in one syntax
        * -- and of the two collisions this is the one worth having, because
        * the rule can be stated in a sentence and applies to both axes.
        * Each filter records its own rendered fragment rather than appending
        * to one string. The line is assembled later, in the order the reader
        * ADDED them, which is not the order they are applied in -- and the
        * difference matters the moment a button offers to remove "the last"
        * one: applied order put year() before region() however they were
        * typed, so the filter named last on screen was not the filter the
        * button would take off.
        local said ""
        if (`"`countrycode'"'!="") {
            local CC = upper(trim(`"`countrycode'"'))
            local CC : subinstr local CC "," " ", all
            frame dtlb_list {
                capture drop _keep
                gen byte _keep = 0
                foreach c of local CC {
                    replace _keep = 1 if country == "`c'"
                }
                drop if !_keep
                drop _keep
            }
            local part_countrycode `"countrycode(`CC')"'
        }

        * The plain-column filters. Each is a list, each is a union within
        * itself and an intersection with the others, and each says what it did
        * -- the country filter above set that pattern.
        *
        * surveycode() rather than survey(): `survey' is already the VIEW
        * switch, and one word cannot be both a flag and an option. Spelling
        * the filter differently is better than renaming the view, which is
        * what the user asked for by name.
        foreach f in surveycode year vintage kind {
            if (`"``f''"'=="") continue
            local V = upper(trim(`"``f''"'))
            local V : subinstr local V "," " ", all
            local col = cond("`f'"=="surveycode", "survey",                    ///
                        cond("`f'"=="year", "year",                            ///
                        cond("`f'"=="kind", "kind", "version")))
            frame dtlb_list {
                capture drop _keep
                gen byte _keep = 0
                foreach v of local V {
                    if ("`col'"=="year") replace _keep = 1 if year == real("`v'")
                    else                 replace _keep = 1 if upper(`col') == "`v'"
                }
                drop if !_keep
                drop _keep
            }
            local part_`f' `"`f'(`V')"'
        }

        * master / adaptation as a kind filter. Giving both is not an error and
        * not a contradiction -- it is every row, which is the default -- so it
        * is simply not recorded as a filter.
        if ("`master'"!="") & ("`adaptation'"=="") {
            frame dtlb_list: drop if kind != "master"
            local part_master "master"
        }
        if ("`adaptation'"!="") & ("`master'"=="") {
            frame dtlb_list: drop if kind != "adaptation"
            local part_adaptation "adaptation"
        }

        * Registry enrichment, once per DISTINCT country rather than per row:
        * __dtlb_regname caches per session, but a 2000-row library would still
        * make 2000 macro round trips for 104 answers.
        frame dtlb_list {
            gen str40 _name = ""
            gen str8  _reg  = ""
            gen str8  _inc  = ""
            gen str8  _ureg = ""
            levelsof country, local(_ctys) clean
            foreach c of local _ctys {
                capture __dtlb_regname, kind(country) code("`c'")
                if (_rc==0) {
                    replace _name = "`r(name)'"          if country=="`c'"
                    replace _reg  = "`r(region)'"        if country=="`c'"
                    replace _inc  = "`r(income_level)'"  if country=="`c'"
                    replace _ureg = "`r(unicef_region)'" if country=="`c'"
                }
            }
        }

        local unclassified 0
        foreach f in region income unicefregion {
            if (`"``f''"'=="") continue
            local V = upper(trim(`"``f''"'))
            local V : subinstr local V "," " ", all
            local col = cond("`f'"=="region", "_reg", cond("`f'"=="income", "_inc", "_ureg"))
            frame dtlb_list {
                * Counted BEFORE the drop: a filter on a registry field cannot
                * include a country the registry does not know, and a reader
                * comparing this table to the folder count deserves to be told
                * why the numbers differ.
                count if `col' == ""
                local _unc = r(N)
                capture drop _keep
                gen byte _keep = 0
                foreach v of local V {
                    replace _keep = 1 if `col' == "`v'"
                }
                drop if !_keep
                drop _keep
            }
            local unclassified = max(`unclassified', `_unc')
            local part_`f' `"`f'(`V')"'
        }

        local nsel 0
        frame dtlb_list {
            count
            local nsel = r(N)
        }

        * ------------------------------------------------------------------
        * SHAPE THE VIEW
        * ------------------------------------------------------------------
        * The same two numbers for what the filters left, taken BEFORE the
        * country view collapses the frame -- after the collapse one row is a
        * country and neither count can be recovered.
        local nfil 0
        local nfil_s 0
        frame dtlb_list {
            count
            local nfil = r(N)
            if (_N > 0) {
                tempvar _tgfil
                egen byte `_tgfil' = tag(country year survey)
                count if `_tgfil'
                local nfil_s = r(N)
                drop `_tgfil'
            }
        }

        * THREE TABLES, ONE QUESTION EACH, AND AT MOST ONE PER CALL.
        *
        *   country    which countries have data       one row per country
        *   survey     which surveys for this country  one row per survey
        *   products   what can I load for this survey one row per product
        *   vintages   which exact versions exist      one row per vintage
        *
        * FOUR LEVELS BECAUSE THE ARCHIVE HAS FOUR, and each is a real question
        * somebody asks in that order. Measured on a 749-vintage archive: 104
        * countries, 267 surveys, 465 products, 749 vintages.
        *
        * A PRODUCT is a survey plus a deliverable line -- its master, or one
        * named adaptation. It is the thing -datalib load- takes, via vm() and
        * va(). A VINTAGE is one version of a product. Successive versions are
        * the same deliverable revised, so the product table shows the newest
        * and counts the rest: 41.5% of products carry more than one version,
        * and listing each as a peer row makes the archive look 61% larger than
        * the set of things anyone can actually choose between.
        *
        * Each view is a click deeper than the last, which is why the default is
        * the shallowest: a reader arrives asking "what is in here", not "list
        * every deposit".
        local _nviews = ("`country'"!="") + ("`survey'"!="") ///
                      + ("`products'"!="") + ("`vintages'"!="")
        if (`_nviews' > 1) {
            di as err "{p}{bf:country}, {bf:survey}, {bf:products} and {bf:vintages} name four different tables; give at most one.{p_end}"
            exit 198
        }
        local _deep = ("`survey'"!="") | ("`products'"!="") | ("`vintages'"!="")

        if (!`_deep') {
            * COUNTRY TABLE -- the default, and now also spellable as
            * `country' so that a reader can say which one they meant. One row per country: how many surveys, how many
            * vintages, and the most recent year -- the three numbers that say
            * whether a country is worth opening.
            frame dtlb_list {
                if (_N > 0) {
                    * DROPPED FIRST. These are fixed names, not tempvars, and
                    * the frame they are made in is copied from a catalogue that
                    * may have been loaded from disk. A cached catalogue that
                    * carries a column of either name -- however it got there --
                    * makes egen stop with "failed to create new variable", and
                    * datalib_countries catches that and quietly prints a tally
                    * instead of the table. Seen once, not reproducible on
                    * demand, and cheaper to make impossible than to diagnose
                    * again from a one-line fallback message.
                    capture drop _tagsvy
                    capture drop _one
                    egen byte _tagsvy = tag(country year survey)
                    gen byte _one = 1
                    collapse (sum) vintages=_one surveys=_tagsvy (max) latest=year ///
                        (firstnm) _name _reg _inc _ureg, by(country)
                    sort country
                }
                count
                local nrows = r(N)
                count if _name == ""
                local nreg_missing = r(N)
            }
            local unit "country"
            local units "countries"
        }
        else if ("`vintages'"!="") {
            frame dtlb_list {
                sort country year survey kind version aversion
                count
                local nrows = r(N)
                local nreg_missing = 0
            }
            local unit "vintage"
            local units "vintages"
        }
        else if ("`products'"!="") {
            * PRODUCT TABLE -- one row per thing you can LOAD.
            *
            * A product is a survey plus a deliverable line: its master, or one
            * named adaptation. Successive versions of the same line are the
            * same deliverable revised, so they collapse into a count and the
            * newest is shown -- which is the one you would load anyway.
            *
            * Measured on a 749-vintage archive: 749 vintages are 465 products
            * of 267 surveys, and 41.5% of products carry more than one
            * version. Listing every version as a peer row makes the archive
            * look 61% larger than the set of things anyone can choose between.
            * Master versus adaptation is a real choice and stays a row; v01
            * versus v03 of one adaptation is not, and becomes a number.
            frame dtlb_list {
                * A KEY THAT CANNOT BE EMPTY. egen tag() and by-groups drop
                * observations whose components are missing, and -adaptation-
                * is empty for every master -- so keying on the bare variables
                * silently loses all 265 of them. Measured: it reported 200
                * products for an archive with 465.
                capture drop _pkey
                capture drop _nver
                gen _pkey = country + "|" + string(year) + "|" + survey ///
                          + "|" + kind + "|" + adaptation
                bysort _pkey (version aversion): gen int _nver = _N
                by _pkey: keep if _n == _N
                drop _pkey
                sort country year survey kind adaptation
                count
                local nrows = r(N)
                local nreg_missing = 0
            }
            local unit "product"
            local units "products"
        }
        else {
            * SURVEY TABLE -- one row per survey, which is the level between
            * "which countries" and "what can I load".
            *
            * A survey is one fieldwork: AFG 2010 MICS. What it carries is a
            * count of products (its master, and each named adaptation) and a
            * count of vintages (every version of those). Both are shown
            * because they answer different questions -- two products is a
            * choice to make, four vintages is mostly history.
            frame dtlb_list {
                * Same empty-key rule as the product table: -adaptation- is
                * empty for every master, and a by-group keyed on it loses them
                * all without a word.
                capture drop _pkey
                capture drop _skey
                capture drop _tagp
                capture drop _nprod
                capture drop _nvint
                gen _pkey = country + "|" + string(year) + "|" + survey ///
                          + "|" + kind + "|" + adaptation
                gen _skey = country + "|" + string(year) + "|" + survey
                * NO ROWS, NO BY-GROUPS (#231): -by- runs nothing on an empty
                * frame, so _tagp was never made and the next line stopped
                * with r(111) -- whenever the filters matched nothing, where
                * every other view says "Nothing matches".
                if (_N > 0) {
                    bysort _skey _pkey: gen byte _tagp = (_n==1)
                    bysort _skey: egen int _nprod = total(_tagp)
                    bysort _skey: gen int _nvint = _N
                    bysort _skey (version aversion): keep if _n == _N
                }
                else {
                    gen byte _tagp = .
                    gen int  _nprod = .
                    gen int  _nvint = .
                }
                drop _pkey _skey _tagp
                sort country year survey
                count
                local nrows = r(N)
                local nreg_missing = 0
            }
            local unit "survey"
            local units "surveys"
        }

        * ------------------------------------------------------------------
        * PAGINATE, as nada does: limit() per page, page() to move, all to
        * drop the window entirely.
        * ------------------------------------------------------------------
        if ("`all'"!="") local limit = max(`nrows', 1)
        local npages = max(1, ceil(`nrows' / `limit'))
        if (`page' > `npages') local page = `npages'
        local lo = (`page' - 1) * `limit' + 1
        local hi = min(`page' * `limit', `nrows')

        * ------------------------------------------------------------------
        * RENDER
        * ------------------------------------------------------------------
        * Wide enough for a real idno: uzb_2021_mics_v01_m_v02_a_ipums is 30
        * characters before the module suffix, and a rule shorter than its own
        * table reads as a rendering bug.
        * The survey view gained a unicef column, so it needs the width. The
        * country view is unchanged.
        * ----------------------------------------------------------------
        * EVERY CELL THAT NAMES A FILTER VALUE IS A LINK TO THAT FILTER.
        *
        * The filters compose, so reading a table and narrowing it should not
        * mean retyping the path, the view and the filters already in force
        * just to add one more. Clicking SSA in the region column keeps
        * whatever else is applied and adds region(SSA).
        *
        * SWAP, NOT APPEND. A link is built from the current specification with
        * ITS OWN axis removed, then the clicked value added. Appending would
        * emit "region(LAC) region(SSA)", which is rc 198, duplicate option --
        * and the reading that makes sense is anyway "show me SSA instead",
        * not "show me both", because the cell names one value.
        *
        * master/adaptation are the same axis as kind(), so they are dropped
        * from the kind link and kept in every other one. Left in, clicking
        * "adaptation" while -master- was in force would ask for both at once
        * and quietly return nothing.
        * ----------------------------------------------------------------
        local FL countrycode surveycode year vintage kind region income unicefregion
        local vbase "datalib list"
        if ("`vintages'"!="")       local vbase "`vbase', vintages"
        else if ("`products'"!="")  local vbase "`vbase', products"
        else if ("`survey'"!="")    local vbase "`vbase', survey"
        else                        local vbase "`vbase', country"
        * SAY ONLY WHAT THE LINK NEEDS. Every cell on every row repeats this
        * prefix, so each word in it is paid for seven or eight times per row
        * against an 825-character ceiling. On a library reached by a long path
        * the repetition alone was the whole budget.
        *
        * limit() goes when it is the default, because the link would set what
        * the command already does. library() goes when the root IS the library
        * in force, because the link resolves to the same archive without it --
        * and stays when it is not, where dropping it would silently open a
        * different one.
        local _tail ""
        if (`limit'!=20) local _tail "`_tail' limit(`limit')"
        if (`"`root'"'!=`"${datalib}"') local _tail `"`_tail' library(`root')"'
        local vbase `"`vbase'`_tail'"'
        foreach x of local FL {
            local b "`vbase'"
            foreach f of local FL {
                if ("`f'"=="`x'") continue
                if (`"``f''"'!="") local b `"`b' `f'(``f'')"'
            }
            if ("`x'"!="kind") {
                if ("`master'"!="")     local b "`b' master"
                if ("`adaptation'"!="") local b "`b' adaptation"
            }
            local bx_`x' `"`b'"'
        }
        * Clicking a country in the COUNTRY table drills into that country's
        * vintages, so that one link switches view. It still carries the rest
        * of the specification: a drill-down that dropped the filters would
        * open a wider list than the row it was clicked on describes.
        local bdrill `"datalib list, survey`_tail'"'
        foreach f of local FL {
            if ("`f'"=="countrycode") continue
            if (`"``f''"'!="") local bdrill `"`bdrill' `f'(``f'')"'
        }
        if ("`master'"!="")     local bdrill "`bdrill' master"

        * ----------------------------------------------------------------
        * WHICH FILTER WAS ADDED LAST, so it can be taken back off.
        *
        * Read from the options AS TYPED, not from the parsed locals: parsing
        * sorts them into named macros and the sequence is gone. Clicking cells
        * builds the specification left to right, appending each new filter, so
        * the rightmost option in the string is the most recent decision -- and
        * that is the one an undo should reverse.
        *
        * Commas become spaces first and the string is searched for " name(",
        * which settles the one collision that matters: "region(" occurs inside
        * "unicefregion(", and an unguarded strpos would report the UNICEF
        * region as a plain region and undo the wrong axis.
        *
        * Abbreviations are honoured because the reader may have typed them --
        * kin() is kind(), unicef() is unicefregion() -- so each name is tried
        * from its minimum abbreviation up to its full spelling.
        * ----------------------------------------------------------------
        local FLNAMES "countrycode surveycode year vintage kind region income unicefregion master adaptation"
        local FLABB "countrycode:countryc surveycode:surveyc year:year vintage:vint kind:kin region:region income:income unicefregion:unicef master:master adaptation:adaptation"
        local _rawl = " " + subinstr(lower(`"`_raw0'"'), ",", " ", .)
        local lastf ""
        local lastp 0
        foreach pair of local FLABB {
            local fname = substr("`pair'", 1, strpos("`pair'", ":")-1)
            local fabbr = substr("`pair'", strpos("`pair'", ":")+1, .)
            if (`"``fname''"'=="") continue
            local best 0
            local nA = length("`fabbr'")
            local nF = length("`fname'")
            forvalues k = `nA'/`nF' {
                local cand = substr("`fname'", 1, `k')
                * A flag carries no parentheses; an option always does.
                if ("`fname'"=="master" | "`fname'"=="adaptation") ///
                     local pp = strpos(`"`_rawl'"', " `cand'")
                else local pp = strpos(`"`_rawl'"', " `cand'(")
                if (`pp' > 0) {
                    local best = `pp'
                    continue, break
                }
            }
            local pos_`fname' = `best'
            if (`best' > `lastp') {
                local lastp = `best'
                local lastf "`fname'"
            }
        }

        * THE LINE, IN THE ORDER THE READER BUILT IT. Repeatedly take the
        * earliest position not yet used.
        *
        * This is what lets the button carry a generic label. Filters are
        * APPLIED in a fixed order -- countrycode, then surveycode/year/
        * vintage/kind, then region/income/unicefregion -- and the line was
        * assembled as they were applied. So "region(SSA) year(2015)" typed
        * displayed as "year(2015) region(SSA)", and a button offering to
        * remove the last filter would have appeared to point at region while
        * actually removing year. Ordering the line by when each filter was
        * ADDED makes the filter shown last the filter that goes.
        local said ""
        local _remaining "`FLNAMES'"
        local _nax : list sizeof _remaining
        forvalues _i = 1/`_nax' {
            local _pick ""
            local _pickp = .
            foreach f of local _remaining {
                if ("`pos_`f''"=="") continue
                if (`pos_`f''==0) continue
                if (`pos_`f'' < `_pickp') {
                    local _pickp = `pos_`f''
                    local _pick "`f'"
                }
            }
            if ("`_pick'"=="") continue, break
            local said `"`said' `part_`_pick''"'
            local _remaining : list _remaining - _pick
        }

        * The specification with that one axis taken off, and the specification
        * with nothing on it at all.
        local undobase "`vbase'"
        if ("`lastf'"!="") {
            foreach f of local FL {
                if ("`f'"=="`lastf'") continue
                if (`"``f''"'!="") local undobase `"`undobase' `f'(``f'')"'
            }
            if ("`lastf'"!="master" & "`master'"!="")         local undobase "`undobase' master"
            if ("`lastf'"!="adaptation" & "`adaptation'"!="") local undobase "`undobase' adaptation"
        }
        local nfilters 0
        foreach f of local FL {
            if (`"``f''"'!="") local ++nfilters
        }
        if ("`master'"!="")     local ++nfilters
        if ("`adaptation'"!="") local ++nfilters

        local W = cond(`_deep', 136, 104)
        noi di ""
        noi di as text "  Library: " as result "`root'"

        * HOW OLD IS THIS ANSWER. The catalogue is reused rather than rebuilt,
        * which is what makes the command usable on a network library at all --
        * but a reused answer that does not say when it was taken is a silently
        * stale one, and silent staleness is worse than slow. Stating the age
        * turns the reuse into something the reader can judge, and gives them
        * the one word that refreshes it.
        * Derived here, not stored, so the number is true when it is READ.
        * Held as an integer it froze: a session open across midnight kept
        * reporting the age the catalogue had when it was first loaded.
        local _age ""
        if ("${dtlb_list_stamp}"!="") {
            local _sd = date(substr("${dtlb_list_stamp}", 1, 10), "YMD")
            if (`_sd'<.) local _age = date("`c(current_date)'", "DMY") - `_sd'
        }
        if ("`_age'"!="") {
            * Carrying the library (#231): bare, the link rescanned ${datalib}
            * whatever library the table showed.
            local _rsc "datalib list, rescan"
            if (`"`root'"'!=`"${datalib}"') local _rsc "datalib list, library(`root') rescan"
            local _rs `"{stata "`_rsc'":rescan}"'
            * "JUST SCANNED" ONLY ON THE CALL THAT SCANNED (#237). It was read
            * from $dtlb_list_src, which a scan sets for the session, so after
            * one scan -- by this command or by -datalib browse- -- every later
            * listing said "just scanned", the age above was never shown, and
            * neither was the rescan link. A local set by this call's walk
            * cannot outlive the call.
            if (`_justscanned') {
                noi di as text "  Inventory: " as result "just scanned"
            }
            else if (`_age'==0) {
                noi di as text "  Inventory: " as result "scanned today" ///
                    as text "  --  " `"`_rs'"' as text " to rebuild the catalogue"
            }
            else if (`_age'==1) {
                noi di as text "  Inventory: " as result "1 day old" ///
                    as text "  --  " `"`_rs'"' as text " to rebuild the catalogue"
            }
            else {
                noi di as text "  Inventory: " as result "`_age' days old" ///
                    as text "  --  " `"`_rs'"' as text " to rebuild the catalogue"
            }
            * Said plainly rather than buried: a catalogue served because the
            * library could not be reached describes an archive nobody has
            * looked at this session.
            if (strpos("${dtlb_list_src}", "not reachable")>0) {
                noi di as text "             the library itself was not reachable; this is a local copy"
            }
            else if (strpos("${dtlb_list_src}", "holds no catalogue")>0) {
                noi di as text "             from your own copy; the library has no shared catalogue yet"
            }
            else if (strpos("${dtlb_list_src}", "library copy refused")>0) {
                noi di as text "             from your own copy; the library's catalogue does not match its sidecar"
            }
            else if (strpos("${dtlb_list_src}", "local mirror refused")>0) {
                noi di as text "             from the library's copy; your own copy does not match its sidecar"
            }
            * The copy was proved by the library's id or network address, and
            * was scanned under another name for it (a moved library, or one
            * mapped under another letter). Said so the reader knows the rows
            * were matched by identity rather than by the root they typed.
            local _sa = strpos(`"${dtlb_list_src}"', "scanned as ")
            if (`_sa'>0) {
                local _sas = substr(`"${dtlb_list_src}"', `_sa'+11, .)
                local _sas = substr(`"`_sas'"', 1, strlen(`"`_sas'"')-1)
                noi di as text "             scanned when the library was reached as " as result `"`_sas'"'
            }
        }
        * HOW BIG IS THE THING BEING FILTERED. The footer counts what MATCHED;
        * without this line a filtered view gives no sense of what it was drawn
        * from, so "20 of 12" and "20 of 12" read alike whether the library holds
        * 12 vintages or 1,200.
        noi di as text "  Catalogue: " as result "`nall'" as text " vintages in " ///
            as result "`nall_s'" as text " surveys"
        if (`"`said'"'!="") {
            * THE BUTTON NAMES WHAT IT REMOVES. In the table a value is a
            * link that ADDS its filter; an unlabelled control on this line
            * would look the same and do the opposite, so it says which axis
            * it takes off. -clear- appears only with something left to clear
            * after the undo, or it would duplicate the button beside it.
            * ONE GENERIC LABEL. It can be generic because the line above is
            * ordered by when each filter was added, so "the last filter" is
            * the one the reader can see at the end of it. Naming the axis was
            * the earlier answer to an ambiguity that ordering removes at the
            * source.
            local ubtn ""
            if ("`lastf'"!="") {
                _dl_slink, cmd(`"`undobase'"') label([remove last filter])
                local ubtn `"   `s(link)'"'
            }
            local cbtn ""
            if (`nfilters' > 1) {
                _dl_slink, cmd(`"`vbase'"') label([clear all])
                local cbtn `"  `s(link)'"'
            }
            noi di as text "  Filtered by:" as result `"`said'"' as text `"`ubtn'`cbtn'"'
            * WHAT THE FILTERS LEFT, next to what they were applied to. The
            * footer carries the same pair, but the footer is where paging
            * lives; the reader deciding whether a filter did what they meant
            * is looking here, and "729 of 749" is the whole answer.
            noi di as text "  Matching:  " as result "`nfil'" as text ///
                " vintages in " as result "`nfil_s'" as text " surveys"
        }
        noi di as text "  {hline `W'}"

        if (`nrows'==0) {
            noi di as text "  Nothing matches" as result `"`said'"' as text "."
            noi di as text "    " `"{stata "datalib list":datalib list}"' as text " lists the whole library."
            noi di as text "  {hline `W'}"
            return local n = 0
            return local root "`root'"
            exit
        }

        if ("`adaptation'"!="") local bdrill "`bdrill' adaptation"

        * A base pointing at the VINTAGES table, for the product row's version
        * count to open. Country, year and survey are left out and supplied per
        * row: naming them twice is rc 198 on the click.
        local bvint `"datalib list, vintages`_tail'"'
        local bprod `"datalib list, products`_tail'"'
        foreach f of local FL {
            if ("`f'"=="countrycode" | "`f'"=="year" | "`f'"=="surveycode") continue
            if (`"``f''"'!="") {
                local bvint `"`bvint' `f'(``f'')"'
                local bprod `"`bprod' `f'(``f'')"'
            }
        }
        if ("`master'"!="") {
            local bvint "`bvint' master"
            local bprod "`bprod' master"
        }
        if ("`adaptation'"!="") {
            local bvint "`bvint' adaptation"
            local bprod "`bprod' adaptation"
        }
        if (!`_deep') {
            noi di as text "  ctry" _col(9) "country" _col(41) "region" _col(50) "income" ///
                _col(59) "unicef" _col(70) "surveys" _col(80) "vintages" _col(92) "latest"
            noi di as text "  {hline `W'}"
            forvalues i = `lo'/`hi' {
                frame dtlb_list {
                    local c  = country[`i']
                    local nm = _name[`i']
                    local rg = _reg[`i']
                    local ic = _inc[`i']
                    local ur = _ureg[`i']
                    local ns = surveys[`i']
                    local nv = vintages[`i']
                    local ly = latest[`i']
                }
                * The code is the link, not the name: a name may be empty for an
                * unregistered country and an empty link is unclickable.
                * TRUNCATE BEFORE DISPLAYING, and not with `=substr(...)'.
                * Inline evaluation stops at the first closing quote it meets,
                * and a country name can contain one -- Cote d'Ivoire, Lao
                * People's Democratic Republic, Democratic People's Republic
                * of Korea are all in the shipped registry. The nested plain
                * quotes around `nm' made it worse. Measured: the row printed
                * as "CIV   Ivoire" and the command died r(132), having already
                * drawn every country alphabetically before it.
                local nmshort = substr(`"`nm'"', 1, 30)
                * An EMPTY cell is left unlinked. A registry gap prints nothing,
                * and a link with no visible text cannot be clicked -- it just
                * makes the row look damaged.
                local lrg "`rg'"
                local lic "`ic'"
                local lur "`ur'"
                if ("`rg'"!="") {
                    _dl_slink, cmd(`"`bx_region' region(`rg')"') label(`"`rg'"')
                    local lrg `"`s(link)'"'
                }
                if ("`ic'"!="") {
                    _dl_slink, cmd(`"`bx_income' income(`ic')"') label(`"`ic'"')
                    local lic `"`s(link)'"'
                }
                if ("`ur'"!="") {
                    _dl_slink, cmd(`"`bx_unicefregion' unicefregion(`ur')"') label(`"`ur'"')
                    local lur `"`s(link)'"'
                }
                _dl_slink, cmd(`"`bdrill' countrycode(`c')"') label(`"`c'"')
                local lcc `"`s(link)'"'
                noi di as text "  " `"`lcc'"' ///
                    _col(9) as result `"`nmshort'"' ///
                    _col(41) as text `"`lrg'"' _col(50) `"`lic'"' _col(59) `"`lur'"' ///
                    _col(70) as result %7.0f `ns' _col(80) %8.0f `nv' _col(92) %6.0f `ly'
            }
        }
        else {
            * The three deep tables share every column up to the survey name
            * and differ only in what they say about what lies below it: the
            * survey table counts products and vintages, the product table
            * names the kind and counts versions, the vintage table identifies
            * the deposit itself.
            if ("`survey'"!="") {
                noi di as text "  ctry" _col(8) "country" _col(29) "reg" _col(33) "unicef" ///
                    _col(40) "year" _col(45) "survey" _col(54) "name" ///
                    _col(85) "products" _col(96) "vintages"
            }
            else if ("`products'"!="") {
                noi di as text "  ctry" _col(8) "country" _col(29) "reg" _col(33) "unicef" ///
                    _col(40) "year" _col(45) "survey" _col(54) "name" _col(85) "kind" ///
                    _col(96) "vers" _col(101) "idno"
            }
            else {
                noi di as text "  ctry" _col(8) "country" _col(29) "reg" _col(33) "unicef" ///
                    _col(40) "year" _col(45) "survey" _col(54) "name" _col(85) "kind" ///
                    _col(96) "idno"
            }
            noi di as text "  {hline `W'}"
            forvalues i = `lo'/`hi' {
                frame dtlb_list {
                    local c  = country[`i']
                    local rg = _reg[`i']
                    local ur = _ureg[`i']
                    local cn = _name[`i']
                    local yr = year[`i']
                    local sv = survey[`i']
                    local kd = kind[`i']
                    local vm = version[`i']
                    local va = aversion[`i']
                    local cl = adaptation[`i']
                    * Each table carries its own count, and only its own.
                    local nver  = 1
                    local nprod = 1
                    local nvint = 1
                    if ("`products'"!="") local nver  = _nver[`i']
                    if ("`survey'"!="") {
                        local nprod = _nprod[`i']
                        local nvint = _nvint[`i']
                    }
                }
                * The survey NAME, conditioned by country. __dtlb_regname
                * refuses a bare survey code on purpose -- LFS is not one
                * survey, and one country's title printed over another's data
                * is worse than no title -- so the country goes in too.
                local svname ""
                capture __dtlb_regname, kind(survey) code("`sv'") country("`c'")
                if (_rc==0) local svname `"`r(name)'"'
                local svname = substr(`"`svname'"', 1, 30)
                * version/aversion are ALREADY "v01" in the frame (str3).
                * The first draft ran them back through real() to re-pad them
                * and got "v." for every row, which collapsed the two masters
                * of XAA_2015_XHS onto one identifier -- measured.
                local vmlab "`vm'"
                if ("`kd'"=="master") {
                    local idno "`c'_`yr'_`sv'_`vmlab'_M"
                    local scmd "datalib study, country(`c') year(`yr') survey(`sv') vm(`vmlab') library(`root')"
                }
                else {
                    local valab "`va'"
                    local idno "`c'_`yr'_`sv'_`vmlab'_M_`valab'_A_`cl'"
                    local scmd "datalib study, country(`c') year(`yr') survey(`sv') vm(`vmlab') va(`valab') collection(`cl') library(`root')"
                }
                * Same rule as the country table: each cell that names a
                * filter value narrows to it, carrying whatever else is set.
                * ------------------------------------------------------------
                * THE 825-CHARACTER CEILING.
                *
                * -display- stops interpreting SMCL once the source of one line
                * passes 825 characters, and emits the remainder as literal
                * text: the reader sees {stata "datalib study, ...":IDNO} where
                * the identifier should be. Measured exactly, by walking the
                * length one character at a time -- 825 renders, 826 does not.
                *
                * A filtered product row was 1,089, because every cell carries
                * a link and every link repeats the library and the other
                * active filters. Eight links at ~110 characters is the whole
                * budget on its own.
                *
                * TWO THINGS BUY IT BACK, in this order:
                *
                *   1. A cell whose axis is ALREADY filtered to exactly its own
                *      value is a link that changes nothing when clicked. Those
                *      are the cells a reader drilled through to get here, so
                *      the common case pays for itself.
                *   2. If that is not enough, the remaining filter links go and
                *      the two ACTIONS stay -- the version count and the study
                *      identifier. Convenience gives way before function.
                * ------------------------------------------------------------
                _dl_slink, cmd(`"`bx_countrycode' countrycode(`c')"') label(`"`c'"')
                local lc `"`s(link)'"'
                if (`"`countrycode'"'=="`c'") local lc "`c'"
                * THE NAME IS NOT A LINK; the code beside it already is. Two
                * links one space apart, doing the same thing, is two ways to
                * misclick and no extra reach.
                *
                * TRUNCATE WITH A PLAIN ASSIGNMENT, never an inline evaluation.
                * Inline evaluation stops at the first closing quote it meets,
                * and a country name can contain one -- Cote d'Ivoire and Lao
                * People's Democratic Republic are both in the shipped
                * registry. That cost a day the first time, in the country
                * table, and this is the same column read a different way.
                local cnm = substr(`"`cn'"', 1, 20)
                local lrg "`rg'"
                if ("`rg'"!="" & `"`region'"'!="`rg'") {
                    _dl_slink, cmd(`"`bx_region' region(`rg')"') label(`"`rg'"')
                    local lrg `"`s(link)'"'
                }
                local lur "`ur'"
                if ("`ur'"!="" & `"`unicefregion'"'!="`ur'") {
                    _dl_slink, cmd(`"`bx_unicefregion' unicefregion(`ur')"') label(`"`ur'"')
                    local lur `"`s(link)'"'
                }
                local lyr "`yr'"
                if (`"`year'"'!="`yr'") {
                    _dl_slink, cmd(`"`bx_year' year(`yr')"') label(`"`yr'"')
                    local lyr `"`s(link)'"'
                }
                local lsv "`sv'"
                if (`"`surveycode'"'!="`sv'") {
                    _dl_slink, cmd(`"`bx_surveycode' surveycode(`sv')"') label(`"`sv'"')
                    local lsv `"`s(link)'"'
                }
                local lkd "`kd'"
                if (lower(`"`kind'"')!="`kd'") {
                    _dl_slink, cmd(`"`bx_kind' kind(`kd')"') label(`"`kd'"')
                    local lkd `"`s(link)'"'
                }
                * EVERY COUNT IS A DOOR TO THE LEVEL BELOW IT. The survey
                * table's two counts open the product and vintage tables for
                * that survey; the product table's version count opens the
                * vintage table. In the vintage table there is nothing left to
                * open -- you are already looking at every version -- so there
                * the identifier links straight to the study.
                * BUILT ONLY WHERE THEY ARE SHOWN. Building all three in every
                * view was harmless on screen and wrong in the measurement
                * below: three unused links, ~95 characters each, pushed a
                * 743-character vintage row over the 780 budget and stripped
                * every filter link off a row that had room for them.
                local lprod ""
                local lvint ""
                local lver  ""
                if ("`survey'"!="") {
                    _dl_slink, cmd(`"`bprod' countrycode(`c') year(`yr') surveycode(`sv')"') label(`"`nprod'"')
                    local lprod `"`s(link)'"'
                    _dl_slink, cmd(`"`bvint' countrycode(`c') year(`yr') surveycode(`sv')"') label(`"`nvint'"')
                    local lvint `"`s(link)'"'
                }
                else if ("`products'"!="") {
                    _dl_slink, cmd(`"`bvint' countrycode(`c') year(`yr') surveycode(`sv')"') label(`"`nver'"')
                    local lver `"`s(link)'"'
                }
                _dl_slink, cmd(`"`scmd'"') label(`"`idno'"')
                local lidno `"`s(link)'"'

                * THE BACKSTOP. Everything above is an estimate of what will
                * fit; this measures it. 780 rather than 825 leaves room for
                * the column directives and the leading spaces, which are part
                * of the same line and count against the same budget.
                *
                * A row over budget loses its filter links and keeps its two
                * actions. It never loses the ACTION links: a row that cannot
                * open the study it names would be worse than one that cannot
                * be filtered from.
                * Concatenated once and measured once. A sum of length() calls
                * spread over -///- continuations is rc 198, invalid syntax --
                * measured, and it took the whole table with it.
                local _row `"`lc'`lrg'`lur'`lyr'`lsv'`lkd'`lprod'`lvint'`lver'`lidno'`cnm'`svname'"'
                local _src = length(`"`_row'"') + 60
                if (`_src' > 780) {
                    local lc  "`c'"
                    local lrg "`rg'"
                    local lur "`ur'"
                    local lyr "`yr'"
                    local lsv "`sv'"
                    local lkd "`kd'"
                }

                * COUNTS SIT UNDER THE MIDDLE OF THEIR HEADING, by positioning
                * the cell rather than padding it: a padded label would make
                * the surrounding blanks part of the link, and a clickable
                * space is a thing a reader hits by accident. _col() takes an
                * expression, so the centre is just arithmetic on the width of
                * the number.
                local _cprod = 85 + int((8 - length("`nprod'"))/2)
                local _cvint = 96 + int((8 - length("`nvint'"))/2)
                local _cver  = 96 + int((4 - length("`nver'"))/2)
                if ("`survey'"!="") {
                    noi di as text "  " `"`lc'"' _col(8) as result `"`cnm'"' ///
                        _col(29) as text `"`lrg'"' _col(33) `"`lur'"' ///
                        _col(40) `"`lyr'"' _col(45) `"`lsv'"' ///
                        _col(54) as result `"`svname'"' ///
                        _col(`_cprod') as text `"`lprod'"' _col(`_cvint') `"`lvint'"'
                }
                else if ("`products'"!="") {
                    noi di as text "  " `"`lc'"' _col(8) as result `"`cnm'"' ///
                        _col(29) as text `"`lrg'"' _col(33) `"`lur'"' ///
                        _col(40) `"`lyr'"' _col(45) `"`lsv'"' ///
                        _col(54) as result `"`svname'"' _col(85) as text `"`lkd'"' ///
                        _col(`_cver') `"`lver'"' _col(101) `"`lidno'"'
                }
                else {
                    noi di as text "  " `"`lc'"' _col(8) as result `"`cnm'"' ///
                        _col(29) as text `"`lrg'"' _col(33) `"`lur'"' ///
                        _col(40) `"`lyr'"' _col(45) `"`lsv'"' ///
                        _col(54) as result `"`svname'"' _col(85) as text `"`lkd'"' ///
                        _col(96) `"`lidno'"'
                }
            }
        }

        noi di as text "  {hline `W'}"

        * ---- the navigation bar, as nada writes one ------------------------
        * The bar counts the ROWS OF THIS TABLE, whose unit differs by view --
        * countries in one, vintages in the other. The two catalogue-level
        * numbers are stated alongside it so a filtered view says how much of
        * the library it is showing, in both senses, without the reader having
        * to run a second command to find out.
        * The rows are counted in their own unit, and the catalogue pair is
        * stated beside them -- except on the vintage table, where the rows
        * ARE vintages and the pair would name the unit twice.
        local bar "  `lo'-`hi' of `nrows' `units'"
        if ("`vintages'"!="")    local bar "`bar' in `nfil_s' surveys"
        else if ("`survey'"!="") local bar "`bar'   `nfil' vintages"
        else                     local bar "`bar'   `nfil' vintages in `nfil_s' surveys"
        if (`npages' > 1) {
            local prevpage = max(1, `page' - 1)
            local nextpage = min(`npages', `page' + 1)
            local opts `"`said'"'
            * The page link must name the table it is paging, or [Next] lands
            * on a different one -- four views make that a real hazard rather
            * than a theoretical one.
            local base "datalib list"
            if ("`vintages'"!="")      local base "`base', vintages"
            else if ("`products'"!="") local base "`base', products"
            else if ("`survey'"!="")   local base "`base', survey"
            else                       local base "`base',"
            local base "`base' limit(`limit') library(`root')"
            * EVERY filter, not some of them. A page link that carries only
            * part of the specification silently WIDENS the result on the way
            * to page 2: year(2015) paged to a list of every year, looking
            * like data rather than like a lost option. nada names this same
            * defect for its own links. The filters nest, so the link that
            * moves between pages has to carry the whole nest.
            foreach f in countrycode surveycode year vintage kind ///
                         region income unicefregion {
                if (`"``f''"'!="") local base `"`base' `f'(``f'')"'
            }
            if ("`master'"!="")     local base "`base' master"
            if ("`adaptation'"!="") local base "`base' adaptation"

            local prev_link "[Prev]"
            if (`page' > 1) {
                _dl_slink, cmd(`"`base' page(`prevpage')"') label([Prev])
                local prev_link `"`s(link)'"'
            }
            local next_link "[Next]"
            if (`page' < `npages') {
                _dl_slink, cmd(`"`base' page(`nextpage')"') label([Next])
                local next_link `"`s(link)'"'
            }

            * A WINDOW OF PAGE NUMBERS, not the whole range and not just the
            * current one. 38 pages cannot all be listed and printing only
            * "Page 1/38" gives a reader nothing to aim at. Same shape nada
            * already draws (nada.ado, the list footer): both ends, a window
            * around where you are, and ".." for the gaps.
            local plist ""
            local lo = max(1, `page' - 2)
            local hi = min(`npages', `page' + 2)
            forvalues pp = 1/`npages' {
                local show = 0
                if (`npages' <= 12)                    local show = 1
                else if (`pp' <= 2 | `pp' > `npages'-2) local show = 1
                else if (`pp' >= `lo' & `pp' <= `hi')   local show = 1
                if (`show') {
                    if (`pp' == `page') local plist `"`plist' [`pp']"'
                    else {
                        _dl_slink, cmd(`"`base' page(`pp')"') label([`pp'])
                        local plist `"`plist' `s(link)'"'
                    }
                }
                else if (`pp' == 3 & `lo' > 3)                    local plist `"`plist' .."'
                else if (`pp' == `hi'+1 & `hi' < `npages'-2)      local plist `"`plist' .."'
            }
            noi di in smcl as text ///
                `"`bar'   `prev_link' {res}Page `page'/`npages'{txt} `next_link'  `plist'"'
        }
        else {
            noi di as text "`bar'"
        }

        if (`unclassified' > 0) {
            noi di as text "  " as result "`unclassified'" ///
                as text " row(s) could not be filtered: no registry entry for the country code."
        }

        * COVERAGE, STATED. Measured 2026-08-20: countries.yaml carries 24
        * entries and a real archive holds 104 countries, so these two columns
        * are empty for most rows of most libraries. Printing the ratio turns
        * that from "the feature looks broken" into "the registry needs
        * entries", which is the actionable version and the one a curator can
        * do something about. Same argument as the empty fields in study.
        if ("`survey'"=="") & (`nreg_missing' > 0) {
            noi di as text "  region/income known for " ///
                as result "`=`nrows' - `nreg_missing''" as text " of " ///
                as result "`nrows'" as text " countries" ///
                " -- the rest are not in the shipped registry" ///
                " ({help datalib_list##registry:why})"
        }
        if ("`all'"=="") & (`nrows' > `limit') {
            noi di as text "  limit(#) per page  --  " ///
                `"{stata "`=cond("`survey'"!="", "datalib list, survey all", "datalib list, all")'":all}"' ///
                as text " lists every `unit' at once"
        }

        return local n        = `nrows'
        return local n_shown  = `hi' - `lo' + 1
        return local page     = `page'
        return local n_pages  = `npages'
        return local view     = cond("`vintages'"!="", "vintages",  ///
                                cond("`products'"!="", "products", ///
                                cond("`survey'"!="", "survey", "country")))
        return local root     "`root'"
        return local filtered = trim(`"`said'"')
        return local unclassified = `unclassified'
        return local n_unregistered = `nreg_missing'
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
