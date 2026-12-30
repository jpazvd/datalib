"""The catalogue, scanned and saved: ``datalib.catalog(refresh=True)``
(2.4.0, plan phase E2b).

    df = datalib.catalog(refresh=True)                      # scan, save, read
    df = datalib.catalog(refresh=True, root="L:/datalib")

The Python leg of Stata's ``datalib catalog, clear refresh``
(``stata/src/_/_dtlb_catalog.ado``: the scan branch of ``_dtlb_catalog`` and
``_dtlb_catalog_scan``, ``_parse_version``, ``_read_yaml``, ``_save``,
``_pairwrite``, ``_logrow``, ``_keptrows``, ``_savenote``, ``_walkstamp`` and
``_libname``). Each helper below names the Stata routine it ports, with the
same rules, so a catalogue Python saves is the one Stata would have saved,
and each leg reads what the other wrote (``saved.py``; the R reader too).

What a scan does:

1. Walks <root>/<CCC>/<CCC>_YYYY_SSSS/<vintage> and makes one row per
   vintage folder; a master's ``datalib.yaml`` gives producer, license and
   modules.
2. A walk that found nothing is not saved over a catalogue that lists
   vintages (#231): a share that lists as empty for a moment is more often
   unreachable, or the wrong folder, than emptied.
3. Saves the catalogue beside the library (``<root>/.datalib/catalog.csv``)
   and this user's copy (``<catalog_cache>/<key>.csv``), each as a CSV and
   its sidecar written to a temporary name, read back, and only then put in
   place; then a row of the scan's history (``scans.csv``) beside each.
   Nothing is written into a folder that is not a library: a scan records
   what an archive holds and never makes one.
4. Says what could not be saved, and where it was to go. When no copy could
   be saved the caller stops with ``FileUnreadable`` (Stata's r(603)), and
   the rows scanned are on the exception as ``.rows``.

Differences from the Stata leg (internal/divergence_register.md, P13): lines
end in LF on every system (Stata writes CRLF on Windows; every reader drops
carriage returns); a failed write is reported with the system's message
where Stata gives its return code; the rows of a catalogue no copy could hold
are on the exception, where Stata keeps them in frame dtlb_catalog_unsaved;
``datalib.yaml`` is read with PyYAML's ``BaseLoader``, which keeps every value
as text, as Stata's yaml reader does; rows that tie on Stata's sort keys are
ordered by collection and folder too.
"""
from __future__ import annotations

import csv
import getpass
import hashlib
import io
import os
import platform
import re
import shutil
import time
from datetime import datetime

from . import saved as _s
from ._console import say

__all__ = ["scan"]

# The catalogue's columns, in the order every leg writes them (plan 4.2).
CAT_COLS = ["country", "year", "survey", "version", "kind", "adaptation",
            "aversion", "relpath", "has_yaml", "producer", "license",
            "modules", "library", "walk_id"]

LOG_HEADER = ("scanned_at,user,host,os,platform,datalib,format,root,"
              "n_vintages,seconds,root_unc,walk_id,library_id,replaces")
# The one earlier layout of scans.csv. Its rows identify themselves: format 1.
_LOG_FMT1 = "scanned_at,user,host,os,stata,datalib,format,n_vintages,seconds"

# ------------------------------------------------------------------ the walk


def _parse_version(name: str, country: str) -> dict | None:
    """_dtlb_catalog_parse_version: a CCC_YYYY_SSSS_vNN_M[_vNN_A_HHHH]
    folder name, matched without regard to case; None when it is not one."""
    ccc = re.escape(_s._aupper(country))
    n = _s._aupper(name)
    m = re.fullmatch(ccc + r"_([0-9]{4})_([A-Z0-9]+)_V([0-9]{2})_M_V([0-9]{2})"
                     r"_A_([A-Z0-9]+)", n)
    if m:
        return {"kind": "adaptation", "year": int(m.group(1)),
                "survey": m.group(2), "version": "v" + m.group(3),
                "aversion": "v" + m.group(4), "adaptation": m.group(5)}
    m = re.fullmatch(ccc + r"_([0-9]{4})_([A-Z0-9]+)_V([0-9]{2})_M", n)
    if m:
        return {"kind": "master", "year": int(m.group(1)),
                "survey": m.group(2), "version": "v" + m.group(3),
                "aversion": "", "adaptation": ""}
    return None


def _read_meta(path: str) -> tuple[str, str, str]:
    """_dtlb_catalog_read_yaml: producer, license and modules of a
    datalib.yaml, "" for each that cannot be read. Every value is read as
    text (BaseLoader), as Stata's yaml reader reads it: "yes" stays "yes" and
    2020 stays "2020". A list of modules is joined with spaces."""
    try:
        import yaml
        with open(path, encoding="utf-8-sig") as fh:
            doc = yaml.load(fh, Loader=yaml.BaseLoader)
    except Exception:  # unreadable or not YAML: the fields stay empty
        return "", "", ""
    if not isinstance(doc, dict):
        return "", "", ""

    def text(v) -> str:
        return v if isinstance(v, str) else ""

    mods = doc.get("modules")
    if isinstance(mods, list):
        modules = " ".join(x for x in mods if isinstance(x, str))
    else:
        modules = text(mods)
    return text(doc.get("producer")), text(doc.get("license")), modules


def _dirs(path: str) -> list[str]:
    """The folders in path, as stored (Stata's -: dir, respectcase-)."""
    try:
        with os.scandir(path) as it:
            return [e.name for e in it if e.is_dir()]
    except OSError:
        return []


def _libfolder(path: str) -> str:
    """The library column: the root's own folder name, the same for every
    user (not the sidecar's library: name, which is this user's word for
    it, #226)."""
    p = _s._fwd(path)
    if p.endswith("/"):
        p = p[:-1]
    return p[p.rfind("/") + 1:] or "datalib"


def _walk(path: str) -> tuple[list[dict], int, int]:
    """_dtlb_catalog_scan: one row per vintage folder, country -> survey ->
    vintage; the numbers of masters and adaptations. Folders whose names are
    not the grammar's are passed over."""
    lib = _libfolder(path)
    rows: list[dict] = []
    nm = na = 0
    for c in _dirs(path):
        cup = _s._aupper(c)
        if not re.fullmatch(r"[A-Z]{3}", cup):
            continue
        cdir = f"{path}/{c}"
        for s in _dirs(cdir):
            if not re.fullmatch(r"[A-Z]{3}_[0-9]{4}_[A-Z0-9]+", _s._aupper(s)):
                continue
            sdir = f"{cdir}/{s}"
            for v in _dirs(sdir):
                p = _parse_version(v, cup)
                if p is None:
                    continue
                vdir = f"{sdir}/{v}"
                has_yaml, producer, lic, modules = 0, "", "", ""
                if p["kind"] == "master" and _s._isfile(f"{vdir}/datalib.yaml"):
                    has_yaml = 1
                    producer, lic, modules = _read_meta(f"{vdir}/datalib.yaml")
                rows.append({"country": cup, "year": p["year"],
                             "survey": p["survey"], "version": p["version"],
                             "kind": p["kind"], "adaptation": p["adaptation"],
                             "aversion": p["aversion"], "relpath": f"{c}/{s}/{v}",
                             "has_yaml": has_yaml, "producer": producer,
                             "license": lic, "modules": modules,
                             "library": lib, "walk_id": ""})
                if p["kind"] == "master":
                    nm += 1
                else:
                    na += 1
    # Stata: sort country year survey version kind aversion. Ties (two
    # collections of one vintage) are ordered by collection and folder here,
    # where Stata's sort leaves them as they fall.
    rows.sort(key=lambda r: (r["country"], r["year"], r["survey"], r["version"],
                             r["kind"], r["aversion"], r["adaptation"], r["relpath"]))
    return rows, nm, na


# ------------------------------------------------------- who, where, when


def _user() -> str:
    """c(username)."""
    u = os.environ.get("USERNAME") or os.environ.get("USER")
    if u:
        return u
    try:
        return getpass.getuser()
    except Exception:  # no name to be had: the field is left empty
        return ""


def _osname() -> str:
    """c(os): Windows, MacOSX or Unix."""
    s = platform.system()
    return "Windows" if s == "Windows" else ("MacOSX" if s == "Darwin" else "Unix")


def _platform() -> str:
    """The scan log's platform column: name and version, as "Stata 17"."""
    return f"Python {platform.python_version()}"


def _pkgver() -> str:
    """_dtlb_catalog_pkgver: the datalib package version that is running."""
    from . import __version__
    return __version__ or "unknown"


def _walkstamp() -> tuple[str, str]:
    """_dtlb_catalog_walkstamp: ISO 8601 local time to the second, and the
    walk_id naming the scan in its log and in every row it wrote."""
    stamp = datetime.now().strftime("%Y-%m-%dT%H:%M:%S")
    host = re.sub(r"[^A-Za-z0-9-]", "-", _s._hostname())
    return stamp, stamp.replace(":", "").replace("-", "") + "_" + host


def _libname(root) -> str:
    """_dtlb_catalog_libname: the alias this user's libraries: block gives
    the root, or ""."""
    rn = _s._rnorm(root)
    _cc, libs = _s._cfgcache(_s._cfgfile())
    for alias, p in libs:
        if _s._rnorm(p) == rn:
            return alias
    return ""


def _yq(v) -> str:
    """_dtlb_catalog_yq: a value as a double-quoted YAML string (plan D5)."""
    return '"' + str(v).replace("\\", "\\\\").replace('"', '\\"') + '"'


# ------------------------------------------------------------ writing files


def _try(fn, *args):
    """_dtlb_catalog_try: a call that replaces or removes a file, retried at
    0.2, 0.4 and 0.8 s through a share's momentary lock (PermissionError);
    any other failure at once."""
    for t in range(4):
        if t:
            time.sleep(0.1 * 2 ** t)
        try:
            return fn(*args)
        except PermissionError:
            if t == 3:
                raise


def _put(path: str, data: bytes) -> None:
    with open(path, "wb") as fh:
        fh.write(data)


def _get(path: str) -> bytes | None:
    try:
        with open(path, "rb") as fh:
            return fh.read()
    except OSError:
        return None


def _erase(path: str) -> None:
    try:
        _try(os.remove, path)
    except OSError:
        pass


def _catalog_text(rows: list[dict], cols: list[str] = CAT_COLS) -> str:
    """The rows as Stata's export delimited writes them: a header, every
    field unquoted unless it holds a comma or a quote, and a missing number
    (None) as an empty field."""
    buf = io.StringIO()
    w = csv.writer(buf, lineterminator="\n")
    w.writerow(cols)
    for r in rows:
        w.writerow(["" if r[c] is None else r[c] for c in cols])
    return buf.getvalue()


def _pairwrite(csvpath: str, walk_id: str, head: str, text: str,
               nrows: int, cols: list[str] = CAT_COLS) -> dict:
    """_dtlb_catalog_pairwrite: a CSV and its sidecar, written so a reader
    can trust them.

    THE CSV AND ITS SIDECAR TRAVEL TOGETHER (plan 4.3); A WRITE IS NOT DONE
    UNTIL IT READS BACK (plan 6.1). Each file goes to a temporary name
    beside its target, named by the walk so a leftover never collides; it is
    read back and must match; only then is it put in place, and read back
    again. A copy that does not match is removed and never renamed into
    place, so the pair that was there is left as it was. The CSV goes first:
    between the two a reader finds a new CSV under an old sidecar, which the
    pairing rule refuses.

    Returns err ("" when written; else what failed), step (copy, readback,
    replace, verify, replace_yml, verify_yml), rows, bytes, sha256, yml.
    """
    yml = csvpath[:-4] + ".yml"
    data = text.encode("utf-8")
    sha = hashlib.sha256(data).hexdigest()
    cols = ", ".join(f'"{c}"' for c in cols)
    fname = _s._fwd(csvpath).rsplit("/", 1)[-1]
    ydata = (head + "file:\n" + f'  name: "{fname}"\n' + f"  rows: {nrows}\n"
             + f"  bytes: {len(data)}\n" + f'  sha256: "{sha}"\n'
             + f"  columns: [{cols}]\n").encode("utf-8")
    out = {"err": "", "step": "", "rows": nrows, "bytes": len(data),
           "sha256": sha, "yml": yml}
    tc, ty = f"{csvpath}.{walk_id}.tmp", f"{yml}.{walk_id}.tmp"

    def fail(err: str, step: str) -> dict:
        _erase(tc)
        _erase(ty)
        out.update(err=err, step=step)
        return out

    # ---- beside the target, read back, then into place
    for d, t in ((data, tc), (ydata, ty)):
        try:
            _put(t, d)
        except OSError as e:
            return fail(str(e), "copy")
        if _get(t) != d:
            return fail("the copy did not read back as written", "readback")
    for t, final, d, sfx in ((tc, csvpath, data, ""), (ty, yml, ydata, "_yml")):
        try:
            _try(os.replace, t, final)
        except OSError as e:
            return fail(str(e), "replace" + sfx)
        if _get(final) != d:
            return fail("it did not read back as written", "verify" + sfx)
    return out


def _logrow(file: str, row: str, header: str = LOG_HEADER, keep: int = 200) -> str:
    """_dtlb_catalog_logrow: put row first in the scan log, under header,
    and keep at most `keep` rows. Earlier rows are kept under the new header:
    as they are when the header is unchanged, else moved to their columns by
    name -- the old header names them, and a format-1 row names itself.
    Returns "" or what failed."""
    h = header.split(",")
    a = _LOG_FMT1.split(",")
    afmt = a.index("format")
    out = [header, row]
    lines = _s._lines(file) if _s._isfile(file) else None
    if lines:
        same = lines[0] == header
        o = lines[0].split(",")
        k = 0
        for line in lines[1:]:
            if k >= keep - 1:
                break
            if not line.strip(" "):
                continue
            f = line.split(",")
            names = None
            if len(f) == len(o):
                names = o
            elif len(f) == len(a) and f[afmt] == "1":
                names = a
            if names is None:
                continue
            if names is o and same:
                out.append(line)
            else:
                fromstata = ""
                for nm, v in zip(names, f):
                    if nm == "stata":
                        fromstata = v
                vals = []
                for hj in h:
                    v = ""
                    for nm, fv in zip(names, f):
                        if nm == hj:
                            v = fv
                    if hj == "platform" and v == "" and fromstata:
                        v = f"Stata {fromstata}"
                    vals.append(v)
                out.append(",".join(vals))
            k += 1
    tmp = f"{file}.{os.getpid()}.tmp"
    try:
        _put(tmp, ("\n".join(out) + "\n").encode("utf-8"))
        _try(os.replace, tmp, file)
    except OSError as e:
        _erase(tmp)
        return str(e)
    return ""


def _datarows(f: str) -> int | None:
    """_dtlb_catalog_datarows: non-empty lines less the header; None when
    the file is absent or cannot be read."""
    lines = _s._lines(f) if f and _s._isfile(f) else None
    if lines is None:
        return None
    return max(sum(1 for ln in lines if ln.strip(" ")) - 1, 0)


def _keptrows(root) -> tuple[int | None, str, str]:
    """_dtlb_catalog_keptrows: how many vintages the saved copies of a
    library list (the most of any), and the shared and per-user files that
    exist. A per-user copy counts only where its log proves it describes this
    library (_mirrorok): copying a library copies its id, and with it the
    key of the per-user copy (TEST 16c)."""
    libid, libunc, key = _s._libkey(root)
    d = _s._cachedirs(root, key)
    rn = _s._rn1(root)
    n = None
    found = {}
    for name, f, info in (("lib", d["libcsv"], None),
                          ("loc", d["loccsv"], d["locinfo"]),
                          ("leg", d["legcsv"], d["leginfo"])):
        if info is not None:
            if not _s._isfile(info):
                found[name] = ""
                continue
            st = _s._readstamp(info)
            ok, _by, _c = _s._mirrorok(rn, libid, libunc, st["root"],
                                       st["root_unc"], st["library_id"])
            if not ok:
                found[name] = ""
                continue
        k = _datarows(f)
        if k is None:
            found[name] = ""
        else:
            found[name] = f
            n = k if n is None else max(n, k)
    return n, found["lib"], found["loc"] or found["leg"]


# ------------------------------------------------------------------- saving


def _save(root, rows: list[dict], n: int, seconds: str) -> dict:
    """_dtlb_catalog_save: the catalogue beside the library, then this
    user's copy, each with a row of its history. A copy that cannot be
    written is recorded, not raised: a curated archive is often read-only for
    the people reading it."""
    res = {"saved_lib": False, "saved_local": False, "marker_file": False,
           "not_a_library": False, "lib_err": "", "loc_err": "",
           "lib_step": "", "loc_step": "", "shared_with": ""}
    libid, libunc, libkey = _s._libkey(root)
    libname = _libname(root)
    d = _s._cachedirs(root, libkey)
    root = d["root"]
    res.update(libcsv=d["libcsv"], loccsv=d["loccsv"])

    stamp, walk_id = _walkstamp()
    for r in rows:
        r["walk_id"] = walk_id
    user, host, osname = _user(), _s._hostname(), _osname()
    plat, pkg = _platform(), _pkgver()
    # REPLACES (review of #197): the stamp the library's log carried when
    # this scan was saved. When the library's copy cannot be written, this
    # user's newer copy names the one it replaces, and the reader serves it.
    replaces = _s._readstamp(d["libinfo"])["stamp"]
    row = ",".join([stamp, user, host, osname, plat, pkg, "3", root, str(n),
                    seconds, libunc, walk_id, libid, replaces])
    res.update(stamp=stamp, walk_id=walk_id)

    # WRITING A CATALOGUE MUST NOT CREATE A LIBRARY. <root>/.datalib is made
    # only for a root that is a library by another test; a marker left as a
    # file cannot become a folder, and is reported rather than converted.
    layout = _s._libdir(root)[0]
    if layout == "file":
        res["marker_file"] = True
    elif layout != "dir":
        if not _s._islib(root):
            res["not_a_library"] = True
        else:
            try:
                os.mkdir(d["libdir"])
            except OSError:
                pass  # the write below fails, and says where

    sec = seconds or "-1"
    head = ("format: 1\n" 'kind: "catalog"\n'
            f"walk_id: {_yq(walk_id)}\ncreated: {_yq(stamp)}\n"
            f"host: {_yq(host)}\nuser: {_yq(user)}\nos: {_yq(osname)}\n"
            f"platform: {_yq(plat)}\ndatalib: {_yq(pkg)}\n"
            "library:\n"
            f"  id: {_yq(libid)}\n  name: {_yq(libname)}\n"
            f"  root: {_yq(root)}\n  root_unc: {_yq(libunc)}\n"
            "walk:\n  complete: true\n"
            f"  n_vintages: {n}\n  seconds: {sec}\n")
    text = _catalog_text(rows)

    # ---- beside the library (never into a folder that is not one)
    if not (res["marker_file"] or res["not_a_library"]):
        pw = _pairwrite(d["libcsv"], walk_id, head, text, len(rows))
        err, res["lib_step"] = pw["err"], pw["step"]
        if not err:
            err = _logrow(d["libinfo"], row)
            if err:
                res["lib_step"] = "log"
            elif not _s._isfile(d["libinfo"]):
                err = "the history was not there after it was written"
                res["lib_step"] = "log"
        res["lib_err"] = err
        res["saved_lib"] = not err

    # TWO FOLDERS, ONE ID (review of #191): this user's copy under this id
    # describes another folder that still carries the id -- a copy of the
    # library, which shares this one's cached catalogue.
    if libid and _s._isfile(d["locinfo"]):
        st = _s._readstamp(d["locinfo"])
        pri = st["library_id"]
        pru = _s._alower(_s._fwd(st["root_unc"]))
        if libunc and pru == _s._alower(_s._fwd(libunc)):
            pri = ""  # the same library under another drive letter
        prn = _s._alower(_s._fwd(st["root"]))
        if prn.endswith("/"):
            prn = prn[:-1]
        myn = _s._alower(_s._fwd(root))
        if myn.endswith("/"):
            myn = myn[:-1]
        if (prn and prn != myn and pri == libid and _s._islib(st["root"])
                and _s._libdir(st["root"])[2] == libid):
            res["shared_with"] = st["root"]

    try:
        os.makedirs(d["locdir"], exist_ok=True)
    except OSError:
        pass  # the write below fails, and says where

    # THE FIRST SAVE UNDER A KEY takes over the copy named by the root, and
    # the first save after 2.2.0 the copy left in the 2.1 folder: its log is
    # carried into the keyed one, and the old files are removed once the new
    # pair is written. A copy named by a root is taken only when its log
    # names this root, since a derived name can belong to another library.
    myr = _s._alower(_s._fwd(root))
    cands = []
    if d["loccsv"] != d["legcsv"]:
        cands.append((d["legcsv"], d["leginfo"], "root"))
    if d["olddir"]:
        cands.append((d["oldcsv"], d["oldinfo"], "key" if libkey else "root"))
        if d["oldlegcsv"] != d["oldcsv"]:
            cands.append((d["oldlegcsv"], d["oldleginfo"], "root"))
    take = []
    for c, info, how in cands:
        if not _s._isfile(info):
            continue
        if how == "root":
            lgr = _s._alower(_s._fwd(_s._readstamp(info)["root"]))
            if not lgr or lgr != myr:
                continue
        take.append(c)
        if not _s._isfile(d["locinfo"]):
            try:
                shutil.copyfile(info, d["locinfo"])
            except OSError:
                pass

    # ---- this user's copy
    pw = _pairwrite(d["loccsv"], walk_id, head, text, len(rows))
    err, res["loc_step"] = pw["err"], pw["step"]
    if not err:
        err = _logrow(d["locinfo"], row)
        if err:
            res["loc_step"] = "log"
        elif not _s._isfile(d["locinfo"]):
            err = "the history was not there after it was written"
            res["loc_step"] = "log"
    res["loc_err"] = err
    res["saved_local"] = not err
    if not err:
        for c in take:
            for f in (c, c[:-4] + ".scans.csv", c[:-4] + ".yml"):
                _erase(f)
    return res


# -------------------------------------------------------------- the notes


def _showpath(p: str) -> None:
    """A path on a line of its own, indented."""
    say(f"    {p}")


def _savenote(root: str, *, savedlib=True, savedlocal=True, markerfile=False,
              notalib=False, saveerr="", liberr="", locerr="", libcsv="",
              loccsv="", unsaved=False, sharedwith="", libstep="",
              locstep="", refused=False, keptn=0, savefail=False) -> None:
    """_dtlb_catalog_savenote: say what happened to the two copies of a
    scan. A write that failed is a warning naming the copy and where it was
    to go; a copy not written on purpose is a note (#235)."""
    if refused:
        v = "vintage" if keptn == 1 else "vintages"
        say(f"Warning: the scan of {root} found no vintages, but the catalogue "
            f"saved for it lists {keptn} {v}. Nothing was saved, so that "
            "catalogue stays as it was: a library that reads as empty is more "
            "often unreachable for a moment, or the wrong folder, than emptied.")
        say("If the library really is empty now, delete the saved catalogue "
            "and scan again. Its files are:")
        for p in (libcsv, loccsv):
            if p:
                _showpath(p)
        return

    if saveerr:
        say(f"Warning: the catalogue of {root} could not be saved ({saveerr}).")
    elif markerfile:
        own = " Your own copy is still cached." if savedlocal else ""
        say(f"Note: {root} keeps its marker as a FILE named .datalib, so the "
            f"shared catalogue cannot be written beside it.{own} To share one, "
            "convert the marker to a folder: move its contents into "
            ".datalib/marker and remove the file.")
    elif notalib:
        own = (" Your own copy is cached, so the result is still readable."
               if savedlocal else "")
        say(f"Note: {root} does not look like a datalib library -- it is not "
            "named datalib, carries no .datalib marker, and holds no "
            "<CCC>/<CCC>_* folders. Nothing was written into it: a scan "
            f"records what an archive holds and never makes one.{own} If this "
            "is the wrong path, that is what the message is for.")
    elif not savedlib:
        e = f"({liberr})"
        if libstep == "readback":
            say("Warning: the shared catalogue was written to a temporary file "
                f"beside the library but did not read back as written {e}, so "
                "it was not put in place; the copy that was there is unchanged. "
                "It was to be written to:")
        elif libstep == "replace":
            say(f"Warning: the shared catalogue could not be put in place {e}; "
                "the copy that was there is unchanged. It was to be written to:")
        elif libstep == "replace_yml":
            say("Warning: the shared catalogue was put in place, but its sidecar "
                f"could not be {e}. Until the next scan, readers will refuse the "
                "shared copy and scan again. It is at:")
        elif libstep in ("verify", "verify_yml"):
            say("Warning: the shared catalogue was put in place but did not read "
                f"back as written {e}. Readers will refuse it and scan again "
                "until the next scan writes it again. It is at:")
        elif libstep == "log":
            say("Warning: the shared catalogue was written, but the history "
                f"beside it (scans.csv) could not be updated {e}. It is at:")
        else:
            say(f"Warning: the shared catalogue could not be written {e}. The "
                "drive may be read-only, or you may not have write access to "
                "it. It was to be written to:")
        _showpath(libcsv)
        if savedlocal:
            say("Your own copy was saved, so datalib on this computer still "
                "uses this scan. It is at:")
            _showpath(loccsv)

    # Said separately: losing this user's copy costs a full rescan next time.
    if not saveerr and not savedlocal:
        then = ("datalib on this computer reads the copy beside the library "
                "instead" if savedlib else "the next call will scan the library again")
        e = f"({locerr})"
        if locstep == "replace_yml":
            say("Warning: your own copy of the catalogue was put in place, but "
                f"its sidecar could not be {e}, so it will be refused and "
                f"{then}. It is at:")
        elif locstep in ("verify", "verify_yml"):
            say("Warning: your own copy of the catalogue was put in place but "
                f"did not read back as written {e}, so it will be refused and "
                f"{then}. It is at:")
        elif locstep == "log":
            say("Warning: your own copy of the catalogue was written, but its "
                f"history (scans.csv) could not be updated {e}, so {then}. "
                "It is at:")
        else:
            either = "" if savedlib else " either"
            say(f"Warning: your own copy of the catalogue could not be written"
                f"{either} {e}, so {then}. It was to be written to:")
        _showpath(loccsv)
        say("To keep your copies in a folder you can write to, add "
            "catalog_cache: <folder> to your block in datalib_config.yml.")

    if savefail:
        say(f"No copy of the catalogue of {root} was saved, so the command "
            "stops with an error.")
    if unsaved:
        say("The rows scanned are on the error, as .rows. To save them to a "
            "folder you can write to:")
        say('    err.rows.to_csv("<folder>/catalog.csv", index=False)')

    if sharedwith:
        say("Note: this library carries the same library id as another "
            "library folder, so the two share one cached catalogue on this "
            "computer and each scan of one replaces the other's. Copying a "
            "library folder copies its id. The other folder is:")
        _showpath(sharedwith)
        say("If this folder is a copy, give it an id of its own (in Stata):")
        say("    datalib config, libraryid new root(<this folder>)")


# ------------------------------------------------------------------ the scan


def scan(root) -> dict:
    """Scan the library at root and save what was found: the scan branch of
    _dtlb_catalog. Returns the rows (dicts, in CAT_COLS order, walk_id
    filled when saved), their counts, and what happened to each copy:
    save_failed (no copy saved), save_refused (an empty walk over a
    catalogue that lists vintages), saved_lib, saved_local, and the paths.
    Writing failures are said here, not raised; the caller decides what a
    scan no copy could hold means.
    """
    path = _s._fwd(str(root))
    t0 = time.monotonic()
    rows, nm, na = _walk(path)
    seconds = f"{time.monotonic() - t0:.1f}"
    n = len(rows)

    # A WALK THAT FOUND NOTHING IS NOT SAVED OVER ONE THAT FOUND SOMETHING
    # (#231). A library that really is empty has no rows to lose.
    refused, keptn, keptlib, keptloc = False, 0, "", ""
    if n == 0:
        k, kl, kc = _keptrows(path)
        if k is not None and k > 0:
            refused, keptn, keptlib, keptloc = True, k, kl, kc

    sv: dict = {}
    saveerr = ""
    if not refused:
        try:
            sv = _save(path, rows, n, seconds)
        except OSError as e:  # the writer itself failed: no copy is known
            saveerr = str(e)

    slib = bool(sv.get("saved_lib"))
    sloc = bool(sv.get("saved_local"))
    smf = bool(sv.get("marker_file"))
    snl = bool(sv.get("not_a_library"))
    libcsv = keptlib if refused else sv.get("libcsv", "")
    loccsv = keptloc if refused else sv.get("loccsv", "")
    shared = sv.get("shared_with", "")

    # A COPY THAT FAILED AND NO COPY SAVED ARE DIFFERENT FACTS (#235).
    anyfail = bool(saveerr) or (not refused and not sloc) or (
        not refused and not slib and not snl and not smf)
    nosave = not refused and (bool(saveerr) or (not sloc and not slib))
    if anyfail or smf or snl or shared or refused:
        _savenote(path, savedlib=slib, savedlocal=sloc, markerfile=smf,
                  notalib=snl, saveerr=saveerr, liberr=sv.get("lib_err", ""),
                  locerr=sv.get("loc_err", ""), libcsv=libcsv, loccsv=loccsv,
                  unsaved=nosave, sharedwith=shared,
                  libstep=sv.get("lib_step", ""), locstep=sv.get("loc_step", ""),
                  refused=refused, keptn=keptn, savefail=nosave)

    return {"rows": rows, "n": n, "n_masters": nm, "n_adaptations": na,
            "path": path, "seconds": seconds, "save_failed": nosave,
            "save_refused": refused, "kept_n": keptn, "saved_lib": slib,
            "saved_local": sloc, "marker_file": smf, "not_a_library": snl,
            "save_err": saveerr, "lib_err": sv.get("lib_err", ""),
            "loc_err": sv.get("loc_err", ""), "lib_step": sv.get("lib_step", ""),
            "loc_step": sv.get("loc_step", ""), "libcsv": libcsv,
            "loccsv": loccsv, "shared_with": shared,
            "stamp": sv.get("stamp", ""), "walk_id": sv.get("walk_id", "")}
