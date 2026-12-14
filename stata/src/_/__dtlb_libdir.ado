*******************************************************************************
* __dtlb_libdir
*! v2.2.0  13Dec2026  the marker carries the library's id
* v1.15.1  07Sep2026                by Joao Pedro Azevedo (UNICEF)
*!                                  and Minh Cong Nguyen (World Bank)
* The one place that knows the layout of a library's own dot-directory.
*
*   __dtlb_libdir, root(path) [create setid [replaceid]]
*   -> r(dir)       <root>/.datalib
*      r(layout)    "dir" | "file" | "none"   what is at <root>/.datalib
*      r(marker)    the marker file actually present, or "" when there is none:
*                   <root>/.datalib/marker, else the FILE at
*                   <root>/.datalib that datalib_makelib wrote before 1.15.1
*      r(catalog)   <root>/.datalib/catalog.csv
*      r(scans)     <root>/.datalib/scans.csv
*      r(ok)        1 if the directory exists on return
*      r(migrated)  1 if a file-form marker was converted on this call
*      r(id)        the library's id (the marker's "id:" line), or ""
*   with setid, when the marker carries no id yet:
*      r(idset)     1 if an id was written on this call
*      r(idrc)      0, or the error code of the write that failed
*      r(newid)     the id generated, kept when the write failed so the caller
*                   can print the line to add by hand
*   with setid replaceid, an id already there is replaced, not kept:
*      r(oldid)     the id it replaced, or ""
*
* THE ID (2.2.0). The root as typed cannot identify a library across machines:
* one person's L:/datalib is another's network path. A UUID in the marker
* travels with the data and survives any mount, so the per-user cache is keyed
* by it and two spellings of one library share one cache. -setid- writes one
* where none exists and never replaces one: an id that changed would orphan
* every cache keyed by it. It writes into the marker as it finds it -- a
* file-form marker gets the line appended, not converted, by the rule below.
*
* -replaceid- is the one exception, and only a maintainer asks for it
* (datalib config, libraryid new): COPYING A LIBRARY FOLDER COPIES ITS
* MARKER, id included, and a copy that is to be a library of its own needs an
* id of its own. The old id line is dropped and a new one written, the rest
* of the marker kept as it was.
*
* ONE DOT-DIRECTORY PER LIBRARY. Everything datalib keeps ABOUT a library lives
* under <root>/.datalib/: the marker that says what the library is
* (marker: demo: true, readonly: 1), the shared catalogue cache
* (catalog.csv, scans.csv), and in time the survey registry. Before 1.15.1 the
* marker was a FILE at <root>/.datalib and the cache sat beside it in a
* sibling .datalib_cache/, which read as a second, unrelated cache next to the
* per-user mirror. The per-user mirror is a separate matter, settled in
* _dtlb_catalog_cachedirs, and is not described here.
*
* THE FILE FORM IS STILL A MARKER. Libraries built by earlier releases carry
* it, and every reader here recognises it, or those libraries stop resolving.
*
* CONVERTING ONE IS A SEPARATE ACT, and it happens only under -create-, which
* only datalib_makelib passes -- it is building or replacing the library, so
* the marker is its own to rewrite. A scan writes BESIDE a library without
* owning it, so it never converts: _dtlb_catalog_save finds the file form,
* leaves it alone, keeps the catalogue in the per-user mirror and reports
* why the shared copy is missing. Restructuring somebody else's archive as a
* side effect of reading it is the thing this rule exists to prevent.
*
* The conversion cannot lose the marker either way round: the content is
* copied aside first, and if the directory cannot be made -- or cannot be
* written into -- the file is put back where it was.
*
* Without -create- this command changes nothing on disk: it is safe on a
* read-only tree and on a path that is not a library at all. It does read the
* directory entry, so callers that guard against a dead share must do so
* before calling, as _dl_islib does.
*******************************************************************************

program define __dtlb_libdir, rclass
    version 15

    syntax , root(string) [create setid replaceid]

    local root = subinstr(`"`root'"', "\", "/", .)
    while (substr(`"`root'"', -1, 1)=="/" & strlen(`"`root'"')>1 & substr(`"`root'"', -2, 1)!=":") {
        local root = substr(`"`root'"', 1, strlen(`"`root'"')-1)
    }
    local dir `"`root'/.datalib"'
    local mkf `"`dir'/marker"'

    return local  dir     `"`dir'"'
    return local  catalog `"`dir'/catalog.csv"'
    return local  scans   `"`dir'/scans.csv"'
    return scalar migrated = 0

    * What is there now. The directory test goes first: -confirm file- can
    * answer yes for a directory on some platforms, so it is only consulted
    * once we know there is no directory.
    mata: st_local("isdir", strofreal(direxists(st_local("dir"))))
    local layout "none"
    if ("`isdir'"=="1") local layout "dir"
    else {
        capture confirm file `"`dir'"'
        if (_rc==0) local layout "file"
    }

    if ("`create'"!="" & "`layout'"=="file") {
        * Convert the file-form marker. Copy it aside, take it out of the way,
        * make the directory, copy it back inside as marker. Every step
        * that can fail is followed by putting the file back, so a failure
        * leaves the library exactly as it was found.
        tempfile keep
        capture copy `"`dir'"' `"`keep'"', replace
        if (_rc==0) {
            capture erase `"`dir'"'
            if (_rc==0) {
                capture mkdir `"`dir'"'
                if (_rc==0) {
                    capture copy `"`keep'"' `"`mkf'"', replace
                    if (_rc==0) {
                        local layout "dir"
                        return scalar migrated = 1
                    }
                    else {
                        capture rmdir `"`dir'"'
                        capture copy `"`keep'"' `"`dir'"', replace
                    }
                }
                else {
                    capture copy `"`keep'"' `"`dir'"', replace
                }
            }
        }
    }

    if ("`create'"!="" & "`layout'"=="none") {
        capture mkdir `"`dir'"'
        if (_rc==0) local layout "dir"
    }

    local marker ""
    if ("`layout'"=="dir") {
        capture confirm file `"`mkf'"'
        if (_rc==0) local marker `"`mkf'"'
    }
    else if ("`layout'"=="file") local marker `"`dir'"'

    return local  layout `"`layout'"'
    return local  marker `"`marker'"'
    return scalar ok = ("`layout'"=="dir")

    * ---- the id --------------------------------------------------------------
    local id ""
    if (`"`marker'"'!="") {
        __dtlb_libdir_readid, file(`"`marker'"')
        local id `"`r(id)'"'
    }
    return local id `"`id'"'
    if ("`setid'"=="") exit

    return scalar idset = 0
    return scalar idrc  = 0
    return local  newid ""
    return local  oldid ""
    if (`"`id'"'!="" & "`replaceid'"=="") exit
    local oldid `"`id'"'
    return local oldid `"`oldid'"'

    * Generated before the layout is judged, so a caller refused below still
    * has the line to print for someone who can write it.
    __dtlb_libdir_uuid, root(`"`root'"')
    local newid `"`r(uuid)'"'
    return local newid `"`newid'"'
    if ("`layout'"=="none") {
        return scalar idrc = 459
        exit
    }

    * The marker as found plus one line, written to a temporary file and copied
    * over it, so a failed write leaves the old marker whole. A dot-directory
    * with no marker in it gets one.
    local target `"`marker'"'
    if (`"`target'"'=="") local target `"`mkf'"'
    tempfile nm
    tempname rh wh
    capture file open `wh' using `"`nm'"', write text replace
    if (_rc) {
        return scalar idrc = _rc
        exit
    }
    if (`"`marker'"'!="") {
        capture file open `rh' using `"`marker'"', read text
        if (_rc==0) {
            file read `rh' line
            while (r(eof)==0) {
                local line : subinstr local line "`=char(13)'" "", all
                * The id being replaced is not carried over (replaceid); the
                * reader takes the first id line, so leaving it would keep it.
                local _t = lower(trim(`"`macval(line)'"'))
                if (!("`replaceid'"!="" & substr(`"`_t'"', 1, 3)=="id:")) {
                    file write `wh' `"`macval(line)'"' _n
                }
                file read `rh' line
            }
            file close `rh'
        }
    }
    else {
        file write `wh' "# datalib library marker" _n
    }
    file write `wh' "id: `newid'" _n
    file close `wh'
    capture copy `"`nm'"' `"`target'"', replace
    local rc = _rc
    * Read back: a copy that reported success but left no id is a failure.
    if (`rc'==0) {
        __dtlb_libdir_readid, file(`"`target'"')
        if (`"`r(id)'"'!=`"`newid'"') local rc = 603
    }
    return scalar idrc = `rc'
    if (`rc'==0) {
        return scalar idset = 1
        return local  id    `"`newid'"'
        if (`"`marker'"'=="") return local marker `"`mkf'"'
    }
end


*-------------------------------------------------------------------------------
* The "id:" line of a marker. Same reading as the marker's other keys
* (_dl_isdemo): "key: value", first colon splits, quotes and CR dropped.
*-------------------------------------------------------------------------------
program define __dtlb_libdir_readid, rclass
    version 15
    syntax , file(string)
    return local id ""
    tempname fh
    capture file open `fh' using `"`file'"', read text
    if (_rc) exit
    local id ""
    file read `fh' line
    while (r(eof)==0) {
        local t = trim(subinstr(`"`macval(line)'"', char(13), "", .))
        if (lower(substr(`"`macval(t)'"', 1, 3))=="id:") {
            local v = trim(substr(`"`macval(t)'"', 4, .))
            local v = subinstr(subinstr(`"`macval(v)'"', char(34), "", .), char(39), "", .)
            if (`"`v'"'!="" & `"`id'"'=="") local id `"`v'"'
        }
        file read `fh' line
    }
    file close `fh'
    return local id `"`id'"'
end


*-------------------------------------------------------------------------------
* A version-4 UUID, without touching the caller's random-number state.
*
* Python's uuid4 where Stata has Python (16+, configured): 122 random bits from
* the operating system. Otherwise Mata, seeded from what differs between two
* calls -- time, machine, user, working folder, the library's folder, a
* temporary file's name (which carries the Stata process), and a counter kept
* for the session -- with the caller's RNG state saved and put back, because
* datalib_makelib draws its synthetic data from a pinned seed and an id drawn
* from that stream would make two builds share one. Global DTLB_NOPYTHON
* forces the Mata path (tests).
*
* WHAT THE MATA PATH IS WORTH, said plainly (review of #191). One seed is one
* 31-bit hash, so two different sources would collide one time in about two
* billion. Each quarter of the id is now drawn from its own seed -- the hash
* of the source with the quarter's number appended -- so two different
* sources give the same id only if all four hashes collide. That widens the
* id; it adds no entropy. Two calls with the SAME source text still give the
* same id, and the source is only as unpredictable as what it is made of.
* Good enough to tell libraries apart; not a secret, and not meant to be one.
*
* THE COUNTER AND THE FOLDER ARE NOT DECORATION. A temporary file made inside
* a program is deleted when the program exits, and the next call is handed
* the same name -- measured: two calls in one second gave one source, and one
* id, before either was added (13 Dec 2026). The time moves only once a
* second, so without them two libraries made in a loop shared an id.
*-------------------------------------------------------------------------------
program define __dtlb_libdir_uuid, rclass
    version 15
    syntax [, root(string)]
    local u ""
    if (`"$DTLB_NOPYTHON"'=="" & c(stata_version)>=16) {
        capture version 16: python: import uuid as _dlu, sfi as _dls; _dls.Macro.setLocal("u", str(_dlu.uuid4()))
        if (_rc) local u ""
    }
    if (!ustrregexm(`"`u'"', "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$")) {
        tempfile tf
        local _n = real(`"$DTLB_UUID_N"')
        if (missing(`_n')) local _n 0
        local ++_n
        global DTLB_UUID_N `_n'
        local src `"`c(current_date)' `c(current_time)' `c(hostname)' `c(username)' `c(pwd)' `root' `tf' `_n'"'
        local rs = c(rngstate)
        mata: st_local("u", __dtlb_libdir_hex(st_local("src")))
        set rngstate `rs'
    }
    return local uuid `"`u'"'
end

mata:
string scalar __dtlb_libdir_hex(string scalar src)
{
    real rowvector d
    string scalar h, s
    real scalar i, k
    h = "0123456789abcdef"
    d = J(1, 32, 0)
    for (k = 1; k <= 4; k++) {
        rseed(hash1(src + "|" + strofreal(k), 2147483646))
        d[|8*k-7 \ 8*k|] = runiformint(1, 8, 0, 15)
    }
    d[13] = 4
    d[17] = 8 + mod(d[17], 4)
    s = ""
    for (i = 1; i <= 32; i++) {
        s = s + substr(h, d[i] + 1, 1)
        if (i==8 | i==12 | i==16 | i==20) s = s + "-"
    }
    return(s)
}
end
