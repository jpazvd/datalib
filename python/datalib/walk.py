"""A tree, walked and saved: ``datalib.index()`` without ``use`` (2.4.0,
plan phase E2b).

    ix = datalib.index(root="L:/datalib")                       # the whole tree
    ix = datalib.index("XAA", root="L:/datalib", sizes=True)    # a subtree
    ix = datalib.index(root="Z:/staging", maxnodes=2000, dirs=True)

The Python leg of Stata's ``datalib, index`` (``stata/src/d/datalib_index.ado``,
and in ``stata/src/_/_dtlb_catalog.ado`` the routines ``_indexdirs``,
``_indexslug``, ``_indexlast``, ``_indexsave``, ``_indexput`` and
``_indexnote``). Each helper below names the Stata routine it ports, with the
same rules, so an index Python saves is read by every leg (``saved.py``, R's
``datalib_saved.R``, Stata's ``datalib, index use``).

What a walk does:

1. Walks the tree breadth first from ``<root>/<path>``: one row per file
   (``pattern`` narrows them), and one per folder with ``dirs``. It stops at
   ``maxnodes`` folders (400 by default: on a network share a folder costs
   about 0.35 s to open, and the cap is announced, never silent), below
   ``maxdepth``, or at Ctrl+C.
2. Prints a line every 60 seconds with the rate so far and what it implies,
   and opens with the rate of the last walk of the same folder, when there is
   one.
3. Saves the index beside the library (``<root>/.datalib/index/``) when the
   tree already is a library, and in this user's own folder always, each as a
   CSV and its sidecar read back before it is put in place, then a row of the
   folder's history. A walk that did not cover the tree -- the cap, Ctrl+C,
   ``pattern`` or ``maxdepth`` -- is saved as ``.partial`` and never replaces
   one that did. ``saving="<file>.csv"`` writes one more pair there.

Differences from the Stata leg (internal/divergence_register.md, P14): names
in a folder are taken in a fixed order (ignoring case, then as stored) where
Stata takes the system's listing order; lines end in LF; ``saving`` takes a
``.csv`` only (a DataFrame writes any other format itself); text is never
cut to the widths of Stata's variables; sizes come from the directory
listing, where Stata opens each file.
"""
from __future__ import annotations

import fnmatch
import math
import os
import re
import time

from . import saved as _s
from . import scan as _c
from ._console import say

__all__ = ["walk", "IDX_COLS"]

IDX_COLS = ["walk_id", "relpath", "parent", "name", "ext", "depth",
            "is_dir", "bytes", "looks_grammar"]

IDX_HEADER = ("walked_at,user,host,os,platform,datalib,format,root,path,"
              "maxdepth,maxnodes,pattern,sizes,dirs,complete,stopped_by,"
              "nodes,n_files,n_dirs,bytes,seconds,root_unc,walk_id,"
              "library_id,file")

_GRAMMAR = re.compile(r"[A-Za-z]{3}_[0-9]{4}_[A-Za-z0-9-]+")
_RULE = "-" * 78


class WalkInterrupted(KeyboardInterrupt):
    """Ctrl+C during a walk, raised again once what was walked is saved as
    partial. Stata's walk exits 1 the same way, after saving."""


# ------------------------------------------------------------ the wording


def _dur(s) -> str:
    """_dl_index_dur: seconds as "1h 05m", "12m 05s" or "32 s"."""
    if s is None or (isinstance(s, float) and math.isnan(s)):
        return "unknown"
    s = max(0, int(math.floor(s + 0.5)))
    if s >= 3600:
        return f"{s // 3600}h {(s % 3600) // 60:02d}m"
    if s >= 60:
        return f"{s // 60}m {s % 60:02d}s"
    return f"{s} s"


def _progress(elapsed, nodes, nfiles, left, maxnodes) -> None:
    """_dl_index_progress: time so far, what has been walked, and what the
    measured rate implies. The walk ends when the queue empties or at the
    cap, so it is at least the queued folders away and at most the cap."""
    line = (f"  {_dur(elapsed)}   {nodes:,} folders, {nfiles:,} files, "
            f"{left:,} queued")
    if nodes > 0 and elapsed > 0:
        rate = elapsed / nodes
        capleft = max(0, maxnodes - nodes)
        line += f"; {rate:.3f} s per folder"
        if left >= capleft:
            line += f"; the cap of {maxnodes} in about {_dur(capleft * rate)}"
        else:
            line += (f"; at least {_dur(left * rate)} more, at most "
                     f"{_dur(capleft * rate)} (the cap)")
    say(line)


def _tick() -> float:
    """Seconds between progress lines: 60, or DTLB_INDEX_TICK (for tests),
    as Stata's $DTLB_INDEX_TICK."""
    try:
        return float(os.environ.get("DTLB_INDEX_TICK", ""))
    except ValueError:
        return 60.0


# ------------------------------------------------------- the last walk


def _last(root, path) -> dict | None:
    """_dtlb_catalog_indexlast: the seconds per folder of the newest walk of
    the same path that covered at least 25 folders, from this user's history,
    else the library's; failing that, the newest walk of the path at all. A
    walk of two or three folders times the start-up, not the folders."""
    d = _s._indexdirs(root)
    want = _s._alower(_s._fwd(path or "")).replace(",", ";")
    fb = None
    hit = False
    for f, frm in ((d["idxloc"] + "/scans.csv", "local"),
                   (d["idxlib"] + "/scans.csv", "library")):
        lines = _s._lines(f) if _s._isfile(f) else None
        if not lines:
            continue
        h = lines[0].split(",")
        if not all(c in h for c in ("path", "nodes", "seconds")):
            continue
        ip, inn, isec = h.index("path"), h.index("nodes"), h.index("seconds")
        iw = h.index("walked_at") if "walked_at" in h else -1
        for line in lines[1:201]:
            v = line.split(",")
            if len(v) != len(h):
                continue
            n, sec = _s._real(v[inn]), _s._real(v[isec])
            if _s._alower(v[ip]) == want and n and n > 0 and sec and sec > 0:
                if n >= 25:
                    hit = True
                if n >= 25 or fb is None:
                    fb = {"nodes": n, "seconds": sec, "rate": sec / n,
                          "walked_at": v[iw] if iw >= 0 else "", "file": f,
                          "from": frm}
                if hit:
                    break
        if hit:
            break
    return fb


# ----------------------------------------------------------------- the walk


def _listing(here: str, pattern: str) -> tuple[list[str], list[str]]:
    """The folders in here, and the files matching pattern (the system's
    case rule, as Stata's dir() applies it), each in a fixed order. A folder
    that cannot be listed lists as empty, as dir() returns it."""
    try:
        with os.scandir(here) as it:
            ents = list(it)
    except OSError:
        return [], []
    dirs, files = [], []
    for e in ents:
        try:
            isdir = e.is_dir()
        except OSError:
            continue
        if isdir:
            dirs.append(e.name)
        elif fnmatch.fnmatch(e.name, pattern):
            files.append(e.name)
    key = (lambda n: (_s._alower(n), n))
    return sorted(dirs, key=key), sorted(files, key=key)


def _ext(name: str) -> str:
    """Lowercased, no dot; "none" for a file without one."""
    return "none" if "." not in name else _s._alower(name[name.rfind(".") + 1:])


def _walk(r, rel, maxdepth, maxnodes, sizes, dirs, pattern) -> dict:
    """datalib_index, step 3: a worklist, not recursion, so the node cap is
    exact. Ctrl+C stops the walk, not the command: what was walked is kept,
    and stopped_by says why it ended early."""
    rows: list[dict] = []
    queue = [(rel, 0)]
    nodes = nfiles = ndirs = 0
    totbytes = 0
    truncated = False
    stoppedby = ""
    tick = _tick()
    t0 = time.monotonic()
    lastp = 0.0
    try:
        while queue:
            cur, curd = queue.pop(0)
            nodes += 1
            if nodes > maxnodes:
                truncated = True
                nodes -= 1
                queue.insert(0, (cur, curd))
                break
            here = f"{r}/{cur}" if cur else r
            kids, fs = _listing(here, pattern)
            parent = cur or "."
            for f in fs:
                nfiles += 1
                b = None
                if sizes:
                    try:
                        b = os.path.getsize(f"{here}/{f}")
                    except OSError:
                        b = 0
                    totbytes += b
                rows.append({"relpath": f"{cur}/{f}" if cur else f,
                             "parent": parent, "name": f, "ext": _ext(f),
                             "depth": curd + 1, "is_dir": 0, "bytes": b,
                             "looks_grammar": int(bool(_GRAMMAR.match(f)))})
            for k in kids:
                ndirs += 1
                krel = f"{cur}/{k}" if cur else k
                if dirs:
                    rows.append({"relpath": krel, "parent": parent, "name": k,
                                 "ext": "", "depth": curd + 1, "is_dir": 1,
                                 "bytes": None,
                                 "looks_grammar": int(bool(_GRAMMAR.match(k)))})
                # maxdepth 0 is no limit; the start's children are depth 1
                if maxdepth == 0 or curd + 1 < maxdepth:
                    queue.append((krel, curd + 1))
            el = time.monotonic() - t0
            if queue and el - lastp >= tick:
                lastp = el
                _progress(el, nodes, nfiles, len(queue), maxnodes)
    except KeyboardInterrupt:
        stoppedby = "break"
    if not stoppedby and truncated:
        stoppedby = "maxnodes"
    return {"rows": rows, "nodes": nodes, "nfiles": nfiles, "ndirs": ndirs,
            "bytes": totbytes if sizes else -1, "truncated": truncated,
            "left": len(queue), "stoppedby": stoppedby,
            "seconds": time.monotonic() - t0}


# ------------------------------------------------------------------- saving


def _indexput(csv, walk_id, head, text, nrows, log, row, full, base) -> dict:
    """_dtlb_catalog_indexput: one copy of an index -- the pair, then its
    history row, which is last, so a history row always names a file that
    was put in place. A complete walk then removes the partial of the same
    path: with the complete pair in place the partial is out of date,
    whether or not its history could be written."""
    pw = _c._pairwrite(csv, walk_id, head, text, nrows, IDX_COLS)
    err, step = pw["err"], pw["step"]
    paired = not err
    if paired:
        err = _c._logrow(log, row, IDX_HEADER)
        if err:
            step = "log"
    if paired and full:
        _c._erase(f"{base}.partial.csv")
        _c._erase(f"{base}.partial.yml")
    return {"err": err, "step": step}


def _indexsave(root, path, w, *, maxdepth, maxnodes, pattern, sizes, dirs,
               seconds, saving="", replace=False) -> dict:
    """_dtlb_catalog_indexsave: the index a walk just made, kept where it is
    found -- beside the library when the tree already is one (writing a
    description of a folder must not make it a library), and per user
    always. A walk that did not cover the tree is labelled partial and never
    replaces one that did; one that did replaces the index of that path and
    removes any partial of it."""
    d = _s._indexdirs(root)
    libid, libunc, root = d["id"], d["unc"], d["root"]
    libname = _c._libname(root)
    base = f"index__{_s._indexslug(path)}" if path else "index"
    complete = not w["stoppedby"]
    full = complete and pattern == "*" and maxdepth == 0
    name = base if full else f"{base}.partial"
    res = {"saved_lib": False, "saved_local": False, "saved_csv": False,
           "partial": not full, "not_a_library": False, "marker_file": False,
           "lib_err": "", "loc_err": "", "csv_err": "", "csv_exists": "",
           "lib_step": "", "loc_step": "", "name": f"{name}.csv",
           "libcsv": "", "loccsv": "", "csvfile": saving or ""}

    stamp, walk_id = _c._walkstamp()
    res.update(walk_id=walk_id, stamp=stamp)
    user, host, osname = _c._user(), _s._hostname(), _c._osname()
    plat, pkg = _c._platform(), _c._pkgver()
    sec = seconds or "-1"
    rows = [dict(r, walk_id=walk_id) for r in w["rows"]]
    text = _c._catalog_text(rows, IDX_COLS)
    tf = (lambda b: "true" if b else "false")
    # COMPLETE MEANS THE WHOLE TREE (review of #198): a walk narrowed by
    # pattern or maxdepth ran to its end but does not cover the tree.
    head = ("format: 1\n" 'kind: "index"\n'
            f"walk_id: {_c._yq(walk_id)}\ncreated: {_c._yq(stamp)}\n"
            f"host: {_c._yq(host)}\nuser: {_c._yq(user)}\nos: {_c._yq(osname)}\n"
            f"platform: {_c._yq(plat)}\ndatalib: {_c._yq(pkg)}\n"
            "library:\n"
            f"  id: {_c._yq(libid)}\n  name: {_c._yq(libname)}\n"
            f"  root: {_c._yq(root)}\n  root_unc: {_c._yq(libunc)}\n"
            "walk:\n"
            f"  path: {_c._yq(path or '.')}\n  maxdepth: {maxdepth}\n"
            f"  maxnodes: {maxnodes}\n  pattern: {_c._yq(pattern)}\n"
            f"  sizes: {tf(sizes)}\n  dirs: {tf(dirs)}\n  complete: {tf(full)}\n"
            f"  stopped_by: {_c._yq(w['stoppedby'])}\n  nodes: {w['nodes']}\n"
            f"  n_files: {w['nfiles']}\n  n_dirs: {w['ndirs']}\n"
            f"  bytes: {w['bytes']}\n  seconds: {sec}\n")
    # The history row is unquoted, like the catalogue's log, so a comma in a
    # path or a pattern is written as ";"; the sidecar keeps it as it was.
    semi = (lambda v: str(v).replace(",", ";"))
    row = ",".join(str(x) for x in [
        stamp, user, host, osname, plat, pkg, 1, semi(root), semi(path),
        maxdepth, maxnodes, semi(pattern), int(sizes), int(dirs), int(full),
        w["stoppedby"], w["nodes"], w["nfiles"], w["ndirs"], w["bytes"], sec,
        semi(libunc), walk_id, libid, f"{name}.csv"])

    # ---- beside the library, if the tree is one
    layout = _s._libdir(root)[0]
    canlib = True
    if layout == "file":
        res["marker_file"], canlib = True, False
    elif layout != "dir":
        if not _s._islib(root):
            res["not_a_library"], canlib = True, False
        else:
            try:
                os.mkdir(d["libdir"])
            except OSError:
                pass  # the write below fails, and says where
    if canlib:
        libcsv = f"{d['idxlib']}/{name}.csv"
        try:
            os.mkdir(d["idxlib"])
        except OSError:
            pass
        p = _indexput(libcsv, walk_id, head, text, len(rows),
                      f"{d['idxlib']}/scans.csv", row, full,
                      f"{d['idxlib']}/{base}")
        res.update(libcsv=libcsv, lib_err=p["err"], lib_step=p["step"],
                   saved_lib=not p["err"])

    # ---- per user, always
    loccsv = f"{d['idxloc']}/{name}.csv"
    try:
        os.makedirs(d["idxloc"], exist_ok=True)
    except OSError:
        pass
    p = _indexput(loccsv, walk_id, head, text, len(rows),
                  f"{d['idxloc']}/scans.csv", row, full, f"{d['idxloc']}/{base}")
    res.update(loccsv=loccsv, loc_err=p["err"], loc_step=p["step"],
               saved_local=not p["err"])

    # ---- saving="<file>.csv": one more pair, where the caller asked. The
    # sidecar counts (review of #198): an existing <file>.yml is not
    # overwritten without replace any more than <file>.csv is.
    if saving:
        sy = saving[:-4] + ".yml"
        if not replace:
            for f in (saving, sy):
                if _s._isfile(f):
                    res["csv_exists"] = f
                    break
        if not res["csv_exists"]:
            pw = _c._pairwrite(saving, walk_id, head, text, len(rows), IDX_COLS)
            res["csv_err"] = pw["err"]
            res["saved_csv"] = not pw["err"]
    return res


def _indexnote(root, v, stoppedby) -> None:
    """_dtlb_catalog_indexnote: where the index went, and why a copy did
    not. Unlike the catalogue's note it also speaks when everything worked:
    the first anyone hears of the saved copies should not be a full drive."""
    show = _c._showpath
    if v["partial"]:
        if stoppedby == "maxnodes":
            why = "it stopped at the maxnodes cap"
        elif stoppedby == "break":
            why = "it was stopped with Ctrl+C"
        else:
            why = "pattern or maxdepth narrowed it"
        say(f"This walk did not cover the whole tree -- {why} -- so it was "
            f"saved as {v['name']}. A complete index of the same folder, if "
            "there is one, is left as it was.")
    e = f"({v['lib_err']})"
    if v["saved_lib"]:
        say("  index saved beside the library:")
        show(v["libcsv"])
    elif v["marker_file"]:
        say(f"Note: {root} keeps its marker as a FILE named .datalib, so the "
            "index cannot be written beside it. To share one, convert the "
            "marker to a folder: move its contents into .datalib/marker and "
            "remove the file.")
    elif v["not_a_library"]:
        say(f"Not written into {root}: it is not a datalib library, and an "
            "index never makes one. The walk is kept in your own copy.")
    elif v["libcsv"]:
        st = v["lib_step"]
        if st == "readback":
            say("Note: the index was written to a temporary file beside the "
                f"library but did not read back as written {e}, so it was not "
                "put in place; the copy that was there is unchanged. It was to "
                "be written to:")
        elif st == "replace":
            say(f"Note: the index could not be put in place beside the library "
                f"{e}; the copy that was there is unchanged. It was to be "
                "written to:")
        elif st == "replace_yml":
            say("Note: the index was put in place beside the library, but its "
                f"sidecar could not be {e}, so readers will refuse it until the "
                "next walk. It is at:")
        elif st in ("verify", "verify_yml"):
            say("Note: the index was put in place beside the library but did "
                f"not read back as written {e}; readers will refuse it until "
                "the next walk. It is at:")
        elif st == "log":
            say("Note: the index was written beside the library, but the "
                f"history beside it (scans.csv) could not be updated {e}. It "
                "is at:")
        else:
            say(f"Note: the index could not be written beside the library {e}. "
                "The drive may be read-only, or you may not have write access "
                "to it. It was to be written to:")
        show(v["libcsv"])
    e = f"({v['loc_err']})"
    if v["saved_local"]:
        say("  your own copy:")
        show(v["loccsv"])
    else:
        st = v["loc_step"]
        if st == "replace_yml":
            say("Warning: your own copy of the index was put in place, but its "
                f"sidecar could not be {e}, so readers will refuse it until the "
                "next walk. It is at:")
        elif st in ("verify", "verify_yml"):
            say("Warning: your own copy of the index was put in place but did "
                f"not read back as written {e}, so readers will refuse it until "
                "the next walk. It is at:")
        elif st == "log":
            say("Warning: your own copy of the index was written, but its "
                f"history (scans.csv) could not be updated {e}. It is at:")
        else:
            say(f"Warning: your own copy of the index could not be written {e}. "
                "It was to be written to:")
        show(v["loccsv"])
    if v["csvfile"]:
        if v["saved_csv"]:
            say("  saved to:")
            show(v["csvfile"])
        elif v["csv_exists"]:
            say(f"{v['csv_exists']} already exists; add replace=True to "
                "overwrite it.")
        else:
            say(f"Warning: the index could not be saved to saving= "
                f"({v['csv_err']}). It was to be written to:")
            show(v["csvfile"])


# ------------------------------------------------------------------ the walk


def walk(r, rel, *, maxdepth=0, maxnodes=400, sizes=False, dirs=False,
         pattern="*", saving="", replace=False) -> dict:
    """datalib_index without use: walk <r>/<rel>, say how it went, save it,
    and say where it went. r and rel are spelled as datalib_index spells
    them (forward slashes, no trailing slash). Returns the rows (dicts in
    IDX_COLS order, without walk_id), the walk's counts and what happened to
    each copy. Raises WalkInterrupted after saving when Ctrl+C stopped it.
    """
    last = None
    try:
        last = _last(r, rel)
    except OSError:
        pass  # failing costs only the estimate
    tick = _tick()

    say(_RULE)
    say(f"index: {rel or r}")
    if last:
        frm = ("in the library's history" if last["from"] == "library"
               else "on this computer")
        l0 = f"{int(last['nodes']):,} folders in {_dur(last['seconds'])}"
        if last["walked_at"][:10]:
            l0 += f", {last['walked_at'][:10]}"
        say(f"  last walk of this folder {frm}: {last['rate']:5.3f} s per "
            f"folder ({l0}).")
        say(f"  At that rate the cap of {maxnodes} folders is at most "
            f"{_dur(last['rate'] * maxnodes)} away.")
    else:
        say("  about 0.35 s per folder on a network share.")
    say(f"  Progress every {tick:g} s. Press Ctrl+C to stop: what was walked "
        "is still saved.")
    say(_RULE)

    w = _walk(r, rel, maxdepth, maxnodes, sizes, dirs, pattern)
    nodes, secs = w["nodes"], w["seconds"]

    # ---- the report. The cap is ANNOUNCED: a short answer that looks
    # complete is the failure this package has been bitten by.
    rate = secs / nodes if nodes > 0 and secs > 0 else 0.35
    say(_RULE)
    say(f"  {nodes:6d} folders walked, {w['nfiles']:7d} files indexed, "
        f"{secs:6.1f} s")
    pad = " " * 19
    if w["stoppedby"] == "maxnodes":
        # Breadth first, so the queue holds only the frontier found so far:
        # the children of folders never visited were never listed.
        say(f"  STOPPED at the maxnodes cap of {maxnodes} folders.")
        say(f"{pad}At least {w['left']} more folder(s) were already queued, and")
        say(f"{pad}the children of unvisited folders were never listed -- so the")
        say(f"{pad}true remainder is larger than that, and unknown until the walk")
        say(f"{pad}finishes. This dataset is a PREFIX of the subtree.")
        say(f"{pad}Raise it with maxnodes={maxnodes * 4}: at {rate:5.3f} s per "
            f"folder that is about {_dur(maxnodes * 4 * rate)}.")
    elif w["stoppedby"] == "break":
        say(f"  STOPPED with Ctrl+C after {nodes} folders.")
        say(f"{pad}This dataset is a PREFIX of the subtree, and is saved as such.")
    if not sizes:
        say("  bytes not measured -- add sizes=True.")
    say(_RULE)

    # ---- saving: a failure here is not the walk's failure
    seconds = f"{secs:.3f}".rstrip("0").rstrip(".") or "0"
    v: dict = {}
    try:
        v = _indexsave(r, rel, w, maxdepth=maxdepth, maxnodes=maxnodes,
                       pattern=pattern, sizes=sizes, dirs=dirs,
                       seconds=seconds, saving=saving, replace=replace)
    except OSError as e:
        say(f"Warning: the index could not be saved ({e}). The rows walked "
            "are still returned.")
    if v:
        _indexnote(r, v, w["stoppedby"])
    out = dict(w, saved=v, root=r, path=rel, seconds=secs)
    if w["stoppedby"] == "break":
        raise WalkInterrupted(
            f"The walk of {rel or r} was stopped after {nodes} folders; what "
            "was walked is saved as partial. datalib.index(use=True) reads it.")
    return out
