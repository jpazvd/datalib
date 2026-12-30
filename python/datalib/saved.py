"""The saved catalogue and index, read back (2.2.0, plan phase E).

    df = datalib.catalog()                          # the saved catalogue
    df = datalib.catalog("XAA", root="L:/datalib")  # one country of it
    df = datalib.catalog(using="host-a/catalog.csv", root="D:/lib")
    df = datalib.catalog(refresh=True)              # scan and save (2.4.0)
    ix = datalib.index(use=True, root="L:/datalib")             # the saved index
    ix = datalib.index("XAA", use=True, root="L:/datalib")      # of a subtree
    ix = datalib.index("XAA", root="L:/datalib")      # walk and save (2.4.0)

The Python leg of Stata's ``datalib catalog`` and ``datalib, index use``
(``stata/src/_/_dtlb_catalog.ado``: ``_dtlb_catalog_read``,
``_dtlb_catalog_indexread`` and the helpers they call). Each helper below is
a port of the Stata routine it names, in the same order and with the same
rules, so the three legs find the same copy, refuse the same damaged one and
place a copy made on another machine under the same root
(internal/index_catalogue_portability_plan.md, sections 4 and 6.2).

Nothing here writes a file. Scanning a library (``refresh=True``) is the
writer's, in ``scan.py``, and walking a tree (``datalib.index()`` without
``use``) is in ``walk.py`` (both 2.4.0).

What is read:

* the copy saved beside the library (``<root>/.datalib/catalog.csv``, or
  ``.datalib/index/index.csv``), which proves it describes the library by
  where it is;
* else this user's own copy (``~/.datalib/catalog_cache/...``), which must
  prove it by what its log or sidecar records: this root, this library's
  network address, or its id;
* or a file named by ``using=``, which is checked against its sidecar and
  then given this machine's root by the five rules of ``_reroot``.

The rows come back with ``abspath``, this machine's folder for each row, and
``df.attrs["datalib"]`` records where they came from (the ``_dta`` chars and
``r()`` of the Stata leg).

Strings are folded the way Stata folds them, because cache file names are
made from them and must agree across legs: ``lower()``/``upper()`` touch ASCII
letters only, lengths are counted in UTF-8 bytes, and the name hash is
Stata's ``hash1()``.
"""
from __future__ import annotations

import math
import os
import re
import socket
import string
from datetime import date, datetime
from pathlib import Path

from ._console import say
from .config import getuserconfig, resolve_root
from .errors import (DatalibError, DatalibRootNotSet, FileUnreadable,
                     IntegrityError, InvalidArgumentError, NotFoundError,
                     TargetExists)

__all__ = ["datalib_catalog", "datalib_index"]

# ---------------------------------------------------------------- strings

_LOWER = str.maketrans(string.ascii_uppercase, string.ascii_lowercase)
_UPPER = str.maketrans(string.ascii_lowercase, string.ascii_uppercase)


def _alower(s) -> str:
    """Stata's lower(): ASCII letters only."""
    return str(s).translate(_LOWER)


def _aupper(s) -> str:
    """Stata's upper(): ASCII letters only."""
    return str(s).translate(_UPPER)


def _fwd(s) -> str:
    return str(s).replace("\\", "/")


def _strip_slashes(s: str, keep: int = 1) -> str:
    """Trailing slashes off while the text is longer than ``keep``."""
    while s.endswith("/") and len(s) > keep:
        s = s[:-1]
    return s


def _rnorm(v) -> str:
    """_dtlb_catalog_rnorm: lower case, forward slashes, no trailing slash."""
    return _strip_slashes(_alower(_fwd(v or "")))


def _rn1(v) -> str:
    """The loader's own spelling: as _rnorm, but one trailing slash off."""
    v = _alower(_fwd(v or ""))
    return v[:-1] if v.endswith("/") else v


def _rootspell(v) -> str:
    """A root as the walker spells it: forward slashes, no trailing slash
    unless the root is a drive (``C:/``)."""
    v = _fwd(v)
    while v.endswith("/") and len(v) > 1 and v[-2:-1] != ":":
        v = v[:-1]
    return v


def _hash1(s: str) -> int:
    """Stata's hash1(): Jenkins one-at-a-time over the UTF-8 bytes, plus 1."""
    h = 0
    for b in s.encode("utf-8"):
        h = (h + b) & 0xFFFFFFFF
        h = (h + (h << 10)) & 0xFFFFFFFF
        h ^= h >> 6
    h = (h + (h << 3)) & 0xFFFFFFFF
    h ^= h >> 11
    h = (h + (h << 15)) & 0xFFFFFFFF
    return h + 1


def _hostname() -> str:
    """This computer's name, as c(hostname) gives it to the Stata leg."""
    return socket.gethostname()


def _now() -> str:
    return datetime.now().strftime("%Y-%m-%dT%H:%M:%S")


def _day(stamp) -> date | None:
    """Stata's date(substr(stamp, 1, 10), "YMD"), or None."""
    m = re.fullmatch(r"\s*(\d{4})[-/. ]?(\d{1,2})[-/. ]?(\d{1,2})\s*",
                     str(stamp or "")[:10])
    if not m:
        return None
    try:
        return date(int(m.group(1)), int(m.group(2)), int(m.group(3)))
    except ValueError:
        return None


def _days(stamp) -> int | None:
    """_dtlb_catalog_days: days from a stamp's date to today."""
    d = _day(stamp)
    return None if d is None else (date.today() - d).days


def _real(v) -> float | None:
    """Stata's real(): a number, or None for missing."""
    try:
        x = float(str(v).strip())
    except (TypeError, ValueError):
        return None
    return None if math.isnan(x) else x


def _numtext(x) -> str:
    """A number as Stata prints it in a message: 507, or "." when missing."""
    if x is None:
        return "."
    return str(int(x)) if float(x).is_integer() else str(x)


def _lines(path) -> list[str] | None:
    """A text file's lines without their line ends, or None if unreadable.
    Every carriage return is dropped, as the Stata leg drops char(13)."""
    try:
        with open(path, encoding="utf-8", errors="replace", newline="") as fh:
            text = fh.read()
    except OSError:
        return None
    text = text.replace("\r", "")
    out = text.split("\n")
    if out and out[-1] == "":
        out.pop()
    return out


def _isfile(p) -> bool:
    try:
        return os.path.isfile(p)
    except (OSError, ValueError):
        return False


def _isdir(p) -> bool:
    try:
        return bool(p) and os.path.isdir(p)
    except (OSError, ValueError):
        return False


# ------------------------------------------------- the library and its key


def _libdir(root) -> tuple[str, str, str]:
    """__dtlb_libdir, read-only: (layout, marker file, id).

    layout is "dir" (``.datalib/`` is a folder), "file" (an older marker
    file named ``.datalib``) or "none".
    """
    r = _rootspell(root)
    d = r + "/.datalib"
    if _isdir(d):
        layout = "dir"
        marker = d + "/marker" if _isfile(d + "/marker") else ""
    elif _isfile(d):
        layout, marker = "file", d
    else:
        layout, marker = "none", ""
    return layout, marker, _readid(marker) if marker else ""


def _readid(file) -> str:
    """__dtlb_libdir_readid: the first non-empty ``id:`` line, unquoted."""
    for line in _lines(file) or []:
        t = line.strip(" ")
        if _alower(t[:3]) == "id:":
            v = t[3:].strip(" ").replace('"', "").replace("'", "")
            if v:
                return v
    return ""


def _islib(p) -> bool:
    """_dl_islib, without its record of offline drives: the folder is
    there, and is named datalib, or holds a marker, or holds CCC folders
    with CCC_* folders inside."""
    p = _rootspell(p)
    if not _isdir(p):
        return False
    # The last word, as Stata's word(subinstr(p, "/", " "), -1) takes it: a
    # space splits too, so "C:/Data/My datalib" is named datalib in both legs.
    if _alower((p.replace("/", " ").split() or [""])[-1]) == "datalib":
        return True
    if _libdir(p)[0] != "none":
        return True
    try:
        ccs = [e for e in os.scandir(p) if len(e.name) == 3 and e.is_dir()]
    except OSError:
        return False
    for c in ccs:
        pre = _alower(c.name) + "_"
        try:
            if any(e.is_dir() and _alower(e.name).startswith(pre)
                   for e in os.scandir(c.path)):
                return True
        except OSError:
            continue
    return False


_UNC_MEMO: dict[str, str] = {}


def _wnet(drive: str) -> str:
    """Windows' own answer for a mapped drive letter, or ""."""
    try:
        import ctypes
        buf = ctypes.create_unicode_buffer(1024)
        n = ctypes.c_ulong(1024)
        rc = ctypes.windll.mpr.WNetGetConnectionW(f"{drive}:", buf,
                                                  ctypes.byref(n))
    except (AttributeError, OSError):
        return ""
    return buf.value if rc == 0 else ""


def _unc(root) -> str:
    """_dtlb_catalog_unc: the network address of a root, where one is known.

    A network path is its own address. A drive letter (Windows) is looked up
    once per drive per session: the zDrive/zDriveUNC pair of this user's
    configuration if it names the drive, else WNetGetConnectionW. Neither:
    "", and everything that uses it works without it.
    """
    r = _strip_slashes(_fwd(root), keep=2)
    if r.startswith("//"):
        return r
    m = re.match(r"^([A-Za-z]):(.*)$", r)
    if not m or os.name != "nt":
        return ""
    drv, rest = m.group(1).upper(), m.group(2)
    if drv not in _UNC_MEMO:
        u = ""
        try:
            cfg = getuserconfig()
            zd = (cfg.zDrive or "").strip()
            if zd[:1].upper() == drv and zd[1:2] == ":" and cfg.zDriveUNC:
                u = cfg.zDriveUNC
        except Exception:  # a probe: no configuration is an answer too
            u = ""
        if not u:
            u = _wnet(drv)
        _UNC_MEMO[drv] = u or "-"
    u = _UNC_MEMO[drv]
    if u == "-":
        return ""
    u = _fwd(u)
    while u.endswith("/"):
        u = u[:-1]
    return u + rest


def _libkey(root) -> tuple[str, str, str]:
    """_dtlb_catalog_libkey: (id, network address, key).

    The key is "id:<id>" from the marker, else "unc:<address>", else "".
    """
    _layout, _marker, lid = _libdir(root)
    unc = _unc(root)
    if lid:
        key = f"id:{lid}"
    elif unc:
        key = f"unc:{_alower(unc)}"
    else:
        key = ""
    return lid, unc, key


# ------------------------------------------------------ the configuration


def _home() -> str:
    return _fwd(os.environ.get("USERPROFILE") or os.environ.get("HOME") or "")


def _cfgfile() -> str:
    """_dtlb_catalog_cfgfile: DATALIB_CONFIG_DIR, else ~/.config, then
    datalib_config.yml. The library list and catalog_cache live there only:
    user_config.yml is shared with other tools."""
    cdir = os.environ.get("DATALIB_CONFIG_DIR") or (_home() + "/.config")
    return _fwd(cdir + "/datalib_config.yml")


def _cfgval(v: str) -> str:
    """_dtlb_catalog_cfgval: a value without its quotes or trailing comment."""
    q = v[:1]
    if q in ('"', "'"):
        v = v[1:]
        qp = v.find(q)
        if qp >= 0:
            v = v[:qp]
    elif " #" in v:
        v = v[:v.find(" #")].strip(" ")
    return v


def _cfgcache(file, user=None) -> tuple[str, list[tuple[str, str]]]:
    """_dtlb_catalog_cfgcache: (catalog_cache, [(alias, path), ...]).

    Read by hand, line by line, as the Stata leg reads it: catalog_cache is a
    key of the user's block at the block's own indentation, so a library
    alias of that name one level down is not taken for it.
    """
    user = user or os.environ.get("USERNAME") or os.environ.get("USER") or ""
    lines = _lines(file)
    if lines is None:
        return "", []
    in_user, ulead, in_libs = False, 0, False
    found, libs = "", []
    for line in lines:
        raw = line.replace("\ufeff", "")
        trm = raw.strip(" ")
        if not trm or trm.startswith("#"):
            continue
        lead = len(raw) - len(raw.lstrip(" "))
        cpos = trm.find(":")
        if cpos < 0:
            continue
        k = trm[:cpos].strip(" ")
        v = trm[cpos + 1:].strip(" ")
        if lead == 0:
            in_user, ulead, in_libs = (k == user), 0, False
        elif in_user:
            if ulead == 0:
                ulead = lead
            if lead == ulead:
                in_libs = (k == "libraries" and v == "")
                if k == "catalog_cache":
                    found = _cfgval(v)
            elif lead > ulead and in_libs:
                v = _cfgval(v)
                if v:
                    libs.append((k, v))
    return found, libs


def _cachehome() -> tuple[str, str]:
    """_dtlb_catalog_cachehome: (folder of the per-user copies, 2.1 folder).

    catalog_cache in this user's block of datalib_config.yml, else
    ~/.datalib/catalog_cache. The 2.1 folder (<config dir>/datalib_cache) is
    returned so a copy left there is still read; "" when it is the same
    folder. (Stata's session-only ${datalib_catalog_cache} has no Python
    counterpart: set catalog_cache instead.)
    """
    home = _home()
    cdir = _fwd(os.environ.get("DATALIB_CONFIG_DIR") or (home + "/.config"))
    olddir = cdir + "/datalib_cache"
    d, _libs = _cfgcache(cdir + "/datalib_config.yml")
    if not d:
        d = home + "/.datalib/catalog_cache"
    d = _fwd(d)
    if d[:2] == "~/" or d == "~":
        d = home + d[1:]
    d = _strip_slashes(d, keep=3)
    return d, ("" if _alower(olddir) == _alower(d) else olddir)


def _safe(s: str) -> str:
    """A cache file name made from a root or a key: lowercased, every
    character not a letter or digit folded to "_", the last 60 kept, and the
    length in bytes appended."""
    t = re.sub(r"[^a-z0-9]", "_", _alower(s))
    if len(t) > 60:
        t = t[-60:]
    return f"{t}_{len(s.encode('utf-8'))}"


def _cachedirs(root, key: str = "") -> dict:
    """_dtlb_catalog_cachedirs: where the copies of a library's catalogue
    are, beside it and per user. Touches no disk."""
    d, odir = _cachehome()
    root = _fwd(root)
    # A leading slash is absolute (review of #206): /srv/lib and
    # /Volumes/lib were given the working directory in front, so on macOS
    # and Linux the copy beside the library was never found.
    if not re.match(r"^([A-Za-z]:|/)", root):
        root = _fwd(os.getcwd()) + "/" + root
    leg = _safe(root)
    safe = _safe(key) if key else leg
    out = {
        "root": root,
        "libdir": f"{root}/.datalib",
        "libcsv": f"{root}/.datalib/catalog.csv",
        "libinfo": f"{root}/.datalib/scans.csv",
        "locdir": d,
        "loccsv": f"{d}/{safe}.csv",
        "locinfo": f"{d}/{safe}.scans.csv",
        "legcsv": f"{d}/{leg}.csv",
        "leginfo": f"{d}/{leg}.scans.csv",
        "olddir": odir,
    }
    if odir:
        out.update(oldcsv=f"{odir}/{safe}.csv",
                   oldinfo=f"{odir}/{safe}.scans.csv",
                   oldlegcsv=f"{odir}/{leg}.csv",
                   oldleginfo=f"{odir}/{leg}.scans.csv")
    return out


def _indexdirs(root) -> dict:
    """_dtlb_catalog_indexdirs: beside the library in .datalib/index, per
    user in <cache>/index/<key>, the key being the catalogue's own."""
    lid, unc, key = _libkey(root)
    d = _cachedirs(root, key)
    lockey = d["loccsv"].rsplit("/", 1)[-1][:-4]
    return dict(d, id=lid, unc=unc, key=key, lockey=lockey,
                idxlib=d["libdir"] + "/index",
                idxloc=f"{d['locdir']}/index/{lockey}")


def _indexslug(path) -> str:
    """_dtlb_catalog_indexslug: index__<slug>.csv names the walk of a path.
    The path made safe and cut to 60 characters, plus a hash of all of it."""
    p = _alower(_fwd(path))
    s = re.sub(r"[^a-z0-9_-]+", "_", p)
    if len(s) > 60:
        s = s[:60]
    return f"{s}_{_hash1(p):x}"


# ---------------------------------------------------- logs and sidecars


def _split(line: str) -> list[str]:
    """_dtlb_catalog_logsplit: the log is unquoted, so every comma splits."""
    return line.split(",")


def _readstamp(file) -> dict:
    """_dtlb_catalog_readstamp: the first data row of a scan log.

    stamp is its first field when that starts with a date; root, root_unc,
    library_id and replaces (the library stamp the scan replaced) are found
    by their column names in the log's header. Two lines are read and no
    more.
    """
    out = {"stamp": "", "root": "", "root_unc": "", "library_id": "",
           "replaces": "", "day": None}
    if not _isfile(file):
        return out
    try:
        with open(file, encoding="utf-8", errors="replace", newline="") as fh:
            hdr = fh.readline()
            line = fh.readline()
    except OSError:
        return out
    if not line:
        return out
    hdr = hdr.rstrip("\n").replace("\r", "")
    line = line.rstrip("\n").replace("\r", "")
    cols = _split(hdr)
    idx = {}
    for j, c in enumerate(cols):
        if c in ("root", "root_unc", "library_id", "replaces"):
            idx[c] = j
    if idx:
        vals = _split(line)
        for c, j in idx.items():
            if len(vals) > j:
                out[c] = vals[j]
    first = line.split(",", 1)[0].strip(" ")
    if not first:
        return out
    day = _day(first)
    if day is None:
        return out
    out["stamp"], out["day"] = first, day
    return out


def _sidecar(file) -> dict | None:
    """_dtlb_catalog_sidecar: a sidecar's fields, by path with "_" between
    levels (walk_id, library_id, file_rows, walk_complete, ...); None when
    it cannot be read. Two levels of "key: value", read by hand."""
    lines = _lines(file)
    if lines is None:
        return None
    out: dict[str, str] = {}
    sect = ""
    for line in lines:
        t = line.strip(" ")
        c = t.find(":")
        if c > 0 and not t.startswith("#"):
            ind = line.startswith(" ")
            k = t[:c]
            v = t[c + 1:].strip(" ")
            if not ind and v == "":
                sect = f"{k}_"
                continue
            if not ind:
                sect = ""
            if v[:1] == '"' and v[-1:] == '"':
                v = v[1:-1].replace('\\"', '"').replace("\\\\", "\\")
            out[sect + k] = v
    return out


def _mirrorok(rn, libid, unc, lroot, lunc, lid) -> tuple[bool, str, str]:
    """_dtlb_catalog_mirrorok: (ok, by, copyof) for a per-user copy.

    Proof is the copy recording this root, this library's network address,
    or its id. The id proves it only where the root the copy records is not
    itself a library still: copying a library folder copies its marker, so
    two folders can carry one id and describe different holdings.
    """
    lr = _alower(_fwd(lroot or ""))
    if lr.endswith("/"):
        lr = lr[:-1]
    lu = _alower(_fwd(lunc or ""))
    if lr and lr == rn:
        return True, "root", ""
    if unc and lu == _alower(_fwd(unc)):
        return True, "unc", ""
    if libid and (lid or "") == libid:
        if lroot and _islib(lroot):
            return False, "", lroot
        return True, "id", ""
    return False, "", ""


def _findmirror(d, root, unc="") -> tuple[str, str]:
    """_dtlb_catalog_findmirror: (log, csv) of the per-user copy whose log
    names this root or this network address, or ("", "")."""
    rn = _alower(_fwd(root))
    if rn.endswith("/"):
        rn = rn[:-1]
    un = _alower(_fwd(unc or ""))
    try:
        logs = sorted((f for f in os.listdir(d)
                       if _alower(f).endswith(".scans.csv")
                       and _isfile(f"{d}/{f}")), key=_alower)
    except OSError:
        return "", ""
    for f in logs:
        st = _readstamp(f"{d}/{f}")
        if not st["stamp"]:
            continue
        lr = _alower(_fwd(st["root"]))
        if lr.endswith("/"):
            lr = lr[:-1]
        lu = _alower(_fwd(st["root_unc"]))
        if (lr and lr == rn) or (un and lu == un):
            return f"{d}/{f}", f"{d}/{f[:-len('.scans.csv')]}.csv"
    return "", ""


# ------------------------------------------------------- reading a pair


def _read_csv(path):
    """Every column as text, empty fields as "", as Stata's import
    delimited with stringcols(_all) reads them."""
    import pandas as pd
    return pd.read_csv(path, dtype=str, keep_default_na=False,
                       na_filter=False, encoding="utf-8")


def _destring(s):
    """Stata's destring: numbers where every value is one (empty is
    missing); the column unchanged where any is not."""
    import pandas as pd
    t = s.astype(str).str.strip()
    num = pd.to_numeric(t.mask(t == ""), errors="coerce")
    if (num.isna() & (t != "")).any():
        return s
    if pd.api.types.is_integer_dtype(num) or (num.dropna() % 1 == 0).all():
        return num.astype("Int64")
    return num.astype("float64")


_SHA_WHY = ("the CSV's SHA-256 is not the one the sidecar records: it was "
            "changed after it was saved")


def _sha256(path) -> str:
    """_dtlb_catalog_sha256: a file's SHA-256, read a megabyte at a time;
    "" when it cannot be read."""
    import hashlib
    h = hashlib.sha256()
    try:
        with open(path, "rb") as fh:
            for chunk in iter(lambda: fh.read(1048576), b""):
                h.update(chunk)
    except OSError:
        return ""
    return h.hexdigest()


def _shamismatch(csv, sc) -> bool:
    """The sidecar records a SHA-256 and the CSV's is another (review of
    #200). An edit that keeps the length passed the bytes check before."""
    want = _alower(sc.get("file_sha256", ""))
    if not want:
        return False
    got = _sha256(csv)
    return bool(got) and got != want


def _readpair(csv, rn="") -> tuple[object, str, str]:
    """_dtlb_catalog_readpair: (rows or None, sidecar, why).

    THE PAIRING RULE: the sidecar's walk_id in every row, and its rows,
    bytes and SHA-256 (when it records one) matching the CSV. A mismatch is
    a refusal (why says which); a CSV
    with no sidecar is one from 2.1.2 or earlier, read as before. An older
    file with absolute paths is converted to relpath when every row lies
    under rn. Any other failure is (None, "", "").
    """
    if not _isfile(csv):
        return None, "", ""
    yml = csv[:-4] + ".yml"
    sc = None
    if _isfile(yml):
        sc = _sidecar(yml)
        why = ""
        if sc is None:
            why = "the sidecar could not be read"
        elif sc.get("format", "") != "1":
            why = (f"the sidecar is format {sc.get('format', '')}, and this "
                   "reader knows format 1")
        elif sc.get("kind", "") != "catalog":
            why = f"the sidecar describes a {sc.get('kind', '')}, not a catalogue"
        if why:
            return None, yml, why
        sc_bytes = _real(sc.get("file_bytes", ""))
        try:
            size = os.path.getsize(csv)
        except OSError:
            return None, "", ""
        if sc_bytes is None or size != sc_bytes:
            return None, yml, (f"the CSV is {size} bytes, the sidecar says "
                               f"{_numtext(sc_bytes)}")
        if _shamismatch(csv, sc):
            return None, yml, _SHA_WHY
    try:
        df = _read_csv(csv)
    except Exception:  # unreadable as a CSV: not a catalogue, no refusal
        return None, "", ""
    for c in ("year", "has_yaml"):
        if c in df.columns:
            df[c] = _destring(df[c])
    if "relpath" not in df.columns:
        if "path" not in df.columns:
            return None, "", ""
        rel = df["path"].map(_fwd)
        if (~rel.map(lambda r: _alower(r).startswith(f"{rn}/"))).sum() != 0:
            return None, "", ""
        df["relpath"] = rel.str.slice(len(rn) + 1)
    if "walk_id" not in df.columns:
        df["walk_id"] = ""
    if sc is not None:
        rows = _real(sc.get("file_rows", ""))
        why = ""
        if rows is None or len(df) != rows:
            why = f"the CSV has {len(df)} rows, the sidecar says {_numtext(rows)}"
        else:
            sw = sc.get("walk_id", "")
            nb = int((df["walk_id"] != sw).sum())
            if nb > 0:
                why = f"{nb} rows carry another walk_id than the sidecar's {sw}"
        if why:
            return None, yml, why
    return df, "", ""


_CAT_COLS = ["country", "year", "survey", "version", "kind", "adaptation",
             "aversion", "relpath", "has_yaml", "producer", "license",
             "modules", "library", "walk_id"]


def _load(root) -> dict:
    """_dtlb_catalog_load: the saved catalogue of root, newest authority
    first -- the copy beside the library, else this user's, which must
    prove it describes this library.

    Returns loaded, rows (with path), source, stamp, age_days, csv, and the
    refused_* of a copy its sidecar refused.
    """
    out = {"loaded": False, "rows": None, "source": "", "stamp": "",
           "age_days": None, "csv": "", "refused_csv": "",
           "refused_yml": "", "refused_why": ""}
    libid, libunc, key = _libkey(root)
    d = _cachedirs(root, key)
    libcsv, libinfo = d["libcsv"], d["libinfo"]
    loccsv, locinfo = d["loccsv"], d["locinfo"]
    if not _isfile(locinfo):
        loccsv, locinfo = d["legcsv"], d["leginfo"]
    if d["olddir"]:
        if not _isfile(locinfo) and _isfile(d["oldinfo"]):
            loccsv, locinfo = d["oldcsv"], d["oldinfo"]
        if not _isfile(locinfo) and _isfile(d["oldleginfo"]):
            loccsv, locinfo = d["oldlegcsv"], d["oldleginfo"]
    # Neither name: look for it by what its log says (a library whose
    # marker cannot be read right now, so its key is unknown).
    if not _isfile(locinfo):
        i, c = _findmirror(d["locdir"], root, libunc)
        if i:
            loccsv, locinfo = c, i
    if not _isfile(locinfo) and d["olddir"]:
        i, c = _findmirror(d["olddir"], root, libunc)
        if i:
            loccsv, locinfo = c, i

    lib = _readstamp(libinfo)
    loc = _readstamp(locinfo)
    want = frm = stamp = ""
    day = None
    lmir = ("local mirror", "local mirror (newer than the library copy)")
    if lib["stamp"] and loc["stamp"] and loc["stamp"] == lib["stamp"]:
        want, frm, stamp, day = loccsv, "local mirror", loc["stamp"], loc["day"]
    elif lib["stamp"] and loc["stamp"] and loc["replaces"] == lib["stamp"]:
        # This user's scan replaced the library's copy and could not write
        # beside it (a read-only share): its own copy is the newer one.
        want, frm, stamp, day = loccsv, lmir[1], loc["stamp"], loc["day"]
    elif lib["stamp"]:
        want, frm, stamp, day = libcsv, "library", lib["stamp"], lib["day"]
    elif loc["stamp"]:
        # A mirror and no library log: the library may be out of reach, or
        # reachable and holding no catalogue -- opposite things to a reader.
        want = loccsv
        frm = ("local mirror (library holds no catalogue)" if _isdir(root)
               else "local mirror (library not reachable)")
        stamp, day = loc["stamp"], loc["day"]
    if not want:
        return out
    if not _isfile(want) and frm in lmir:
        # This user's copy was chosen and its CSV is gone: the library's.
        want, frm, stamp, day = libcsv, "library", lib["stamp"], lib["day"]
    if not _isfile(want):
        return out

    rn = _rn1(root)
    df, yml, why = _readpair(want, rn)
    if df is None and why:
        rfc, rfy, rfw = want, yml, why
        alt = ""
        if frm == "library" and loc["stamp"]:
            alt, afrm, ast, aday = (loccsv, "local mirror (library copy refused)",
                                    loc["stamp"], loc["day"])
        elif frm in lmir and lib["stamp"]:
            alt, afrm, ast, aday = (libcsv, "library (local mirror refused)",
                                    lib["stamp"], lib["day"])
        if alt and _isfile(alt):
            want, frm, stamp, day = alt, afrm, ast, aday
            df, yml, why = _readpair(want, rn)
            if df is None and why:
                rfc, rfy, rfw = want, yml, why
        if df is None:
            out.update(refused_csv=rfc, refused_yml=rfy, refused_why=rfw)
            return out
    if df is None:
        return out

    # THE CATALOGUE IS A KNOWN RECTANGLE: its own columns and nothing else.
    if any(c not in df.columns for c in _CAT_COLS):
        return out
    df = df[[c for c in df.columns if c in _CAT_COLS]].copy()

    # The per-user copy must still prove it describes this library.
    if frm.startswith("local mirror"):
        ok, by, _copyof = _mirrorok(rn, libid, libunc, loc["root"],
                                    loc["root_unc"], loc["library_id"])
        if not ok:
            return out
        if by != "root" and loc["root"]:
            if frm == "local mirror":
                frm = f"local mirror (scanned as {loc['root']})"
            else:
                frm = f"{frm} (scanned as {loc['root']})"

    rs = _fwd(root)
    df.insert(df.columns.get_loc("relpath"), "path", rs + "/" + df["relpath"])
    today = date.today()
    out.update(loaded=True, rows=df, source=frm, stamp=stamp, csv=want,
               age_days=None if day is None else (today - day).days)
    return out


def _reroot(host, lroot, unc, lid, name, given) -> tuple[str, str]:
    """_dtlb_catalog_reroot: (this machine's root, by) for a copy made
    elsewhere, or ("", ""). Never a guess -- in order:

    0. id / unc / given: the root the caller named holds the same library
       -- the same id or, when the copy records no id, the same network
       address -- or the copy records neither;
    1. host: made on this computer, and the root it records is still there
       and still this library;
    2. id / unc: the configured root holds the same library, as in 0;
    3. name / libid: an entry of this user's libraries: block names it, or
       holds a marker with its id;
    4. address: the network address it records can be reached, and is
       still this library.

    Rules 1, 3 and 4 take a folder only when the copy records no id or the
    folder's marker holds the same one (_sameid, review of #200).

    The configured root of rule 2 is resolve_root()'s: DATALIB_ROOT, then
    the datalib: key of the configuration. The Stata leg's is ${datalib},
    then DATALIB_ROOT; Python cannot see a Stata global
    (internal/divergence_register.md).
    """
    un = _rnorm(unc)
    # 0. the root the caller named
    if given:
        by = _rerootat(given, lid, un, named=True)
        if by:
            return given, by
    # 1. this computer, and its own root, still this library
    if (lroot and _alower(host or "") == _alower(_hostname()) and _isdir(lroot)
            and _sameid(lroot, lid)):
        return lroot, "host"
    # 2. the root this session is pointed at
    try:
        g = _fwd(resolve_root())
    except DatalibError:
        g = ""
    if g:
        by = _rerootat(g, lid, un)
        if by:
            return g, by
    # 3. this user's libraries: block, by name, then by the id in a marker
    _cc, libs = _cfgcache(_cfgfile())
    if name:
        for alias, p in libs:
            # A name is the user's word for a library; an id in the folder
            # that says otherwise outranks it, and a folder with no id cannot
            # confirm one the copy has.
            if alias == name and _isdir(p) and _sameid(p, lid):
                return p, "name"
    if lid:
        for _alias, p in libs:
            if _isdir(p) and _libdir(p)[2] == lid:
                return p, "libid"
    # 4. the network address the copy records, still this library
    if unc and _isdir(unc) and _sameid(unc, lid):
        return unc, "address"
    return "", ""


def _rerootat(root, lid, un, named=False) -> str:
    """_dtlb_catalog_rerootat: does this root hold the library a copy
    records? "id", "unc" or (named) "given"; "" when the root is not there
    or holds another library."""
    if not root or not _isdir(root):
        return ""
    gid, gunc, _k = _libkey(root)
    gu = _rnorm(gunc)
    if lid:
        return "id" if gid == lid else ""
    if un and gu:
        return "unc" if gu == un else ""
    return "given" if named else ""


def _sameid(root, lid) -> bool:
    """_dtlb_catalog_sameid: may a folder that is there be the library a
    copy names? Yes when the copy records no id, or the folder's marker
    holds it; no when the marker holds another id, or none."""
    if not lid:
        return True
    return _libdir(root)[2] == lid


def _spot(df, root, isdir=None) -> tuple[int, list[str]]:
    """_dtlb_catalog_spot: (checked, misses) -- the first, middle and last
    relpath looked for under root, in the rows' own order. A miss is
    reported, not fatal."""
    n = len(df)
    if n == 0:
        return 0, []
    rs = _strip_slashes(_fwd(root))
    rows = []
    for i in (1, math.ceil(n / 2), n):
        if i not in rows:
            rows.append(i)
    misses = []
    for i in rows:
        rp = str(df["relpath"].iloc[i - 1])
        p = f"{rs}/{rp}"
        d = 1
        if isdir is not None:
            v = df[isdir].iloc[i - 1]
            d = 1 if (v is not None and not _isna(v) and int(v) == 1) else 0
        if not (_isdir(p) if d == 1 else _isfile(p)):
            misses.append(rp)
    return len(rows), misses


def _isna(v) -> bool:
    try:
        import pandas as pd
        return bool(pd.isna(v))
    except (TypeError, ValueError):
        return False


_SK = ["walk_id", "created", "host", "user", "datalib", "library_id",
       "library_name", "library_root", "library_root_unc"]


def _read(root="", using="", country="", scanned=None) -> dict:
    """_dtlb_catalog_read: the saved catalogue as rows, or why not.

    Default: the copy _load serves for root. using: a catalogue file,
    checked against its sidecar and re-rooted. scanned: the rows a scan has
    just made (scan.scan's result). Then three rows are looked for under the
    root, and the rows get the columns datalib catalog has always had, plus
    relpath and abspath.
    """
    import pandas as pd

    res = {"found": False, "noroot": False, "refused_csv": "",
           "refused_yml": "", "refused_why": ""}
    s = {k: "" for k in _SK}
    src = csv = yml = by = ""
    age = None
    used = root or ""

    if scanned is not None:
        # ---- the rows a scan has just made, typed as a saved copy reads
        from .scan import _libname, _pkgver, _user
        src = by = "scan"
        age = 0
        df = pd.DataFrame([[str(r[c]) for c in _CAT_COLS] for r in scanned["rows"]],
                          columns=_CAT_COLS, dtype=str)
        for c in ("year", "has_yaml"):
            df[c] = _destring(df[c])
        df["path"] = _fwd(used) + "/" + df["relpath"]
        lid, unc, _key = _libkey(root)
        s.update(created=_now(), host=_hostname(), datalib=_pkgver(),
                 walk_id=scanned["rows"][0]["walk_id"] if scanned["rows"] else "",
                 user=_user(),
                 library_id=lid, library_root_unc=unc, library_root=root,
                 library_name=_libname(root))
    elif using:
        csv = _fwd(using)
        if not _isfile(csv):
            return res
        src = "file"
        df, ryml, why = _readpair(csv, _rnorm(root))
        if df is None:
            res.update(refused_csv=csv, refused_yml=ryml,
                       refused_why=why or "it could not be read as a catalogue")
            return res
        if any(c not in df.columns for c in _CAT_COLS):
            res.update(refused_csv=csv,
                       refused_why="a column of the catalogue is missing")
            return res
        df = df[[c for c in df.columns if c in _CAT_COLS]].copy()
        yml = csv[:-4] + ".yml"
        if _isfile(yml):
            sc = _sidecar(yml) or {}
            s = {k: sc.get(k, "") for k in _SK}
        else:
            yml = ""
        used, by = _reroot(s["host"], s["library_root"], s["library_root_unc"],
                           s["library_id"], s["library_name"], root)
        if not used:
            res.update(noroot=True, host=s["host"],
                       recorded_root=s["library_root"],
                       root_unc=s["library_root_unc"], csv=csv)
            return res
        age = _days(s["created"])
        df["path"] = _fwd(used) + "/" + df["relpath"]
    else:
        ld = _load(root)
        src, csv, age = ld["source"], ld["csv"], ld["age_days"]
        if not ld["loaded"]:
            res.update(refused_csv=ld["refused_csv"],
                       refused_yml=ld["refused_yml"],
                       refused_why=ld["refused_why"])
            return res
        df = ld["rows"]
        by = "library" if src.startswith("library") else "mirror"
        yml = csv[:-4] + ".yml"
        if _isfile(yml):
            sc = _sidecar(yml) or {}
            s = {k: sc.get(k, "") for k in _SK}
        else:
            yml = ""

    # ---- three rows, looked for under this machine's root
    reach = _isdir(used)
    nchk, misses = _spot(df, used) if reach else (0, [])

    # ---- the columns datalib catalog has always had, then the rest
    cu = _aupper(str(country or "").strip())
    if cu:
        df = df[df["country"] == cu].copy()
    rel = df["relpath"].astype(str)
    after = rel.map(lambda r: r[r.find("/") + 1:])
    out = pd.DataFrame({
        "country": df["country"],
        "year": _year_col(df["year"]),
        "survey": df["survey"],
        "kind": df["kind"],
        "master_version": _vnum(df["version"]),
        "adaptation_version": _vnum(df["aversion"]),
        "collection": df["adaptation"],
        "survey_folder": after.map(lambda r: _aupper(r[:r.find("/")])
                                   if "/" in r else ""),
        "vintage_folder": after.map(lambda r: _aupper(r[r.find("/") + 1:])),
        "relpath": df["relpath"],
        "abspath": df["path"],
        "has_yaml": df["has_yaml"],
        "producer": df["producer"],
        "license": df["license"],
        "modules": df["modules"],
    })
    out = out.sort_values(["country", "year", "survey", "kind", "collection",
                           "master_version", "adaptation_version"],
                          kind="mergesort", na_position="last")
    out = out.reset_index(drop=True)
    res.update(found=True, rows=out, n=len(out), age_days=age,
               reachable=reach, nchk=nchk, nmiss=len(misses), misses=misses,
               source=src, by=by, csv=csv, yml=yml, root=used,
               walk_id=s["walk_id"], created=s["created"], host=s["host"],
               user=s["user"], library_id=s["library_id"],
               library_name=s["library_name"],
               recorded_root=s["library_root"],
               root_unc=s["library_root_unc"])
    return res


def _year_col(s):
    """year as _readpair's destring left it: whole numbers as Int64, other
    numbers as they are, and text when any value is not a number -- Stata
    keeps such a column as a string, and coercing it would put <NA> where
    the value was (review of #206)."""
    import pandas as pd
    if pd.api.types.is_integer_dtype(s):
        return s.astype("Int64")
    return s


def _vnum(s):
    """real(substr(v, 2, .)): "v01" is 1, "" is missing."""
    import pandas as pd
    return pd.to_numeric(s.astype(str).str.slice(1), errors="coerce").astype("Int64")


# ----------------------------------------------------------- the index

_IDX_COLS = ["walk_id", "relpath", "parent", "name", "ext", "depth",
             "is_dir", "bytes", "looks_grammar"]
_IDX_SK = _SK + ["walk_path", "walk_complete", "walk_stopped_by",
                 "walk_nodes", "walk_maxnodes", "walk_maxdepth", "walk_pattern"]


def _readidx(csv) -> tuple[object, str, str]:
    """_dtlb_catalog_readidx: (rows or None, sidecar, why). The catalogue's
    pairing rule; every index is 2.2.0 or later, so no sidecar is a
    refusal. The numbers come back as a walk gives them."""
    import pandas as pd
    yml = csv[:-4] + ".yml"
    if not _isfile(csv):
        return None, yml, "the CSV is not there"
    if not _isfile(yml):
        return None, yml, "it has no sidecar beside it"
    sc = _sidecar(yml)
    if sc is None:
        return None, yml, "the sidecar could not be read"
    if sc.get("format", "") != "1":
        return None, yml, (f"the sidecar is format {sc.get('format', '')}, and "
                           "this reader knows format 1")
    if sc.get("kind", "") != "index":
        return None, yml, f"the sidecar describes a {sc.get('kind', '')}, not an index"
    sw = sc.get("walk_id", "")
    sr = _real(sc.get("file_rows", ""))
    sb = _real(sc.get("file_bytes", ""))
    try:
        size = os.path.getsize(csv)
    except OSError:
        return None, yml, "the CSV could not be read"
    if sb is None or size != sb:
        return None, yml, f"the CSV is {size} bytes, the sidecar says {_numtext(sb)}"
    if _shamismatch(csv, sc):
        return None, yml, _SHA_WHY
    try:
        df = _read_csv(csv)
    except Exception:  # unreadable as a CSV
        return None, yml, "the CSV could not be read"
    if any(c not in df.columns for c in _IDX_COLS):
        return None, yml, "a column of the index is missing"
    if sr is None or len(df) != sr:
        return None, yml, f"the CSV has {len(df)} rows, the sidecar says {_numtext(sr)}"
    nb = int((df["walk_id"] != sw).sum())
    if nb > 0:
        return None, yml, f"{nb} rows carry another walk_id than the sidecar's {sw}"
    df = df[_IDX_COLS].copy()
    try:
        for c in ("depth", "is_dir", "looks_grammar", "bytes"):
            t = df[c].astype(str).str.strip()
            num = pd.to_numeric(t.mask(t == ""), errors="raise")
            df[c] = num.astype("float64") if c == "bytes" else num.astype("Int64")
    except (ValueError, TypeError):
        return None, yml, "a column of the index that holds numbers does not"
    return df, yml, ""


def _indexread(root="", path="", using="") -> dict:
    """_dtlb_catalog_indexread: the saved index of a tree, or why not.

    Every copy -- index.csv, or index__<slug>.csv for a path, each also as
    .partial -- beside the library and in this user's folder; the newest
    complete one is served, a partial only when no complete one reads, and
    this user's copy must still describe this tree. A copy its sidecar
    refuses is passed over for the next and listed in refused
    (complete_refused counts the complete walks among them); a copy of this
    user's that describes another folder is listed in dropped. using reads
    one named file and re-roots it.
    """
    res = {"found": False, "noroot": False, "nrefused": 0, "refused": [],
           "complete_refused": 0, "ndropped": 0, "dropped": []}
    # (csv, where, probe): a probe is a copy looked for under another key
    cands: list[tuple[str, str, bool]] = []
    libid = libunc = ""
    if using:
        u = _fwd(using)
        if not _isfile(u):
            return res
        cands.append((u, "file", False))
    else:
        dd = _indexdirs(root)
        idxlib, idxloc, locdir = dd["idxlib"], dd["idxloc"], dd["locdir"]
        libid, libunc = dd["id"], dd["unc"]
        base = f"index__{_indexslug(path)}" if path else "index"
        for f in (base, f"{base}.partial"):
            cands.append((f"{idxloc}/{f}.csv", "loc", False))
            cands.append((f"{idxlib}/{f}.csv", "lib", False))
        # This user's copy under another key: a library out of reach has no
        # readable id, so its copy is looked for in the other folders.
        if not any(_isfile(f"{idxloc}/{f}.yml") for f in (base, f"{base}.partial")):
            try:
                subs = sorted((e.name for e in os.scandir(f"{locdir}/index")
                               if e.is_dir()), key=_alower)
            except OSError:
                subs = []
            for sd in subs:
                for f in (base, f"{base}.partial"):
                    cf = f"{locdir}/index/{sd}/{f}.csv"
                    if cf != f"{idxloc}/{f}.csv" and _isfile(cf):
                        # a probe: most of these are other libraries'
                        cands.append((cf, "loc", True))

    # ---- newest complete first; on a tie, this user's copy
    keyed = []
    for c, w, pr in cands:
        y = c[:-4] + ".yml"
        if not _isfile(c):
            continue
        if _isfile(y):
            sc = _sidecar(y) or {}
            cm = "1" if sc.get("walk_complete", "") == "true" else "0"
            keyed.append((f"{cm}{sc.get('created', '')}{int(w != 'lib')}", c, w, pr))
        else:
            keyed.append(("0", c, w, pr))  # offered, so it is reported refused
    keyed.sort(key=lambda t: t[0], reverse=True)

    # REFUSED AND PASSED OVER ARE COUNTED, AND NAMED (review of #200). A copy
    # its sidecar refuses is in refused, whether or not another is served,
    # and complete_refused counts those that were complete walks, so a
    # partial served after them is not said to be all there is. A copy of
    # this user's, kept under this library's key, that describes another
    # folder (a copy of the library, say) is in dropped. The probes, copies
    # looked for under other keys, are passed over without a word.
    rn = _rnorm(root)
    got = None
    s: dict[str, str] = {}
    refused, dropped = [], []
    ncref = 0
    for order, c, w, pr in keyed:
        df, yml, why = _readidx(c)
        if df is None:
            refused.append({"csv": c, "yml": yml, "why": why})
            if order[:1] == "1":
                ncref += 1
            continue
        sc = _sidecar(yml) or {}
        s = {k: sc.get(k, "") for k in _IDX_SK}
        if w == "loc":
            ok, _by, copyof = _mirrorok(rn, libid, libunc, s["library_root"],
                                        s["library_root_unc"], s["library_id"])
            if not ok:
                if not pr:
                    if copyof:
                        dw = (f"it was walked under {copyof}, which carries this "
                              "library's id: one of the two is a copy of the other")
                    else:
                        dw = ("it describes another folder, walked under "
                              f"{s['library_root']}")
                    dropped.append({"csv": c, "why": dw, "copyof": copyof})
                continue
        got = (c, w, df)
        break
    res.update(nrefused=len(refused), refused=refused, complete_refused=ncref,
               ndropped=len(dropped), dropped=dropped)
    if got is None:
        return res

    csv, src, df = got
    yml = csv[:-4] + ".yml"
    used = root or ""
    by = "library" if src == "lib" else "mirror"
    if src == "file":
        used, by = _reroot(s["host"], s["library_root"], s["library_root_unc"],
                           s["library_id"], s["library_name"], root)
        if not used:
            res.update(noroot=True, host=s["host"],
                       recorded_root=s["library_root"],
                       root_unc=s["library_root_unc"], csv=csv)
            return res
    age = _days(s["created"])

    reach = _isdir(used)
    nchk, misses = _spot(df, used, isdir="is_dir") if reach else (0, [])

    # ---- has the catalogue been scanned since the walk?
    catst, catnew = "", False
    if used:
        _i, _u, key = _libkey(used)
        d = _cachedirs(used, key)
        for f in (d["libinfo"], d["locinfo"]):
            st = _readstamp(f)["stamp"]
            if st > catst:
                catst = st
        catnew = bool(catst and s["created"] and catst > s["created"])

    us = _strip_slashes(_fwd(used))
    df = df.drop(columns="walk_id").reset_index(drop=True)
    df["abspath"] = us + "/" + df["relpath"]
    res.update(found=True, rows=df, n=len(df),
               partial=(s["walk_complete"] != "true"), age_days=age,
               reachable=reach, nchk=nchk, nmiss=len(misses), misses=misses,
               catalog_newer=catnew, catalog_stamp=catst, source=src, by=by,
               csv=csv, yml=yml, root=used, walk_id=s["walk_id"],
               created=s["created"], host=s["host"], user=s["user"],
               library_id=s["library_id"], library_name=s["library_name"],
               recorded_root=s["library_root"],
               root_unc=s["library_root_unc"], walk_path=s["walk_path"],
               complete=s["walk_complete"], stopped_by=s["walk_stopped_by"],
               nodes=s["walk_nodes"])
    return res


# -------------------------------------------------------- the two verbs


def _scan_hint(given) -> str:
    """The scan to name when there is no saved catalogue, with the root the
    caller gave (in forward slashes, which every leg reads)."""
    if given:
        return f'datalib.catalog(root="{_fwd(given)}", refresh=True)'
    return "datalib.catalog(refresh=True)"


def _walk_hint(given, rel) -> str:
    """The walk to name when there is no saved index, with the root the
    caller gave (in forward slashes) and the subtree."""
    args = []
    if rel:
        args.append(f'"{rel}"')
    if given:
        args.append(f'root="{_fwd(given)}"')
    return f"datalib.index({', '.join(args)})"


def _ago(age, created) -> str:
    if age == 0:
        ag = "today"
    elif age == 1:
        ag = "yesterday"
    elif age is not None:
        ag = f"{age} days ago"
    else:
        ag = "date not recorded"
    made = (created or "")[:10]
    return f"{made}, {ag}" if made else ag


def _provenance(res, kind) -> dict:
    keys = ["walk_id", "created", "host", "user", "library_id",
            "library_name", "recorded_root", "root_unc"]
    prov = {"kind": kind}
    prov.update({k: res.get(k, "") for k in keys})
    prov.update(root_used=res["root"], read_from=res["csv"], read_at=_now(),
                source=res["source"], by=res["by"], yml=res["yml"],
                age_days=res["age_days"], reachable=res["reachable"],
                nchk=res["nchk"], nmiss=res["nmiss"],
                misses=list(res["misses"]))
    return prov


def _refresh(root, country):
    """The refresh branch of datalib catalog: scan, save, and return what
    the scan found. What happened to each copy is said by the scan itself
    (scan._savenote); a scan no copy could hold stops here, after it."""
    import pandas as pd
    from .scan import CAT_COLS, scan
    if not _isdir(root):
        raise NotFoundError(f"datalib library root not found: {root}.")
    sc = scan(root)
    if sc["save_failed"]:
        err = FileUnreadable(
            f"No copy of the catalogue of {sc['path']} could be saved. The "
            "rows scanned are on this error, as .rows.")
        err.rows = pd.DataFrame([[r[c] for c in CAT_COLS] for r in sc["rows"]],
                                columns=CAT_COLS)
        raise err
    res = _read(root=root, country=country or "", scanned=sc)
    df = res["rows"]
    df.attrs["datalib"] = _provenance(res, "catalog")
    n = res["n"]
    say(f"  {n} {'vintage' if n == 1 else 'vintages'} from {res['root']}, "
        "scanned now")
    return df


def datalib_catalog(country=None, *, root=None, refresh=False, using=None):
    """The library's saved catalogue, one row per survey-vintage.

    Python leg of Stata's ``datalib catalog``. Reads the catalogue saved
    beside the library, or this user's own copy of it; ``using=`` reads a
    catalogue file instead and finds this machine's root for it;
    ``refresh=True`` scans the library and saves what it found. Nothing is
    scanned unless asked: with no saved copy it raises ``NotFoundError``
    naming the scan.

    Parameters
    ----------
    country : str, optional
        Keep one country's rows (case does not matter).
    root : str or Path, optional
        The library. Default: the resolved root (``datalib.resolve_root``).
        With ``using=``, the root to try first for the file's library.
    refresh : bool
        Scan the library's folders, save the catalogue beside the library and
        this user's copy of it, and return what the scan found
        (``scan.py``). A copy that cannot be written is said, not raised.
    using : str or Path, optional
        A catalogue file (``.csv``, with its ``.yml`` sidecar beside it).

    Returns
    -------
    pandas.DataFrame
        country year survey kind master_version adaptation_version collection
        survey_folder vintage_folder, then relpath, abspath (this machine's
        folder), has_yaml, producer, license, modules.
        ``df.attrs["datalib"]`` says where the rows came from.

    Raises
    ------
    NotFoundError
        No saved catalogue, the file named by ``using`` is not there, no
        folder here can be shown to be the library a file describes, or the
        library to scan is not there.
    IntegrityError
        The saved copy does not match its sidecar.
    FileUnreadable
        A scan no copy of the catalogue could be saved for. The rows it found
        are on the error as ``.rows``, in the catalogue's own columns.
    InvalidArgumentError
        ``refresh`` with ``using``.
    DatalibRootNotSet
        No root given and none configured, and no ``using``.
    """
    if refresh and using:
        raise InvalidArgumentError(
            "refresh scans the library and using reads a file: choose one.")
    given = "" if root is None else str(root)
    if not given and not using:
        root = str(resolve_root())
    else:
        root = given
    if refresh:
        return _refresh(root, country)
    rfx = _scan_hint(given)
    if using:
        res = _read(root=given, using=str(using), country=country or "")
    else:
        res = _read(root=root, country=country or "")

    if not res["found"]:
        if res["noroot"]:
            u = res["root_unc"] or "no network address recorded"
            raise NotFoundError(
                f"This catalogue was made on {res['host']} from "
                f"{res['recorded_root']} ({u}), and no folder on this machine "
                "could be shown to be that library. Point at the library with "
                "root=, or add it to the libraries: block of your configuration.")
        if res["refused_csv"]:
            c, y, w = res["refused_csv"], res["refused_yml"], res["refused_why"]
            if y:
                msg = f"The saved catalogue {c} does not match its sidecar {y}: {w}."
            else:
                msg = f"{c} could not be read as a catalogue: {w}."
            if not using:
                msg += f" Scan the library again with {rfx}."
            raise IntegrityError(msg)
        if using:
            raise NotFoundError(f"Catalogue file not found: {using}")
        raise NotFoundError(
            f"No saved catalogue of {root}, beside the library or on this "
            f"machine. Scan it with {rfx}: that reads its folders and "
            "saves the catalogue for next time.")

    df = res["rows"]
    df.attrs["datalib"] = _provenance(res, "catalog")
    n, used = res["n"], res["root"]
    say(f"  {n} {'vintage' if n == 1 else 'vintages'} from {used}")
    by = res["by"]
    if by == "library":
        wh = "the catalogue saved beside the library"
    elif by == "mirror":
        wh = "your own saved copy"
    else:
        wh = res["csv"]
    say(f"  read from {wh} (scanned {_ago(res['age_days'], res['created'])})")
    if "not reachable" in res["source"]:
        say("  The library cannot be reached from here: this is the copy "
            "saved when it last could.")
    host, rroot = res["host"], res["recorded_root"]
    if host and (_alower(host) != _alower(_hostname())
                 or _rnorm(rroot) != _rnorm(used)):
        say(f"  scanned on {host} from {rroot}; read here under {used}")
    if not res["reachable"]:
        say(f"  Note: {used} cannot be reached from here; abspath shows "
            "where its folders would be.")
    for m in res["misses"]:
        say(f"  Note: {m} is in the catalogue but not under {used}.")
    if res["misses"]:
        say(f"  If the library has changed, scan it again with {rfx}.")
    return df


def _walkcmd(given, rel, *, maxdepth, maxnodes, sizes, dirs, pattern,
             saving, replace):
    """datalib_index without use: walk the tree, save it, and return the
    rows a walk gives (walk.py). A saving file that could not be written
    stops here, after the note, with the rows on the error."""
    import pandas as pd
    from .walk import IDX_COLS, walk
    if saving and not str(saving).lower().endswith(".csv"):
        raise InvalidArgumentError(
            "saving takes a .csv name: the index and its sidecar are written "
            "there. For another format, write the DataFrame this returns.")
    r = _rootspell(given or str(resolve_root()))
    start = f"{r}/{rel}" if rel else r
    if not _isdir(start):
        raise NotFoundError(f"Not a directory: {start}")
    out = walk(r, rel, maxdepth=int(maxdepth), maxnodes=int(maxnodes),
               sizes=bool(sizes), dirs=bool(dirs), pattern=pattern or "*",
               saving=_fwd(saving) if saving else "", replace=bool(replace))
    cols = IDX_COLS[1:]
    df = pd.DataFrame([[x[c] for c in cols] for x in out["rows"]], columns=cols)
    for c in ("depth", "is_dir", "looks_grammar"):
        df[c] = df[c].astype("Int64")
    df["bytes"] = pd.to_numeric(df["bytes"], errors="coerce").astype("float64")
    v = out["saved"]
    df.attrs["datalib"] = {
        "kind": "index", "source": "walk", "by": "walk", "root_used": r,
        "walk_path": rel or ".", "walk_id": v.get("walk_id", ""),
        "created": v.get("stamp", ""), "host": _hostname(),
        "nodes": out["nodes"], "n_files": out["nfiles"],
        "n_dirs": out["ndirs"], "bytes": out["bytes"],
        "truncated": out["truncated"], "seconds": out["seconds"],
        "stopped_by": out["stoppedby"], "partial": v.get("partial", True),
        "saved_lib": v.get("saved_lib", False),
        "saved_local": v.get("saved_local", False),
        "libcsv": v.get("libcsv", ""), "loccsv": v.get("loccsv", ""),
        "csvfile": v.get("csvfile", "")}
    if v.get("csv_exists"):
        err = TargetExists(
            f"{v['csv_exists']} already exists; add replace=True to overwrite "
            "it. The rows walked are on this error, as .rows.")
        err.rows = df
        raise err
    if v.get("csv_err"):
        err = FileUnreadable(
            f"The index could not be saved to {saving} ({v['csv_err']}). The "
            "rows walked are on this error, as .rows.")
        err.rows = df
        raise err
    return df


def datalib_index(path=None, *, root=None, use=False, using=None, maxdepth=0,
                  maxnodes=400, sizes=False, dirs=False, pattern=None,
                  saving=None, replace=False):
    """An index of a tree: one row per file (and folder, with ``dirs``),
    walked now and saved, or read back from a saved walk.

    Python leg of Stata's ``datalib, index`` and ``datalib, index use``.
    Without ``use`` it walks the tree breadth first (``walk.py``), saves the
    index beside the library -- when the tree is one -- and in this user's
    folder, and returns it. With ``use`` it reads the newest complete index
    saved beside the library or in this user's folder -- a partial one only
    when no complete one reads, and then said to be one; ``using=`` reads an
    index file and finds this machine's root for it.

    Parameters
    ----------
    path : str, optional
        The subtree to walk, or whose saved index to read, relative to the
        root.
    root : str or Path, optional
        The tree. Default: the resolved root (``datalib.resolve_root``).
    use : bool
        Read the saved index instead of walking.
    using : str or Path, optional
        An index file (``.csv``, with its ``.yml`` sidecar beside it).
    maxdepth : int
        Walk this many levels below the start (0, the default: no limit).
        A walk narrowed this way is saved as partial.
    maxnodes : int
        Stop after this many folders (400). On a network share a folder takes
        about 0.35 s to open. A walk stopped by the cap is saved as partial.
    sizes : bool
        Record each file's size in ``bytes`` (missing otherwise).
    dirs : bool
        Add one row per folder (``is_dir`` 1).
    pattern : str, optional
        Index only the files whose names match (``"*.dta"``); folders are
        walked either way. A walk narrowed this way is saved as partial.
    saving : str, optional
        Also write the index and its sidecar to this ``.csv`` file.
    replace : bool
        Overwrite the ``saving`` file and its sidecar.

    Returns
    -------
    pandas.DataFrame
        relpath parent name ext depth is_dir bytes looks_grammar; a saved
        index read back adds abspath (this machine's path).
        ``df.attrs["datalib"]`` says where the rows came from, and whether
        the walk was complete.

    Raises
    ------
    NotFoundError
        The tree to walk is not there; no saved index, the file named by
        ``using`` is not there, or no folder here can be shown to be the tree
        a file describes.
    IntegrityError
        Every saved copy found was refused by its sidecar.
    TargetExists
        The ``saving`` file or its sidecar exists and ``replace`` was not
        given (the rows walked are on the error as ``.rows``).
    FileUnreadable
        The ``saving`` file could not be written (rows on ``.rows``).
    InvalidArgumentError
        ``using`` with ``path``; ``use`` or ``using`` with an option of a
        walk (``sizes``, ``dirs``, ``pattern``, ``saving``); a ``saving``
        name that is not a ``.csv``.
    KeyboardInterrupt
        Ctrl+C stopped the walk (``walk.WalkInterrupted``), after what was
        walked was saved as partial.
    """
    if using and path:
        # using names the file, so there is no subtree to find (review of
        # #200: path was dropped without a word).
        raise InvalidArgumentError(
            "using names the saved index to read; path names a subtree whose "
            "saved index is looked for. Give one of them.")
    if (use or using) and (sizes or dirs or pattern is not None
                           or saving is not None):
        raise InvalidArgumentError(
            "use reads a saved index: sizes, dirs, pattern and saving belong "
            "to a walk.")
    given = "" if root is None else str(root)
    rel = _fwd(path or "")
    while rel.startswith("/"):
        rel = rel[1:]
    while rel.endswith("/"):
        rel = rel[:-1]
    wfx = _walk_hint(given, rel)
    if not use and not using:
        return _walkcmd(given, rel, maxdepth=maxdepth, maxnodes=maxnodes,
                        sizes=sizes, dirs=dirs, pattern=pattern,
                        saving=saving, replace=replace)
    r = given or ("" if using else str(resolve_root()))
    r = _rootspell(r) if r else ""
    start = f"{r}/{rel}" if rel else r

    if using:
        res = _indexread(root=given, using=str(using))
    else:
        res = _indexread(root=r, path=rel)

    if not res["found"]:
        if res["noroot"]:
            u = res["root_unc"] or "no network address recorded"
            raise NotFoundError(
                f"This index was walked on {res['host']} from "
                f"{res['recorded_root']} ({u}), and no folder on this machine "
                "could be shown to be that tree. Point at it with root=, or add "
                "the library to the libraries: block of your configuration.")
        if res["nrefused"]:
            msg = " ".join(
                f"The saved index {x['csv']} does not match its sidecar "
                f"{x['yml']}: {x['why']}." for x in res["refused"])
            if not using:
                msg += f" Walk the tree again with {wfx}."
            raise IntegrityError(msg)
        if using:
            raise NotFoundError(f"Index file not found: {using}")
        dropped = "".join(f" Passed over your saved copy {x['csv']}: {x['why']}."
                          for x in res["dropped"])
        raise NotFoundError(
            f"No saved index of {start}, beside the library or on this "
            f"machine.{dropped} Walk it with {wfx}: that saves the "
            "index for next time.")

    df = res["rows"]
    prov = _provenance(res, "index")
    prov.update(walk_path=res["walk_path"], complete=res["complete"],
                partial=res["partial"], stopped_by=res["stopped_by"],
                nodes=res["nodes"], catalog_newer=res["catalog_newer"],
                catalog_stamp=res["catalog_stamp"],
                nrefused=res["nrefused"], refused=res["refused"],
                complete_refused=res["complete_refused"],
                ndropped=res["ndropped"], dropped=res["dropped"])
    df.attrs["datalib"] = prov

    used, n = res["root"], res["n"]
    at = used
    if res["walk_path"] and res["walk_path"] != ".":
        at = f"{used}/{res['walk_path']}"
    say(f"  {n:,} {'row' if n == 1 else 'rows'}, the saved index of {at}")
    by = res["by"]
    if by == "library":
        wh = "the copy saved beside the library"
    elif by == "mirror":
        wh = "your own saved copy"
    else:
        wh = res["csv"]
    cp = "partial" if res["partial"] else "complete"
    say(f"  read from {wh} (walked {_ago(res['age_days'], res['created'])}, {cp})")
    host, rroot = res["host"], res["recorded_root"]
    if host and (_alower(host) != _alower(_hostname())
                 or _rnorm(rroot) != _rnorm(used)):
        say(f"  walked on {host} from {rroot}; read here under {used}")
    # Copies passed over for the one served are named too (review of #200),
    # not only when nothing could be read.
    for x in res["refused"]:
        say(f"  Note: passed over {x['csv']}, which does not match its "
            f"sidecar {x['yml']}: {x['why']}.")
    if res["partial"]:
        stop = res["stopped_by"]
        if stop == "maxnodes":
            why = "stopped at its maxnodes() cap"
        elif stop == "break":
            why = "stopped with Break"
        else:
            why = "narrowed by pattern() or maxdepth()"
        say(f"  This index is PARTIAL: the walk was {why}. It is a prefix of "
            "the tree, not all of it.")
        # A complete walk refused above is still a complete walk saved.
        if res["complete_refused"]:
            say("  A complete walk is saved but could not be read (above); "
                f"{wfx} walks again.")
        else:
            say(f"  No complete walk is saved; {wfx} makes one.")
    if res["catalog_newer"]:
        say(f"  Note: the library's catalogue was scanned on "
            f"{res['catalog_stamp'][:10]}, after this walk; folders added since "
            f"are not in it. {wfx} walks again.")
    if not res["reachable"]:
        say(f"  Note: {used} cannot be reached from here; abspath shows "
            "where its files would be.")
    for m in res["misses"]:
        say(f"  Note: {m} is in the index but not under {used}.")
    return df
