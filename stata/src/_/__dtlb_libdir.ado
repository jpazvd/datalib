*******************************************************************************
* __dtlb_libdir
*! v1.15.1  07Sep2026               by Joao Pedro Azevedo (UNICEF)
*!                                  and Minh Cong Nguyen (World Bank)
* The one place that knows the layout of a library's own dot-directory.
*
*   __dtlb_libdir, root(path) [create]
*   -> r(dir)       <root>/.datalib
*      r(layout)    "dir" | "file" | "none"   what is at <root>/.datalib
*      r(marker)    the marker file actually present, or "" when there is none:
*                   <root>/.datalib/marker, else the FILE at
*                   <root>/.datalib that datalib_makelib wrote before 1.15.1
*      r(catalog)   <root>/.datalib/catalog.csv
*      r(scans)     <root>/.datalib/scans.csv
*      r(ok)        1 if the directory exists on return
*      r(migrated)  1 if a file-form marker was converted on this call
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

    syntax , root(string) [create]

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
end
