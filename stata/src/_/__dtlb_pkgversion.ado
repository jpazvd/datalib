*******************************************************************************
* __dtlb_pkgversion
*! v2.3.0 15Dec2026  the datalib package version, read once for datalib config and the catalogue (#226)
*!                   by Joao Pedro Azevedo (UNICEF) and Minh Cong Nguyen (World Bank)
* Which datalib PACKAGE is running, read from where the package records it.
*
*   __dtlb_pkgversion
*   -> r(version)    the package version; "unknown" when it cannot be read
*      r(origin)     installed | checkout | unknown
*      r(source)     installed: where it was installed from (stata.trk's S
*                    line); checkout: the folder holding VERSION
*      r(n)          datalib.pkg entries in stata.trk (0 when none is there)
*      r(trkfile)    the stata.trk that was read; empty when there is none
*      r(trkbad)     1 when that stata.trk could not be read
*      r(ado_file)   the datalib.ado on the adopath; empty when there is none
*      r(ado_stamp)  that file's own *! stamp; "unknown" when it has none
*
* MOVED, NOT WRITTEN AGAIN (#226). #219 put this reader in datalib_config.ado,
* where only -datalib config, list- could call it. The catalogue needed the
* same answer: its sidecar and its scan log record "datalib:", and that field
* carried _dtlb_catalog.ado's own stamp, so a library scanned with 2.2.1
* installed said datalib: "2.2.6". One reader for both, so the two cannot
* disagree about which release is running.
*
* A STAMP IS THE VERSION OF ONE FILE. Each PR raises the stamp of the files it
* touches, so a stamp says when that file last changed and nothing about the
* release (#219). The package version is read from:
*   - an install made by -net install-: the LAST datalib.pkg entry in the
*     stata.trk beside the install (its `d Version' line, and its `S' line for
*     where it came from). Several entries are counted, because by-name
*     -ado uninstall- then refuses;
*   - a checkout on the adopath: VERSION at the repo root above the file,
*     recognised by datalib.pkg beside it.
* r(ado_stamp) is returned as well, for the one report that shows both.
*
* READS ONLY, AND NEVER FAILS. A caller is writing a report or a catalogue;
* neither should stop over someone else's package in stata.trk. Anything that
* cannot be read comes back "unknown".
*******************************************************************************

program define __dtlb_pkgversion, rclass
    version 16
    local dlver  "unknown"
    local pkgver "unknown"
    local pkgfrom ""
    local origin "unknown"
    local npkg 0
    local dlfile ""
    local trkfile ""
    local trkbad 0
    * -findfile-, not -which-: -which- prints a path but does not reliably
    * return it in r(fn). WHICH FILE comes from the adopath: a repo checked out
    * on the adopath ahead of an installed copy answers with the checkout, and
    * should say so.
    capture findfile datalib.ado
    if (_rc==0) {
        local dlfile `"`r(fn)'"'
        tempname vh
        capture file open `vh' using `"`dlfile'"', read text
        if (_rc==0) {
            local i 0
            file read `vh' vl
            while (r(eof)==0 & `i' < 40) {
                local ++i
                if (regexm(`"`macval(vl)'"', "^\*! *v?([0-9]+\.[0-9]+\.[0-9]+)")) {
                    local dlver = regexs(1)
                    continue, break
                }
                file read `vh' vl
            }
            file close `vh'
        }

        local dlf  = subinstr(`"`dlfile'"', "\", "/", .)
        * A RELATIVE ADOPATH ENTRY (adopath ++ "stata/src/d", from the repo
        * root) makes findfile answer with a relative path, and the walk up
        * below then ran out of slashes at "stata" without ever looking at
        * the current folder. Anchor it at the working directory first.
        if (!regexm(`"`dlf'"', "^([A-Za-z]:/|/|~)")) local dlf `"`c(pwd)'/`dlf'"'
        local dlf = subinstr(`"`dlf'"', "\", "/", .)
        local dlf = subinstr(`"`dlf'"', "/./", "/", .)
        local plus = subinstr(`"`c(sysdir_plus)'"', "\", "/", .)
        if (`"`plus'"'!="" & substr(`"`plus'"', -1, 1)!="/") local plus `"`plus'/"'
        local np = length(`"`plus'"')
        local inplus = (`np' > 0 & lower(substr(`"`dlf'"', 1, `np'))==lower(`"`plus'"'))
        * -net install- puts the file in <ado dir>/<letter>/ and records the
        * install in <ado dir>/stata.trk. The ado dir is PLUS unless -net set
        * ado- chose another (a shared or institutional ado folder), so look
        * beside the letter folder rather than in PLUS only.
        local dd = substr(`"`dlf'"', 1, strrpos(`"`dlf'"', "/") - 1)
        local adodir = substr(`"`dd'"', 1, strrpos(`"`dd'"', "/"))
        if (`"`adodir'"'!="") {
            capture confirm file `"`adodir'stata.trk"'
            if (_rc==0) local trkfile `"`adodir'stata.trk"'
        }
        if (`"`trkfile'"'!="") {
            local origin "installed"
            local n 0
            local version ""
            local source ""
            * capture: a report must not die on a line of someone else's
            * package in stata.trk.
            capture mata: _dtlb_pkgv_trk_read(st_local("trkfile"))
            if (_rc) local trkbad 1
            else {
                local npkg = `n'
                if (`"`version'"'!="") local pkgver `"`version'"'
                local pkgfrom `"`source'"'
            }
        }
        else if (`inplus') {
            local origin "installed"
        }
        else {
            * Up from the file's folder, at most six levels: stata/src/d/ is
            * three. VERSION alone is not enough -- an unrelated VERSION
            * higher up would be read as this package's -- so datalib.pkg
            * must sit beside it.
            forvalues k = 1/6 {
                capture confirm file `"`dd'/VERSION"'
                local _hasv = (_rc==0)
                capture confirm file `"`dd'/datalib.pkg"'
                if (`_hasv' & _rc==0) {
                    tempname vf
                    capture file open `vf' using `"`dd'/VERSION"', read text
                    if (_rc==0) {
                        file read `vf' vline
                        file close `vf'
                        local vline = strtrim(`"`vline'"')
                        if (regexm(`"`vline'"', "^[0-9]+\.[0-9]+\.[0-9]+$")) {
                            local pkgver `"`vline'"'
                            local origin "checkout"
                            local pkgfrom `"`dd'"'
                        }
                    }
                    continue, break
                }
                local p = strrpos(`"`dd'"', "/")
                if (`p' <= 1) continue, break
                local dd = substr(`"`dd'"', 1, `p' - 1)
            }
        }
    }

    return local  version   `"`pkgver'"'
    return local  origin    "`origin'"
    return local  source    `"`pkgfrom'"'
    return scalar n         = `npkg'
    return local  trkfile   `"`trkfile'"'
    return scalar trkbad    = `trkbad'
    return local  ado_file  `"`dlfile'"'
    return local  ado_stamp "`dlver'"
end


*===============================================================================
* _dtlb_pkgv_trk_read : the datalib entries in a stata.trk
*===============================================================================
* stata.trk is the record -net install- keeps in the ado dir: one block per
* install,
*     S <where it came from>
*     N datalib.pkg
*     D <date>  U <n>  d <the .pkg's d lines, including "d Version X.Y.Z">
*     f <files> ...
*     e
* appended in install order, so the LAST datalib.pkg block is the install
* whose files are there now. Sets the caller's locals n (blocks found),
* version and source (the last block's). A file that cannot be opened sets
* n to 0.
*
* READ IN MATA, NOT WITH -file read- INTO A MACRO. stata.trk holds every
* installed package's description lines, and one of them carrying `"' (an
* unbalanced compound quote) closed the macro early and stopped the whole
* report with r(132) (#222). Mata strings carry no quoting, so no line of
* another package's block can reach the parser as code. Only the datalib
* block's source and version come back, the source with quote characters
* removed (a path or URL has none).
*===============================================================================
version 16
mata:
void _dtlb_pkgv_trk_read(string scalar trk)
{
    real scalar fh, n, inblk
    string scalar c2, nm, ver, src, cursrc
    string matrix line
    string matrix eofmark

    n = 0; inblk = 0; ver = ""; src = ""; cursrc = ""
    fh = _fopen(trk, "r")
    if (fh < 0) {
        st_local("n", "0")
        return
    }
    eofmark = J(0, 0, "")
    while ((line = fget(fh)) != eofmark) {
        line = subinstr(line, char(13), "", .)
        c2 = substr(line, 1, 2)
        if (c2 == "S ") {
            cursrc = strtrim(substr(line, 3, .))
        }
        else if (c2 == "N ") {
            nm = strlower(strtrim(substr(line, 3, .)))
            inblk = (nm == "datalib.pkg")
            if (inblk) {
                n++
                src = cursrc
                ver = ""
            }
        }
        else if (inblk & c2 == "d ") {
            if (ver == "" & regexm(line, "^d Version +([0-9]+(\.[0-9]+)*)")) {
                ver = regexs(1)
            }
        }
        else if (strtrim(line) == "e") {
            inblk = 0
        }
    }
    fclose(fh)
    src = subinstr(subinstr(subinstr(src, char(96), "", .), char(34), "", .), char(39), "", .)
    st_local("n", strofreal(n))
    st_local("version", ver)
    st_local("source", src)
}
end
