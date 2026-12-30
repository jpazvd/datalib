*******************************************************
* datalib_config: read the operator's datalib configuration
* Author: Joao Pedro Azevedo
* Co-author: Minh Cong Nguyen (World Bank)
*! v2.4.0 28Dec2026  list: nada is a link only when nada.ado is found, not whenever a catalogs.yaml is
* v2.3.0 17Dec2026  list: a library whose file server did not answer reads NO ANSWER; a server that answers clears an offline record (#230)
* v2.3.0 15Dec2026  list: the package version is read by __dtlb_pkgversion, shared with the catalogue (#226)
* v2.3.0 15Dec2026  list: a library on a drive Windows reports disconnected says so, not "not found" (#226)
* v2.3.0 15Dec2026  list: the package row shows the package version (stata.trk or VERSION); the datalib.ado stamp gets its own row (#219)
* v2.2.2 14Dec2026  list: datalib's own folder (~/.datalib) is named, and a folder not made yet is marked (#214)
* v2.2.1 13Dec2026  list: the catalogue cache folder and which setting chose it
* v2.2.0 13Dec2026  libraryid: give an existing library its id
* v2.1.0 12Dec2026  naming: help and messages say datalib <verb>
*! v1.15.5  2026-11-22  the scratch-library note agrees in number: "1 ... is", "n ... are"
*******************************************************
* Mostly an alias for -getuserconfig-, under the datalib_* name used by the R
* and Python legs (datalib_config() there). Every option EXCEPT list and
* retryvolumes is passed through unchanged, and in that case every r() result
* is the one getuserconfig returned.
*
* list and retryvolumes are handled here and exit before the getuserconfig
* call, so neither reaches it and neither leaves anything in r() -- not even
* _dtlb_config_list's own r(n_sources)/r(winner), because the list branch
* exits without -return add-. They report and repair state that belongs to
* this package rather than to the configuration file.
*
* The help file has said this since both options landed; this header did not,
* and the manuscript inherited the header's version of it.
*
* The command it wraps is deliberately NOT datalib-specific: one config file is
* meant to serve sibling tools, and only the `datalib:` key belongs to this
* package. The alias exists so the three languages name the same operation.
*
* Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
* stata/src/d/datalib_config.ado (there v0.9.3). Generalized: upstream's
* -init- branch (which called datalib_root, find to bootstrap a config file) is
* not carried. The bootstrap it existed for is served instead by getuserconfig's
* -create- option, which writes only what is missing and never guesses a root.
*******************************************************

capture program drop datalib_config
program define datalib_config, rclass

    version 15

    syntax [, USER(string) CONFIG(string) CONFIGDIR(string) QUIETly EDIT CREATE ROOT(string) LIST RETRYVolumes CLEARCache OPEN(string) LIBraries LIBRARYid NEW]

    * Any call re-reads catalog_cache: from datalib_config.yml next time the
    * cache folder is asked for (2.2.0): the answer is remembered for the
    * session, and this command is where someone who edited the file comes.
    global DTLB_CC_READ

    * ---- libraryid: give an existing library its id, once ------------------
    * THE ID IS WHAT IDENTIFIES A LIBRARY ACROSS MACHINES (2.2.0): the root as
    * typed cannot, because one person's L:/datalib is another's network path.
    * datalib makelib writes one into every new marker; a library built any
    * other way gets it here, from someone with write access, once. An id that
    * is there is reported and never replaced -- every per-user cache of the
    * library is keyed by it. A root this user cannot write to is refused, and
    * the line to add is printed for someone who can.
    *
    * -new- REPLACES IT (review of #191). Copying a library folder copies its
    * marker, id included, so a copy that is to be a library of its own -- a
    * subset taken for travel, a test copy -- shares the original's id and,
    * with it, the original's per-user cache. -new- gives such a folder an id
    * of its own. It is never the default: on the original it would orphan
    * every cache keyed by the old id, which the next scan rebuilds.
    if ("`new'"!="" & "`libraryid'"=="") {
        di as err `"{p}{bf:new} goes with {bf:libraryid}: {bf:datalib config, libraryid new root(}{it:path}{bf:)}.{p_end}"'
        exit 198
    }
    if ("`libraryid'"!="") {
        local _r `"`root'"'
        if (`"`_r'"'=="") local _r `"${datalib}"'
        if (`"`_r'"'=="") {
            di as err `"{p}{bf:libraryid} needs the library: {bf:datalib config, libraryid root(}{it:path}{bf:)}.{p_end}"'
            exit 198
        }
        local _r = subinstr(`"`_r'"', "\", "/", .)
        mata: st_local("_rx", strofreal(direxists(st_local("_r"))))
        if ("`_rx'"!="1") {
            di as err `"{p}No folder at {bf:`_r'}.{p_end}"'
            exit 601
        }
        capture __dtlb_libdir, root(`"`_r'"')
        local _lay = cond(_rc, "none", `"`r(layout)'"')
        local _id  = cond(_rc, "", `"`r(id)'"')
        return local root `"`_r'"'
        if (`"`_id'"'!="" & "`new'"=="") {
            di as text `"{p}{bf:`_r'} already has an id: {bf:`_id'}. Left as it is. If this folder is a copy of another library, {bf:datalib config, libraryid new} gives it one of its own.{p_end}"'
            return local  id      `"`_id'"'
            return scalar written = 0
            exit 0
        }
        * Not a library by its marker: one by its structure may still get a
        * dot-directory, because a maintainer asked; anything else is refused.
        if ("`_lay'"=="none") {
            capture _dl_islib `"`_r'"'
            if (_rc | r(islib)!=1) {
                di as err `"{p}{bf:`_r'} is not a datalib library, so it gets no id.{p_end}"'
                exit 459
            }
            capture mkdir `"`_r'/.datalib"'
        }
        local _rid = cond("`new'"!="", "replaceid", "")
        capture __dtlb_libdir, root(`"`_r'"') setid `_rid'
        local _set  = cond(_rc, 0, r(idset))
        local _irc  = cond(_rc, _rc, r(idrc))
        local _new  `"`r(newid)'"'
        local _mk   `"`r(marker)'"'
        if (`"`_mk'"'=="") local _mk `"`_r'/.datalib/marker"'
        return local oldid `"`_id'"'
        if (`_set'==1) {
            if (`"`_id'"'!="") di as text `"{p}Replaced id {bf:`_id'} with {bf:`_new'} in {bf:`_mk'}. This folder no longer shares a cached catalogue with the library it was copied from; the next scan builds its own.{p_end}"'
            else di as text `"{p}Wrote id {bf:`_new'} into {bf:`_mk'}. Per-user caches of this library are keyed by it from the next scan.{p_end}"'
            return local  id      `"`_new'"'
            return local  marker  `"`_mk'"'
            return scalar written = 1
            exit 0
        }
        local _inpl ""
        if (`"`_id'"'!="") local _inpl ", in place of its id line"
        di as err `"{p}Could not write the id into {bf:`_mk'} (rc `_irc'): the library is read-only to you. Someone with write access can add this line to that file, creating it if it is not there`_inpl':{p_end}"'
        di as res `"    id: `_new'"'
        return local  newid   `"`_new'"'
        return local  marker  `"`_mk'"'
        return scalar written = 0
        exit 603
    }

    * ---- list: every configuration found, which one wins, and its state ----
    * "Which datalib am I running, against which root?" is two questions, and
    * a user with more than one answer to either has no way to see it. Both
    * are reported, because the package matters as much as the root: two
    * different packages can both provide -datalib- and whichever is first on
    * the adopath wins silently.
    if ("`list'"!="") {
        _dtlb_config_list
        return add
        exit
    }

    * EMPTY THE LOCAL CACHE. Scoped to the datalib cache directory and nothing
    * else: not the catalogues beside the libraries, which are shared and not
    * this machine to discard. Everything removed is regenerable by one rescan,
    * which is what makes it safe to offer as a single click -- and it says what
    * it removed rather than reporting silence.
    * THE DECLARED LIBRARIES, as data rather than as a table. A sibling program
    * is not reachable from outside the file that hosts it, so without a door
    * like this the block could only be exercised through the rendered report --
    * which tests the renderer as much as the reader, and cannot be pointed at
    * a fixture file, because the config directory comes from the environment
    * and Stata cannot set an environment variable.
    *
    * Useful on its own terms too: a script can ask what is declared without
    * parsing a report written for a person.
    if ("`libraries'"!="") {
        local _cf `"`config'"'
        if (`"`_cf'"'=="") {
            local _cd : environment DATALIB_CONFIG_DIR
            if (`"`_cd'"'=="") {
                local _ch : environment USERPROFILE
                if (`"`_ch'"'=="") local _ch : environment HOME
                local _cd `"`_ch'/.config"'
            }
            local _cf `"`_cd'/datalib_config.yml"'
        }
        local _u `"`user'"'
        if (`"`_u'"'=="") local _u "`c(username)'"
        _dtlb_cfglibs, file(`"`_cf'"') user(`"`_u'"')
        return scalar n = r(n)
        return local  file `"`_cf'"'
        exit 0
    }
    * OPEN A FOLDER, rather than run anything in it. The library report makes
    * the alias the link that RUNS datalib and the path the link that BROWSES,
    * so the two questions a reader has about a library -- what is in it, and
    * where is it -- stop being the same click.
    *
    * The platform branch is _dl_fileaction's, not repeated here: it already
    * knows that Windows needs "start" with an empty title argument, that POSIX
    * needs single quotes because double quotes still expand $ and backticks,
    * and that a path containing a quote gets no action at all.
    if (`"`open'"'!="") {
        * EXISTENCE, NOT WRITABILITY. The directory test used to be
        * -confirm new file <path>/.x-, which asks "could I CREATE a file
        * here" and answers no for a directory that exists and is read-only,
        * or that sits on a share mounted without write permission. Opening a
        * folder in a file browser needs neither, so a perfectly openable
        * library answered "Nothing to open" -- and a read-only reference
        * archive is exactly the kind this report lists. direxists() asks the
        * question actually being asked, and writes nothing. (Copilot, PR #145.)
        capture confirm file `"`open'"'
        local _isfile = (_rc==0)
        mata: st_local("_isdir", strofreal(direxists(st_local("open"))))
        if ("`_isdir'"!="1" & !`_isfile') {
            di as err `"{p}Nothing to open at {bf:`open'}.{p_end}"'
            exit 601
        }
        _dl_fileaction `"`open'"', folder
        if (`"`r(action)'"'=="") {
            di as err `"{p}That path cannot be opened safely: it contains a quote.{p_end}"'
            exit 198
        }
        capture noisily `r(action)'
        if (_rc) di as text `"{p}Could not open it. The path is: {bf:`open'}{p_end}"'
        exit 0
    }

    if ("`clearcache'"!="") {
        _dtlb_catalog, clearcache
        local ne = r(n_erased)
        local cd `"`r(dir)'"'
        local od `"`r(olddir)'"'
        di as text ""
        di as text "  cleared " as result "`ne'" as text " file(s) from " `"`cd'"'
        if (`"`od'"'!="") di as text "  and from " `"`od'"' " (where datalib 2.1 kept them)"
        di as text "  The libraries themselves are untouched. The next listing of each"
        di as text "  will read the catalogue beside it, or rebuild it if there is none."
        di as text ""
        return scalar n_erased = `ne'
        return local  dir `"`cd'"'
        exit
    }

    * Forget which volumes were recorded unreachable. _dl_islib skips a
    * recorded volume WITHOUT probing it, which is the point -- but a drive
    * that comes back would stay invisible, so the record has to be
    * forgettable, and by a command rather than by knowing which file to
    * delete.
    if ("`retryvolumes'"!="") {
        capture __dtlb_userhome
        if (_rc) {
            display as error "datalib_config: cannot locate your home directory"
            exit 198
        }
        local dhome = subinstr(`"`r(datalib_home)'"', "\", "/", .)
        local memof `"`dhome'/offline_volumes.txt"'

        local cleared ""
        capture confirm file `"`memof'"'
        if (_rc==0) {
            tempname rh
            file open `rh' using `"`memof'"', read text
            file read `rh' rline
            while (r(eof)==0) {
                local rv = strtrim(upper(`"`macval(rline)'"'))
                if (`"`rv'"'!="") {
                    global dtlb_dead_`rv' ""
                    local cleared `"`cleared' `rv'"'
                }
                file read `rh' rline
            }
            file close `rh'
            capture erase `"`memof'"'
        }
        global dtlb_deadmemo_loaded ""

        * The OS-state cache has to go too, or this command does nothing for
        * the case it exists to serve. _dl_islib asks __dtlb_volstate only when
        * ${dtlb_volstate_<V>} is EMPTY, and skips a drive whenever that cache
        * reads "disconnected" -- so clearing only the dead-memo left a
        * reconnected drive still cached as disconnected and still skipped.
        * The faster guard, added later, quietly defeated the escape hatch.
        * Cleared for every letter because nothing records which were asked.
        * dtlb_dead_<V> too: until 2.3.0 the disconnected guard set it
        * in-session WITHOUT writing the memo file, so clearing only what the
        * file listed left the session flag standing. Since 2.3.0 (#226) that
        * guard sets neither -- a "disconnected" answer is asked again on
        * every call -- so this is now the reset for a PROBE that failed;
        * clearing every letter stays, as the cheap and complete answer.
        foreach L in A B C D E F G H I J K L M N O P Q R S T U V W X Y Z {
            global dtlb_volstate_`L' ""
            global dtlb_dead_`L'     ""
        }

        if (`"`cleared'"'=="") {
            display as text "No volumes were recorded unreachable; nothing to forget."
        }
        else {
            display as text `"Forgot:`cleared'. They will be probed again on the next lookup, which costs the operating system's timeout if a drive is still down."'
        }
        exit
    }

    getuserconfig, user(`"`user'"') config(`"`config'"') configdir(`"`configdir'"') ///
                   root(`"`root'"') `quietly' `edit' `create'
    return add

end


* --- which configurations exist, and which one is in force -------------------
capture program drop _dtlb_config_list
*===============================================================================
* _dtlb_config_list : what this installation is, and every library it knows
*===============================================================================
* WHY THIS SHOWS MORE THAN THE ACTIVE ROOT.
*
* It used to print the root in force and the sources it could have come from.
* That answers "what am I pointed at", which is only useful to someone who
* already knows what else there is. Anyone with more than one archive -- a
* production library, a staging one, a demo -- has to remember the paths and
* retype them, and a path retyped from memory is a path typed wrong.
*
* So it lists every library this machine has scanned, marks the one in force,
* and makes the others clickable. The registry is not a new file to maintain:
* the local catalogue cache already holds one mirror per library scanned, and
* each mirror records the root it describes. The set of files IS the set of
* libraries.
*
* NOTHING HERE TOUCHES THE NETWORK. Ages and vintage counts are read from the
* local mirrors; reachability goes through _dtlb_config_state, which consults
* the dead-volume memo rather than probing. A status command that hangs while
* explaining why datalib hangs would be a poor joke, and this one is reached
* precisely when something is already wrong.
*===============================================================================
program define _dtlb_config_list, rclass
    version 16

    local W 90

    di as text ""
    di as text "  datalib configuration"
    di as text "  {hline `W'}"

    * ---- which PACKAGE is answering, and which version of it ----------------
    * The PACKAGE matters as much as the root -- two installs can both provide
    * -datalib- and the one first on the adopath wins silently.
    *
    * TWO VERSIONS, LABELLED (#219). This row used to print datalib.ado's own
    * `*!' stamp as "package". A stamp is the version of one FILE, and until
    * 2.3.0 each PR raised it again, so 2.2.1 installed read "package v2.2.3"
    * -- and `which datalib', which prints the same stamp, agreed. Both looked
    * like the wrong release installed. The package version is read from where
    * the package records it (stata.trk for an install, VERSION for a
    * checkout), and the stamp gets its own row.
    *
    * THE READING IS __dtlb_pkgversion's (#226), shared with the catalogue,
    * which records the same version in its sidecar and scan log. Captured:
    * this report is where a broken install is diagnosed, so a helper missing
    * from one is said, not fatal.
    local dlfile ""
    local dlver  "unknown"
    local pkgver "unknown"
    local pkgfrom ""
    local origin "unknown"
    local npkg 0
    local trkfile ""
    local trkbad 0
    capture __dtlb_pkgversion
    local pvrc = _rc
    if (`pvrc'==0) {
        local dlfile  `"`r(ado_file)'"'
        local dlver   "`r(ado_stamp)'"
        local pkgver  `"`r(version)'"'
        local pkgfrom `"`r(source)'"'
        local origin  "`r(origin)'"
        local npkg    = r(n)
        local trkfile `"`r(trkfile)'"'
        local trkbad  = r(trkbad)
    }
    if (`pvrc') {
        di as text "  package      " as result "unknown" as text ///
            "  could not be read (__dtlb_pkgversion, r(`pvrc')); reinstall datalib"
    }
    else if (`"`dlfile'"'!="") {
        if ("`origin'"=="installed") {
            if (`trkbad') {
                di as text "  package      " as result "unknown" as text ///
                    "  could not read " `"`trkfile'"'
            }
            else if (`"`trkfile'"'=="") {
                di as text "  package      " as result "unknown" as text ///
                    "  in PLUS, but no stata.trk there (copied by hand?)"
            }
            else if (`npkg'==0) {
                di as text "  package      " as result "unknown" as text ///
                    "  stata.trk has no datalib entry (copied by hand?)"
            }
            else {
                local _src `"`pkgfrom'"'
                if (`"`_src'"'=="") local _src "(source not recorded)"
                di as text "  package      " as result "`pkgver'" as text ///
                    "    installed from " `"`_src'"'
            }
            if (`npkg' > 1) {
                di as text "               " as error "`npkg' datalib entries in stata.trk" ///
                    as text "; {cmd:ado uninstall datalib} will refuse. See {cmd:ado dir}."
            }
        }
        else if ("`origin'"=="checkout") {
            di as text "  package      " as result "`pkgver'" as text ///
                "    checkout " `"`pkgfrom'"'
        }
        else {
            di as text "  package      " as result "unknown" as text ///
                "  not installed by net install, and no VERSION above the file"
        }
        di as text "  datalib.ado  " as result "v`dlver'" as text "   " `"`dlfile'"'
    }
    else di as text "  package      " as error "datalib.ado not on the adopath"

    * ---- who and where. Both are configuration: a shared library behaves ----
    * ---- differently per user, and a cache is per machine. --------------------
    di as text "  session      " as result "`c(username)'" as text " on " ///
        as result "`c(hostname)'" as text "   `c(os)', Stata `c(stata_version)'"

    * ---- which configuration file is actually answering --------------------
    * TWO FILES CAN SUPPLY THE ROOT, and until now nothing said which one did.
    * getuserconfig reads user_config.yml first and datalib_config.yml second,
    * so a value can come from either -- and -datalib config, edit- opens the
    * FIRST that exists, which is not necessarily the one in force. That is how
    * you end up editing a generic file, seeing no datalib settings in it, and
    * having no way to tell whether you are even in the right file.
    *
    * Both are named here, the one that supplied the value is marked, and each
    * carries its own edit link -- config() names the file, so the link opens
    * the one you pointed at rather than the one the search happens to reach
    * first.
    *
    * getuserconfig PUBLISHES ${datalib} as a side effect, which a report has
    * no business doing, so the global is put back exactly as it was found.
    local _dlsave `"${datalib}"'
    capture quietly getuserconfig
    local cfgstage "`r(source_stage)'"
    local cfgsrc  `"`r(source_file)'"'
    local cfgroot `"`r(datalib)'"'
    global datalib `"`_dlsave'"'

    local cdir : environment DATALIB_CONFIG_DIR
    if (`"`cdir'"'=="") {
        local chome : environment USERPROFILE
        if (`"`chome'"'=="") local chome : environment HOME
        local cdir `"`chome'/.config"'
    }

    di as text ""
    di as text "  configuration"
    di as text "  {hline `W'}"
    * BOTH FILES ARE ALWAYS LISTED, present or not.
    *
    * Skipping the absent one silently is what made the message below name
    * "either file" while the reader could see only one of them. Reported from
    * a live machine: user_config.yml existed and carried no root, so the
    * report named a second file that was invisible, offered no way to make
    * it, and left the operator with nothing to click. The second file is also
    * the ONLY place a -libraries:- block is read from, so an operator without
    * it cannot declare a library at all and has no way to find that out.
    *
    * An absent file is therefore a row too, carrying the link that creates
    * it. -create- is additive -- it writes the file or appends this user's
    * block, and never rewrites a block that is already there -- so offering
    * it here cannot cost anybody a configuration they already had.
    local nseen 0
    foreach _cf in user_config datalib_config {
        local _cp `"`cdir'/`_cf'.yml"'
        capture confirm file `"`_cp'"'
        local _has = (_rc==0)
        * The path goes in BARE. A {stata "..."} command is scanned to its
        * first inner quote, so neither "path" nor a compound quote can
        * survive inside one -- both truncate the command at the quote.
        * A config directory holding a space therefore has no working
        * link, and the row still prints the path to copy.
        if (`_has') {
            local ++nseen
            local _mark " "
            local _note ""
            if (`"`_cp'"'==`"`cfgsrc'"') {
                local _mark "*"
                local _note "  supplies the root in force"
            }
            di as text "  " as result "`_mark'" as text " " ///
                `"`_cp'"' _col(56) `"{stata "datalib config, edit config(`_cp')":edit}"' ///
                as text "`_note'"
        }
        else {
            di as text "    " `"`_cp'"' _col(56) ///
                `"{stata "datalib config, create config(`_cp')":create}"' ///
                as text "  not present"
        }
    }
    if (`nseen'==0) {
        di as text "  no configuration file in " `"`cdir'"'
        di as text "  " `"{stata "datalib config, create":create one}"'
    }
    else {
        * Only three stages exist -- getuserconfig sets "unset" and then either
        * config_generic or config_package -- and none of them is a phrase to
        * put in front of a reader.
        if (`"`cfgroot'"'!="") {
            di as text "    datalib root = " as result `"`cfgroot'"'
            if ("`cfgstage'"=="unset" | `"`cfgsrc'"'=="") {
                di as text "    ...but not from either file above: something else set it" ///
                    " this session. " ///
                    `"{stata "datalib config, list":recheck}"'
            }
        }
        else {
            * TWO REMEDIES, AND THE DIFFERENCE BETWEEN THEM IS THE POINT.
            * Only -datalib_root, set- was offered here, and it writes
            * nothing: an operator who follows it is back at this same
            * report on the next start, having been told the fix and given
            * the temporary one. The writer is named first because "no root
            * anywhere" is a question about configuration, not about this
            * session.
            *
            * The writer is NOT a link. A {stata} link runs what it says, and
            * what it says here is the placeholder -- one stray click would
            * append a block whose root is the literal word "path". The
            * session command stays clickable because setting a global to a
            * placeholder costs nothing and is undone by the next call.
            di as text "    no datalib root in either file above"
            di as text "    to keep one:  {bf:datalib config, create root(}{it:path}{bf:)}" ///
                "   writes it into your block"
            di as text "    for this session only:  " ///
                `"{stata "datalib root, root(path) set":datalib root, root(}{it:path}{bf:) set}"'
        }
    }

    * ---- the libraries -----------------------------------------------------
    local active "${datalib}"
    capture _dl_islib `"`active'"'
    if (_rc==0) local active `"`r(path)'"'
    local activen = lower(subinstr(`"`active'"', "\", "/", .))

    capture _dtlb_catalog, registry
    local ndir `"`r(dir)'"'
    local nfiles = r(n_files)
    local odir `"`r(olddir)'"'
    local nold = r(n_oldfiles)
    if (missing(`nold')) local nold 0
    capture _dtlb_catalog, cachedir
    local nsrc "`r(src)'"
    local ncfg `"`r(cfgfile)'"'

    di as text ""
    di as text "  libraries mapped on this machine"
    di as text "  {hline `W'}"
    di as text "    " %-9s "alias" _col(16) "library" _col(52) "state" ///
        _col(68) "vint" "  last scan"

    local nlib 0
    local nmissing 0
    local nscratch 0
    local seen_active 0

    * SCRATCH LIBRARIES ARE NOT MAPPED LIBRARIES. Anything under the Stata
    * temp directory is a fixture built by a test or a demo built to be thrown
    * away; each one leaves a mirror, and they accumulate. Measured on this
    * machine after a day of gate runs: 17 of 22 rows were scratch, which is a
    * report nobody reads. They are counted and named as a total, not listed.
    local tmproot = lower(subinstr(`"`c(tmpdir)'"', "\", "/", .))
    if (substr(`"`tmproot'"', -1, 1)=="/") local tmproot = substr(`"`tmproot'"', 1, length(`"`tmproot'"')-1)
    capture frame dtlb_registry: quietly count
    local nreg = cond(_rc, 0, r(N))

    * ONE DEMO, NOT ALL OF THEM. A demo library is built to be practised on and
    * thrown away; datalib_makelib stamps every one with "demo: true", and each
    * leaves a mirror. Four of them listed beside two real archives is a report
    * about the test suite rather than about the machine. One is kept -- the
    * most recently scanned, so the link opens the one still being used -- and
    * the rest are counted.
    *
    * STATE IS DECIDED BEFORE ANYTHING PRINTS, because "which demo is newest"
    * cannot be answered while walking the rows in order.
    * DECLARED LIBRARIES COME FIRST, in the order they are written. The cache
    * records what has been SCANNED, which is a different question: a library
    * you have declared but not yet opened belongs on this list, and a scratch
    * fixture you opened once does not. So the config leads and the cache fills
    * in the counts.
    capture _dtlb_cfglibs, file(`"`cdir'/datalib_config.yml"') user("`c(username)'")
    local ndecl = cond(_rc, 0, r(n))

    local ndemo 0
    local nhidden 0
    local demopick 0
    local demostamp ""
    forvalues i = 1/`nreg' {
        frame dtlb_registry {
            local rt = root[`i']
            local st = scanned_at[`i']
        }
        local rtn = lower(subinstr(`"`rt'"', "\", "/", .))
        if (`"`tmproot'"'!="" & strpos(`"`rtn'"', `"`tmproot'"')==1) continue
        if (!regexm(`"`rtn'"', "^([a-z]:|//)")) continue
        _dtlb_config_probe, root(`"`rt'"')
        if (r(isdemo)==1) {
            local ++ndemo
            if (`"`st'"' > `"`demostamp'"') {
                local demostamp `"`st'"'
                local demopick  = `i'
            }
        }
    }

    local declpaths ""
    forvalues d = 1/`ndecl' {
        frame dtlb_cfglibs {
            local dal = alias[`d']
            local dpt = path[`d']
        }
        local dptn = lower(subinstr(`"`dpt'"', "\", "/", .))
        local declpaths `"`declpaths' "`dptn'""'

        * The counts come from the cache if this library has ever been scanned,
        * and are simply absent if it has not -- which is honest, and is the
        * one thing declaring a library cannot tell you.
        local dst ""
        local dnv "."
        forvalues i = 1/`nreg' {
            frame dtlb_registry {
                local rt = root[`i']
            }
            if (lower(subinstr(`"`rt'"', "\", "/", .))==`"`dptn'"') {
                frame dtlb_registry {
                    local dst = scanned_at[`i']
                    local dnv = n_vintages[`i']
                }
                continue, break
            }
        }
        local ++nlib
        _dtlb_config_row, root(`"`dpt'"') stamp(`"`dst'"') n(`dnv') ///
            alias(`"`dal'"') active(`"`activen'"') width(`W')
        if (r(missing)==1)  local ++nmissing
        if (r(isactive)==1) local seen_active 1
    }

    forvalues i = 1/`nreg' {
        frame dtlb_registry {
            local rt = root[`i']
            local st = scanned_at[`i']
            local nv = n_vintages[`i']
        }
        local rtn = lower(subinstr(`"`rt'"', "\", "/", .))
        if (`"`tmproot'"'!="" & strpos(`"`rtn'"', `"`tmproot'"')==1) {
            local ++nscratch
            continue
        }
        * A RELATIVE ROOT CANNOT NAME A LIBRARY, so it is not listed as one.
        * Roots are recorded absolute now; anything relative was written before
        * that and is unusable by construction -- it identifies a folder only
        * in combination with a working directory nobody wrote down. Counted
        * with the scratch, and cleared with them.
        if (!regexm(`"`rtn'"', "^([a-z]:|//)")) {
            local ++nscratch
            continue
        }
        if (`: list posof `"`rtn'"' in declpaths' > 0) continue
        _dtlb_config_probe, root(`"`rt'"')
        if (r(isdemo)==1 & `i'!=`demopick') {
            local ++nhidden
            continue
        }
        local ++nlib
        _dtlb_config_row, root(`"`rt'"') stamp(`"`st'"') n(`nv') ///
            active(`"`activen'"') width(`W')
        if (r(missing)==1)  local ++nmissing
        if (r(isactive)==1) local seen_active 1
    }

    * The library in force need not have been scanned yet -- a root set this
    * session has no mirror until something reads it. Showing it anyway is the
    * point: this is the list of libraries you can reach, not a list of files.
    if (`"`active'"'!="" & !`seen_active') {
        local ++nlib
        _dtlb_config_row, root(`"`active'"') stamp("") n(.) ///
            active(`"`activen'"') width(`W')
        if (r(missing)==1) local ++nmissing
    }

    if (`nlib'==0) {
        di as text "  none yet. Set one with " ///
            `"{stata "datalib root, root(path) set":datalib root, root(}{it:path}{bf:) set}"' ///
            as text ", or build a practice"
        di as text "  library with " `"{stata "datalib makelib, families(demo)":datalib makelib, families(demo)}"' as text "."
    }
    di as text "  {hline `W'}"
    * WHERE AN ALIAS COMES FROM, said to the only reader who needs to know it:
    * the one whose alias column is empty. Declared libraries are read from
    * datalib_config.yml alone -- not from user_config.yml, which is shared
    * with other tooling and whose reader sees five flat keys, so a nested
    * block there would put those tools behind a parser change they did not
    * ask for. That asymmetry with the ROOT, which does fall back across both
    * files, is exactly the kind of thing a reader cannot deduce from a table
    * of blanks.
    * Only when there ARE rows to contrast with. With nothing scanned either,
    * the "none yet" message above has already said it, and "the rows above"
    * would point at an empty table.
    if (`ndecl'==0 & `nlib'>0) {
        di as text "  no library is DECLARED; the rows above are the ones this" ///
            " machine has scanned."
        di as text "  Declaring one names it and keeps it listed: add a " ///
            as result "libraries:" as text " block under your" ///
            " username in " as result "datalib_config.yml" as text "."
    }
    if (`nlib'>0) {
        di as text "  " as result "*" as text " is in force now. Click any other library to switch to it."
        if (`nmissing'>0) {
            di as text "  " as result "`nmissing'" as text ///
                " of `nlib' no longer present -- their cached copies can be cleared below."
        }
        if (`nscratch'>0) {
            * "librarie(s)" is not a word -- the singular is library and the
            * plural libraries, so the "(s)" trick that works for file(s) does
            * not work here. The count is in hand, so the form is chosen.
            * (Copilot, PR #145.) The verb agrees too, as it does for the demo
            * line below: "1 scratch library ... is", not "... are".
            local _sw = cond(`nscratch'==1, "library", "libraries")
            local _sv = cond(`nscratch'==1, "is", "are")
            di as text "  " as result "`nscratch'" as text ///
                " scratch `_sw' under the Stata temp directory `_sv' not listed."
        }
        if (`nhidden'>0) {
            local _hw = cond(`nhidden'==1, "library", "libraries")
            local _hv = cond(`nhidden'==1, "is", "are")
            di as text "  " as result "`nhidden'" as text ///
                " further demo `_hw' `_hv' not listed; the newest one stands for them."
        }
    }

    * ---- the cache ---------------------------------------------------------
    di as text ""
    di as text "  catalogue cache"
    di as text "  {hline `W'}"
    * DATALIB'S OWN FOLDER (2.2.1, #214), named because a missing one was
    * invisible: 2.2.0 never made it, so on a fresh machine the per-user copy
    * was never kept, and nothing on this screen said why. A folder not made
    * yet is said to be so; the next scan makes it.
    local _hm ""
    capture __dtlb_userhome
    if (_rc==0) local _hm = subinstr(`"`r(datalib_home)'"', "\", "/", .)
    if (`"`_hm'"'!="") {
        mata: st_local("_hmx", strofreal(direxists(st_local("_hm"))))
        if (`_hmx') di as text "  home         " `"`_hm'"'
        else        di as text "  home         " `"`_hm'"' as text "   (not made yet: the next scan makes it)"
        di as text "               datalib's own folder on this machine: your catalogue copies (by default),"
        di as text "               the registry cache, the audit log and the offline-volume memo"
    }
    mata: st_local("_ndx", strofreal(direxists(st_local("ndir"))))
    if (`_ndx') di as text "  local        " `"`ndir'"'
    else        di as text "  local        " `"`ndir'"' as text "   (not made yet: the next scan makes it)"
    * Which setting chose the folder, so moving it is one look away.
    if ("`nsrc'"=="session") di as text "               set for this session by " as result "${datalib_catalog_cache}" as text " (global datalib_catalog_cache)"
    else if ("`nsrc'"=="config") di as text "               set by catalog_cache: in " `"`ncfg'"'
    else di as text "               the default; to move it, add catalog_cache: {it:folder} to your block in datalib_config.yml"
    local _rw = cond(`nreg'==1, "library", "libraries")
    di as text "               " as result "`nfiles'" as text " file(s) for `nreg' `_rw'   " ///
        `"{stata "datalib config, clearcache":clear}"'
    if (`nold' > 0) {
        di as text "  2.1 folder   " `"`odir'"'
        di as text "               " as result "`nold'" as text " file(s) left by datalib 2.1: still read, moved as each library is saved   " ///
            `"{stata "datalib config, clearcache":clear}"'
    }
    di as text "  shared       " as result "<library>/.datalib/" as text ///
        "   written beside each library on a scan,"
    di as text "               so one scan serves everyone who reads that archive."

    * ---- the integrations --------------------------------------------------
    * READY means the code is here AND whatever it needs to run is set. A row
    * that says "installed" while the key is missing has told you nothing you
    * could act on, which is the only reason to print a status line at all.
    di as text ""
    di as text "  integrations"
    di as text "  {hline `W'}"

    * nada is asked for first (2.4.0). The row keyed on catalogs.yaml alone, so
    * a registry left in PLUS by an older install made it a link to a command
    * that was not there -- the rule below, broken. Seen on 28 Dec 2026: a
    * 10 Aug build's catalogs.yaml in PLUS, and no nada.ado on the adopath.
    capture findfile nada.ado
    if (_rc) di as text "  nada" _col(16) as text "not installed"
    else {
        capture findfile catalogs.yaml
        if (_rc==0) {
            local cfile `"`r(fn)'"'
            local ncat 0
            tempname ch
            capture file open `ch' using `"`cfile'"', read text
            if (_rc==0) {
                file read `ch' cl
                while (r(eof)==0) {
                    if (regexm(`"`macval(cl)'"', "^[a-z0-9_]+:")) local ++ncat
                    file read `ch' cl
                }
                file close `ch'
            }
            di as text "  " `"{stata "help nada":nada}"' _col(16) as result "ready" ///
                as text "        `ncat' catalogue(s) registered   " ///
                `"{stata "help _dtlb_catalogregistry":which}"'
        }
        else di as text "  " `"{stata "help nada":nada}"' _col(16) as error "no catalogue registry found"
    }

    * THE NAME IS THE LINK, and only when the command is actually here. A help
    * link to something not installed opens an error, which is a worse answer
    * than plain text -- so an absent integration is named without one.
    capture findfile ibge.ado
    if (_rc==0) {
        di as text "  " `"{stata "help ibge":ibge}"' _col(16) as result "ready" ///
            as text "        Brazilian microdata (IBGE)"
    }
    else di as text "  ibge" _col(16) as text "not installed"

    * The KEY IS NEVER PRINTED, only whether one is set. A configuration report
    * that echoes a credential turns every pasted log into a disclosure.
    * IPUMS has no command of its own to open -- it is reached through the
    * extract helpers -- so its row carries no link.
    capture findfile __dtlb_ipums_api_read.ado
    local _anyint 0
    if (_rc==0) {
        local _anyint 1
        local ik : environment IPUMS_API_KEY
        if (`"`ik'"'!="") di as text "  ipums" _col(16) as result "ready" as text "        IPUMS_API_KEY is set"
        else              di as text "  ipums" _col(16) as text "waiting" as text "      set IPUMS_API_KEY to enable"
    }

    di as text "  {hline `W'}"
    di as text `"{p 2 2 2}An integration named above is a link to its help, which opens only for the ones installed here. {bf:ready} means the code is present {it:and} what it needs to run is set.{p_end}"'
    di as text ""

    * Kept for callers: datalib_config's list branch documents that it returns
    * these, and something reading them should not break because the report
    * around them was rewritten.
    return scalar n_sources = `nlib'
    return scalar n_libs    = `nlib'
    return scalar n_missing = `nmissing'
    return scalar n_scratch = `nscratch'
    return scalar n_demo    = `ndemo'
    * How many demos were WITHHELD, which is what the note reports. n_demo
    * counts every demo including the declared ones that are shown, so it
    * cannot stand in for this.
    return scalar n_hidden  = `nhidden'
    return scalar n_declared = `ndecl'
    return local  winner    `"`active'"'
    return local  cachedir  `"`ndir'"'
    * r(version) is the PACKAGE version since 2.3.0 (#219); it was the
    * datalib.ado stamp, which is now r(ado_stamp).
    return local  version    "`pkgver'"
    return local  ado_stamp  "`dlver'"
    return local  pkg_origin "`origin'"
    return local  pkg_from   `"`pkgfrom'"'
    return scalar n_pkg_entries = `npkg'
end


*===============================================================================
* _dtlb_config_row : one library, rendered
*===============================================================================
* Split out because the active library is drawn from a different source than
* the mapped ones and must still look identical. Two renderers would drift.
*===============================================================================
capture program drop _dtlb_config_row
program define _dtlb_config_row, rclass
    version 16
    * active() IS OPTIONAL, because "no library in force" is a real state and
    * not a caller mistake. Stata's -syntax- treats a REQUIRED option given
    * empty as one that was not given at all, so active(`"`activen'"') with an
    * empty ${datalib} raised "option active() required" and took the whole
    * report down with r(198) -- at the first row it had to draw.
    *
    * Reproduced on a fresh session: nothing has set ${datalib} yet, the
    * report deliberately restores it to empty after asking getuserconfig, and
    * then every library it knows is a row that cannot be drawn. It went
    * unseen because it needs a session where the global is unset AND there is
    * at least one library to list; declaring libraries in datalib_config.yml
    * makes that the ordinary case rather than a rare one.
    *
    * Empty simply means no row matches, which the comparison below already
    * gets right.
    syntax , root(string) width(integer) ///
        [stamp(string) n(string) alias(string) active(string)]

    return scalar missing  = 0
    return scalar isactive = 0

    local norm = lower(subinstr(`"`root'"', "\", "/", .))
    local mark " "
    if (`"`norm'"'==`"`active'"') {
        local mark "*"
        return scalar isactive = 1
    }

    _dtlb_config_state `"`root'"'
    local state `"`r(state)'"'
    if (`"`state'"'=="not found") return scalar missing = 1

    * Demo-ness is decided in one place, _dtlb_config_probe, because the
    * listing has to know it BEFORE it prints in order to pick which demo to
    * keep -- and two tests for the same fact drift.
    _dtlb_config_probe, root(`"`root'"')
    if (r(isdemo)==1) local state "ok (demo)"

    * CLOCK TIME, NOT ELAPSED TIME. "12 days old" answers a different question
    * than "was this scanned before or after the deposit I am looking for", and
    * only the second one can be checked against anything else.
    local when "never"
    if (`"`stamp'"'!="") {
        local d = date(substr(`"`stamp'"', 1, 10), "YMD")
        if (`d'<.) local when = string(`d', "%tdDD_Mon_CCYY") + " " + substr(`"`stamp'"', 12, 5)
    }

    local nv = "`n'"
    if ("`nv'"=="." | "`nv'"=="") local nv "-"

    * TWO LINKS, TWO QUESTIONS. A reader asks two things about a library --
    * what is in it, and where is it -- and one overloaded link can only
    * answer one of them. So the ALIAS runs datalib on the library, and the
    * PATH opens the folder in the file browser. Clicking the name does the
    * datalib thing; clicking the location goes to the location.
    *
    * Shortened from the FRONT. abbrev() cuts the tail, which on a path is the
    * only part that identifies it: four libraries all rendered as
    * "C:/Users/JPAZEV~1/AppData/Local/" and became indistinguishable.
    local shown `"`root'"'
    if (length(`"`shown'"') > 34) local shown = "..." + substr(`"`shown'"', -31, .)

    * A library that cannot be reached gets no links at all. Running it would
    * fail and browsing it would hang on the share this command exists to keep
    * from being touched.
    local acell `"`alias'"'
    local pcell `"`shown'"'
    if (`"`state'"'=="ok" | `"`state'"'=="ok (demo)") {
        if (`"`alias'"'!="" & `"`mark'"'!="*") ///
            local acell `"{stata "datalib list, library(`root')":`alias'}"'
        local pcell `"{stata "datalib config, open(`root')":`shown'}"'
    }

    * A drive that is genuinely unreachable offers the command that forgets
    * the record, so the row is never a dead end.
    if (strpos("`state'", "UNREACHABLE")) ///
        local state `"{stata "datalib config, retryvolumes":`state'}"'
    * NO WIDTH FORMAT ON A CELL THAT MAY BE A LINK -- the alias and the state.
    * A width format TRUNCATES, and neither cell is plain text: for a declared
    * library the alias is a SMCL link,
    * {stata "datalib list, library(...)":alias}, which %-9s cut after nine
    * characters -- to a bare `{stata "'. That left an unterminated directive,
    * and Stata then read the rest of the line as an expression and stopped
    * the whole report with "datalib not found", r(111).
    *
    * The format was doing nothing anyway: _col(16) already places the next
    * cell, and it counts rendered position rather than markup, which is why
    * the path cell beside it has always aligned without one. The alias column
    * only ever held an empty string until libraries could be declared, so the
    * truncation had nothing to cut.
    *
    * The state cell is the same hazard and was already live: an unreachable
    * volume renders as {stata "datalib config, retryvolumes":...}, and %-15s
    * cut that one too. It needed a row for a drive that was mapped but idle
    * to be seen at all -- which is the moment the report matters most.
    di as text "  " as result "`mark'" as text " " `"`acell'"' ///
        _col(16) `"`pcell'"' _col(52) ///
        as text `"`state'"' _col(68) as result %5s "`nv'" ///
        as text "  `when'"
end

* --- reachable, unreachable, or skipped -- WITHOUT hanging on a dead share ---
capture program drop _dtlb_config_state
program define _dtlb_config_state, rclass
    version 15
    args p
    local vol = ""
    if (regexm(`"`p'"', "^([A-Za-z]):")) local vol = upper(regexs(1))
    if (substr(`"`p'"',1,2)=="//")       local vol = "UNC"

    * Report a KNOWN-dead volume from the memo rather than probing it: a status
    * command that hangs while telling you why datalib hangs would be a poor
    * joke.
    *
    * BUT ASK THE MAPPING TABLE FIRST, because the memo is a memory. It is set
    * when a touch fails and, read from here, was never revisited -- so a drive
    * that had come back still read UNREACHABLE for the rest of the session.
    * Observed: Z: reported unreachable in this report while -net use- said OK
    * and the folder listed fine.
    *
    * _dl_islib ALREADY CLEARS a memo the mapping table contradicts, and drops
    * it from the persisted file too. The defect was only that this shortcut
    * answered before that code could run. So refresh the volume state and, if
    * the mapping is live, fall through and let the existing self-heal do its
    * job -- rather than grow a second, parallel notion of staleness here.
    *
    * The refresh is cheap and safe: __dtlb_volstate reads LOCAL state through
    * -net use- and never contacts the share, which is the reason it exists.
    if ("`vol'"!="" & "${dtlb_dead_`vol'}"=="1") {
        local _live ""
        if ("`vol'"!="UNC") {
            capture __dtlb_volstate, volume("`vol'")
            if (_rc==0) {
                local _live `"`r(state)'"'
                global dtlb_volstate_`vol' `"`_live'"'
            }
        }
        * #230: the server decides. A record says a probe once failed; if the
        * server behind the root answers now, fall through and let _dl_islib
        * clear it, as it does for a drive Windows reports connected.
        if ("`_live'"!="connected") {
            capture __dtlb_reach, path(`"`p'"')
            if (_rc | "`r(state)'"!="reachable") {
                return local state "UNREACHABLE (`vol':)"
                exit
            }
        }
    }
    if ("`vol'"!="" & "`vol'"!="C" & "${datalib_offline}"=="1") {
        return local state "skipped (offline)"
        exit
    }

    * EXISTS AND IS A LIBRARY ARE TWO FACTS. Reporting only the first called an
    * empty directory "ok": S:/datalib-chp holds nothing and S:/datalib-nut is
    * not laid out country-first, and both read as ready to use. A row that
    * says "ok" about a folder datalib cannot list is worse than one that says
    * what it found.
    capture _dl_islib `"`p'"'
    * A drive Windows reports disconnected or reconnecting was not read, so
    * "not found" would be a claim about a folder nobody looked at. Since
    * 2.3.0 (#226) that answer no longer marks the drive dead, so the memo
    * branch above does not catch it either; say what Windows said. Plain
    * text, not the retryvolumes link: there is no record to forget, and
    * the next report asks again. Fits the 16-column state cell.
    * "NO ANSWER" when the skip was the file server's silence (#230), named
    * with its drive letter when it has one.
    if (_rc==0 & "`r(skipped_unreachable)'"=="1") {
        local _lab = upper("`r(volstate)'")
        if ("`vol'"!="" & "`vol'"!="UNC") local _lab "`_lab' `vol':"
        return local state `"`_lab'"'
        exit
    }
    if (_rc | r(exists)!=1) {
        return local state "not found"
        exit
    }
    if (r(islib)!=1) {
        return local state "not a library"
        exit
    }
    return local state "ok"
end
*===============================================================================
* _dtlb_config_probe : is this library reachable, and is it a demo
*===============================================================================
* Separated from the rendering because the listing needs the answer twice --
* once to choose which demo to show, once to draw it -- and a fact computed in
* two places is a fact that will eventually disagree with itself.
*
* The marker is read only when the library is REACHABLE. A dead share must not
* be opened to answer a cosmetic question; that is the whole point of the
* unreachable-volume record the state check consults.
*===============================================================================
capture program drop _dtlb_config_probe
program define _dtlb_config_probe, rclass
    version 16
    syntax , root(string)

    return scalar isdemo = 0
    _dtlb_config_state `"`root'"'
    local _st `"`r(state)'"'
    return local state `"`_st'"'
    if (`"`_st'"'!="ok") exit

    * THE MARKER IS A FILE OR A FILE INSIDE A FOLDER. .datalib began as a file
    * and is now also the folder holding the library's own assets, so the text
    * that says "demo: true" is either the one or .datalib/marker within the
    * other. __dtlb_libdir owns that layout and says which one is present.
    capture __dtlb_libdir, root(`"`root'"')
    if (_rc | `"`r(marker)'"'=="") exit
    local mk `"`r(marker)'"'

    tempname mh
    capture file open `mh' using `"`mk'"', read text
    if (_rc) exit
    file read `mh' ml
    while (r(eof)==0) {
        if (strpos(lower(`"`macval(ml)'"'), "demo: true")) {
            return scalar isdemo = 1
            continue, break
        }
        file read `mh' ml
    }
    file close `mh'
end
*===============================================================================
* _dtlb_cfglibs : the libraries a user has DECLARED, with their aliases
*===============================================================================
* Reads a nested block that getuserconfig's parser cannot see:
*
*     jpazevedo:
*       libraries:
*         main: "S:/datalib"
*         edu:  "S:/datalib-edu"
*
* PARSED HERE RATHER THAN IN getuserconfig, deliberately. That command is
* shared -- user_config.yml also carries dw_mode, unpd_* and l2t_* keys for
* other tooling -- and it reads exactly five flat keys. Teaching it nesting to
* serve datalib would put every other consumer of that file behind a parser
* change they did not ask for. datalib reads its own file for its own settings,
* and the shared reader keeps doing what it did.
*
* The block is a MAP, not a list, because the alias is the point: it is what
* the report makes clickable, so that running a library and opening its folder
* are two different links rather than one overloaded one.
*===============================================================================
capture program drop _dtlb_cfglibs
program define _dtlb_cfglibs, rclass
    version 16
    syntax , file(string) user(string)

    return scalar n = 0
    capture frame drop dtlb_cfglibs
    frame create dtlb_cfglibs str32 alias str244 path

    capture confirm file `"`file'"'
    if (_rc) exit

    tempname fh
    capture file open `fh' using `"`file'"', read text
    if (_rc) exit

    local in_user 0
    local in_libs 0
    local libind  0
    local n 0
    file read `fh' line
    while (r(eof)==0) {
        * Same two hazards getuserconfig names: a CRLF file leaves a stray CR
        * on every line, and PowerShell writes a BOM that would make the first
        * key eight characters long and silently unmatchable.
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
                    local in_libs 0
                }
                else if (`in_user') {
                    if ("`k'"=="libraries" & `"`macval(v)'"'=="") {
                        local in_libs 1
                        local libind = `lead'
                    }
                    else if (`in_libs' & `lead' > `libind') {
                        * Values may be quoted, and may carry a trailing
                        * comment. Both are stripped the way the shared parser
                        * strips them, so one file reads the same either way.
                        local q = substr(`"`macval(v)'"', 1, 1)
                        if (`"`macval(q)'"'==char(34) | `"`macval(q)'"'==char(39)) {
                            local v = substr(`"`macval(v)'"', 2, .)
                            local qp = strpos(`"`macval(v)'"', `"`macval(q)'"')
                            if (`qp'>0) local v = substr(`"`macval(v)'"', 1, `qp'-1)
                        }
                        else if (strpos(`"`macval(v)'"', " #")>0) {
                            local v = trim(substr(`"`macval(v)'"', 1, strpos(`"`macval(v)'"', " #")-1))
                        }
                        if (`"`macval(v)'"'!="") {
                            local ++n
                            frame dtlb_cfglibs {
                                local N = _N + 1
                                set obs `N'
                                replace alias = `"`k'"'          in `N'
                                replace path  = `"`macval(v)'"'  in `N'
                            }
                        }
                    }
                    else if (`lead' <= `libind') local in_libs 0
                }
            }
        }
        file read `fh' line
    }
    file close `fh'
    return scalar n = `n'
end
