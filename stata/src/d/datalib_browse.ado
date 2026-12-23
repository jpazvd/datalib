*******************************************************************************
* datalib_browse
*! v2.3.0 15Dec2026  the scan's note is said, no copy saved stops with r(603) (#235); the frame names its library for datalib list (#231)
*! v2.2.0 13Dec2026  fold: _dtlb_show is now a subprogram of this file
*! v2.1.0 12Dec2026  naming: help and messages say datalib <verb>
*! v1.13.2 02Sep2026               by Joao Pedro Azevedo (UNICEF)
*!                                  and Minh Cong Nguyen (World Bank)
* Browse the catalogue in the Results window: country by library, then survey
* by country, then the three things a vintage actually is.
*
*   datalib_browse                       country x library
*   datalib_browse, country(CCC)         survey  x year, for one country
*   datalib_browse, country(CCC) survey(SSSS)
*                                        vintage x target -- DATA, CODE, DOC
*
* Every cell is a link, so the depth is reached by clicking rather than by
* retyping. Each render prints a breadcrumb, because the Results window is not
* a widget: clicking issues a NEW command whose output lands below the last
* one, and a screen of table with no heading is indistinguishable from the
* screen above it.
*
* Depths 1 and 2 are rendered by _dtlb_show, the last subprogram in this file
* (a separate ado-file until v2.2.0). Depth 3 -- the vintage view -- is drawn by
* _dtlb_browse_targets, which emits its own -display as text- table and never
* calls _dtlb_show. This header used to
* claim rendering was delegated entirely and that the command drew nothing
* itself; the manuscript copied that claim into a status table, which is how
* it was caught.
*******************************************************************************

program define datalib_browse, rclass
    version 16

    syntax [,                   ///
                country(string) ///
                survey(string)  ///
                year(string)    ///
                LIBrary(string) ///
                SEARCH(string)  ///
                rescan          ///
                NOLinks         ///
                NOWARNing       ///
            ]

    * ------------------------------------------------------------------------
    * DEPRECATED 2026-08-20, in favour of -datalib list- and -datalib study-.
    *
    * browse answered three questions at three depths with three different
    * matrices. list answers the first two in one table that carries names,
    * counts and years rather than bare codes, and study answers the third
    * properly -- with the vintage's metadata, not a DATA/CODE/DOC triple that
    * says a folder exists without saying whether it holds anything. Nothing
    * browse does is now the best way to do it.
    *
    * It still WORKS. This is a signpost, not a removal: the internal plan
    * (section H) always had browse deprecating into these two, and a command
    * that vanishes the day its replacement lands strands anyone with a do-file
    * that calls it. The notice is printed once per session so a loop does not
    * become a wall of text, and -nowarning- silences it for scripts that have
    * read this and decided.
    * ------------------------------------------------------------------------
    if ("${dtlb_browse_warned}"!="1") & ("`nowarning'"=="") {
        di as text "{p}{bf:Note:} {bf:datalib browse} is deprecated. " ///
            `"{stata "datalib list":datalib list} shows the same library as a table with names, counts and years; "' ///
            `"{stata "help datalib_study":datalib study} describes one vintage. "' ///
            "browse still works, and this notice appears once per session.{p_end}"
        global dtlb_browse_warned "1"
    }

    local country = upper(strtrim("`country'"))
    local survey  = upper(strtrim("`survey'"))

    // ---- the catalogue, scanned once per session unless asked otherwise ----
    * library() NAMES a different library, so it must rescan: reusing a frame
    * built from the previous root would answer confidently about the wrong
    * archive. The help says it forces a rescan; before this it only did so
    * when the frame happened to be missing.
    capture frame dtlb_catalog: describe, short
    if (_rc | "`rescan'"!="" | `"`library'"'!="") {
        if (`"`library'"'!="") datalib_root, root(`"`library'"') find set
        * -deferfail- (#235): with no copy of the catalogue saved, the scan
        * returns r(save_failed) rather than stopping inside -quietly-, which
        * would have hidden every word of the note. Said here, then stopped.
        quietly _dtlb_catalog, scan deferfail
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
        if (`_sfail') {
            global dtlb_list_root ""
            exit 603
        }
        * RECORD WHICH ROOT THIS FRAME NOW DESCRIBES. browse and list share
        * dtlb_catalog but only list was writing the key, so a browse against
        * one library left list believing the frame still described another:
        *
        *   datalib list,   library(S:/datalib)   <- key := S:/datalib
        *   datalib browse, library(C:/other)     <- frame := C:/other
        *   datalib list,   root(S:/datalib)      <- key matches, frame does not
        *
        * and the third command drew C:/other from the S: key. Writing
        * the same global from both writers is what makes the key mean what it
        * claims. Canonicalised the same way list canonicalises it.
        local _scanned "${datalib}"
        capture _dl_islib `"`_scanned'"'
        if (_rc==0) local _scanned `"`r(path)'"'
        global dtlb_list_root `"`_scanned'"'
        * And on the frame, which datalib list now checks as well (#231).
        frame dtlb_catalog: char _dta[dtlb_list_root] `"`_scanned'"'

        * THE CLOCK BELONGS TO THE FRAME, NOT TO THE COMMAND THAT FILLED IT.
        * browse used to write the root key without writing the age beside it,
        * so a later -datalib list- found a frame it accepted, skipped the scan,
        * and reported whatever age the previous list had left behind -- an age
        * describing a catalogue that was no longer loaded. Every writer of the
        * key writes the clock.
        local _d  = string(date("`c(current_date)'", "DMY"), "%tdCCYY-NN-DD")
        local _tm = substr("`c(current_time)'", 1, 8)
        global dtlb_list_stamp "`_d'T`_tm'"
        global dtlb_list_src   "scan"
    }

    // ---- filter into a working frame, so the catalogue is never mutated ----
    capture frame drop dtlb_browse
    frame copy dtlb_catalog dtlb_browse

    // Drilling and searching both narrow the frame, but they are not the same
    // fact. Rows dropped by drilling into XAA are not "hidden" -- the reader
    // asked for XAA. Only the SEARCH hides something the reader did not
    // exclude, so only that is counted and reported.
    local hidden 0
    frame dtlb_browse {
        if ("`country'"!="") quietly keep if country == "`country'"
        if ("`survey'"!="")  quietly keep if survey  == "`survey'"
        if ("`year'"!="")    quietly keep if year    == real("`year'")
        quietly count
        local before = r(N)
        if (`"`search'"'!="") {
            local s = lower(`"`search'"')
            quietly keep if strpos(lower(country), "`s'")  ///
                          | strpos(lower(survey), "`s'")   ///
                          | strpos(lower(modules), "`s'")  ///
                          | strpos(lower(adaptation), "`s'")
        }
        quietly count
        local after  = r(N)
        local hidden = `before' - `after'
    }

    // A filtered view that looks like a full one is the same class of defect
    // as a green gate that never ran, so the count of what was hidden is
    // stated rather than left to be inferred.
    _dtlb_browse_crumb, country(`country') survey(`survey') hidden(`hidden')

    frame dtlb_browse: quietly count
    if (r(N)==0) {
        display as error "  nothing matches -- widen the filter"
        capture frame drop dtlb_browse
        * Still return. A caller that branches on r(depth) or r(hidden) should
        * not have to know that the empty case exits early -- the help
        * advertises these unconditionally, so they exist unconditionally.
        return scalar depth  = cond("`country'"=="", 1, cond("`survey'"=="", 2, 3))
        return scalar hidden = `hidden'
        return scalar nrows  = 0
        return scalar ncols  = 0
        exit 0
    }

    // ---- depth 1: the whole library ---------------------------------------
    if ("`country'"=="") {
        _dtlb_show, frame(dtlb_browse) format(matrix)       ///
            row(country) col(library)                       ///
            title("Countries by library") `nolinks'         ///
            linkcmd("datalib_browse, country(@row)")
        local depth 1
    }

    // ---- depth 2: one country ---------------------------------------------
    else if ("`survey'"=="") {
        _dtlb_show, frame(dtlb_browse) format(matrix)       ///
            row(survey) col(year)                           ///
            title("`country' -- surveys by year") `nolinks' ///
            linkcmd("datalib_browse, country(`country') survey(@row)")
        local depth 2
    }

    // ---- depth 3: one survey -- the three things a vintage is -------------
    else {
        _dtlb_browse_targets, country(`country') survey(`survey') `nolinks'
        local depth 3
    }

    local nr = r(nrows)
    local nc = r(ncols)
    capture frame drop dtlb_browse

    return scalar depth  = `depth'
    return scalar hidden = `hidden'
    return scalar nrows  = `nr'
    return scalar ncols  = `nc'
end


*===============================================================================
* Breadcrumb. Cheap, and the difference between a navigable trail and a
* scrollback of similar-looking tables.
*===============================================================================
program define _dtlb_browse_crumb
    version 16
    syntax , [country(string) survey(string) hidden(integer 0)]

    local crumb `"{stata datalib_browse:datalib}"'
    if ("`country'"!="") {
        local crumb `"`crumb' {c |} {stata datalib_browse, country(`country'):`country'}"'
    }
    if ("`survey'"!="") {
        local crumb `"`crumb' {c |} `survey'"'
    }
    display as text _n "  `crumb'"
    if (`hidden' > 0) {
        display as text "  {res:`hidden'} row" cond(`hidden'==1,"","s") " hidden by the filter"
    }
end


*===============================================================================
* Depth 3. A vintage on disk is three things, and the menu is a menu over all
* three -- someone opening a survey they did not build needs the harmonization
* script and the README at least as often as the dataset.
*===============================================================================
program define _dtlb_browse_targets, rclass
    version 16
    syntax , country(string) survey(string) [NOLinks]

    // {hline N} fills columns 1..N and puts the junction at N+1, so a stub of
    // width 29 needs {hline 29} to land the junction under the header's bar at
    // column 30. Off-by-two here is visible as a kinked table.
    local stub 29
    frame dtlb_browse {
        local nrows 0
        display as text ""
        display as text "  vintage" _col(`=`stub'+1') "{c |}  DATA   CODE    DOC"
        display as text "{hline `stub'}{c +}{hline 22}"

        * ONE RENDERED ROW PER FRAME ROW. A row in the catalogue IS a version
        * directory, so depth 3 is a straight enumeration of what the frame
        * holds. After this, r(nrows) equals the number of rows held, which is
        * the invariant qa/test_catalog.do TEST 9 asserts.
        *
        * It used to group by (year, version, kind) with -levelsof- and then
        * take `word 1' of the adaptation family and of the aversion. Two
        * defects came out of that, both silent:
        *
        *   - every adaptation after the first was DROPPED. A master carrying
        *     two adaptation vintages rendered one and said nothing about the
        *     other. Measured on a library -datalib_makelib, families(qa)-
        *     builds: eight rows held, six rendered, r(nrows)=6.
        *   - the two `word 1' picks came from INDEPENDENTLY sorted lists, so a
        *     master with HCL/v02 and IPUMS/v01 rendered "v01_A_HCL" -- a
        *     pairing present in neither row, whose link pointed at a vintage
        *     that does not exist. Not an undercount: a wrong row, which no
        *     count-based check can detect.
        *
        * The sort reproduces the previous display order exactly -- year, then
        * version, then kind, where "adaptation" sorts before "master" -- so an
        * archive with at most one adaptation per master renders byte for byte
        * as before. That is why paper1_sj_stata/examples/ex8_browse.log.tex
        * does not move.
        sort year version kind adaptation aversion
        local nskip 0
        forvalues i = 1/`=_N' {
                    local y   = year[`i']
                    local v   = version[`i']
                    local k   = kind[`i']
                    local fam = adaptation[`i']
                    local av  = aversion[`i']

                    * A ROW MISSING EITHER COORDINATE CANNOT BECOME A LOAD
                    * COMMAND. vm() is what the loader resolves the vintage on,
                    * and year is half the folder name, so BOTH are required:
                    * `datalib, country(BRA) year() survey(PHC) vm() ... ' opens
                    * nothing, and neither does the same line with a vintage but
                    * no year. Such a row is counted and skipped rather than
                    * drawn.
                    *
                    * The message says "year or vintage" rather than "vintage"
                    * for that reason -- the guard tests two fields, so wording
                    * that named only one would be inaccurate for half the rows
                    * it catches. (Copilot, #127.)
                    *
                    * Both failure modes this replaces were silent. Grouping by
                    * -levelsof- used to drop these rows AND everything beside
                    * them, printing a header and a closing rule with nothing
                    * between -- the operator report behind issue #122. Removing
                    * the grouping in #126 fixed the collateral loss but made
                    * these rows render as "_M__A_" with a link that cannot
                    * work, which is a worse lie than showing nothing. Neither
                    * said anything; this says how many and why.
                    if ("`v'"=="" | missing(`y')) {
                        local nskip = `nskip' + 1
                        continue
                    }

                    // An adaptation is NOT reachable with vm() alone -- that
                    // loads the master underneath it. It needs its own
                    // vintage and family, or every adaptation row in this
                    // menu would silently open the wrong file.
                    local coord "country(`country') year(`y') survey(`survey') vm(`v')"
                    if ("`k'"=="master") {
                        local tag "`v'_M"
                    }
                    else {
                        local tag "`v'_M_`av'_A_`fam'"
                        local coord "`coord' va(`av') collection(`fam') adaptation"
                    }
                    local lbl "`y' `tag'"
                    local nrows = `nrows' + 1

                    local line ""
                    local at `=`stub'+4'
                    foreach t in data programs doc {
                        local shown = cond("`t'"=="programs", "CODE", upper("`t'"))
                        local cmd `"datalib, `coord' `t' clear"'
                        * COMPOUND-QUOTE THE COMMAND, as datalib.ado:561 does.
                        * {stata args:text} splits at the FIRST colon, so any
                        * colon reaching `cmd' -- a Windows drive letter is
                        * enough -- truncates the command and spills its tail
                        * into the label. It does not fail: rc is 0 and all
                        * three cells plus the column alignment are destroyed
                        * silently. Nothing puts a colon there today, which is
                        * why this was latent rather than reported; it goes
                        * live the moment anything does.
                        if ("`nolinks'"=="") local txt `"{stata `"`cmd'"':`shown'}"'
                        else                 local txt "`shown'"
                        local line `"`line' _col(`at') `"`txt'"'"'
                        local at = `at' + 7
                    }
                    display as text "  `lbl'" _col(`=`stub'+1') "{c |}" `line'
        }
        display as text "{hline `stub'}{c BT}{hline 22}"

        * STATE WHAT WAS NOT DRAWN. An observation, never a diagnosis: the
        * renderer knows how many rows it held and which field was empty, and
        * it does NOT know why. Saying "this catalogue is metadata-only" would
        * be a guess, and a wrong one for any other route to an empty vintage.
        *
        * Deliberately not "widen the filter" either -- datalib_browse already
        * exited with that message when the frame was empty, so at depth 3 it
        * would be a false instruction: the rows are here, they just cannot be
        * opened from here.
        if (`nskip' > 0) {
            display as text "  `nskip' row" cond(`nskip'==1,"","s") ///
                " held for this survey lack" cond(`nskip'==1,"s","")  ///
                " the year or vintage needed to open " cond(`nskip'==1,"it","them")
        }
        if (`nrows'==0) {
            display as text "  nothing here can be opened -- no row the catalogue holds for this survey carries both a year and a vintage"
        }
    }

    return scalar nrows = `nrows'
    return scalar ncols = 3
end


*===============================================================================
* _dtlb_show -- the renderer for depths 1 and 2.
* Was stata/src/_/_dtlb_show.ado, with its own help page, until v2.2.0.
* Folded here because datalib_browse is its only caller; as a subprogram
* of this file it is private to it and is no longer callable on its own.
*
* Render a catalog frame in the Results window as a LIST, a GRID, or a MATRIX.
*
* One renderer, three formats, differing only in how many dimensions are bound
* to axes:
*
*   list    0 pivots  one record per line, attributes in columns
*   grid    1 pivot   one dimension's values, wrapped across the line
*   matrix  2 pivots  row x col, an aggregate in each cell
*
* Only the matrix can show ABSENCE: it allocates a cell to every combination of
* its axes, so a gap is rendered. A list of what exists has no row for the
* survey nobody deposited.
*
*   _dtlb_show, format(matrix) row(country) col(survey)         ///
*               [ cell(varname) linkcmd(string) frame(name)     ///
*                 title(string) nolinks ]
*
* WHY THIS IS HAND-ROLLED AND NOT -tabdisp-
* Measured on Stata 17: tabdisp does not interpret SMCL in cells (a 14-char
* link that fits whole still renders as literal markup, while the same string
* through -display- renders as a working link), and it truncates string cells
* at 20 characters. Either alone rules it out for a clickable menu. This is
* also why datalibweb's dlw_display is 124 lines of hand-rolled _col().
*
* WIDTH ARITHMETIC USES THE LABEL, NOT THE MARKUP
* Also measured: SMCL directives cost no display columns -- `{stata di 1:AAAA}'
* and a plain `AAAA' put a following _col(11) in the same place. So every width
* below is computed from the visible label; the emitted string is far longer.
*
* linkcmd() is a template. @row and @col are replaced by the current cell's
* coordinates, so the renderer needs no knowledge of what it is rendering.
*
* Never changes the caller's data or current frame.
*===============================================================================
program define _dtlb_show, rclass
    version 16

    syntax [,                       ///
                FORMat(string)      ///
                row(string)         ///
                col(string)         ///
                cell(string)        ///
                frame(string)       ///
                LINKcmd(string)     ///
                title(string)       ///
                NOLinks             ///
                MAXCols(integer 0)  ///
            ]

    // ---- defaults -------------------------------------------------------
    if ("`frame'"=="")  local frame "dtlb_catalog"
    if ("`format'"=="") local format = cond("`col'"!="", "matrix",  ///
                                       cond("`row'"!="", "grid", "list"))
    local format = lower("`format'")
    if !inlist("`format'","list","grid","matrix") {
        display as error "format() must be list, grid or matrix"
        exit 198
    }
    if ("`format'"=="matrix" & ("`row'"=="" | "`col'"=="")) {
        display as error "format(matrix) requires both row() and col()"
        exit 198
    }
    if ("`format'"=="grid" & "`row'"=="") {
        display as error "format(grid) requires row()"
        exit 198
    }

    capture frame `frame': describe, short
    if (_rc) {
        display as error "frame `frame' not found -- run: _dtlb_catalog, scan"
        exit 111
    }

    // The caller's frame is restored no matter which branch exits. datalib is
    // called mid-analysis; a renderer that leaves you in another frame is a
    // renderer nobody trusts.
    local _dtlb_caller_frame = c(frame)
    cwf `frame'

    quietly count
    local N = r(N)
    if (`N'==0) {
        cwf `_dtlb_caller_frame'
        display as text "  (catalog is empty)"
        return scalar rows = 0
        exit 0
    }

    local LS = c(linesize)
    if (`LS' < 40) local LS 40

    if ("`title'"!="") {
        display as text _n "  `title'"
        display as text "  {hline `=min(length("`title'"), `LS'-2)'}"
    }

    if ("`format'"=="list")   _dtlb_show_list,   linkcmd(`"`linkcmd'"') `nolinks' ls(`LS')
    if ("`format'"=="grid")   _dtlb_show_grid,   row(`row') linkcmd(`"`linkcmd'"') `nolinks' ls(`LS')
    if ("`format'"=="matrix") _dtlb_show_matrix, row(`row') col(`col') cell(`cell') ///
                                  linkcmd(`"`linkcmd'"') `nolinks' ls(`LS') maxcols(`maxcols')

    local nr = r(nrows)
    local nc = r(ncols)
    local nt = r(ntrunc)

    cwf `_dtlb_caller_frame'

    return scalar rows   = `N'
    return scalar nrows  = `nr'
    return scalar ncols  = `nc'
    return scalar ntrunc = `nt'
    return local  format "`format'"
end


*===============================================================================
* LIST -- zero pivots. One record per line.
*===============================================================================
program define _dtlb_show_list, rclass
    version 16
    syntax , ls(integer) [linkcmd(string) NOLinks]

    local vars country year survey version kind
    local shown ""
    foreach v of local vars {
        capture confirm variable `v'
        if (_rc==0) local shown "`shown' `v'"
    }
    local shown = trim("`shown'")

    // Column widths from the widest VALUE actually present, never a guess.
    local pos 3
    local hdr ""
    local i 0
    foreach v of local shown {
        local i = `i' + 1
        capture confirm string variable `v'
        if (_rc==0) quietly gen long _w`i' = length(`v')
        else        quietly gen long _w`i' = length(strofreal(`v'))
        quietly summarize _w`i', meanonly
        local w`i' = max(r(max), length("`v'"))
        drop _w`i'
        local hdr `"`hdr' _col(`pos') "`v'""'
        local p`i' = `pos'
        local pos = `pos' + `w`i'' + 2
    }
    local nv = `i'

    display as text `hdr'
    display as text "  {hline `=min(`pos'-2, `ls'-2)'}"

    forvalues r = 1/`=_N' {
        local line ""
        local i 0
        foreach v of local shown {
            local i = `i' + 1
            capture confirm string variable `v'
            if (_rc==0) local val = `v'[`r']
            else        local val = strofreal(`v'[`r'])
            local line `"`line' _col(`p`i'') "`val'""'
        }
        display as text `line'
    }

    return scalar nrows  = _N
    return scalar ncols  = `nv'
    return scalar ntrunc = 0
end


*===============================================================================
* GRID -- one pivot. The distinct values of one dimension, wrapped.
*===============================================================================
program define _dtlb_show_grid, rclass
    version 16
    syntax , row(string) ls(integer) [linkcmd(string) NOLinks]

    quietly levelsof `row', local(vals) clean
    local n : word count `vals'

    // Widest label decides the column; +2 gutter.
    local w 0
    foreach v of local vals {
        if (length("`v'") > `w') local w = length("`v'")
    }
    local cw = `w' + 3
    local percol = max(1, int((`ls' - 4) / `cw'))

    display as text "  `row' {hline 1} {res:`n'}"
    display as text "  {hline `=min(min(`percol',`n')*`cw', `ls'-2)'}"

    local i 0
    local line ""
    foreach v of local vals {
        local i = `i' + 1
        local slot = mod(`i'-1, `percol')
        local at = 3 + `slot'*`cw'
        local lbl "`v'"
        if ("`nolinks'"=="" & `"`linkcmd'"'!="") {
            local cmd = subinstr(`"`linkcmd'"', "@row", "`v'", .)
            local lbl `"{stata `cmd':`v'}"'
        }
        local line `"`line' _col(`at') `"`lbl'"'"'
        if (`slot'==`percol'-1 | `i'==`n') {
            display as text `line'
            local line ""
        }
    }

    return scalar nrows  = ceil(`n'/`percol')
    return scalar ncols  = `percol'
    return scalar ntrunc = 0
end


*===============================================================================
* MATRIX -- two pivots. The only format that renders ABSENCE.
*===============================================================================
program define _dtlb_show_matrix, rclass
    version 16
    syntax , row(string) col(string) ls(integer) ///
             [cell(string) linkcmd(string) NOLinks maxcols(integer 0)]

    quietly levelsof `row', local(rvals) clean
    quietly levelsof `col', local(cvals) clean
    local nr : word count `rvals'
    local nc : word count `cvals'

    // An axis may be numeric (year) or string (country). Quoting a numeric
    // comparison exits 109, so the quoting is decided once, here, rather than
    // assumed -- found by pointing the matrix at year.
    capture confirm string variable `row'
    local rq = cond(_rc==0, `"""', "")
    capture confirm string variable `col'
    local cq = cond(_rc==0, `"""', "")

    // Stub width from the widest row label; cell width from the widest of the
    // column headers and the widest cell CONTENT that will actually print.
    local sw = length("`row'")
    foreach r of local rvals {
        if (length("`r'") > `sw') local sw = length("`r'")
    }
    local sw = `sw' + 2

    local cw 1
    foreach c of local cvals {
        if (length("`c'") > `cw') local cw = length("`c'")
    }
    // widest cell content: counts, or the cell() variable's values
    foreach r of local rvals {
        foreach c of local cvals {
            quietly count if `row'==`rq'`r'`rq' & `col'==`cq'`c'`cq'
            local k = r(N)
            local txt = cond(`k'==0, ".", strofreal(`k'))
            if ("`cell'"!="" & `k'>0) {
                quietly levelsof `cell' if `row'==`rq'`r'`rq' & `col'==`cq'`c'`cq', local(cv) clean
                local txt : word 1 of `cv'
                if (`k' > 1) local txt "`txt'+"
            }
            if (length("`txt'") > `cw') local cw = length("`txt'")
        }
    }
    local cw = `cw' + 2

    // Fit. A matrix wider than the line must say so, never silently truncate.
    local fits = int((`ls' - `sw' - 2) / `cw')
    if (`fits' < 1) local fits 1
    if (`maxcols' > 0 & `maxcols' < `fits') local fits `maxcols'
    local ntrunc = max(0, `nc' - `fits')

    local shown = min(`fits', `nc')
    local width = `sw' + 1 + `shown'*`cw'
    if (`width' > `ls'-1) local width = `ls'-1

    // header
    local hdr ""
    local i 0
    foreach c of local cvals {
        local i = `i' + 1
        if (`i' > `fits') continue, break
        local at = `sw' + 1 + (`i'-1)*`cw' + (`cw' - length("`c'"))
        local hdr `"`hdr' _col(`at') "`c'""'
    }
    display as text _col(`=`sw'-length("`row'")') "`row'" _col(`sw') "{c |}" as result `hdr'
    display as text "{hline `sw'}{c +}{hline `=`width'-`sw''}"

    // body
    foreach r of local rvals {
        local line ""
        local i 0
        foreach c of local cvals {
            local i = `i' + 1
            if (`i' > `fits') continue, break
            quietly count if `row'==`rq'`r'`rq' & `col'==`cq'`c'`cq'
            local k = r(N)
            if (`k'==0) {
                // The empty cell is the point of the format. It is rendered,
                // not skipped, and it means "nothing here" -- never "the
                // renderer lost it".
                local at = `sw' + 1 + (`i'-1)*`cw' + (`cw' - 1)
                local line `"`line' _col(`at') "{txt:.}""'
            }
            else {
                local txt = strofreal(`k')
                if ("`cell'"!="") {
                    quietly levelsof `cell' if `row'==`rq'`r'`rq' & `col'==`cq'`c'`cq', local(cv) clean
                    local txt : word 1 of `cv'
                    if (`k' > 1) local txt "`txt'+"
                }
                local at = `sw' + 1 + (`i'-1)*`cw' + (`cw' - length("`txt'"))
                local lbl "`txt'"
                if ("`nolinks'"=="" & `"`linkcmd'"'!="") {
                    local cmd = subinstr(`"`linkcmd'"', "@row", "`r'", .)
                    local cmd = subinstr(`"`cmd'"',     "@col", "`c'", .)
                    local lbl `"{stata `cmd':`txt'}"'
                }
                local line `"`line' _col(`at') `"`lbl'"'"'
            }
        }
        display as text _col(`=`sw'-length("`r'")') "`r'" _col(`sw') "{c |}" `line'
    }
    display as text "{hline `sw'}{c BT}{hline `=`width'-`sw''}"

    if (`ntrunc' > 0) {
        display as error "  `ntrunc' of `nc' `col' columns not shown -- widen linesize or filter"
    }

    return scalar nrows  = `nr'
    return scalar ncols  = `nc'
    return scalar ntrunc = `ntrunc'
end
