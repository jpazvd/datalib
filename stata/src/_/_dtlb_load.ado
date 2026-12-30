*******************************************************
* _dtlb_load: Data Loading and Processing Utility (formerly _dlw)
* Author: Joao Pedro Azevedo
* Co-author: Minh Cong Nguyen (World Bank)
*! Version: 2.4.0       Date: 2026-12-29  the data says which library it came from: root, relpath, library id
* Version: 2.3.0       Date: 2026-12-17  a load that finds nothing to open lists the .dta files there (#245)
* Version: 2.3.0       Date: 2026-12-17  doc and programs list the files of their sub-folders too (#242)
* Version: 2.2.1       Date: 2026-12-14  a vintage deposited without a module loads (#201)
* Version: 2.2.0       Date: 2026-12-13  the _dlw alias is removed
* Version: 2.1.0       Date: 2026-12-12
* Description: 
* This program is designed to facilitate the loading, processing, and 
* merging of survey data modules across different countries and years. 
* The utility provides options to select specific surveys, modules, 
* and collections, with default settings for common use cases.
*******************************************************

capture program drop _dtlb_load
program define _dtlb_load, rclass

    version 15

    syntax  [varlist]                      ///
            [in] [if]                      ///
            [,                             ///
                country(string)            ///
                year(string)               ///
                survey(string)             ///
                MODule(string)             ///
                NOWARNing                  ///
                filename(string)           ///
                MASter			           ///
                adaptation                 ///
                LATest                     ///
                collection(string)         ///
                harmonization(string)      ///
                va(string)                 ///
                vm(string)                 ///
                DEBUG                      ///
                data                       ///   
                doc                        ///
                programs                   ///
                NOMerge                    ///
                cross(string)              ///
                WRK                        ///
                clear                      ///
            ]

    quietly {

        *---------------------------------------------------------------------
        * The package version, read ONCE and FIRST.
        *
        * -findfile- is rclass: it sets r(fn) and in doing so CLEARS r().
        * Read next to the char that consumes it -- which is what the first
        * version of this did -- it wiped the merge-plan returns that
        * _dtlb_mergeplan had just accumulated for -return add-, and DET-10i
        * went red on r(mergeplan). So it happens here, before anything this
        * program returns exists to be destroyed.
        *
        * Read rather than typed: the value was hardcoded "1.5.0" and stayed
        * there through four releases, so datalib_whence reported a version
        * that had not been current since 1.5.0. A provenance stamp that lies
        * is worse than none.
        *---------------------------------------------------------------------
        local _dtlb_pkgver "unknown"
        capture findfile datalib.ado
        if (_rc==0) {
            local _pvfile `"`r(fn)'"'
            tempname _pvh
            local _pvline ""
            capture file open `_pvh' using `"`_pvfile'"', read text
            if (_rc==0) {
                file read `_pvh' _pvline
                while (r(eof)==0) {
                    if (regexm(`"`macval(_pvline)'"', "^\*! *v?([0-9]+\.[0-9]+\.[0-9]+)")) {
                        local _dtlb_pkgver = regexs(1)
                        continue, break
                    }
                    file read `_pvh' _pvline
                }
                file close `_pvh'
            }
        }

        /** 
        * Flow Control 
        */

        * -master- now MEANS something, where it used to be refused outright
        * ("Option master not currently supported").
        *
        * It was always redundant as a selector -- master is the default -- so
        * refusing it cost nothing and it sat documented but dead. The
        * adaptation fallback below gives it a job: it is the way to say "a
        * master, or nothing", turning a silent substitution into an error for
        * callers that cannot use a harmonized file.
        *
        * With an adaptation named too, the request contradicts itself, and
        * guessing which half was meant is exactly what this package does not
        * do.
        if ("`master'"!="") & (("`adaptation'"!="") | ("`collection'"!="") | ("`harmonization'"!="")) {
            di as err `"{p}{bf:master} asks for the master vintage and {bf:adaptation}/{bf:collection()} asks for a harmonized one. Name one.{p_end}"'
            exit 198
        }

        * Check if country is specified
        if ("`country'" == "") {
            di as err "Country needs to be specified."
            exit 198
        }

        * Set year to latest if not specified
        if ("`year'" == "") {
            di in y "Year not specified. Latest available survey will be used."
            local latest latest
        }

        * Ensure the datalib path is set
        if ("${datalib}" == "") {
            di as err "Path to datalib needs to be specified. Global datalib needs to be defined."
            exit 198
        }

        * The library's id, read here, before anything this program returns
        * exists: __dtlb_libdir is rclass, and a call placed later would wipe
        * the r() that -return add- adopts (see the version read above). The
        * id is what names this library on every machine; the root as typed
        * names it only on this one. A library without one stamps none.
        local _dtlb_libid ""
        capture __dtlb_libdir, root("${datalib}")
        if (_rc==0) local _dtlb_libid `"`r(id)'"'

        * Set default collection to 'HLT' if not specified
        if ("`collection'" != "") & ("`adaptation'" == "") {
            local adaptation "adaptation"
        }
        
        * Set default collection to 'HLT' if not specified
        if ("`collection'" == "") & ("`adaptation'" != "") {
            local collection "HLT"
        }
        local clct "`collection'"

        * Supported modules and sort keys by collection
        * HLT's MODULE LIST is no longer typed here (v1.14.0): it is the one the
        * collection registry ships (collections.yml, read by _dtlb_modspec),
        * applied below once the vintage folder is known, as the R and Python
        * legs do. An undeclared HLT adaptation is joined on the registry keys
        * by _dtlb_mergeplan, collection(); these sort keys serve only the
        * legacy row-order path, which such a vintage no longer reaches.
        if ("`clct'"=="HLT") {
            local sort_household_hhmembers "svy_id household_id"
            local sort_adult_children "svy_id household_id line_number"
        }
        * Brazilian PNAD
        if ("`clct'"=="DTZ") & ("`survey'"=="PNAD") {
            local allmodule "household hhmembers adult children "
            local sort_household_hhmembers "svy_id household_id"
            local sort_adult_children "svy_id household_id line_number"
        }
        
        * Brazilian PNADC
        if ("`clct'"=="DTZ") & ("`survey'"=="PNADC") {
            local allmodule "household hhmembers adult children "
            local sort_household_hhmembers "svy_id household_id"
            local sort_adult_children "svy_id household_id line_number"
        }
        * What the CALLER asked for, before a collection's default list fills
        * module() in: the module-less vintage below (#201) is read only when
        * nobody named a module, as in load.py and load_engine.R.
        local _usermod `"`module'"'

        * Select all modules if none specified
        if ("`module'"=="") {
            local module "`allmodule'"
        }

        * Count the number of modules selected
        local cntmod = wordcount("`module'")

        * Enable noisy output for debugging if requested
        if ("`debug'"!="") {
            local noi noisily
        }

        ******************************************
        * Folder Navigation and Data Selection
        ******************************************

        * List available country folders in datalib
        local list : dir "${datalib}/" dirs "*"
        * Drop machinery before the list is shown or matched against: the
        * catalogue cache is a dot-directory at the library root, and a
        * leading dot is never a country code.
        local _keep ""
        foreach _d of local list {
            if (substr(`"`_d'"', 1, 1)!=".") local _keep `"`_keep' `"`_d'"'"'
        }
        local list `"`_keep'"'
        `noi' di `"`list'"'

        * List available survey folders for the selected country
        local list : dir "${datalib}/" dirs "`country'"
        `noi' di "ctry: `"`list'"'"

        * Verify if the selected country exists
        cap: local ctrycheck = match(upper(`list'),"*`country'*")
        if _rc!=0 {
            local ctrycheck = 0
        }

        * If country is valid, list survey folders
        if (`ctrycheck'==1) {

            local list : dir "${datalib}/`country'" dirs "*`survey'*"
            `noi' di "Survey folders: `"`list'"'"

            * Handle cases where the survey is not specified or not available
            if ("`survey'"!="" & `"`list'"'==`""') {
                di as err "`survey' for `country' not available. Please select an eligible survey."
                exit 198
            }

            * Default to the latest available survey if not specified
            if ("`survey'"=="") {
                local list = word(`"`list'"',-1)
                local survey = word(subinstr(`list',"_"," ",.),3)
            }

            * Extract the latest year if not specified
            if ("`year'"=="") {
                foreach folders in `list' {
                    local yr = word(subinstr("`folders'","_"," ",.),2)
                    local year "`year' `yr'"
                }

                `noi' di "`year'"

                if ("`latest'" == "latest") {
                    local year = word("`year'",-1)
                }
            }

            * Construct the file name
            local ctry "`country'"
            local svy "`survey'"

            *-------------------------------------------------------------------
            * Vintage resolution: default to the LATEST, and say so.
            *
            * Before this, vm() had no default anywhere in this file. Omitting it
            * built a path with an empty vintage slot --
            * `ctry'_`year'_`svy'__M -- which could only ever fail with a bare
            * "file not found", naming a directory that never existed rather than
            * the omission that caused it.
            *
            * Defaulting to the latest is the safe direction for an archive whose
            * whole point is versioned deliveries: a caller who does not name a
            * vintage wants the current one, not the first one ever published.
            * But it is a CHOICE MADE ON THE USER'S BEHALF, so it is announced.
            * Silence here would mean a do-file's meaning changes the day someone
            * deposits v03 -- the reader of that do-file should be able to see,
            * in the log, which delivery the numbers came from.
            *
            * Normalisation is applied whether or not the value was defaulted:
            * _dtlb_idno accepts 1, 01, v01 and V01, and a user who learned that
            * form there is entitled to use it here. Without this, vm(01) built
            * `..._01_M' against a folder named `..._v01_m' and failed.
            *-------------------------------------------------------------------
            *-------------------------------------------------------------------
            * The WORKING vintage, vWRK.
            *
            * A vintage folder named `..._vWRK_M' is the WORKING vintage: the
            * delivery as it stands BEFORE a public release. It is a real stage
            * of the archive's lifecycle, not a scratch directory -- the copy
            * being assembled, checked and corrected until it is numbered and
            * published as vNN. Two rules, and the asymmetry between them is the
            * point.
            *
            *   - It WINS THE DEFAULT. Asking for no particular vintage while a
            *     working copy exists almost always means you want the working
            *     copy; that is why you made one.
            *   - It does NOT override an EXPLICIT vm(). A do-file that pins
            *     vm(01) is making a reproducibility claim, and silently handing
            *     it work in progress would break the one promise this archive
            *     exists to keep -- that an analysis can name the exact data it
            *     ran on. Pass -wrk- to override deliberately.
            *
            * Either way it is announced, and more loudly than the numbered
            * default: numbers in a log that came from a working copy should
            * never be mistaken for numbers from a delivery.
            *-------------------------------------------------------------------
            local wrkdir "${datalib}/`ctry'/`ctry'_`year'_`svy'/`ctry'_`year'_`svy'_vWRK_M"
            mata: st_local("haswrk", strofreal(direxists(st_local("wrkdir"))))

            if ("`wrk'"!="") {
                if ("`haswrk'"!="1") {
                    di as err `"{p}No working vintage at: `wrkdir'{p_end}"'
                    di as err `"{p}{bf:wrk} asks for {bf:vWRK} specifically. Drop it to load a published vintage, or deposit a working copy first.{p_end}"'
                    exit 601
                }
                if ("`vm'"!="") {
                    noi di as text `"{p}Note: {bf:wrk} overrides {bf:vm(`vm')}.{p_end}"'
                }
                local vm "vWRK"
                local vmsrc "wrk-forced"
            }

            * Scan the survey folder once when EITHER vintage was left to us.
            * The lists are wanted twice over: to resolve the default, and to
            * report what else was on offer.
            local mvlist ""
            local avlist ""
            if ("`vm'"=="") | ("`va'"=="") {
                capture _dtlb_svycheck, path("${datalib}/`ctry'/`ctry'_`year'_`svy'/")
                local mvlist "`r(mastervintages)'"
                local avlist "`r(adaptationvintages)'"
                * The adaptation FOLDERS, kept so the menu can be narrowed to
                * one master and one collection below without a second scan.
                local mafiles "`r(masteradaptfiles)'"
                if (`"`mvlist'"'==".") local mvlist ""
                if (`"`avlist'"'==".") local avlist ""
                if (`"`mafiles'"'==".") local mafiles ""
                * _dtlb_svycheck DOES enumerate the working vintage -- it walks
                * the folder names, and Windows -dir- lowercases, so it comes
                * back as "vwrk". Appending unconditionally listed it twice
                * ("v01 v02 vwrk vWRK"). Normalise the spelling instead, and only
                * append when the scan genuinely missed it.
                local mvnorm ""
                local sawwrk 0
                foreach _v of local mvlist {
                    if (lower("`_v'")=="vwrk") {
                        local mvnorm "`mvnorm' vWRK"
                        local sawwrk 1
                    }
                    else local mvnorm "`mvnorm' `_v'"
                }
                local mvlist = trim("`mvnorm'")
                if ("`haswrk'"=="1") & (`sawwrk'==0) local mvlist = trim("`mvlist' vWRK")
            }

            local vmauto 0
            if ("`vm'"!="") & ("`vmsrc'"=="") local vmsrc "explicit"
            if ("`vm'"=="") {
                if ("`haswrk'"=="1") {
                    local vm "vWRK"
                    local vmauto 1
                    local vmsrc "wrk-default"
                }
                else if (`"`mvlist'"'!="") {
                    local vm = word("`mvlist'", -1)
                    local vmauto 1
                    local vmsrc "latest"
                }
            }

            * If resolution found NOTHING, stop here. Falling through with an
            * empty vm() rebuilds `<ccc>_<yyyy>_<ssss>__M' -- the exact empty
            * vintage slot this whole block exists to eliminate -- and the user
            * gets a bare "file not found" naming a directory that never
            * existed. The failure is that no vintage could be resolved, so say
            * that, and name what was looked at.
            *---------------------------------------------------------------
            * NO MASTER. Before failing, look for adaptations.
            *
            * An adaptation folder carries its parent master's number
            * (..._vNN_M_vMM_A_HHHH), so a survey can hold harmonized
            * deliveries with no bare ..._vNN_M beside them -- an archive that
            * received only the harmonized product. Refusing to load it, when
            * exactly one thing is unambiguously there, is unhelpful.
            *
            * THREE GUARDS, and each is a decision rather than a convenience:
            *
            * 1. -master- explicitly requested: this is an ERROR, never a
            *    substitution. An explicit request that cannot be honoured must
            *    not be silently answered with a different object.
            *
            * 2. More than one collection: STOP and list them. Adaptations are
            *    keyed (master, adaptation, collection) and there is no order
            *    ACROSS collections -- "latest" between an HCL and an HLT is not
            *    a fact, and any tiebreak here would be this package inventing a
            *    preference between harmonizations it is supposed to be neutral
            *    about.
            *
            * 3. Exactly one collection: load its latest, and SAY SO. The
            *    switch is announced because a master and an adaptation are
            *    categorically different objects -- different variables,
            *    different harmonization choices. r(kind) carries the same fact
            *    to scripts, which is the channel that survives -quietly-.
            *---------------------------------------------------------------
            if ("`vm'"=="") {
                local svydir "${datalib}/`ctry'/`ctry'_`year'_`svy'"
                local afolders : dir "`svydir'" dirs "`ctry'_`year'_`svy'_*"
                local fbcls ""
                foreach _d of local afolders {
                    local _D = upper("`_d'")
                    local _t = subinstr("`_D'","_"," ",.)
                    if (wordcount("`_t'")==8) & (word("`_t'",5)=="M") & (word("`_t'",7)=="A") {
                        local _c = word("`_t'",8)
                        local fbcls : list fbcls | _c
                    }
                }
                * A caller who named a collection has already disambiguated, so
                * the multiplicity guard below must not fire at them: narrow the
                * candidate set to what they asked for. Naming one that is not
                * there falls through to the ordinary not-found error, which
                * names the folder it looked for -- better than a list.
                if ("`clct'"!="") {
                    local fbcls : list fbcls & clct
                }
                local nfbcls : word count `fbcls'

                if (`nfbcls'>0) & ("`master'"!="") {
                    di as err `"{p}No master vintage for {bf:`ctry' `year' `svy'}, and {bf:master} was asked for explicitly.{p_end}"'
                    di as err `"{p}The survey folder holds only adaptations ({bf:`fbcls'}). Drop {bf:master} to load one, or name it with {bf:collection(}{it:NAME}{bf:)}.{p_end}"'
                    exit 601
                }
                if (`nfbcls'>1) {
                    di as err `"{p}No master vintage for {bf:`ctry' `year' `svy'}, and more than one adaptation is available: {bf:`fbcls'}.{p_end}"'
                    di as err `"{p}These are different harmonizations, not versions of one thing, so there is no latest among them. Name the one you want with {bf:collection(}{it:NAME}{bf:)}.{p_end}"'
                    exit 198
                }
                if (`nfbcls'==1) {
                    * Adopt the sole collection and the newest master it was
                    * built from, then let the ordinary adaptation path below
                    * resolve va() -- it already knows how.
                    local clct "`fbcls'"
                    local collection "`fbcls'"
                    local adaptation "adaptation"
                    local _mbest = -1
                    foreach _d of local afolders {
                        local _D = upper("`_d'")
                        local _t = subinstr("`_D'","_"," ",.)
                        if (wordcount("`_t'")==8) & (word("`_t'",8)=="`fbcls'") {
                            local _n = real(substr(word("`_t'",4),2,.))
                            if (`_n'<.) & (`_n'>`_mbest') local _mbest = `_n'
                        }
                    }
                    if (`_mbest'>=0) {
                        local vm = "v" + string(`_mbest', "%02.0f")
                        local vmauto 1
                        local vmsrc "adaptation-fallback"
                        noi di as text `"{p}No master vintage for {bf:`ctry' `year' `svy'}; loading the {bf:`fbcls'} adaptation instead. This is a different object from a master -- see {bf:r(kind)}.{p_end}"'
                    }
                }
            }

            if ("`vm'"=="") {
                di as err `"{p}No vintage found for {bf:`ctry' `year' `svy'}.{p_end}"'
                di as err `"{p}Looked in: {bf:${datalib}/`ctry'/`ctry'_`year'_`svy'/}{p_end}"'
                di as err `"{p}The survey folder holds no master vintage (no {bf:..._vNN_M} and no {bf:..._vWRK_M}) and no adaptation. Check the library root with {bf:datalib root}, or name a vintage with {bf:vm(}{it:NN}{bf:)}.{p_end}"'
                exit 601
            }
            if ("`vm'"!="") {
                * One spelling rule for every vintage token. Strip the optional
                * leading v, then decide by what is left:
                *
                *   1  01  v01  V01   -> v01   (numbers, zero-padded to two)
                *   wrk WRK vwrk vWRK -> vWRK  (the working vintage)
                *
                * Both halves matter for the same reason. _dtlb_idno already
                * accepts 1/01/v01/V01, so a user who learned the form there is
                * entitled to use it here; and a caller who can write vm(2) will
                * reasonably expect vm(wrk) to work, which it did not -- vWRK
                * resolved and wrk failed 601, for no reason a user could see.
                local vmraw "`vm'"
                local vmdig = subinstr(lower("`vm'"), "v", "", .)
                if ("`vmdig'"=="wrk") {
                    local vm "vWRK"
                }
                else {
                    capture confirm integer number `vmdig'
                    if (_rc==0) local vm = "v" + string(real("`vmdig'"), "%02.0f")
                }
            }
            * Announce whichever way the vintage was chosen. A working vintage
            * gets a louder notice than a numbered one: numbers in a log that
            * came from a PRE-RELEASE delivery must never be mistaken for
            * numbers from a published one.
            if ("`vmsrc'"=="wrk-default") | ("`vmsrc'"=="wrk-forced") {
                noi di as text `"{p}{bf:NOTE: loading the WORKING vintage (vWRK)} — a pre-release delivery, not a published one. Results from it are provisional and the folder may change under you. Name a published vintage with {bf:vm(}{it:NN}{bf:)}.{p_end}"'
            }
            else if (`vmauto') & ("`vmsrc'"=="adaptation-fallback") {
                * The fallback already said what it was doing, and there is no
                * master here to describe: `vm' names the master this adaptation
                * was BUILT FROM, which is a lineage fact, not a thing on disk.
                * Printing "loading the latest master vintage" would contradict
                * the line above it.
                noi di as text `"{p}Built from master {bf:`vm'} (no master vintage is present).{p_end}"'
            }
            else if (`vmauto') {
                noi di as text `"{p}Loading the latest master vintage: {bf:`vm'}. Name one with {bf:vm(}{it:NN}{bf:)} to pin it.{p_end}"'
            }

            *-------------------------------------------------------------------
            * The ADAPTATION vintage, resolved exactly as the master one is.
            *
            * va() was left behind when vm() was fixed, and the two sit on the
            * same command: vm(2) resolved while va(2) did not, and omitting
            * va() on an adaptation load built `..._vNN_M__A_<clct>' -- the same
            * empty-vintage slot, one level down. A caller who has learned vm()
            * is entitled to expect va() to behave, and had no way to see why it
            * did not.
            *
            * Only on the adaptation path: va() is meaningless without it, and
            * resolving a vintage nobody asked for would print notices on every
            * master load.
            *-------------------------------------------------------------------
            local vaauto 0
            local vasrc  ""
            if ("`adaptation'"!="") {
                * Narrow the menu to THIS master and THIS collection before
                * taking a default from it. r(adaptationvintages) from
                * _dtlb_svycheck has one entry per adaptation folder, across
                * every master and collection, in folder order: a survey with
                * an HLT v01 and an IPUMS v01 read "v01 v01", and its last word
                * could be a vintage of another collection -- a folder that
                * does not exist for this one, so the load failed rc 601 with a
                * loadable vintage on disk. R and Python always narrowed
                * (divergence register R2, closed in 2.0.1).
                if (`"`mafiles'"'!="") {
                    local _vmU = upper("`vm'")
                    local _clU = upper("`clct'")
                    local _avn ""
                    foreach _d of local mafiles {
                        local _t = subinstr(upper("`_d'"),"_"," ",.)
                        if (wordcount("`_t'")==8) & (word("`_t'",4)=="`_vmU'") ///
                            & (word("`_t'",8)=="`_clU'") {
                            local _n = real(substr(word("`_t'",6),2,.))
                            if (`_n'<.) local _avn "`_avn' `_n'"
                        }
                    }
                    local avlist ""
                    if (trim("`_avn'")!="") {
                        mata: st_local("_avn", invtokens(strofreal(uniqrows(strtoreal(tokens(st_local("_avn"))')))'))
                        foreach _n of local _avn {
                            local avlist = trim("`avlist' v" + string(`_n', "%02.0f"))
                        }
                    }
                }
                if ("`va'"!="") local vasrc "explicit"
                if ("`va'"=="") & (`"`avlist'"'!="") {
                    local va = word("`avlist'", -1)
                    local vaauto 1
                    local vasrc  "latest"
                }
                if ("`va'"=="") {
                    di as err `"{p}No adaptation vintage found for {bf:`ctry' `year' `svy'}.{p_end}"'
                    di as err `"{p}Looked in: {bf:${datalib}/`ctry'/`ctry'_`year'_`svy'/}{p_end}"'
                    di as err `"{p}The survey folder holds no {bf:`clct'} adaptation of master {bf:`vm'} (no {bf:..._`vm'_M_vNN_A_`clct'}). Load the master instead by dropping {bf:adaptation}, name another master with {bf:vm(}{it:NN}{bf:)}, or name a vintage with {bf:va(}{it:NN}{bf:)}.{p_end}"'
                    exit 601
                }

                * The working vintage wins the MASTER default, but adaptations
                * are built off PUBLISHED deliveries -- so an adaptation load
                * that was handed vWRK by default is asking for a folder that
                * cannot exist, and used to fail with a bare "file not found"
                * naming it. Say what actually happened instead. Only when the
                * master was chosen FOR the caller: someone who typed vm(wrk)
                * and adaptation together has asked for this explicitly and gets
                * the file-not-found they aimed at.
                if ("`vm'"=="vWRK") & ("`vmsrc'"=="wrk-default") {
                    di as err `"{p}{bf:`ctry' `year' `svy'} has a working vintage (vWRK), which wins the master default -- but adaptations are built off published masters, so {bf:..._vWRK_M_`va'_A_`clct'} does not exist.{p_end}"'
                    di as err `"{p}Name the published master you want, for example {bf:vm(}{it:NN}{bf:)}. Published masters here: {bf:`mvlist'}.{p_end}"'
                    exit 601
                }
                * The same spelling rule as vm(). vWRK is carried through rather
                * than mangled into "v." if someone writes it, but it is a
                * master-side concept: no adaptation default resolves to it.
                local vadig = subinstr(lower("`va'"), "v", "", .)
                if ("`vadig'"=="wrk") {
                    local va "vWRK"
                }
                else {
                    capture confirm integer number `vadig'
                    if (_rc==0) local va = "v" + string(real("`vadig'"), "%02.0f")
                }
                if (`vaauto') {
                    noi di as text `"{p}Loading the latest adaptation vintage: {bf:`va'}. Name one with {bf:va(}{it:NN}{bf:)} to pin it.{p_end}"'
                }
            }

            *-------------------------------------------------------------------
            * Report the whole menu, not just the pick.
            *
            * When a vintage was chosen FOR the caller and the survey held more
            * than one, saying only which one we took is half the story: the
            * caller cannot tell whether that was the only option or one of five.
            * r(mastervintages) / r(adaptationvintages) publish the full list --
            * published deliveries and the working vintage together -- so a
            * script can branch on what exists rather than guess, and an
            * interactive user can see what they did not get.
            *
            * Announced only when there was a real choice. A one-vintage survey
            * needs no menu, and printing one on every load would train people to
            * ignore it.
            *-------------------------------------------------------------------
            if (`vmauto') & (wordcount(`"`mvlist'"') > 1) {
                noi di as text `"{p}Master vintages available for `ctry' `year' `svy': {bf:`mvlist'} — loaded {bf:`vm'}.{p_end}"'
            }
            if (`vaauto') & (wordcount(`"`avlist'"') > 1) {
                noi di as text `"{p}Adaptation vintages available: {bf:`avlist'} — loaded {bf:`va'}.{p_end}"'
            }
            else if ("`adaptation'"=="") & (wordcount(`"`mafiles'"') > 1) {
                * Not an adaptation load, so nothing was chosen -- but saying
                * that adaptations exist is still worth a line. Each one named
                * with its collection and master: a bare list of numbers read
                * "v01 v01" for an HLT and an IPUMS adaptation, which says
                * nothing. Same words in R and Python.
                local _have ""
                foreach _d of local mafiles {
                    local _t = subinstr(upper("`_d'"),"_"," ",.)
                    if (wordcount("`_t'")==8) {
                        local _one = word("`_t'",8) + " " + lower(word("`_t'",6)) ///
                            + " (master " + lower(word("`_t'",4)) + ")"
                        local _have = cond("`_have'"=="", "`_one'", "`_have', `_one'")
                    }
                }
                noi di as text `"{p}Adaptation vintages available: {bf:`_have'}.{p_end}"'
                * The return carries the distinct vintage numbers, sorted, as
                * Python's does on a master load.
                local _avn ""
                foreach _d of local mafiles {
                    local _t = subinstr(upper("`_d'"),"_"," ",.)
                    if (wordcount("`_t'")==8) {
                        local _n = real(substr(word("`_t'",6),2,.))
                        if (`_n'<.) local _avn "`_avn' `_n'"
                    }
                }
                local avlist ""
                if (trim("`_avn'")!="") {
                    mata: st_local("_avn", invtokens(strofreal(uniqrows(strtoreal(tokens(st_local("_avn"))')))'))
                    foreach _n of local _avn {
                        local avlist = trim("`avlist' v" + string(`_n', "%02.0f"))
                    }
                }
            }
            return local mastervintages     "`mvlist'"
            return local adaptationvintages "`avlist'"
            return local vintage            "`vm'"
            return local vintage_source     "`vmsrc'"
            * Symmetric with the master pair, so a script can branch on how the
            * adaptation vintage was arrived at without re-deriving it.
            return local adaptationvintage  "`va'"
            return local avintage_source    "`vasrc'"
            * WHAT ARRIVED, on every load path, whatever the caller asked for.
            *
            * A master and an adaptation are categorically different objects,
            * and the adaptation fallback above can hand back one when the
            * caller named neither. The notice announcing that is printed with
            * -noisily-, which is enough for a person and nothing at all for a
            * script: -quietly datalib, ...- swallows it, and -nowarning- is
            * meant to silence advisories.
            *
            * So the fact travels as a return value too. r(kind) is the one a
            * script asserts; r(collection) says which harmonization, empty for
            * a master.
            return local kind       = cond("`adaptation'"!="", "adaptation", "master")
            return local collection = cond("`adaptation'"!="", "`clct'", "")
            if ("`adaptation'"!="") {
                local file "`ctry'_`year'_`svy'_`vm'_M_`va'_A_`clct'"
            }
            if ("`adaptation'"=="") {
                local file "`ctry'_`year'_`svy'_`vm'_M"
            }
        }

        * Check if the file exists and load the data
        * If the file does not exist, return an error message
        * If the file exists, load the data and list the variables
        * Prepare the data for merging if more than one module is selected
        * Recode specific variables as needed
        * cross() is read at exactly one point below, and that point sits
        * behind two gates: this one, and -alldecl-. An option that is
        * accepted by -syntax- and then never read is the defect this release
        * fixed for -nomerge-; reintroducing it for cross() would be worse,
        * because a silently-dropped cross() returns ONE module's rows and
        * looks like a successful load. So refuse here, before either gate,
        * rather than let the request evaporate.
        *
        * filename() names files directly and bypasses module resolution
        * entirely, so there is no module structure for cross() to pair on.
        * AT MOST ONE SECTION. Nothing checked these against each other, so
        * `datalib, ... doc programs' parsed and quietly did neither. None given
        * still means data, which is the documented default.
        local _nsec = 0
        if ("`data'"=="data")         local _nsec = `_nsec' + 1
        if ("`doc'"=="doc")           local _nsec = `_nsec' + 1
        if ("`programs'"=="programs") local _nsec = `_nsec' + 1
        if (`_nsec' > 1) {
            di as err `"{p}Give at most one of {bf:data}, {bf:doc}, {bf:programs}: they name different things to open, and combining them cannot mean both.{p_end}"'
            exit 198
        }

        if (`"`cross'"'!="") & ("`filename'"!="") {
            di as err `"{p}{bf:cross()} and {bf:filename()} cannot be combined. {bf:filename()} names files directly and skips module resolution, so there are no declared modules to pair and no parent key to pair them on.{p_end}"'
            di as err `"{p}Name the two modules with {bf:cross()} and drop {bf:filename()}.{p_end}"'
            exit 198
        }

        if ("`file'"!="") & ("`filename'"=="") {

            * ---------------------------------------------------------------
            * A SECTION WAS ASKED FOR, NOT DATA. doc/ programs are honoured
            * only in the sibling block below (:1067), which requires
            * filename(). Without it they used to be read by nothing at all and
            * control fell through to the module merge -- so `datalib, ... doc'
            * returned microdata, rc 0, byte-identical to `... data'. The help
            * page ships that call captioned "Opens the documentation held
            * beside a survey-version", so the promise existed and the
            * behaviour did not.
            *
            * There is nothing to guess at here: the folder is known, so list
            * it and let the reader pick. Each link opens its file directly
            * (1.16.2; it used to re-invoke datalib with filename()).
            * `noi' because this whole program body runs inside a quietly {
            * block; without it the listing is computed and swallowed.
            if ("`doc'"=="doc") | ("`programs'"=="programs") {
                local _sec = cond("`doc'"=="doc", "Doc", "Programs")
                noi _dtlb_load_section, dir("${datalib}/`ctry'/`ctry'_`year'_`svy'/`file'/`_sec'") ///
                    section("`_sec'")

                * The section results reach the caller only if they are
                * ADOPTED here: this early -exit- skips the -return add- at the
                * end of the program, so without this line `datalib, ... doc'
                * would print a listing and hand back an empty r(). The names
                * match datalib_files.ado's (n, dir, section) so a script does
                * not have to know which of the two answered it.
                return add
                exit
            }


            * ================= self-describing module path =================
            * If the modules declare their own structure -- module_schema: in
            * datalib.yaml, or datalib_* chars on the files -- the join is
            * planned from that declaration instead of from the hardcoded
            * per-collection table below. See
            * internal/hierarchical_modules_implementation_plan.md.
            local vdir "${datalib}/`ctry'/`ctry'_`year'_`svy'/`file'"
            * The same folder relative to the root: with the library id it
            * finds this vintage on another machine, where the root differs.
            local _relpath "`ctry'/`ctry'_`year'_`svy'/`file'"

            * module() now defaults to EVERY module the vintage has, joined.
            * It used to default to `allmodule', which is empty for any master
            * without a recognised collection -- so a plain master load with no
            * module() resolved an empty list and returned an EMPTY DATASET
            * with no error. That defect is why every example in the article
            * names its module explicitly.
            local wantmod `"`module'"'

            * THE COLLECTION REGISTRY (v1.14.0). An adaptation of a registered
            * collection (HLT, IPUMS) that declares nothing about its modules
            * defaults to the modules the registry says the collection ships,
            * and is joined on the registry's keys -- below, once it is known
            * that no requested module declares itself. A module_schema: block
            * in datalib.yaml keeps the vintage's own word on what it holds,
            * so the default stays the files on disk. Same rule as the Python
            * leg (load.py) and the R leg (load_engine.R).
            *
            * v1.14.1: the registry's modules THAT THIS VINTAGE HAS, in registry
            * order. Asking for all of them stopped an IPUMS vintage holding
            * hh and wm with rc 601 over bh, which nobody had asked for; the
            * absent ones are now named in one note instead, worded as in the R
            * and Python legs. None present is still rc 601, naming what was
            * expected, and a module() typed by the caller is never trimmed.
            * Upstream (_dlw.ado) asks for every registry module and errors --
            * divergence register row 7.
            *
            * v1.17.0 (registry contract 2): the registry's DEFAULT modules,
            * not all of them. IPUMS defaults to hh and hl: its person modules
            * side by side share variables (serial, psu, interview dates) and a
            * join keeps the first module's values, so ch, fs, wm, mn and bh
            * load only when named -- and a second note says which of them
            * this vintage has, so the default never hides a module.

            * The modules on disk, lowercased. -: dir- LOWERCASES names on
            * Windows and preserves them on Linux and macOS, so the stem must be
            * matched case-insensitively before it is stripped. Matching the
            * uppercase stem directly strips nothing here, leaving the whole
            * filename as the "module" name -- which then resolves no
            * declaration, and the load falls silently back to the legacy path.
            * This is the same trap that made the catalog scanner skip every
            * survey folder.
            local _ondisk ""
            local dtas : dir "`vdir'/Data/Stata" files "*.dta"
            foreach d of local dtas {
                local d = subinstr(`"`d'"', `"""', "", .)
                if (substr(lower(`"`d'"'), 1, length("`file'_"))!=lower("`file'_")) continue
                local nm = subinstr(lower(`"`d'"'), lower("`file'_"), "", 1)
                local nm = subinstr(`"`nm'"', ".dta", "", .)
                if (`"`nm'"'!="") local _ondisk `"`_ondisk' `nm'"'
            }
            local _ondisk = trim(`"`_ondisk'"')

            * A VINTAGE DEPOSITED WITHOUT A MODULE (#201). -datalib put- with
            * no module() writes <stem>.dta, which carries no module token, so
            * _ondisk is empty and wantmod with it. That used to fall through
            * to the legacy path, which loops over an empty module list: rc 0,
            * nothing loaded, and the caller's data still in memory -- a
            * do-file carried on with the wrong dataset and no error. With no
            * module asked for and no <stem>_<module>.dta beside it, <stem>.dta
            * IS the vintage's data, as in load.py and load_engine.R; and a
            * vintage with neither is an error, never an empty success.
            *
            * #245: the error is raised further down, once the registry has
            * had its say, as in load_engine.R and load.py. An HLT or IPUMS
            * adaptation holding no module file was told "holds neither" here
            * and, in R and Python, which of the registry's modules it lacks.
            local _single 0
            if (`"`_usermod'"'=="") & (`"`_ondisk'"'=="") {
                capture confirm file "`vdir'/Data/Stata/`file'.dta"
                local _single = (_rc==0)
            }
            if (`_single') {
                * -clear- unconditionally, as the module path does
                * (_dtlb_mergeplan): see the nomerge note below.
                use "`vdir'/Data/Stata/`file'.dta", clear
                capture confirm variable ctrycode, exact
                if (_rc) gen ctrycode = "`ctry'"
                capture confirm variable year, exact
                if (_rc) gen year = `year'
                char _dta[datalib_idno]       "`file'"
                char _dta[datalib_source]     "`vdir'"
                char _dta[datalib_root]       "${datalib}"
                char _dta[datalib_relpath]    "`_relpath'"
                char _dta[datalib_library_id] `"`_dtlb_libid'"'
                char _dta[datalib_loaded]     "`c(current_date)' `c(current_time)'"
                char _dta[datalib_pkgversion] "`_dtlb_pkgver'"
                return local mergeplan        ""
                return local mergespec_source "none"
                return local modules          ""
                return local filename1        "`file'.dta"
                return local data1            "`vdir'/Data/Stata/`file'.dta"
                exit
            }

            local _hasschema 0
            capture confirm file "`vdir'/datalib.yaml"
            if (_rc==0) {
                tempname _sfh
                capture file close `_sfh'
                file open `_sfh' using "`vdir'/datalib.yaml", read text
                file read `_sfh' _sline
                while (r(eof)==0) {
                    if (trim(subinstr(`"`macval(_sline)'"', char(13), "", .))=="module_schema:") local _hasschema 1
                    file read `_sfh' _sline
                }
                file close `_sfh'
            }
            local _registered ""
            if (`"`wantmod'"'=="") & ("`adaptation'"!="") & (!`_hasschema') {
                _dtlb_modspec, collection(`clct')
                local _registered "`r(registered)'"
                if ("`_registered'"=="1") {
                    local _allreg "`r(modules)'"
                    local _regmods "`r(default_modules)'"
                    local _have : list _regmods & _ondisk
                    local _miss : list _regmods - _have
                    local _nreg : word count `_regmods'
                    local _nhave : word count `_have'
                    if (`_nhave'==0) {
                        noisily di as err `"{p}No module the `clct' registry loads by default ({bf:`_regmods'}) is in this vintage: no `file'_<module>.dta for any of them in `vdir'/Data/Stata.{p_end}"'
                        noisily _dl_dtalist, dir("`vdir'/Data/Stata") stem("`file'")
                        exit 601
                    }
                    if ("`_miss'"!="") {
                        noisily di as text "note: the `clct' registry loads `_nreg' modules by default; this vintage has `_nhave' (`_have'). Not found: `_miss'."
                    }
                    * The modules the default leaves out that this vintage
                    * HAS, in registry order: what module() would add.
                    local _extra : list _allreg - _regmods
                    local _extra : list _extra & _ondisk
                    if ("`_extra'"!="") {
                        noisily di as text "note: the `clct' default is `_regmods'; this vintage also has `_extra', loaded only when you name them."
                    }
                    local wantmod "`_have'"
                }
            }

            if (`"`wantmod'"'=="") local wantmod `"`_ondisk'"'

            * NOTHING TO OPEN (#201, #245): no module() asked for, no
            * <stem>.dta and no <stem>_<module>.dta. The message names what
            * was looked for, then what the folder does hold and, for a file
            * no module() opens, the filename() call that does. Same words in
            * load_engine.R and load.py (_dl_dtalist).
            if (`"`wantmod'"'=="") {
                noisily di as err `"{p}No data for `file' available: `vdir'/Data/Stata holds neither `file'.dta nor any `file'_<module>.dta.{p_end}"'
                noisily _dl_dtalist, dir("`vdir'/Data/Stata") stem("`file'")
                exit 601
            }

            * Use the planner only when EVERY requested module declares a
            * structure. A half-declared vintage falls through to the legacy
            * path rather than being joined on a guess.
            local alldecl = ("`wantmod'"!="")
            local nodecl  ""
            local anydecl 0
            foreach m of local wantmod {
                capture _dtlb_modspec, dir("`vdir'") module(`m') stem(`file')
                if (_rc) {
                    local alldecl 0
                    local nodecl `"`nodecl' `m'"'
                }
                else if (`"`r(level)'"'=="") {
                    local alldecl 0
                    local nodecl `"`nodecl' `m'"'
                }
                else if (inlist("`r(source)'", "yaml", "char")) local anydecl 1
            }

            * The registry join, decided for the WHOLE vintage: an adaptation
            * of a registered collection none of whose requested modules
            * declares anything (datalib.yaml or _dta chars -- the legacy
            * table is not a declaration) joins on the registry keys, which
            * carry cluster_id, instead of on the legacy household/person
            * keys, which do not identify households in such data. A vintage
            * that declares even one module keeps the planner, as in the R and
            * Python legs: a declaration takes precedence over the registry.
            local regjoin 0
            if ("`adaptation'"!="") & (!`anydecl') & (`"`wantmod'"'!="") {
                if ("`_registered'"=="") {
                    _dtlb_modspec, collection(`clct')
                    local _registered "`r(registered)'"
                }
                if ("`_registered'"=="1") local regjoin 1
            }
            if (`regjoin') & (`"`cross'"'!="") {
                di as err `"{p}{bf:cross()} pairs two modules on the key of the parent they declare, and this {bf:`clct'} vintage declares nothing: it is joined on the collection registry, which gives each module a level and keys but no parent.{p_end}"'
                di as err `"{p}Load the modules without {bf:cross()}, or declare the vintage's structure in a {bf:module_schema:} block of its {bf:datalib.yaml}.{p_end}"'
                exit 198
            }
            * The planner's gates below (cross(), several leaves) read the
            * modules' own declarations; this vintage has none to read.
            if (`regjoin') local alldecl 0

            * The second gate. cross() pairs on a key it reads out of the
            * modules' own declarations, so an undeclared vintage cannot be
            * crossed -- but it must be TOLD that, not quietly handed the
            * legacy path, which does not know the option exists and would
            * return a plain single-module load with rc 0.
            *
            * The loop above already knows which modules failed to declare;
            * before this it discarded that and only kept the flag, so the
            * message could not say what to fix.
            if (`"`cross'"'!="") & (!`alldecl') {
                di as err `"{p}{bf:cross()} needs every module of this vintage to declare its own structure -- unit of observation, keys, and parent -- because the pairing key is read from those declarations rather than guessed.{p_end}"'
                di as err `"{p}Undeclared here: {bf:`=trim(`"`nodecl'"')'}. This vintage loads through the legacy path, which has no pairing operation.{p_end}"'
                exit 198
            }

            * A survey whose hierarchy has TWO leaves -- teacher and student
            * both hang off classroom -- has no single natural "everything"
            * join, so defaulting to all modules would refuse. Erroring is
            * right, but the message must say why the user is seeing it when
            * they never asked for those two modules together.
            * cross() -- the deliberate opt-in past the refusal below.
            *
            * The refusal exists because the RESULT's unit of observation is
            * undetermined, not because the join is impossible. cross() is how
            * a caller determines it: the answer is one row per pair, and
            * saying so is the whole point of naming the option after the
            * object it builds rather than after the override. -force- would
            * say "I know better"; it would not say what you get, and with
            * three branches it could not say WHICH pairing was meant.
            *
            * The fan-out is measured and reported here because the files are
            * being read anyway. On the refusal path the same numbers would
            * cost two file reads purely to produce an error message.
            if (`alldecl') & (`"`cross'"'!="") {
                local xn : word count `cross'
                if (`xn'!=2) {
                    di as err `"{p}{bf:cross()} takes exactly two modules -- the two branches to pair. You gave `xn'.{p_end}"'
                    exit 198
                }
                local xa = word("`cross'", 1)
                local xb = word("`cross'", 2)
                * The same module twice passes the arity check -- it is two
                * words -- and would then be joined to itself on its own
                * parent key, multiplying every row by the number of its
                * siblings under that parent. There is no reading of that
                * request that is what the caller wanted.
                if (`"`xa'"'==`"`xb'"') {
                    di as err `"{p}{bf:cross()} pairs two {it:different} modules; you named {bf:`xa'} twice. Crossing a module with itself joins it to its own siblings under the same parent, which multiplies rows without adding anything.{p_end}"'
                    di as err `"{p}To load {bf:`xa'} on its own, use {bf:module(`xa')}.{p_end}"'
                    exit 198
                }
                foreach x in `xa' `xb' {
                    capture quietly _dtlb_modspec, dir("`vdir'") module(`x') stem(`file')
                    if (_rc | `"`r(level)'"'=="") {
                        di as err `"{p}{bf:cross(): `x'} is not a declared module of this vintage. Declared: {bf:`=trim(`"`wantmod'"')'}.{p_end}"'
                        exit 198
                    }
                    local xpar_`x' `"`r(parent)'"'
                    local xkey_`x' `"`r(parentkeys)'"'
                    * Where this module's declaration came from. Captured per
                    * module because the two sides can differ -- one answered
                    * by datalib.yaml, the other by _dta chars.
                    local xsrc_`x' `"`r(source)'"'
                }
                * Ancestor-descendant is not a cross() case, but neither is it
                * an error in the data: the default merge already joins a
                * module to its own ancestors without duplicating anything.
                * Walking the chain, rather than testing the immediate parent,
                * catches grandparent pairs too. Bounded by the module count
                * so a malformed cyclic declaration cannot hang the loop.
                * Both directions, explicitly. -foreach ... in- splits its list
                * on whitespace even when the elements are compound-quoted, so
                * a list of two-word pairs silently iterates over four single
                * words and only the first direction is ever tested.
                local nest ""
                forvalues _d = 1/2 {
                    if (`_d'==1) {
                        local up `"`xa'"'
                        local down `"`xb'"'
                    }
                    else {
                        local up `"`xb'"'
                        local down `"`xa'"'
                    }
                    local walk `"`xpar_`down''"'
                    local guard = 0
                    while (`"`walk'"'!="" & `guard'<20) {
                        if (`"`walk'"'==`"`up'"') local nest `"`up' `down'"'
                        capture quietly _dtlb_modspec, dir("`vdir'") module(`walk') stem(`file')
                        if (_rc) continue, break
                        local walk `"`r(parent)'"'
                        local guard = `guard' + 1
                    }
                }
                if (`"`nest'"'!="") {
                    local anc : word 1 of `nest'
                    local des : word 2 of `nest'
                    di as err `"{p}{bf:`anc'} and {bf:`des'} are not siblings: {bf:`anc'} is an ancestor of {bf:`des'}, so they nest rather than sit side by side. There is nothing to pair -- every {bf:`des'} row already belongs to exactly one {bf:`anc'} row.{p_end}"'
                    di as err `"{p}Drop {bf:cross()} and let the default merge join them. That attaches the {bf:`anc'} columns onto {bf:`des'} without duplicating any row, which is what {bf:cross()} exists to avoid.{p_end}"'
                    exit 198
                }
                if (`"`xpar_`xa''"'!=`"`xpar_`xb''"') {
                    * A root module has no parent, so naming one blindly
                    * produces "school hangs off  and student off classroom".
                    * Say what is true of each side instead.
                    foreach x in `xa' `xb' {
                        if (`"`xpar_`x''"'=="") local xsay_`x' `"{bf:`x'} is the root of the hierarchy and hangs off nothing"'
                        else                    local xsay_`x' `"{bf:`x'} hangs off {bf:`xpar_`x''}"'
                    }
                    di as err `"{p}{bf:`xa'} and {bf:`xb'} do not share a parent -- `xsay_`xa'' and `xsay_`xb''. Only modules meeting at the same parent can be paired, because that parent is what defines which rows belong together.{p_end}"'
                    exit 198
                }
                * Two ROOT modules both declare an empty parent, so they pass
                * the equality test above without sharing anything. Caught
                * here rather than folded into that test, so the message can
                * say what is actually true of them.
                if (`"`xpar_`xa''"'=="") {
                    di as err `"{p}{bf:`xa'} and {bf:`xb'} are both roots of their own hierarchies: neither hangs off anything, so there is no shared parent whose key could pair them. Equal emptiness is not a shared parent.{p_end}"'
                    exit 198
                }

                local xkey `"`xkey_`xa''"'

                * A DECLARATION IS A CLAIM, NOT A FACT -- the rule
                * _dtlb_mergeplan states in its own header and enforces
                * through _dtlb_mergeplan_check. The cross path was taking the
                * declared key and handing it straight to -joinby- unchecked,
                * and an unchecked key here is worse than on the merge path:
                * -joinby- with an EMPTY varlist does not error, it silently
                * joins on every variable the two files have in common. A
                * vintage declaring parent: but leaving parentkeys: blank --
                * which _dtlb_modspec accepts as a complete declaration, since
                * it requires only level and keys -- therefore produced a
                * confident report reading "paired on ," and a row count
                * governed by whatever columns happened to share a name.
                if (`"`=trim(`"`xkey'"')'"'=="") {
                    di as err `"{p}{bf:`xa'} declares {bf:`xpar_`xa''} as its parent but declares no {bf:parentkeys}, so there is no key to pair on. Pairing without one would join on whatever variable names the two modules happen to share, which is not a relationship anybody declared.{p_end}"'
                    di as err `"{p}Add {bf:parentkeys:} for {bf:`xa'} to the {bf:module_schema:} block of this vintage's {bf:datalib.yaml}.{p_end}"'
                    exit 198
                }

                * Each file is confirmed to exist before it is opened, and the
                * declared key is confirmed to be IN it, module by module, so
                * a failure names the module and the variable rather than
                * surfacing as a bare -file not found- or, worse, as a join
                * that quietly used a different set of columns.
                foreach x in `xa' `xb' {
                    capture confirm file "`vdir'/Data/Stata/`file'_`x'.dta"
                    if (_rc) {
                        di as err `"{p}{bf:`x'} is declared in this vintage but its file is missing: {bf:`file'_`x'.dta}.{p_end}"'
                        exit 601
                    }
                }
                use "`vdir'/Data/Stata/`file'_`xa'.dta", `clear'
                local n_a = _N
                foreach v of local xkey {
                    capture confirm variable `v'
                    if (_rc) {
                        di as err `"{p}{bf:`xa'} declares {bf:`v'} among its parent keys, but that variable is not in {bf:`file'_`xa'.dta}. A declaration is a claim, not a fact.{p_end}"'
                        exit 111
                    }
                }
                tempfile _xfile
                quietly save `"`_xfile'"'
                use "`vdir'/Data/Stata/`file'_`xb'.dta", clear
                local n_b = _N
                foreach v of local xkey {
                    capture confirm variable `v'
                    if (_rc) {
                        di as err `"{p}{bf:`xb'} does not carry {bf:`v'}, the parent key {bf:`xa'} is paired on. Two modules can only meet at a parent both of them name.{p_end}"'
                        exit 111
                    }
                }
                quietly joinby `xkey' using `"`_xfile'"', unmatched(none)
                local n_x = _N

                noisily di as text `"{p}{bf:cross(`xa' `xb')}: paired on {bf:`xkey'}, the key of their shared parent {bf:`xpar_`xa''}.{p_end}"'
                noisily di as text `"  `xa' rows      `n_a'"'
                noisily di as text `"  `xb' rows      `n_b'"'
                noisily di as text `"  paired rows   `n_x'"'
                * Report BOTH directions. Either module may be the one the
                * caller cares about, and the multiplication is different for
                * each: pairing 240 with 900 under a shared parent inflates
                * the first 7.5x and the second 2x. Reporting only one leaves
                * whichever the caller was watching unmeasured.
                if (`n_a'>0 & `n_b'>0) {
                    local fan_a = trim(string(`n_x'/`n_a', "%9.2f"))
                    local fan_b = trim(string(`n_x'/`n_b', "%9.2f"))
                    noisily di as text `"{p}The unit of observation is now the pair, not either module. Each {bf:`xa'} row appears {bf:`fan_a'} times on average and each {bf:`xb'} row {bf:`fan_b'} times, so any statistic computed on either from this table, without correction, is inflated by its own factor.{p_end}"'
                }
                * Stamp provenance BEFORE returning. This path used to exit
                * straight past the char block below, so a crossed dataset
                * carried no datalib_* chars at all and datalib_whence could
                * not say which vintage it came from -- visible in the
                * article's own example log, where (b) and (c) report
                * "Contains data from .../XAA_2021_XSA_v01_M_student.dta" and
                * (d) reports a bare "Contains data". The version local is
                * read at the top of this program precisely for this stamp;
                * on this path it was computed and thrown away.
                * The ctrycode / year columns too, as on every module path.
                capture confirm variable ctrycode, exact
                if (_rc) gen ctrycode = "`ctry'"
                capture confirm variable year, exact
                if (_rc) gen year = `year'
                char _dta[datalib_idno]       "`file'"
                char _dta[datalib_source]     "`vdir'"
                char _dta[datalib_root]       "${datalib}"
                char _dta[datalib_relpath]    "`_relpath'"
                char _dta[datalib_library_id] `"`_dtlb_libid'"'
                char _dta[datalib_loaded]     "`c(current_date)' `c(current_time)'"
                char _dta[datalib_pkgversion] "`_dtlb_pkgver'"
                * The rows are pairs, not records of either module. Anything
                * reading these chars back should be able to learn that here
                * rather than infer it from a row count.
                char _dta[datalib_cross]      "`xa' `xb'"

                return local mergeplan        "`xa' x `xb'"
                * _dtlb_mergeplan sets r(spec_source); this path never calls
                * it, so reading that macro here always returned empty.
                * _dtlb_modspec answers r(source), per module -- so report
                * that, and say "mixed" when the two sides disagree rather
                * than silently picking one.
                local xsrc = cond(`"`xsrc_`xa''"'==`"`xsrc_`xb''"', `"`xsrc_`xa''"', "mixed")
                return local mergespec_source `"`xsrc'"'
                return local modules          "`xa' `xb'"
                return local base             ""
                return local unit             "pair"
                return local filename1        "`file'_`xa'.dta"
                return local filename2        "`file'_`xb'.dta"
                return scalar n_modules  = 2
                return scalar rows_`xa'  = `n_a'
                return scalar rows_`xb'  = `n_b'
                return scalar rows_pairs = `n_x'
                exit
            }

            if (`alldecl') & (`"`module'"'=="") & (`"`cross'"'=="") {
                local leaves ""
                foreach m of local wantmod {
                    quietly _dtlb_modspec, dir("`vdir'") module(`m') stem(`file')
                    local isparent 0
                    foreach o of local wantmod {
                        quietly _dtlb_modspec, dir("`vdir'") module(`o') stem(`file')
                        if (`"`r(parent)'"'=="`m'") local isparent 1
                    }
                    if (!`isparent') local leaves `"`leaves' `m'"'
                }
                if (wordcount(`"`leaves'"')>1) {
                    * WHY THE MESSAGE SAYS WHAT IT SAYS.
                    * The old text named the condition ("more than one finest
                    * level", "many-to-many") and stopped. That is the
                    * taxonomy, not the consequence, and a reader who does not
                    * already know what a many-to-many join does to their rows
                    * learns nothing from it.
                    *
                    * The consequence is derivable here for free, from the
                    * DECLARATIONS alone: two modules with no ancestor relation
                    * between them share only a common parent, so pairing them
                    * on that parent repeats each row of one for every row of
                    * the other within the same parent. Row counts would make
                    * it sharper still, but they would cost opening both files
                    * merely to produce an error -- which on a slow share is
                    * the expense the whole resolver works to avoid. The counts
                    * are reported by -cross()- instead, where the files are
                    * being read anyway.
                    *
                    * Deliberately domain-neutral: it speaks of modules, a
                    * shared parent and repeated rows, so it reads correctly
                    * whether the leaves are teachers and students, plots and
                    * household members, or firms and workers.
                    local l1 = word(`"`leaves'"', 1)
                    local l2 = word(`"`leaves'"', 2)
                    di as err `"{p}{bf:`=trim(`"`leaves'"')'} are each the finest level of their own branch: no one of them is an ancestor of another, so none of them is "the" unit this survey describes.{p_end}"'
                    di as err `"{p}Merging them is not an extension of the data but a multiplication of it. They meet only at a shared parent, so every row of {bf:`l1'} would be repeated once for each row of {bf:`l2'} under the same parent, and every statistic computed on either would be inflated by that factor. That is why the default merge refuses rather than guessing.{p_end}"'
                    di as err `"{p}Choose one of three:{p_end}"'
                    di as err `"{p2colset 8 24 26 2}{...}"'
                    di as err `"{p2col :{bf:module(`l1')}}load one branch. Everything above it is joined automatically, which is the usual answer.{p_end}"'
                    di as err `"{p2col :{bf:cross(`l1' `l2')}}build the pairing deliberately, as its own unit of observation. The row multiplication is reported when it happens.{p_end}"'
                    di as err `"{p2col :{bf:nomerge}}with {bf:module()} naming one branch, load it without its ancestors.{p_end}"'
                    di as err `"{p2colreset}{...}"'
                    exit 459
                }
            }

            * ---- the registry join (v1.14.0) ----------------------------------
            * Upstream's contract join, executed by _dtlb_mergeplan,
            * collection(): person modules chain 1:1, household modules attach
            * m:1, both outer, keys checked per module, the person-line variable
            * renamed to line_number. -nomerge- loads the base module alone --
            * the first person module requested, else the first household one
            * -- renamed and unjoined, with the others named.
            if (`regjoin') {
                * Read before the join, whose r() replaces modspec's.
                quietly _dtlb_modspec, collection(`clct')
                local rctr_ "`r(record_counters)'"
                local rkhh_ "`r(keys_hh)'"
                if ("`nomerge'"!="") {
                    quietly _dtlb_mergeplan, dir("`vdir'") stem(`file') ///
                        modules(`"`wantmod'"') collection(`clct') baseonly
                    local base_   "`r(base)'"
                    local others_ : list wantmod - base_
                    local plan_   ""
                    if (`"`others_'"'!="") {
                        noisily di as text `"{p}note: {bf:nomerge} -- loaded {bf:`base_'} alone. Not joined: {bf:`=trim(`"`others_'"')'}. Load one of those instead with {bf:module()}, or drop {bf:nomerge} to have them joined onto {bf:`base_'}.{p_end}"'
                    }
                }
                else {
                    noisily _dtlb_mergeplan, dir("`vdir'") stem(`file') ///
                        modules(`"`wantmod'"') collection(`clct') `nowarning'
                    local plan_ `"`r(plan)'"'
                    local base_ "`r(base)'"
                }
                local rkeys_ "`r(keys)'"

                * A RECORD COUNTER IS NOT AN IDENTIFIER (v1.17.0). IPUMS sets
                * serial = _n-1 in each file separately, so joining two IPUMS
                * files on (sample serial) passes -isid- and pairs unrelated
                * records. Its values are left as they are -- loaders never
                * mutate values -- and the reader is told, once per counter.
                foreach v of local rctr_ {
                    capture confirm variable `v', exact
                    if (_rc==0) noisily di as text "note: `v' is a record counter (each `clct' file numbers its own rows), not an identifier: never join on it. `clct' households are identified by `rkhh_'."
                }

                * Provenance columns, added when absent and never overwritten
                * (contract v1; upstream's _dlw adds them on every module load).
                capture confirm variable ctrycode, exact
                if (_rc) gen ctrycode = "`ctry'"
                capture confirm variable year, exact
                if (_rc) gen year = `year'
                capture order ctrycode year source `rkeys_'
                if (_rc) capture order ctrycode year `rkeys_'

                char _dta[datalib_idno]       "`file'"
                char _dta[datalib_source]     "`vdir'"
                char _dta[datalib_root]       "${datalib}"
                char _dta[datalib_relpath]    "`_relpath'"
                char _dta[datalib_library_id] `"`_dtlb_libid'"'
                char _dta[datalib_loaded]     "`c(current_date)' `c(current_time)'"
                char _dta[datalib_pkgversion] "`_dtlb_pkgver'"

                return add
                return local mergeplan        `"`plan_'"'
                return local mergespec_source "registry"
                return local modules          `"`wantmod'"'
                return local filename1        "`file'_`base_'.dta"
                exit
            }

            if (`alldecl') {
                * -nomerge- WAS SILENTLY IGNORED HERE. The planner ran
                * regardless, so -datalib, ... nomerge- returned the joined
                * dataset and the option did nothing at all: measured on the
                * demo library, with and without it, N=400 and
                * r(mergeplan)="roster <- household" both times. A documented
                * option that does nothing is worse than one that errors,
                * because nothing tells the caller their instruction was
                * dropped.
                *
                * What it now means on this path is the only thing it CAN
                * mean: Stata holds one dataset, so "do not join them" is a
                * request for the base module alone -- the finest level, the
                * one whose rows the join would have preserved. The ancestors
                * are named rather than silently withheld.
                if ("`nomerge'"!="") {
                    quietly _dtlb_mergeplan, dir("`vdir'") stem(`file') ///
                        modules(`"`wantmod'"') nowarning
                    local base_    "`r(base)'"
                    local others_  : list wantmod - base_
                    * -clear- unconditionally, matching _dtlb_mergeplan:163,
                    * which is the branch this one replaces. Honouring the
                    * caller's -clear- instead makes -nomerge- stricter than
                    * the merge it stands in for: the documented example
                    * -datalib, country(XAA) year(2015) survey(XHS) nomerge-
                    * then dies with rc 4 where the merge path succeeds, which
                    * DOC-03 caught. Whether this path should refuse to discard
                    * in-memory data is a real question, but it is one for both
                    * branches at once, not for this one alone.
                    use "`vdir'/Data/Stata/`file'_`base_'.dta", clear
                    if (`"`others_'"'!="") {
                        noisily di as text `"{p}note: {bf:nomerge} -- loaded {bf:`base_'} alone. Not joined: {bf:`=trim(`"`others_'"')'}. Load one of those instead with {bf:module()}, or drop {bf:nomerge} to have them joined onto {bf:`base_'}.{p_end}"'
                    }
                    return local mergeplan       ""
                    return local mergespec_source "`r(spec_source)'"
                    return local modules          `"`wantmod'"'
                    return local filename1        "`file'_`base_'.dta"
                }
                else {
                * -noisily- because _dtlb_load's whole body runs inside a
                * -quietly- block (line 43). Without it the merge report is
                * written and then swallowed, which is the worst of both: the
                * cost of producing it and none of the benefit. Found by
                * running the command and seeing nothing.
                noisily _dtlb_mergeplan, dir("`vdir'") stem(`file') ///
                    modules(`"`wantmod'"') `nowarning'
                }

                * Stamp provenance onto the data itself, so a .dta carried out
                * of its folder still answers "which vintage is this?".
                * datalib_whence reads these. They record ORIGIN, not current
                * content: they survive collapse and reshape, so an aggregate
                * keeps the identifier it was built from -- which is why
                * datasignature, not this, answers "has it changed?".
                *
                * And the ctrycode / year provenance COLUMNS, added when absent
                * and never overwritten (v1.14.0). They used to be generated
                * only on the legacy path, so the same vintage arrived with or
                * without them depending on how its modules were joined; the
                * contract (golden cases l01-l06) and the R and Python legs add
                * them on every module load. Generating a variable leaves r()
                * alone, which the -return add- below depends on.
                capture confirm variable ctrycode, exact
                if (_rc) gen ctrycode = "`ctry'"
                capture confirm variable year, exact
                if (_rc) gen year = `year'
                char _dta[datalib_idno]       "`file'"
                char _dta[datalib_source]     "`vdir'"
                char _dta[datalib_root]       "${datalib}"
                char _dta[datalib_relpath]    "`_relpath'"
                char _dta[datalib_library_id] `"`_dtlb_libid'"'
                char _dta[datalib_loaded]     "`c(current_date)' `c(current_time)'"
                * The version that actually loaded this dataset, read from
                * the installed datalib.ado rather than typed. It was
                * hardcoded "1.5.0" and stayed there through 1.6.0, 1.7.0,
                * 1.7.1 and 1.7.2 -- so datalib_whence reported a version that
                * had not been current for four releases. A provenance stamp
                * that lies is worse than none: the whole point of this char
                * is to answer "where did this come from".
                *
                * VERSION is not installed by the package, but datalib.ado is,
                * and it carries the stamp the version guards keep pinned to
                * VERSION. -findfile- rather than -which-, which does not
                * reliably return the path in r(fn).
                char _dta[datalib_pkgversion] "`_dtlb_pkgver'"

                * -return add- rather than a hand-listed subset: the planner
                * returns one rows_/distinct_ pair per module, and a list
                * written out by hand here would silently omit whichever module
                * nobody thought of. That is how r(rows_roster) came back
                * missing the first time.
                local plan_ `"`r(plan)'"'
                local src_   "`r(spec_source)'"
                local base_  "`r(base)'"
                return add
                return local mergeplan       `"`plan_'"'
                return local mergespec_source "`src_'"
                return local modules          `"`wantmod'"'
                return local filename1        "`file'_`base_'.dta"
                exit
            }
            * =============== end self-describing module path ===============

            di "`year'"

            * A MODULE ASKED FOR THAT IS NOT THERE (#245). -use- stopped with
            * Stata's own "file ... not found", which names what was looked
            * for and not what the folder holds. Every module is checked
            * before any is read, so a missing second module no longer
            * replaces the data in memory with the first. Same words in
            * load_engine.R and load.py (_dl_dtalist).
            foreach type in `module' {
                capture confirm file "`vdir'/Data/Stata/`file'_`type'.dta"
                if (_rc) {
                    noisily di as err `"{p}File `file'_`type'.dta not found under `vdir'/Data/Stata.{p_end}"'
                    noisily _dl_dtalist, dir("`vdir'/Data/Stata") stem("`file'")
                    exit 601
                }
            }

            local i = 0
            foreach type in `module' {

                local i = `i'+1
                
                * Load the data    the specified module if ADAPATATION
                if ("`adaptation'"!="") {
                    local tousedta`i' "${datalib}/`ctry'/`ctry'_`year'_`svy'/`ctry'_`year'_`svy'_`vm'_M_`va'_A_`clct'/Data/Stata/`file'_`type'.dta"
                    use "`tousedta`i''", `clear'
                    `noi' di "`type`i''"
                    `noi' ds, varwidth(30) alpha
                    `noi' di ""
                }
                if ("`adaptation'"=="") {
                    local tousedta`i' "${datalib}/`ctry'/`ctry'_`year'_`svy'/`ctry'_`year'_`svy'_`vm'_M/Data/Stata/`file'_`type'.dta"
                    use "`tousedta`i''", `clear'
                }

                * Sort and prepare data for merging
                * Guarded on the key being DEFINED, not merely on the module
                * name matching. The keys are only set for HLT and DTZ
                * collections (see :83-100), so a MASTER load left this local
                * empty and reached -sort- with no varlist -> r(100), after
                * the data had already loaded. The sibling blocks at :327/:336
                * carry the equivalent guard; these two never did.
                if match("sort_household_hhmembers","*`type'*")==1 & ("`sort_household_hhmembers'"!="") {
                    sort `sort_household_hhmembers'
                    gen ctrycode = "`ctry'"
                    gen year = `year'
                    order ctrycode year source `sort_household_hhmembers'
                    local merge "`sort_household_hhmembers'"
                    noi di "Sort: `sort_household_hhmembers' (module `type')"
                }

                if match("sort_adult_children","*`type'*")==1 & ("`sort_adult_children'"!="") {
                    sort `sort_adult_children'
                    gen ctrycode = "`ctry'"
                    gen year = `year'
                    order ctrycode year source `sort_adult_children'
                    local merge "`sort_adult_children'"
                    noi di "Sort: `sort_adult_children' (module: `type')"
                }

                local merge`i' ""

                tempfile tmp`i'
                save `tmp`i'', replace

                return local filename`i' = "`file'_`type'.dta"
            }
        } 
        if ("`file'"!="") & ("`filename'"!="") {

            di "`year'"
            
            local i = 0
            foreach flname in `"`filename'"'{

                local i = `i'+1
                
                * Load the data for the specified modules
                if ("`data'"=="data") { 
                    if ("`adaptation'"!="") {
                        local tousedta`i' "${datalib}/`ctry'/`ctry'_`year'_`svy'/`ctry'_`year'_`svy'_`vm'_M_`va'_A_`clct'/Data/Stata/`flname'"
                        use "`tousedta`i''", `clear'
                        `noi' di "`type'"
                        `noi' ds, varwidth(30) alpha
                        `noi' di ""
                    }
                    if ("`adaptation'"=="") {
                        local tousedta`i' "${datalib}/`ctry'/`ctry'_`year'_`svy'/`ctry'_`year'_`svy'_`vm'_M/Data/Stata/`flname'"
                        use "`tousedta`i''", `clear'
                    }
                    return local data`i' "`tousedta`i''"
                }
                * View the documents from specific surveys
                if ("`doc'"=="doc") { 
                    if ("`adaptation'"!="") {
                        local tousedoc`i'  "${datalib}/`ctry'/`ctry'_`year'_`svy'/`ctry'_`year'_`svy'_`vm'_M_`va'_A_`clct'/Doc/`flname'"
                        view browse      "`tousedoc`i''"
                        `noi' di "`type'"
                        `noi' ds, varwidth(30) alpha
                        `noi' di ""
                    }
                    if ("`adaptation'"=="") {
                        local tousedoc`i'  "${datalib}/`ctry'/`ctry'_`year'_`svy'/`ctry'_`year'_`svy'_`vm'_M/Doc/`flname'"
                        view browse "`tousedoc`i''"
                    }
                    return local doc`i' "`tousedoc`i''"
                }
                * View the files in the program folder
                if ("`programs'"=="programs") { 
                    if ("`adaptation'"!="") {
                        local touseprog`i' "${datalib}/`ctry'/`ctry'_`year'_`svy'/`ctry'_`year'_`svy'_`vm'_M_`va'_A_`clct'/Programs/`flname'"
                        view browse "`touseprog`i''"
                        `noi' di "`type'"
                        `noi' ds, varwidth(30) alpha
                        `noi' di ""
                    }
                    if ("`adaptation'"=="") {
                        local touseprog`i' "${datalib}/`ctry'/`ctry'_`year'_`svy'/`ctry'_`year'_`svy'_`vm'_M/Programs/`flname'"
                        view browse "`touseprog`i''"
                    }
                    return local programs`i' "`touseprog`i''"
                }

                * A DOCUMENT IS NOT A MODULE. doc and programs only open the
                * file: nothing was loaded, so nothing is sorted or kept for a
                * merge. The sort and -save- below ran for them too -- rc 111
                * with no data in memory, else a write of the caller's own data
                * -- and that was the click every section listing offered until
                * 1.16.2. The filename() form stays reachable when typed.
                if ("`doc'"=="doc") | ("`programs'"=="programs") {
                    return local filename`i' = "`flname'"
                    continue
                }

                * Sort and prepare data for merging
                if match("sort_household_hhmembers","*`type'*")==1 & ("`clct'"=="HLT") {
                    sort `sort_household_hhmembers'
                    cap: gen ctrycode = "`ctry'"
                    cap: gen year = `year'
                    order ctrycode year source `sort_household_hhmembers'
                    local merge "`sort_household_hhmembers'"
                    noi di "Sort: `sort_household_hhmembers' (module `type')"
                }

                if match("sort_adult_children","*`type'*")==1 & ("`clct'"=="HLT")  {
                    sort `sort_adult_children'
                    cap: gen ctrycode = "`ctry'"
                    cap: gen year = `year'
                    order ctrycode year source `sort_adult_children'
                    local merge "`sort_adult_children'"
                    noi di "Sort: `sort_adult_children' (module: `type')"
                }

                local merge`i' ""

                tempfile tmp`i'
                save `tmp`i'', replace

                return local filename`i' = "`flname'"
            }


        }
        if ("`file'"=="") & ("`filename'"=="") {
            noi di as err "No data for `country' available. Please check your selection and resubmit."
            exit 198
        }


        * Merge selected modules if more than one module is chosen
        if (`cntmod'>1 & "`nomerge'"=="") {
            use `tmp1', clear
            forvalues merge = 2(1)`i' {
                local k = `merge'-1
                merge `merge`k'' using `tmp`merge''
                `noi' tab _merge
                drop _merge                    
            }
        }

        * Recode specific variables as needed
        cap: recode windex5 8=.

        * Return the harmonization file name
        return local harmonization = "`file'"
        return add
    }

end


*===============================================================================
* List one section of a vintage, with a clickable link per file.
*
* A sub-program of _dtlb_load.ado, so Stata autoloads it with the file that uses
* it -- the sole-caller rule this package already follows (datalib.ado,
* ibge.ado). The listing itself is shared (1.16.2): _dl_fileaction prints it for
* this, for -datalib files- and for _foldernav's clicks, so all three look and
* click alike. A helper of its own would need an .ado slot, and datalib.pkg is
* at net install's 100-file ceiling.
*
* THE LINKS NO LONGER RE-ENTER -datalib-. Each used to run
* `datalib, <coords> filename("f") doc clear', which reached the filename()
* block, opened the file with -view browse-, and then -save-d the data in
* memory to a tempfile as if a module had been loaded: rc 111 with nothing in
* memory, and a pointless write of the caller's data otherwise. Nothing tested
* the click. The link is now the file's own action (the Viewer for text, the
* OS for a PDF, describe using for a .dta), which needs no coordinates.
*===============================================================================
capture program drop _dtlb_load_section
program define _dtlb_load_section, rclass
    version 15
    syntax , dir(string) section(string)

    * -confirm file "dir/."- is not a directory test in Stata and answered no
    * for a folder that exists. direxists() through mata is the idiom this
    * package already uses (datalib_countries.ado:27).
    *
    * THE SUB-FOLDERS TOO (#242). Doc and Programs are trees: -datalib create-
    * makes Doc/Questionnaires, Doc/Reports and Doc/Technical, and this
    * listing read the top level only, so a vintage laid out that way said
    * "Doc is present but holds no files". _dl_lstree walks the folder, gives
    * each file as a path relative to it (Reports/x.pdf), names as stored
    * (#159), and keeps the provenance sidecars apart. Sidecars are machinery,
    * not documents: listed, each would show as a clickable "document" and
    * double the count below. That helper now does what four copies of the
    * same sidecar filter did here, in _foldernav (DOC, PROGRAMS),
    * datalib_study and datalib_files.
    mata: st_local("_direxists", strofreal(direxists(st_local("dir"))))
    local list ""
    local _pj ""
    if ("`_direxists'"=="1") {
        _dl_lstree `"`dir'"'
        local list `"`r(files)'"'
        local _pj `"`r(sidecars)'"'
    }

    if ("`_direxists'"!="1") {
        di as text "  No " as result "`section'" as text " folder in this vintage."
        exit
    }
    if (`"`list'"'=="") {
        di as text "  " as result "`section'" as text " is present but holds no files."
        exit
    }

    * The count line, a rule, one linked name per line, a rule: the listing
    * every section view shares (see the header). The sidecars dropped above
    * go along, so a file that has one gets a [provenance] link (1.16.3 of
    * _dl_fileaction) without a second read of the share.
    _dl_fileaction `"`dir'"', section("`section'") names(`list') sidecars(`_pj')
    local n = r(n)

    return local n = `n'
    return local dir "`dir'"
    return local section "`section'"
end


* NOTE: the version-history block below opens `/*' and never closes it, so
* everything after it is comment to end of file. Anything that must EXECUTE
* goes above it. Appending a sub-program below cost a debugging cycle: the
* file loaded rc=0 and the program simply did not exist.
*  _foldernav lives in its own file (stata/src/_/_foldernav.ado) since v1.1.
*  It used to be defined inline below this program, which meant a clean
*  net-install could not resolve datalib's _foldernav calls until
*  _dtlb_load had run once in the session.
/*******************************************************
Version History

v1.01 (2024-08-18)
Enhancements:
Improved handling of the year and survey options to ensure the correct survey year is selected when not specified, defaulting to the latest available survey.
Added more robust logic for loading and merging data modules, ensuring appropriate sorting and variable management across multiple modules.
Enhanced the debugging functionality to provide clearer, noisier output when the DEBUG option is specified.
Implemented better error handling for missing or incorrect country, survey, and year inputs.
Improved folder navigation and file verification to handle more complex folder structures and subfolder depth.

v1.00 (2024-03-21)
Initial Release:
Developed the core utility for loading and processing survey data across different countries and years.
Introduced options to select specific surveys, modules, and collections.
Implemented basic error handling and default settings for common use cases.
Supported integration with master and adaptation file types, though master file handling was not fully implemented.
Included initial support for various modules and sorting mechanisms based on the selected collection.
