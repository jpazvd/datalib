*******************************************************
* datalib_clone: copy selected library files into a local root, each checked
* against the sha256 the library's manifest records for it
* Author: Joao Pedro Azevedo
*! Version: 2.2.0       Date: <2026-12-14>  comment: help only: the example names a relative manifest path
*  Version: 2.1.0       Date: <2026-12-12>
*******************************************************
* The Stata leg of datalib.clone() (Python) and datalib_clone()
* (R): the same options, the same values, the same per-file report. The
* rationale is written once, in python/datalib/clone.py; in short:
*
*   - The reference checksum is the library's MANIFEST row (datalib-manifest:
*     one <library>.tsv per library root, kept by dl_integrity.py), where
*     <library> is the name of the root's folder. Not the <file>.provenance.json
*     sidecar beside the file: the manifest is the copy kept outside the files'
*     failure domain, and a file rewritten together with its sidecar passes a
*     sidecar check.
*   - A file with no row is refused unless -unrecorded-; a -damaged- row is
*     always refused, and a local copy of it is left in place.
*   - A manifest row whose path is not a plain path inside the library
*     (absolute, a drive, a '.', '..' or empty part) is ignored; two rows for
*     one path are an input error; a path that matches a row only when case is
*     ignored is refused, even with -unrecorded-.
*   - to() may not be the library root, inside it, or contain it.
*   - A local copy that matches is kept. Otherwise the library copy goes to
*     <local>.<pid>.part, is hashed, and only a match is renamed into place. A
*     fresh copy is always hashed. A .part never survives, and a local copy
*     that did not match and could not be refreshed is moved to
*     <local>.mismatch, so the local path never holds a file that fails its
*     record -- or, if even that move fails, the report says so.
*
* WHY STATA'S PYTHON. Stata has no SHA-256 (-checksum- is a CRC), no recursive
* directory walk and no file rename. The file primitives -- hash, copy,
* rename, walk, and the path grammar the other legs share -- are a few lines of
* Python's standard library, run through Stata's Python integration (Stata
* 16+), rather than -shell- lines that would quote third-party file names into
* a command interpreter (see python/tests/test_shell_safety.py). The decisions
* -- which file, which record, kept / copied / failed -- are made here, in
* Stata, on frames.
*
* The Python half is defined at the bottom of this file, when it loads. A
* Stata whose Python link does not work would fail that load with a bare
* r(7100) before this command could say why, so the file stops reading before
* the python block when Python is not there, and the command then refuses with
* rc 198 and the reason.
*
* Every file is attempted and reported; then, if any failed, the command exits
* 459 (integrity_failed). The report is left in frame -dtlb_clone- either way.
*******************************************************

capture program drop datalib_clone
program define datalib_clone, rclass

    if (c(stata_version) < 16) {
        di as err "{p}datalib_clone needs Stata 16 or newer: it works on frames and through Stata's Python integration.{p_end}"
        exit 198
    }
    version 16

    syntax , paths(string asis) to(string)                   ///
        [                                                    ///
            root(string)                                     ///
            manifest(string)                                 ///
            verify(string)                                   ///
            unrecorded                                       ///
        ]

    * ---- prerequisites and options --------------------------------------
    capture python: import hashlib, shutil
    if (_rc) {
        di as err `"{p}datalib_clone hashes and copies files through Stata's Python integration (Stata 16+), and Python is not available here (rc `=_rc'). See {help python} and {cmd:python query}.{p_end}"'
        exit 198
    }
    capture python: _dlc_ready = _dlc_op
    if (_rc) {
        di as err "{p}datalib_clone was loaded before Stata's Python integration worked, so its file operations are not defined; type {cmd:discard} and run it again.{p_end}"
        exit 198
    }

    if (`"`verify'"'=="") local verify "sha256"
    local verify = lower(strtrim(`"`verify'"'))
    if !inlist(`"`verify'"', "sha256", "size") {
        di as err `"verify() must be sha256 or size (got `verify')."'
        exit 198
    }

    local to = subinstr(strtrim(`"`to'"'), "\", "/", .)
    while (strlen(`"`to'"') > 1 & substr(`"`to'"', -1, 1)=="/") {
        local to = substr(`"`to'"', 1, strlen(`"`to'"') - 1)
    }
    if (`"`to'"'=="") {
        di as err "to(): the local root is required."
        exit 198
    }

    * The configured root when root() is empty: argument, global, environment,
    * the two config files -- and never discovery, so a clone cannot read a
    * library nobody named.
    capture datalib_root, root(`"`root'"') nodiscover quietly
    if (_rc) {
        di as err "datalib root not set: pass root(), set global datalib, or set DATALIB_ROOT."
        exit 198
    }
    local root = subinstr(`"`r(root)'"', "\", "/", .)
    while (strlen(`"`root'"') > 1 & substr(`"`root'"', -1, 1)=="/") {
        local root = substr(`"`root'"', 1, strlen(`"`root'"') - 1)
    }
    local library = substr(`"`root'"', strrpos(`"`root'"', "/") + 1, .)
    if (`"`library'"'=="" | strpos(`"`library'"', ":")) {
        di as err `"{p}root(): `root' has no folder name, so its manifest cannot be named; give the library root itself (e.g. L:/datalib-edu).{p_end}"'
        exit 198
    }

    * A clone writes and renames files under to(); never in the library.
    _dlc_py overlap `"`to'"' `"`root'"'
    if (`"`_out'"'=="1") {
        di as err `"{p}to(): `to' and the library root `root' are the same folder, or one is inside the other; clone into a folder outside the library.{p_end}"'
        exit 198
    }

    if (`"`manifest'"'=="") local manifest : environment DATALIB_MANIFEST
    local manifest = subinstr(strtrim(`"`manifest'"'), "\", "/", .)
    local mfile ""
    if (`"`manifest'"'!="") {
        if (lower(substr(`"`manifest'"', -4, .))==".tsv") local mfile `"`manifest'"'
        else local mfile `"`manifest'/`library'.tsv"'
        capture confirm file `"`mfile'"'
        if (_rc) {
            di as err `"{p}manifest(): no `library'.tsv at `manifest' -- the manifest holds one <library>.tsv per library root, named after the root's folder.{p_end}"'
            exit 198
        }
    }
    else if ("`unrecorded'"=="") {
        di as err `"{p}No manifest to check against: pass manifest() (the folder holding `library'.tsv) or set DATALIB_MANIFEST; {bf:unrecorded} clones unverified.{p_end}"'
        exit 198
    }

    * ---- the manifest, as a frame keyed by library-relative path ----------
    tempname M R T
    tempfile tf
    frame create `M'
    if (`"`mfile'"'!="") {
        frame `M' {
            capture import delimited using `"`mfile'"', delimiters(tab) ///
                varnames(1) stringcols(_all) bindquotes(nobind)        ///
                stripquotes(no) encoding("utf-8") clear
            if (_rc) {
                di as err `"manifest(): `mfile' could not be read (rc `=_rc')."'
                exit 198
            }
            capture confirm variable path size_bytes sha256 status
            if (_rc) {
                di as err `"manifest(): `mfile' lacks the columns path, size_bytes, sha256, status."'
                exit 198
            }
            keep path size_bytes sha256 status
            local pre `"`library'/"'
            quietly keep if substr(path, 1, strlen(`"`pre'"'))==`"`pre'"'
            quietly replace path = substr(path, strlen(`"`pre'"') + 1, .)
            rename path rel
            rename status mstatus
            * a key must not be strL; a str# column is left as it is
            local t : type rel
            if ("`t'"=="strL") capture recast str2045 rel
            local t : type rel
            if ("`t'"=="strL") {
                di as err `"manifest(): `mfile' has a path longer than 2045 characters."'
                exit 198
            }
            * a row whose path is not a plain path inside the library is ignored
            quietly gen byte _plain = 0
            _dlc_py plain `"`M'"'
            quietly count if _plain==0
            local nbad = r(N)
            if (`nbad' > 0) {
                quietly drop if _plain==0
                local s = cond(`nbad'==1, "row", "rows")
                di as text "  note: `nbad' manifest `s' ignored: the path is not a plain path inside the library (absolute, a drive, or a '.', '..' or empty part)"
            }
            drop _plain
            quietly bysort rel: gen byte _dup = (_N > 1)
            quietly count if _dup
            if (r(N) > 0) {
                gsort -_dup rel
                local d = rel[1]
                di as err `"manifest(): `mfile' lists `d' twice."'
                exit 198
            }
            drop _dup
            quietly gen lrel = ustrlower(rel)
        }
    }
    else {
        frame `M' {
            quietly set obs 0
            gen str1 rel = ""
            gen str1 size_bytes = ""
            gen str1 sha256 = ""
            gen str1 mstatus = ""
            gen str1 lrel = ""
        }
    }

    * ---- the selection: each path is a file, or a folder's files ---------
    * grp keeps the order the paths were given; within a folder the files
    * are sorted, and a file selected twice is cloned once.
    frame create `R' str2045 rel double grp
    local g = 0
    foreach p of local paths {
        local g = `g' + 1
        _dlc_py norm `"`p'"'
        if (`"`_err'"'!="") {
            di as err `"paths(): `_err'"'
            exit 198
        }
        local rel `"`_out'"'
        frame `M': quietly count if rel==`"`rel'"'
        if (r(N) > 0) {
            frame post `R' (`"`rel'"') (`g')
            continue
        }
        local pre `"`rel'/"'
        frame `M': quietly count if substr(rel, 1, strlen(`"`pre'"'))==`"`pre'"'
        local nunder = r(N)
        _dlc_py isdir `"`root'/`rel'"'
        local isdir = ("`_out'"=="1")
        if (`isdir' | `nunder' > 0) {
            frame `R': local n0 = _N
            if (`nunder' > 0) {
                frame copy `M' `T', replace
                frame `T' {
                    quietly keep if substr(rel, 1, strlen(`"`pre'"'))==`"`pre'"'
                    keep rel
                    gen double grp = `g'
                    quietly save `"`tf'"', replace
                }
                frame `R': quietly append using `"`tf'"'
            }
            if (`isdir') _dlc_py walk `"`root'/`rel'"' `"`pre'"' `"`R'"' `"`g'"'
            frame `R': local n1 = _N
            if (`n1'==`n0') {
                di as err `"paths(): the folder `rel' holds no files, at the source or in the manifest."'
                exit 198
            }
        }
        else frame post `R' (`"`rel'"') (`g')
    }
    if (`g'==0) {
        di as err "paths(): give at least one library path."
        exit 198
    }

    frame `R' {
        quietly bysort rel (grp): keep if _n==1
        sort grp rel
        frlink m:1 rel, frame(`M') generate(_lk)
        frget size_bytes sha256 mstatus, from(_lk)
        gen str7 status = ""
        gen str6 check = ""
        gen strL reason = ""
        local N = _N
    }

    * ---- one file at a time ------------------------------------------------
    * A .part is named for this process, so two sessions cloning into one
    * folder never write the same temporary file.
    _dlc_py pid
    local pid `"`_out'"'
    local nk = 0
    local nc = 0
    local nf = 0
    forvalues i = 1/`N' {
        frame `R' {
            local rel = rel[`i']
            local sha = lower(strtrim(sha256[`i']))
            local rsz = strtrim(size_bytes[`i'])
            local mst = mstatus[`i']
            local hasrow = (_lk[`i'] < .)
        }
        local loc `"`to'/`rel'"'
        local src `"`root'/`rel'"'
        local part `"`loc'.`pid'.part"'
        local base = substr(`"`rel'"', strrpos(`"`rel'"', "/") + 1, .)
        local st ""
        local why ""
        local ck = cond(`hasrow', "sha256", "none")
        local bad ""

        * a path the manifest records only under another case
        local ci ""
        if (!`hasrow') {
            frame `M' {
                quietly count if lrel==ustrlower(`"`rel'"')
                if (r(N) > 0) {
                    quietly gen long _ix = _n if lrel==ustrlower(`"`rel'"')
                    summarize _ix, meanonly
                    local k = r(min)
                    local ci = rel[`k']
                    drop _ix
                }
            }
        }

        if (`"`ci'"'!="") {
            local st "failed"
            local why `"the manifest records this path as `ci'; the case differs, so it is refused -- give the path as the manifest records it"'
        }
        else if (`hasrow' & (`"`mst'"'=="damaged" | `"`sha'"'=="")) {
            local st "failed"
            local ck "none"
            local m2 = cond(`"`mst'"'=="", "unhashed", `"`mst'"')
            local why "the manifest records this file as `m2'; no good copy exists to clone"
            _dlc_py isfile `"`loc'"'
            if ("`_out'"=="1") local why "`why'; the local copy was left in place, unverified"
        }
        else if (!`hasrow' & "`unrecorded'"=="") {
            local st "failed"
            local why "no recorded checksum in the manifest; pass unrecorded to clone it unverified"
        }
        else {
            _dlc_py isfile `"`loc'"'
            if ("`_out'"=="1") {
                if (!`hasrow') local st "kept"
                else if ("`verify'"=="size" & regexm(`"`rsz'"', "^[0-9]+$")) {
                    * a row with no recorded size is hashed instead (below)
                    _dlc_py size `"`loc'"'
                    if (`"`_err'"'!="") {
                        local st "failed"
                        local why `"the local copy could not be checked: `_err'"'
                    }
                    else if (real(`"`_out'"')==real(`"`rsz'"')) {
                        local st "kept"
                        local ck "size"
                    }
                    else local bad "size"
                }
                else {
                    _dlc_py sha256 `"`loc'"'
                    if (`"`_err'"'!="") {
                        local st "failed"
                        local why `"the local copy could not be checked: `_err'"'
                    }
                    else if (`"`_out'"'==`"`sha'"') local st "kept"
                    else local bad "sha256"
                }
            }
            if ("`st'"=="") {
                _dlc_py isfile `"`src'"'
                if ("`_out'"!="1") local why `"not found at the source: `src'"'
                else {
                    _dlc_py copy `"`src'"' `"`part'"'
                    if (`"`_err'"'!="") {
                        local why `"copy failed: `_err'"'
                        _dlc_py remove `"`part'"'
                    }
                    else if (`hasrow') {
                        _dlc_py sha256 `"`part'"'
                        local got `"`_out'"'
                        if (`"`_err'"'!="") {
                            local why `"the copy could not be hashed: `_err'"'
                            _dlc_py remove `"`part'"'
                        }
                        else if (`"`got'"'!=`"`sha'"') {
                            _dlc_py remove `"`part'"'
                            local why = "the copy does not match the recorded sha256 (copy " + ///
                                substr(`"`got'"', 1, 12) + "..., recorded " +                    ///
                                substr(`"`sha'"', 1, 12) + "...); nothing was put in place"
                        }
                    }
                    if (`"`why'"'=="") {
                        _dlc_py replace `"`part'"' `"`loc'"'
                        if (`"`_err'"'!="") {
                            _dlc_py remove `"`part'"'
                            local why `"could not move the verified copy into place: `loc'"'
                        }
                        else {
                            local st "copied"
                            if ("`bad'"!="") local why "the local copy did not match its record (`bad'); replaced"
                        }
                    }
                }
                if ("`st'"=="") {
                    local st "failed"
                    if ("`bad'"!="") {
                        _dlc_py replace `"`loc'"' `"`loc'.mismatch"'
                        if (`"`_err'"'=="") local how "was moved to"
                        else                local how "could not be moved aside to"
                        local why `"`why'; the local copy did not match its record (`bad') and `how' `base'.mismatch"'
                    }
                }
            }
        }

        frame `R' {
            quietly replace status = "`st'" in `i'
            quietly replace check = "`ck'" in `i'
            quietly replace reason = `"`why'"' in `i'
        }
        if ("`st'"=="kept")   local nk = `nk' + 1
        if ("`st'"=="copied") local nc = `nc' + 1
        if ("`st'"=="failed") local nf = `nf' + 1
        if ("`st'"=="failed") di as err   `"  `st'  "' as text `"`rel'"'
        else                  di as result `"  `st'"' _col(11) as text `"`rel'"'
        if (`"`why'"'!="")    di as text   `"{p 10 10 2}`why'{p_end}"'
    }

    * ---- the report ----------------------------------------------------------
    frame `R' {
        rename rel path
        gen strL local = `"`to'/"' + path
        quietly destring size_bytes, generate(bytes) force
        keep path status check reason local bytes
        order path status check reason local bytes
    }
    frame copy `R' dtlb_clone, replace

    local s = cond(`N'==1, "file", "files")
    di as text "  " as result "`N'" as text " `s': " as result "`nk'" as text " kept, " ///
        as result "`nc'" as text " copied, " as result "`nf'" as text " failed  (to `to')"

    return scalar n        = `N'
    return scalar n_kept   = `nk'
    return scalar n_copied = `nc'
    return scalar n_failed = `nf'
    return local  to       `"`to'"'
    return local  root     `"`root'"'
    return local  library  `"`library'"'
    return local  manifest `"`mfile'"'

    if (`nf' > 0) {
        di as err `"{p}datalib_clone: `nf' of `N' files could not be shown to match their record; the report is in frame {bf:dtlb_clone}.{p_end}"'
        exit 459
    }

end

* ---------------------------------------------------------------------------
* _dlc_py: one file-system primitive, run in Python; answers in the caller's
* locals _out and _err (empty when it succeeded).
* ---------------------------------------------------------------------------
capture program drop _dlc_py
program define _dlc_py

    version 16

    args op a b c d
    local _out ""
    local _err ""
    python: _dlc_op()
    c_local _out `"`_out'"'
    c_local _err `"`_err'"'

end

* ---------------------------------------------------------------------------
* The Python half. The guard comes first: in a Stata older than 16, or one
* whose Python link does not work, the file stops here -- the programs above
* are defined, and datalib_clone refuses with rc 198 and the reason -- instead
* of failing the load with a bare r(7100) at the python block.
* ---------------------------------------------------------------------------
if (c(stata_version) < 16) exit
version 16
capture python: import hashlib
if (_rc) exit
python:
import hashlib
import os
import re
import shutil

from sfi import Frame, Macro

# The path grammar, the skip rules, the plain-path rule and the folder overlap
# are python/datalib/clone.py's, kept identical so the three legs select and
# refuse the same files. A survey or collection token is anything but "_".
_DLC_SIDE = ".provenance.json"
_DLC_SKIP = {".DS_Store", "Thumbs.db", "desktop.ini"}
_DLC_SURVEY = re.compile(r"^([A-Za-z]{3})_([0-9]{4})_([^_/]+)$")
_DLC_VINTAGE = re.compile(
    r"^(([A-Za-z]{3})_[0-9]{4}_[^_/]+)_v([0-9]+|WRK)_M(_v([0-9]+|WRK)_A_[^_/]+)?$",
    re.I)


def _dlc_plain(s):
    if not s or s[0] in "/\\" or re.match(r"^[A-Za-z]:", s):
        return False
    return all(p not in ("", ".", "..") for p in re.split(r"[/\\]", s))


def _dlc_lexical(p):
    return os.path.normcase(os.path.abspath(p))


def _dlc_overlap(a, b):
    x, y = _dlc_lexical(a), _dlc_lexical(b)
    if x == y:
        return True
    xs, ys = x.rstrip("\\/") + os.sep, y.rstrip("\\/") + os.sep
    return x.startswith(ys) or y.startswith(xs)


def _dlc_plain_frame(frame):
    fr = Frame.connect(frame)
    for i in range(fr.getObsTotal()):
        fr.storeAt("_plain", i, 1 if _dlc_plain(fr.getAt("rel", i)) else 0)


def _dlc_norm(p):
    s = p.strip().replace("\\", "/")
    if not s:
        raise ValueError("an empty path was given.")
    if s.startswith("/") or re.match(r"^[A-Za-z]:", s):
        raise ValueError("%s is absolute; give paths relative to the library root." % p)
    parts = [x for x in s.split("/") if x not in ("", ".")]
    if any(x == ".." for x in parts):
        raise ValueError("%s leaves the library root ('..')." % p)
    if not parts:
        raise ValueError("%s names the library root itself." % p)
    m = _DLC_VINTAGE.match(parts[0])
    if m:
        parts = [m.group(2), m.group(1)] + parts
    elif _DLC_SURVEY.match(parts[0]):
        parts = [parts[0][:3]] + parts
    return "/".join(parts)


def _dlc_sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as fh:
        for b in iter(lambda: fh.read(4 << 20), b""):
            h.update(b)
    return h.hexdigest()


def _dlc_walk(top, pre, frame, grp):
    fr = Frame.connect(frame)
    for d, dirs, files in os.walk(top):
        dirs[:] = sorted(x for x in dirs if not x.startswith(("@", "#", ".")))
        for f in sorted(files):
            if (f.endswith(_DLC_SIDE) or f.endswith(".part") or f in _DLC_SKIP
                    or f.startswith("._") or f.startswith("~$")):
                continue
            rel = os.path.relpath(os.path.join(d, f), top).replace(os.sep, "/")
            n = fr.getObsTotal()
            fr.addObs(1)
            fr.storeAt("rel", n, pre + rel)
            fr.storeAt("grp", n, float(grp))


def _dlc_op():
    op, a, b = Macro.getLocal("op"), Macro.getLocal("a"), Macro.getLocal("b")
    out, err = "", ""
    try:
        if op == "norm":
            try:
                out = _dlc_norm(a)
            except ValueError as e:
                err = str(e)
        elif op == "pid":
            out = str(os.getpid())
        elif op == "overlap":
            out = "1" if _dlc_overlap(a, b) else "0"
        elif op == "plain":
            _dlc_plain_frame(a)
        elif op == "isfile":
            out = "1" if os.path.isfile(a) else "0"
        elif op == "isdir":
            out = "1" if os.path.isdir(a) else "0"
        elif op == "size":
            out = str(os.path.getsize(a))
        elif op == "sha256":
            out = _dlc_sha256(a)
        elif op == "copy":
            os.makedirs(os.path.dirname(b), exist_ok=True)
            shutil.copyfile(a, b)
        elif op == "replace":
            os.replace(a, b)
        elif op == "remove":
            if os.path.exists(a):
                os.remove(a)
        elif op == "walk":
            _dlc_walk(a, b, Macro.getLocal("c"), Macro.getLocal("d"))
        else:
            err = "unknown operation " + op
    except Exception as e:  # reported to the caller, which decides
        err = "%s: %s" % (type(e).__name__, e)
    Macro.setLocal("_out", out)
    Macro.setLocal("_err", err)
end
