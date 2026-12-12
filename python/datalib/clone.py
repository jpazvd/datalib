"""datalib_clone: copy selected library files into a local root, each checked.

A research project keeps a LOCAL copy of the library files it reads. The
protocol is: use the local copy if it is there, otherwise copy it from the
library; either way the file must match the checksum the library records for
it before it is used. ``clone`` is that protocol, and the same verb in Stata
(``datalib clone``) and R (``datalib_clone()`` / ``dl_clone()``), with the same
option names and values.

WHERE THE REFERENCE CHECKSUM COMES FROM

The library's manifest: one tab-separated file per library root,
``<library>.tsv``, with columns ``path``, ``size_bytes``, ``sha256`` and
``status`` (the datalib-manifest repository, kept by ``dl_integrity.py``). A
row's ``path`` is ``<library>/<path inside the library>``, where ``<library>``
is the name of the library root's folder (``datalib-edu`` for
``L:/datalib-edu``). The manifest is the record kept OUTSIDE the files' failure
domain, so it -- not the ``<file>.provenance.json`` sidecar that travels beside
each file -- is what a copy is checked against: a file rewritten together with
its sidecar would still pass a sidecar check.

A file with no row is refused unless ``unrecorded=True``; a row with status
``damaged`` (no sha256 is recorded for a damaged file) is always refused, and
a local copy of it is left where it is: it may be the only good copy.

The manifest's paths are not trusted to be paths. A row whose path, after the
library prefix, is absolute, carries a drive letter, or has a ``.``, ``..`` or
empty part is ignored (and counted in a note): it could name a file outside
the library, or a destination outside ``to``. Two rows for one path are an
input error. A requested path that matches a row only when case is ignored is
refused, even with ``unrecorded``: on a case-insensitive file system it is the
recorded file, and copying it unverified would bypass its record.

WHAT HAPPENS TO EACH FILE

* a local copy exists and matches (sha256, or size with ``verify="size"``;
  a row with no recorded size is checked by its sha256): ``kept``;
* otherwise the library copy is copied to ``<local>.<pid>.part`` (a name no
  other process uses), the ``.part`` is hashed and compared with the record,
  and only a match is renamed into place: ``copied``. A fresh copy is ALWAYS
  hashed, whatever ``verify`` says;
* anything else is ``failed`` with the reason. A ``.part`` never survives, and
  a local copy that did not match and could not be refreshed is moved aside
  to ``<local>.mismatch``, so the local path never holds a file that fails its
  record -- or, if even that move fails, the report says so.

``to`` may not be the library root, sit inside it, or contain it: a clone
writes and renames files under ``to``, and must never do so in the library.

Every file is attempted and reported; then, if any failed, the call raises
:class:`~datalib.errors.IntegrityError`, whose ``result`` carries the report.
"""

from __future__ import annotations

import csv
import hashlib
import os
import re
import shutil
from pathlib import Path

from ._console import say
from .config import get_root
from .errors import IntegrityError, InvalidArgumentError

__all__ = ["clone", "datalib_clone"]

#: Environment variable naming the manifest, as a folder or one .tsv file.
MANIFEST_ENV = "DATALIB_MANIFEST"

VERIFY = ("sha256", "size")

SIDE = ".provenance.json"
#: Names the library's own integrity tooling never fingerprints
#: (``dl_integrity.py``'s ``skip_file`` / ``skip_dir``), so a folder selection
#: skips them too: they are machinery, not files of the library.
_SKIP_NAMES = {".DS_Store", "Thumbs.db", "desktop.ini"}

#: A survey folder (CCC_YYYY_SSSS) or a vintage folder (..._vNN_M[_vMM_A_HHHH]),
#: for the shorthand that leaves out the country and survey folders. A survey
#: or collection token is anything but ``_`` (``PISA-D``, ``SEA-PLM``), as in
#: ``grammar.parse_name``, which splits a name on ``_``.
_SURVEY_RE = re.compile(r"^([A-Za-z]{3})_([0-9]{4})_([^_/]+)$")
_VINTAGE_RE = re.compile(
    r"^(([A-Za-z]{3})_[0-9]{4}_[^_/]+)_v([0-9]+|WRK)_M(_v([0-9]+|WRK)_A_[^_/]+)?$",
    re.I,
)

COLUMNS = ["path", "status", "check", "reason", "local", "bytes"]


def _skip_file(name: str) -> bool:
    return (name.endswith(SIDE) or name.endswith(".part") or name in _SKIP_NAMES
            or name.startswith("._") or name.startswith("~$"))


def _skip_dir(name: str) -> bool:
    return name.startswith(("@", "#", "."))


def _plain_rel(s: str) -> bool:
    """True when ``s`` is a plain path inside a root: not absolute, no drive
    letter, and no ``.``, ``..`` or empty part (either slash separates)."""
    if not s or s[0] in "/\\" or re.match(r"^[A-Za-z]:", s):
        return False
    return all(p not in ("", ".", "..") for p in re.split(r"[/\\]", s))


def _lexical(p) -> str:
    """An absolute, normalised, case-folded (on Windows) form of a path, for
    comparing two folders without touching the file system: a library root on
    an unreachable share must not stall the comparison."""
    return os.path.normcase(os.path.abspath(str(p)))


def _overlap(a, b) -> bool:
    """True when folders ``a`` and ``b`` are the same or one is inside the other."""
    x, y = _lexical(a), _lexical(b)
    if x == y:
        return True
    xs, ys = x.rstrip("\\/") + os.sep, y.rstrip("\\/") + os.sep
    return x.startswith(ys) or y.startswith(xs)


def _norm_path(p) -> str:
    """A library-relative path, forward-slashed, with the shorthand expanded."""
    s = str(p).strip().replace("\\", "/")
    if not s:
        raise InvalidArgumentError("paths: an empty path was given.")
    if s.startswith("/") or re.match(r"^[A-Za-z]:", s):
        raise InvalidArgumentError(
            f"paths: {p!r} is absolute; give paths relative to the library root."
        )
    parts = [x for x in s.split("/") if x not in ("", ".")]
    if any(x == ".." for x in parts):
        raise InvalidArgumentError(f"paths: {p!r} leaves the library root ('..').")
    if not parts:
        raise InvalidArgumentError(f"paths: {p!r} names the library root itself.")
    m = _VINTAGE_RE.match(parts[0])
    if m:
        parts = [m.group(2), m.group(1)] + parts
    elif _SURVEY_RE.match(parts[0]):
        parts = [parts[0][:3]] + parts
    return "/".join(parts)


def _manifest_file(manifest, library: str) -> Path | None:
    if manifest is None or str(manifest) == "":
        manifest = os.environ.get(MANIFEST_ENV, "")
    if not manifest:
        return None
    m = Path(manifest)
    f = m if m.suffix.lower() == ".tsv" else m / f"{library}.tsv"
    if not f.is_file():
        raise InvalidArgumentError(
            f"manifest: no {f.name} at {f.parent} -- the manifest holds one "
            f"<library>.tsv per library root, named after the root's folder."
        )
    return f


def _read_manifest(f: Path, library: str) -> dict[str, dict]:
    """Rows of one manifest TSV under this library, keyed by library-relative path."""
    out: dict[str, dict] = {}
    ignored = 0
    with open(f, encoding="utf-8", newline="") as fh:
        rd = csv.DictReader(fh, delimiter="\t", quoting=csv.QUOTE_NONE)
        need = {"path", "size_bytes", "sha256", "status"}
        if not need <= set(rd.fieldnames or []):
            raise InvalidArgumentError(
                f"manifest: {f} lacks the columns {sorted(need)}."
            )
        pre = library + "/"
        for r in rd:
            p = r["path"]
            if not p.startswith(pre):
                continue
            rel = p[len(pre):]
            if not _plain_rel(rel):
                ignored += 1
                continue
            if rel in out:
                raise InvalidArgumentError(f"manifest: {f} lists {rel} twice.")
            out[rel] = r
    if ignored:
        say(f"  note: {ignored} manifest {'row' if ignored == 1 else 'rows'} ignored: "
            f"the path is not a plain path inside the library (absolute, a drive, "
            f"or a '.', '..' or empty part)")
    return out


def _walk(top: Path) -> list[str]:
    """Files under ``top``, relative to it, minus what the library never records."""
    out = []
    for d, dirs, files in os.walk(top):
        dirs[:] = sorted(x for x in dirs if not _skip_dir(x))
        for f in sorted(files):
            if not _skip_file(f):
                out.append(os.path.relpath(os.path.join(d, f), top).replace(os.sep, "/"))
    return out


def _expand(paths, rootp: Path, rows: dict) -> list[str]:
    """Each requested path as the files it selects: itself, or a folder's files."""
    if isinstance(paths, (str, os.PathLike)):
        paths = [paths]
    out: list[str] = []
    for p in paths:
        rel = _norm_path(p)
        if rel in rows:
            out.append(rel)
            continue
        pre = rel + "/"
        under = sorted(k for k in rows if k.startswith(pre))
        src = rootp / rel
        if src.is_dir() or under:
            found = sorted(set(under) | {pre + x for x in (_walk(src) if src.is_dir() else [])})
            if not found:
                raise InvalidArgumentError(
                    f"paths: the folder {rel!r} holds no files, at the source or in the manifest."
                )
            out.extend(found)
        else:
            out.append(rel)
    seen: set[str] = set()
    return [x for x in out if not (x in seen or seen.add(x))]


def _sha256(p: Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as fh:
        for b in iter(lambda: fh.read(4 << 20), b""):
            h.update(b)
    return h.hexdigest()


def _recorded_size(row) -> int | None:
    s = ((row or {}).get("size_bytes") or "").strip()
    return int(s) if re.fullmatch(r"[0-9]+", s) else None


def _remove(p: Path) -> None:
    """Remove a file if it is there; a failure to remove is not a second error."""
    try:
        p.unlink(missing_ok=True)
    except OSError:
        pass


def _clone_one(rel, rootp: Path, top: Path, row, verify, unrecorded, tag, recorded_as=None):
    """(status, check, reason) for one file; the copy, if any, is in place."""
    local = top / rel
    src = rootp / rel
    if row is None and recorded_as:
        return "failed", "none", (
            f"the manifest records this path as {recorded_as}; the case differs, "
            f"so it is refused -- give the path as the manifest records it"
        )
    sha = (row or {}).get("sha256", "").strip().lower()
    if row is not None and (row.get("status") == "damaged" or not sha):
        reason = (f"the manifest records this file as {row.get('status') or 'unhashed'}; "
                  f"no good copy exists to clone")
        if local.is_file():
            reason += "; the local copy was left in place, unverified"
        return "failed", "none", reason
    if row is None and not unrecorded:
        return "failed", "none", (
            "no recorded checksum in the manifest; pass unrecorded to clone it unverified"
        )
    chk = "sha256" if row is not None else "none"

    bad_local = ""
    if local.is_file():
        if row is None:
            return "kept", "none", ""
        size = _recorded_size(row)
        try:
            if verify == "size" and size is not None:
                if local.stat().st_size == size:
                    return "kept", "size", ""
                bad_local = "size"
            elif _sha256(local) == sha:
                return "kept", "sha256", ""
            else:
                bad_local = "sha256"
        except OSError as e:
            return "failed", chk, f"the local copy could not be checked: {e}"

    def fail(reason):
        if bad_local:
            try:
                os.replace(local, str(local) + ".mismatch")
                reason += (f"; the local copy did not match its record ({bad_local}) "
                           f"and was moved to {local.name}.mismatch")
            except OSError:
                reason += (f"; the local copy did not match its record ({bad_local}) "
                           f"and could not be moved aside to {local.name}.mismatch")
        return "failed", chk, reason

    if not src.is_file():
        return fail(f"not found at the source: {src.as_posix()}")
    part = Path(f"{local}.{tag}.part")
    try:
        local.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(src, part)
    except OSError as e:
        _remove(part)
        return fail(f"copy failed: {e}")
    if row is not None:
        try:
            got = _sha256(part)
        except OSError as e:
            _remove(part)
            return fail(f"the copy could not be hashed: {e}")
        if got != sha:
            _remove(part)
            return fail(
                f"the copy does not match the recorded sha256 (copy {got[:12]}..., "
                f"recorded {sha[:12]}...); nothing was put in place"
            )
    try:
        os.replace(part, local)
    except OSError:
        _remove(part)
        return fail(f"could not move the verified copy into place: {local.as_posix()}")
    why = f"the local copy did not match its record ({bad_local}); replaced" if bad_local else ""
    return "copied", chk, why


def clone(paths, to, *, root=None, manifest=None, verify="sha256", unrecorded=False):
    """Copy library files into a local root, each checked: ``datalib_clone``.

    ``paths``: one or more paths relative to the library root -- files, or
    folders, which select every file beneath them (at the source and in the
    manifest). A path may start at a survey or vintage folder
    (``WLD_2023_TIMSS_v01_M/Data/Original``); the country and survey folders
    are then filled in from the name.

    ``to``: the local root. ``<root>/<path>`` is cloned to ``<to>/<path>``. It
    must lie outside the library root (neither the root, inside it, nor
    containing it).

    ``root``: the library root to copy from; default the configured datalib
    root (``datalib_root()``).

    ``manifest``: the manifest folder holding ``<library>.tsv``, or that .tsv
    itself; default the ``DATALIB_MANIFEST`` environment variable.

    ``verify``: how an EXISTING local copy is checked -- ``"sha256"`` (default,
    the full hash) or ``"size"`` (the recorded size only; cheap, and blind to
    a same-size corruption; a row with no recorded size is hashed). A fresh
    copy is always hashed. Case is ignored (``"SHA256"``).

    ``unrecorded``: clone files the manifest has no row for, unverified
    (check ``none``). Off by default: such a file is refused. A ``damaged``
    row is refused either way.

    Returns a DataFrame, one row per file: ``path``, ``status`` (kept / copied
    / failed), ``check`` (sha256 / size / none), ``reason``, ``local``,
    ``bytes`` (the recorded size). Raises :class:`IntegrityError` after the
    report if any file failed; the report is its ``result``.
    """
    import pandas as pd

    verify = str(verify).strip().lower()
    if verify not in VERIFY:
        raise InvalidArgumentError(f"verify must be sha256 or size (got {verify!r}).")
    if to is None or str(to) == "":
        raise InvalidArgumentError("to: the local root is required.")
    if paths is None or (not isinstance(paths, (str, os.PathLike)) and not list(paths)):
        raise InvalidArgumentError("paths: give at least one library path.")
    rootp = Path(get_root(root))
    library = rootp.name
    if not library:
        raise InvalidArgumentError(
            f"root: {rootp} has no folder name, so its manifest cannot be named; "
            f"give the library root itself (e.g. L:/datalib-edu)."
        )
    top = Path(to)
    if _overlap(top, rootp):
        raise InvalidArgumentError(
            f"to: {top.as_posix()} and the library root {rootp.as_posix()} are the same "
            f"folder, or one is inside the other; clone into a folder outside the library."
        )
    mfile = _manifest_file(manifest, library)
    if mfile is None and not unrecorded:
        raise InvalidArgumentError(
            f"no manifest to check against: pass manifest= (the folder holding "
            f"{library}.tsv) or set {MANIFEST_ENV}; unrecorded=True clones unverified."
        )
    rows = _read_manifest(mfile, library) if mfile is not None else {}
    folded: dict[str, str] = {}
    for k in rows:
        folded.setdefault(k.lower(), k)
    sel = _expand(paths, rootp, rows)
    tag = str(os.getpid())

    recs = []
    for rel in sel:
        row = rows.get(rel)
        recorded_as = folded.get(rel.lower()) if row is None else None
        try:
            status, check, reason = _clone_one(rel, rootp, top, row, verify, unrecorded,
                                               tag, recorded_as)
        except OSError as e:          # a file-system error nobody foresaw: still one row
            status, check, reason = "failed", "none", f"{type(e).__name__}: {e}"
        size = _recorded_size(row)
        recs.append({"path": rel, "status": status, "check": check, "reason": reason,
                     "local": (top / rel).as_posix(), "bytes": size})
        say(f"  {status:<7} {rel}")
        if reason:
            say(f"          {reason}")
    out = pd.DataFrame(recs, columns=COLUMNS)
    n = {s: int((out["status"] == s).sum()) for s in ("kept", "copied", "failed")}
    say(f"  {len(out)} {'file' if len(out) == 1 else 'files'}: {n['kept']} kept, "
        f"{n['copied']} copied, {n['failed']} failed  (to {top.as_posix()})")
    if n["failed"]:
        err = IntegrityError(
            f"datalib_clone: {n['failed']} of {len(out)} files could not be shown to "
            f"match their record: "
            + "; ".join(f"{r.path}: {r.reason}" for r in out.itertuples() if r.status == "failed")
        )
        err.result = out
        raise err
    return out


datalib_clone = clone
