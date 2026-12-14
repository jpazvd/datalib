*******************************************************
** datalib_index
* Joao Pedro Azevedo and Minh Cong Nguyen
*! v2.2.1 14Dec2026  use reads the saved index back, re-rooted on this machine; refused copies are named, and the walk it names runs
* v2.2.0 14Dec2026  saved beside the library and per user; progress on a clock with an estimate; a failed saving() is an error
* v2.1.0 12Dec2026  naming: help and messages say datalib <verb>
*! v1.12.2
*******************************************************
* Walk a subtree RECURSIVELY and return it as a DATASET -- one row per file, and
* optionally one per folder.
*
* WHY THIS EXISTS SEPARATELY FROM datalib_explorer
*
* -datalib_explorer- answers "what is in THIS folder" and returns it in r(). That is the
* right shape for browsing and the wrong shape for work: reaching one file in
* Spain/1975 Vital Statistics/Working Datasets/Unzipped/datos partos75 takes five
* round trips, and at the end you have a display rather than something you can
* -tabulate-, -merge- or -export-. This command pays the walk once and hands back data.
*
* THE COST IS REAL, AND IT IS NOT THIS CODE'S FAULT
*
* Measured on Z:/_staging_datalib-nut: 0.35 s per FOLDER, near-constant across subtrees
* of very different size (Spain 1,511 folders / 530 s; Afghanistan 119 / 42 s; Brazil
* 258 / 90 s). That is SMB round-trip latency per directory open, not overhead here:
* PowerShell's -Get-ChildItem -Recurse-, which enumerates in one process, took 538 s on
* the same subtree and found the same 1,510 folders and 2,548 files. There is no faster
* path from a single thread.
*
* So the whole staging tree -- 193 countries -- is a 6-to-8 hour walk, which is why
* -maxnodes()- defaults to 400 (about two and a half minutes) and why the cap is announced rather
* than silent. For the whole archive, use the scheduled catalogue under Z:/_inventory:
* it pays the same per-folder cost but does it in parallel, off-hours, and stores
* checksums this command deliberately does not compute.
*
* SIZES ARE STILL OPT-IN, AND NOW MORE SO
*
* Stata cannot read a file's size without OPENING the file, ~1.4 s each over SMB. At
* 2,548 files, Spain with -sizes- is an hour on top of the walk. Without it, r(bytes)
* and the bytes variable are missing rather than zero: 0 is a real size.
*
* RETURNED
*
* A dataset in memory (and optionally -saving()-), with:
*   relpath        path relative to root, forward-slashed, original casing
*   parent         relpath of the containing folder ("." at the top of the walk)
*   name           final component
*   ext            lowercased, no dot; "" for a folder, "none" for a file without one
*   depth          1 for the children of the walk's starting node
*   is_dir         1 folder, 0 file
*   bytes          size, or missing when -sizes- was not given
*   looks_grammar  1 when THIS row's name parses as CCC_YYYY_SURVEY
*
* Deliberately NOT split into country/survey columns. The whole reason this command and
* -explorer- exist is that these trees do not follow the grammar, so baking in
* "component 1 is a country" would reintroduce exactly the assumption they avoid. When
* the tree does follow it, -split relpath, parse("/")- is one line.
*
* r(n_files) r(n_dirs) r(nodes) r(bytes) r(truncated) r(seconds) r(root) r(path)
*
* SAVED, AND SAID WHERE (2.2.0, plan phase D)
*
* A walk of L: took an hour and 44 minutes and was written nowhere, so the next
* person to need it paid again. Every walk is now kept as a CSV with its
* sidecar (_dtlb_catalog, indexsave): beside the library, in
* <root>/.datalib/index/, when the tree already is one, and in the user's own
* cache always. A walk that did not cover the tree -- the cap, Break,
* pattern() or maxdepth() -- is saved as .partial and never replaces one that
* did. saving() keeps writing a .dta as before; a name ending in .csv writes
* the CSV and its sidecar there instead.
*   r(walk_id) r(libcsv) r(loccsv) r(saved_lib) r(saved_local) r(partial) r(save_rc)
*
* PROGRESS ON A CLOCK, NOT A COUNT (2.2.0). A line every 25 folders printed
* 342 lines over that walk, and none said when it would end. A line now
* prints every 60 seconds with the rate measured so far and what it implies,
* and the opening line uses the last walk of the same folder on this computer
* when there is one. Break stops the walk; what was walked is saved as partial.
*
* READ BACK WITHOUT WALKING (2.2.1, plan phase E). -use- puts the saved index
* of root()/path() in memory: the newest complete copy, beside the library or
* this user's, else a partial one, said to be partial. using() reads one named
* file and finds this machine's root for it (_dtlb_catalog_reroot). With no
* saved copy it says so and names the walk; it never starts one the user did
* not ask for (L: took 1 h 44 min). The variables are a walk's, plus abspath.
*******************************************************


capture program drop datalib_index
program define datalib_index, rclass

    version 15

    syntax [, ROOT(string) PATH(string) MAXDepth(integer 0) MAXNodes(integer 400) ///
              SIZES DIRS PATtern(string) SAVing(string) CLEAR replace          ///
              USE using(string) ]

    * READ THE SAVED INDEX (2.2.1): no walk, so none of a walk's options.
    if ("`use'"!="" | `"`using'"'!="") {
        if ("`sizes'`dirs'"!="" | `"`pattern'`saving'"'!="") {
            di as err "{p}{bf:use} reads a saved index: {bf:sizes}, {bf:dirs}, {bf:pattern()} and {bf:saving()} belong to a walk.{p_end}"
            exit 198
        }
        _dl_index_use, root(`"`root'"') path(`"`path'"') using(`"`using'"') `clear'
        return add
        exit
    }

    *------------------------------------------------------------------
    * 1. resolve the root, exactly as explorer does: no _dl_islib gate,
    *    no case folding, no separator guessing.
    *------------------------------------------------------------------
    local r `"`root'"'
    if (`"`r'"'=="") local r `"${datalib}"'
    if (`"`r'"'=="") {
        di as err `"{p}index needs a tree to walk: pass {bf:root()}, or set {bf:${datalib}}.{p_end}"'
        exit 198
    }
    local r = subinstr(`"`r'"', "\", "/", .)
    while (substr(`"`r'"', -1, 1)=="/" & strlen(`"`r'"')>1 & substr(`"`r'"', -2, 1)!=":") {
        local r = substr(`"`r'"', 1, strlen(`"`r'"')-1)
    }

    local rel = subinstr(`"`path'"', "\", "/", .)
    while (substr(`"`rel'"', 1, 1)=="/") {
        local rel = substr(`"`rel'"', 2, .)
    }
    while (substr(`"`rel'"', -1, 1)=="/") {
        local rel = substr(`"`rel'"', 1, strlen(`"`rel'"')-1)
    }

    local start `"`r'"'
    if (`"`rel'"'!="") local start `"`r'/`rel'"'

    mata: st_local("ok", strofreal(direxists(st_local("start"))))
    if ("`ok'"!="1") {
        di as err `"{p}Not a directory: `start'{p_end}"'
        exit 601
    }

    if (`"`pattern'"'=="") local pattern "*"

    *------------------------------------------------------------------
    * 2. this command REPLACES the data in memory, so say so before doing it.
    *------------------------------------------------------------------
    if ("`clear'"=="") {
        capture describe, short
        if (_rc==0 & (r(N)>0 | r(k)>0)) {
            di as err "{p}data in memory would be lost. Save it, or add {bf:clear}.{p_end}"
            exit 4
        }
    }

    * The last walk of this folder, for the opening estimate (2.2.0): from
    * this computer's history, else the library's, which another computer may
    * have written. Reading it costs a marker read; failing costs only the
    * estimate.
    local rate0 = .
    local last0 ""
    local from0 "on this computer"
    capture _dtlb_catalog, indexlast root(`"`r'"') path(`"`rel'"')
    if (_rc==0 & r(found)==1) {
        local rate0 = r(rate)
        local _n0 = r(nodes)
        local _s0 = r(seconds)
        local _w0 = substr(`"`r(walked_at)'"', 1, 10)
        if ("`r(from)'"=="library") local from0 "in the library's history"
        _dl_index_dur `_s0'
        local last0 = trim(string(`_n0', "%12.0fc")) + " folders in `r(dur)'"
        if (`"`_w0'"'!="") local last0 "`last0', `_w0'"
    }
    * Progress every 60 seconds; DTLB_INDEX_TICK sets it, for tests.
    local tick 60
    if (`"$DTLB_INDEX_TICK"'!="") {
        capture confirm number $DTLB_INDEX_TICK
        if (_rc==0) local tick = $DTLB_INDEX_TICK
    }

    *------------------------------------------------------------------
    * 3. walk. A worklist, not recursion: Stata's nesting limit is finite and a
    *    193-country tree is not, and a queue makes the node cap exact.
    *
    *    The queue lives in MATA, not in a local. At 500 nodes a macro queue is
    *    comfortable, but a user raising maxnodes() to 20000 with long paths would
    *    silently exceed c(macrolen) and get a short answer with no error -- the
    *    silent-wrong-result class this package keeps having to fix.
    *------------------------------------------------------------------
    tempfile idx
    tempname ph
    postfile `ph' str400 relpath str400 parent str200 name str24 ext ///
        int depth byte is_dir double bytes byte looks_grammar using `"`idx'"'

    mata: _dl_iq  = J(1, 1, st_local("rel"))
    mata: _dl_iqd = J(1, 1, 0)

    local nodes     0
    local nfiles    0
    local ndirs     0
    local totbytes  0
    local truncated 0
    local left      1

    timer clear 99
    timer on 99
    local t0 = clock("`c(current_time)'", "hms")
    local lastp 0

    di as txt _n "{hline 78}"
    di as txt "index: " as res cond(`"`rel'"'=="", `"`r'"', `"`rel'"')
    if (`rate0' < .) {
        di as txt "  last walk of this folder `from0': " as res %5.3f `rate0' ///
            as txt " s per folder (`last0')."
        _dl_index_dur `=`rate0' * `maxnodes''
        di as txt "  At that rate the cap of " as res "`maxnodes'" ///
            as txt " folders is at most " as res "`r(dur)'" as txt " away."
    }
    else di as txt "  about 0.35 s per folder on a network share."
    di as txt "  Progress every `tick' s. Press {bf:Break} to stop: what was walked is still saved."
    di as txt "{hline 78}"

    * THE WALK RUNS IN A CAPTURE BLOCK so that Break, which -capture- returns
    * as rc 1, stops the walk but not the command: what was walked is put in
    * memory and saved as partial, and the command then exits 1, so a do-file
    * stops as it would have. Locals set inside the block survive it.
    * DTLB_TEST_BREAKAT raises the same rc 1 after that many folders, for tests.
    capture noisily {
        while (`left' > 0) {
            mata: st_local("cur", _dl_iq[1]); st_local("curd", strofreal(_dl_iqd[1]))
            mata: _dl_iq  = (rows(_dl_iq)  > 1 ? _dl_iq[|2 \ .|]  : J(0, 1, ""))
            mata: _dl_iqd = (rows(_dl_iqd) > 1 ? _dl_iqd[|2 \ .|] : J(0, 1, 0))

            local ++nodes
            if (`nodes' > `maxnodes') {
                local truncated 1
                local --nodes
                continue, break
            }

            local here `"`r'"'
            if (`"`cur'"'!="") local here `"`r'/`cur'"'

            local kids ""
            local fs ""
            mata: st_local("kids", invtokens((char(34) :+ dir(st_local("here"), "dirs", "*") :+ char(34))'))
            mata: st_local("fs", invtokens((char(34) :+ dir(st_local("here"), "files", st_local("pattern")) :+ char(34))'))

            * ---- files at this node ----
            foreach f of local fs {
                local ++nfiles
                local e = lower(substr(`"`f'"', strrpos(`"`f'"', ".") + 1, .))
                if (strpos(`"`f'"', ".") == 0) local e "none"
                local b = .
                if ("`sizes'"!="") {
                    local b 0
                    tempname fh
                    capture file open `fh' using `"`here'/`f'"', read binary
                    if (_rc == 0) {
                        capture file seek `fh' eof
                        capture file seek `fh' query
                        local b = r(loc)
                        capture file close `fh'
                    }
                    if ("`b'"=="" | "`b'"==".") local b 0
                    local totbytes = `totbytes' + `b'
                }
                local g = 0
                if (ustrregexm(`"`f'"', "^[A-Za-z]{3}_[0-9]{4}_[A-Za-z0-9-]+")) local g 1
                local frel `"`f'"'
                if (`"`cur'"'!="") local frel `"`cur'/`f'"'
                post `ph' (`"`frel'"') (`"`=cond(`"`cur'"'=="", ".", `"`cur'"')'"') ///
                    (`"`f'"') ("`e'") (`=`curd'+1') (0) (`b') (`g')
            }

            * ---- folders at this node: recorded if asked, queued either way ----
            foreach k of local kids {
                local ++ndirs
                local krel `"`k'"'
                if (`"`cur'"'!="") local krel `"`cur'/`k'"'
                if ("`dirs'"!="") {
                    local g = 0
                    if (ustrregexm(`"`k'"', "^[A-Za-z]{3}_[0-9]{4}_[A-Za-z0-9-]+")) local g 1
                    post `ph' (`"`krel'"') (`"`=cond(`"`cur'"'=="", ".", `"`cur'"')'"') ///
                        (`"`k'"') ("") (`=`curd'+1') (1) (.) (`g')
                }
                * maxdepth(0) means no limit. The children of the starting node are depth 1.
                if (`maxdepth'==0 | `=`curd'+1' < `maxdepth') {
                    mata: _dl_iq  = _dl_iq  \ st_local("krel")
                    mata: _dl_iqd = _dl_iqd \ (`curd' + 1)
                }
            }

            mata: st_local("left", strofreal(rows(_dl_iq)))

            * ---- progress, on a clock (2.2.0) ----
            * The count it replaced printed every 25 folders: 342 lines over the
            * walk of L:, none saying when it would end.
            local _el = (clock("`c(current_time)'", "hms") - `t0') / 1000
            if (`_el' < 0) local _el = `_el' + 86400
            if (`left' > 0 & `_el' - `lastp' >= `tick') {
                local lastp = `_el'
                _dl_index_progress, elapsed(`_el') nodes(`nodes') nfiles(`nfiles') ///
                    left(`left') maxnodes(`maxnodes')
            }
            if (`"$DTLB_TEST_BREAKAT"'!="") {
                if (`nodes' >= $DTLB_TEST_BREAKAT) error 1
            }
        }
    }
    local walkrc = _rc

    timer off 99
    quietly timer list 99
    local secs = r(t99)

    if (`walkrc' & `walkrc'!=1) {
        capture postclose `ph'
        capture mata: mata drop _dl_iq _dl_iqd
        exit `walkrc'
    }
    local stoppedby ""
    if (`walkrc'==1)     local stoppedby "break"
    else if (`truncated') local stoppedby "maxnodes"

    postclose `ph'
    mata: mata drop _dl_iq _dl_iqd

    use `"`idx'"', clear
    label variable relpath       "path relative to root"
    label variable parent        "containing folder"
    label variable name          "final component"
    label variable ext           "extension, lowercased"
    label variable depth         "1 = child of the starting node"
    label variable is_dir        "1 folder, 0 file"
    label variable bytes         "size in bytes (missing = not measured)"
    label variable looks_grammar "name parses as CCC_YYYY_SURVEY"

    *------------------------------------------------------------------
    * 4. report. The cap is ANNOUNCED: a short answer that looks complete is the
    *    failure mode this package has already been bitten by.
    *------------------------------------------------------------------
    local rate = cond(`nodes' > 0 & `secs' > 0, `secs' / `nodes', 0.35)
    di as txt "{hline 78}"
    di as txt "  " as res %6.0f `nodes' as txt " folders walked, " ///
        as res %7.0f `nfiles' as txt " files indexed, " ///
        as res %6.1f `secs' as txt " s"
    if ("`stoppedby'"=="maxnodes") {
        * Be exact about what the remainder number IS. The walk is breadth-first, so the
        * queue holds only the frontier already discovered -- the children of folders
        * never visited were never enumerated, so the true number of unindexed folders is
        * larger and unknowable without finishing the walk. Reporting the queue length as
        * though it were the remainder understates it badly: this subtree has 8 folders,
        * a cap of 3 leaves 5 unwalked, and the queue said 2.
        _dl_index_dur `=`maxnodes' * 4 * `rate''
        di as err "  STOPPED at the {bf:maxnodes} cap of `maxnodes' folders."
        di as txt "                   At least " as res "`left'" as txt " more folder(s) were already queued, and"
        di as txt "                   the children of unvisited folders were never listed -- so the"
        di as txt "                   true remainder is larger than that, and unknown until the walk"
        di as txt "                   finishes. This dataset is a PREFIX of the subtree."
        di as txt "                   Raise it with {bf:maxnodes(`=`maxnodes'*4')}: at " ///
            as res %5.3f `rate' as txt " s per folder that is about " as res "`r(dur)'" as txt "."
    }
    else if ("`stoppedby'"=="break") {
        di as err "  STOPPED with Break after `nodes' folders."
        di as txt "                   This dataset is a PREFIX of the subtree, and is saved as such."
    }
    if ("`sizes'"=="") {
        di as txt "  bytes not measured -- add {bf:sizes} (about 1.4 s per file over SMB)."
    }
    di as txt "{hline 78}"

    *------------------------------------------------------------------
    * 5. save (2.2.0): beside the library when the tree is one, and per user,
    *    each a CSV with its sidecar and a history row (_dtlb_catalog,
    *    indexsave), which also says where each copy went. A failure here is
    *    not the command's failure: the index is in memory either way.
    *    saving() keeps writing a .dta as before; a name ending in .csv writes
    *    the CSV and its sidecar there instead.
    *------------------------------------------------------------------
    local csvsave ""
    if (lower(substr(`"`saving'"', -4, .))==".csv") local csvsave `"`saving'"'
    local _complete = ("`stoppedby'"=="")
    local _bytes = cond("`sizes'"=="", -1, `totbytes')
    local _sz = ("`sizes'"!="")
    local _dr = ("`dirs'"!="")
    capture noisily _dtlb_catalog, indexsave root(`"`r'"') path(`"`rel'"')     ///
        maxdepth(`maxdepth') maxnodes(`maxnodes') pattern(`"`pattern'"')      ///
        sizes(`_sz') dirs(`_dr') complete(`_complete') stoppedby(`stoppedby') ///
        nnodes(`nodes') nfiles(`nfiles') ndirs(`ndirs') bytes(`_bytes')       ///
        seconds(`secs') saving(`"`csvsave'"') `replace'
    local saverc = _rc
    local s_walk ""
    local s_lib  ""
    local s_loc  ""
    local s_slib 0
    local s_sloc 0
    local s_part = !`_complete'
    local s_csvrc 0
    if (`saverc'==0) {
        local s_walk `"`r(walk_id)'"'
        local s_lib  `"`r(libcsv)'"'
        local s_loc  `"`r(loccsv)'"'
        local s_slib = (r(saved_lib)==1)
        local s_sloc = (r(saved_local)==1)
        local s_part = (r(partial)==1)
        if (`"`csvsave'"'!="") local s_csvrc = r(csv_rc)
    }
    else {
        di as err `"{p}Warning: the index could not be saved (error r(`saverc')). It is still in memory.{p_end}"'
    }

    if (`"`saving'"'!="" & `"`csvsave'"'=="") {
        save `"`saving'"', `replace'
        di as txt "  saved to " as res `"`saving'"'
    }

    if (`walkrc'==1) exit 1
    * A saving(<file>.csv) that failed is the command's error (review of
    * #198), as a .dta that cannot be saved is: 602 when the file or its
    * sidecar exists and replace was not given, else the code of the write.
    * The note above has said why; the index is in memory.
    if (`s_csvrc') exit `s_csvrc'

    return local root        `"`r'"'
    return local path        `"`rel'"'
    return local walk_id     `"`s_walk'"'
    return local libcsv      `"`s_lib'"'
    return local loccsv      `"`s_loc'"'
    return scalar nodes     = `nodes'
    return scalar n_files   = `nfiles'
    return scalar n_dirs    = `ndirs'
    return scalar bytes     = cond("`sizes'"=="", -1, `totbytes')
    return scalar truncated = `truncated'
    return scalar seconds   = `secs'
    return scalar saved_lib   = `s_slib'
    return scalar saved_local = `s_sloc'
    return scalar partial     = `s_part'
    return scalar save_rc     = `saverc'
end


* A progress line: time so far, what has been walked, and what the measured
* rate implies. The walk ends when the queue empties or at the cap, whichever
* comes first, so it is at least the queued folders away and at most the cap.
capture program drop _dl_index_progress
program define _dl_index_progress
    syntax , elapsed(real) nodes(integer) nfiles(integer) left(integer) maxnodes(integer)
    _dl_index_dur `elapsed'
    local el "`r(dur)'"
    local line = "  `el'" + "   " + trim(string(`nodes', "%12.0fc")) + " folders, " ///
        + trim(string(`nfiles', "%12.0fc")) + " files, " + trim(string(`left', "%12.0fc")) + " queued"
    if (`nodes' > 0 & `elapsed' > 0) {
        local rate = `elapsed' / `nodes'
        local capleft = max(0, `maxnodes' - `nodes')
        local line = "`line'" + "; " + trim(string(`rate', "%6.3f")) + " s per folder"
        if (`left' >= `capleft') {
            _dl_index_dur `=`capleft' * `rate''
            local line "`line'; the cap of `maxnodes' in about `r(dur)'"
        }
        else {
            _dl_index_dur `=`left' * `rate''
            local lo "`r(dur)'"
            _dl_index_dur `=`capleft' * `rate''
            local line "`line'; at least `lo' more, at most `r(dur)' (the cap)"
        }
    }
    di as txt `"`line'"'
end


* Seconds as "1h 05m", "12m 05s" or "32 s".
capture program drop _dl_index_dur
program define _dl_index_dur, rclass
    args s
    capture confirm number `s'
    if (_rc | "`s'"==".") {
        return local dur "unknown"
        exit
    }
    local s = max(0, round(`s'))
    if (`s' >= 3600) return local dur = string(floor(`s'/3600)) + "h " + string(floor(mod(`s', 3600)/60), "%02.0f") + "m"
    else if (`s' >= 60) return local dur = string(floor(`s'/60)) + "m " + string(mod(`s', 60), "%02.0f") + "s"
    else return local dur = string(`s') + " s"
end


*******************************************************
* _dl_index_use : the saved index of a tree, as the data in memory (2.2.1)
*******************************************************
* The work is _dtlb_catalog, indexread; this words it. Every way of finding
* nothing names what was looked for and the walk that would make it, and
* leaves the data in memory as it was.
capture program drop _dl_index_use
program define _dl_index_use, rclass
    syntax , [root(string) path(string) using(string) clear]

    * using() names the file, so there is no subtree to find (review of #200:
    * path() was dropped without a word).
    if (`"`using'"'!="" & `"`path'"'!="") {
        di as err "{p}{bf:using()} names the saved index to read; {bf:path()} names a subtree whose saved index is looked for. Give one of them.{p_end}"
        exit 198
    }

    * The root as the walk resolves it: root(), else $datalib, one spelling.
    local r `"`root'"'
    if (`"`r'"'=="") local r `"${datalib}"'
    if (`"`r'"'=="" & `"`using'"'=="") {
        di as err `"{p}index needs a tree: pass {bf:root()}, or set {bf:${datalib}}.{p_end}"'
        exit 198
    }
    local r = subinstr(`"`r'"', "\", "/", .)
    while (substr(`"`r'"', -1, 1)=="/" & strlen(`"`r'"')>1 & substr(`"`r'"', -2, 1)!=":") {
        local r = substr(`"`r'"', 1, strlen(`"`r'"')-1)
    }
    local rel = subinstr(`"`path'"', "\", "/", .)
    while (substr(`"`rel'"', 1, 1)=="/") {
        local rel = substr(`"`rel'"', 2, .)
    }
    while (substr(`"`rel'"', -1, 1)=="/") {
        local rel = substr(`"`rel'"', 1, strlen(`"`rel'"')-1)
    }
    local start `"`r'"'
    if (`"`rel'"'!="") local start `"`r'/`rel'"'

    if ("`clear'"=="") {
        capture describe, short
        if (_rc==0 & (r(N)>0 | r(k)>0)) {
            di as err "{p}data in memory would be lost. Save it, or add {bf:clear}.{p_end}"
            exit 4
        }
    }

    * The walk to name, spelled as typed. -datalib, index- takes the root as
    * library(), not root() (review of #200: the hint failed with r(198)).
    local wfx "datalib, index"
    if (`"`root'"'!="") local wfx `"`wfx' library(`root')"'
    if (`"`rel'"'!="")  local wfx `"`wfx' path(`rel')"'
    local wfx `"`wfx' clear"'

    if (`"`using'"'!="") {
        _dtlb_catalog, indexread using(`"`using'"') root(`"`root'"')
    }
    else {
        _dtlb_catalog, indexread root(`"`r'"') path(`"`rel'"')
    }

    if (r(found)!=1) {
        if (r(noroot)==1) {
            local _h `"`r(host)'"'
            local _r `"`r(recorded_root)'"'
            local _u `"`r(root_unc)'"'
            if (`"`_u'"'=="") local _u "no network address recorded"
            di as err `"{p}This index was walked on `_h' from `_r' (`_u'), and no folder on this machine could be shown to be that tree.{p_end}"'
            di as err `"{p}Point at it with {bf:root()}, or add the library to the {bf:libraries:} block of your configuration.{p_end}"'
            exit 601
        }
        local nref = r(nrefused)
        if (`nref'>0) {
            forvalues j = 1/`nref' {
                local _c `"`r(refused_csv`j')'"'
                local _y `"`r(refused_yml`j')'"'
                local _w `"`r(refused_why`j')'"'
                di as err `"{p}The saved index {bf:`_c'} does not match its sidecar {bf:`_y'}: `_w'.{p_end}"'
            }
            if (`"`using'"'=="") di as err `"{p}Walk the tree again with {bf:`wfx'}.{p_end}"'
            exit 459
        }
        if (`"`using'"'!="") {
            di as err `"{p}Index file not found: `using'{p_end}"'
            exit 601
        }
        di as err `"{p}No saved index of {bf:`start'}, beside the library or on this machine.{p_end}"'
        local ndrop = r(ndropped)
        forvalues j = 1/`ndrop' {
            di as err `"{p}Passed over your saved copy {bf:`r(dropped_csv`j')'}: `r(dropped_why`j')'.{p_end}"'
        }
        di as err `"{p}Walk it with {bf:`wfx'}: that saves the index for next time.{p_end}"'
        exit 601
    }

    * Read into locals first: -return add- empties r().
    local n      = r(n)
    local part   = r(partial)
    local age    = r(age_days)
    local reach  = r(reachable)
    local nmiss  = r(nmiss)
    local catnew = r(catalog_newer)
    forvalues i = 1/`nmiss' {
        local m`i' `"`r(miss`i')'"'
    }
    * Copies passed over for the one served: named here too (review of #200),
    * not only when nothing could be read.
    local nref  = r(nrefused)
    local ncref = r(complete_refused)
    forvalues j = 1/`nref' {
        local rc`j' `"`r(refused_csv`j')'"'
        local ry`j' `"`r(refused_yml`j')'"'
        local rw`j' `"`r(refused_why`j')'"'
    }
    local by    "`r(by)'"
    local used  `"`r(root)'"'
    local csv   `"`r(csv)'"'
    local host  `"`r(host)'"'
    local rroot `"`r(recorded_root)'"'
    local stop  `"`r(stopped_by)'"'
    local catst = substr(`"`r(catalog_stamp)'"', 1, 10)
    local made  = substr(`"`r(created)'"', 1, 10)
    local wpath `"`r(walk_path)'"'
    return add

    local _s = cond(`n'==1, "row", "rows")
    local _at `"`used'"'
    if (`"`wpath'"'!="" & `"`wpath'"'!=".") local _at `"`used'/`wpath'"'
    di as txt "  " as res trim(string(`n', "%12.0fc")) as txt " `_s' in memory, the saved index of " as res `"`_at'"'
    if (`age'==0)      local _ag "today"
    else if (`age'==1) local _ag "yesterday"
    else if (`age'<.)  local _ag "`age' days ago"
    else               local _ag "date not recorded"
    if (`"`made'"'!="") local _ag "`made', `_ag'"
    if ("`by'"=="library")     local _wh "the copy saved beside the library"
    else if ("`by'"=="mirror") local _wh "your own saved copy"
    else                       local _wh `"`csv'"'
    local _cp = cond(`part', "partial", "complete")
    di as txt `"  read from `_wh' (walked `_ag', `_cp')"'
    _dl_index_rndiff `"`rroot'"' `"`used'"'
    if (`"`host'"'!="" & (lower(`"`host'"')!=lower(`"`c(hostname)'"') | `_rn_diff')) {
        di as txt `"  walked on `host' from `rroot'; read here under `used'"'
    }
    forvalues j = 1/`nref' {
        di as txt `"  Note: passed over {bf:`rc`j''}, which does not match its sidecar {bf:`ry`j''}: `rw`j''."'
    }
    if (`part') {
        if (`"`stop'"'=="maxnodes")  local _why "stopped at its maxnodes() cap"
        else if (`"`stop'"'=="break") local _why "stopped with Break"
        else                          local _why "narrowed by pattern() or maxdepth()"
        di as err `"  This index is PARTIAL: the walk was `_why'. It is a prefix of the tree, not all of it."'
        * A complete walk refused above is still a complete walk saved
        * (review of #200: this said none was saved).
        if (`ncref'>0) di as txt `"  A complete walk is saved but could not be read (above); {bf:`wfx'} walks again."'
        else           di as txt `"  No complete walk is saved; {bf:`wfx'} makes one."'
    }
    if (`catnew') {
        di as txt `"  Note: the library's catalogue was scanned on `catst', after this walk; folders added since are not in it. {bf:`wfx'} walks again."'
    }
    if (!`reach') {
        di as txt `"  Note: `used' cannot be reached from here; {bf:abspath} shows where its files would be."'
    }
    forvalues i = 1/`nmiss' {
        di as txt `"  Note: `m`i'' is in the index but not under `used'."'
    }
end

* Are two spellings of a root different? Sets _rn_diff in the caller.
capture program drop _dl_index_rndiff
program define _dl_index_rndiff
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
