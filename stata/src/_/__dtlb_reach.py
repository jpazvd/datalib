r"""Is the file server behind a library root answering? (#230)

ONE FILE, TWO HOMES. This is python/datalib/_reach.py, the Python leg's
check, and stata/src/_/__dtlb_reach.py, the copy the Stata package ships and
runs through Stata's Python (__dtlb_reach.ado). The two are the same bytes --
python/tests/test_reach.py fails otherwise -- so Stata and Python cannot
drift. R's dl_reach() (R/R/reach.R) follows the same rules and says the same
sentence. Standard library only, so the Stata copy needs nothing installed.

THE RULE. Before a library root is read, find the server behind it and try to
open a TCP connection to its file-sharing port, the name lookup and the
connection each limited to the timeout (2 s unless set):

  path                           the server, from               port
  X:/...   a Windows drive       `net use`: its \\server\share   445
  //server/share/... or \\...    the path itself                445
  anything else, macOS           `mount`: the longest mount      445 smbfs,
                                 point the path is under         2049 nfs
  anything else, Linux           /proc/mounts, the same          445 cifs, smb3,
                                                                2049 nfs, nfs4

"reachable": a connection opened. "unreachable": refused, timed out, or the
name did not resolve; the caller skips the root and says so. "unknown": no
server to ask (a local disk, C:, a letter Windows has not mapped, a mount that
is neither SMB nor NFS) or the check is off; the caller goes on as before.

THE SERVER DECIDES, not the client's table of mappings. On 17 Dec 2026
Windows listed L: as OK while the NAS behind it answered nothing on port 445,
so every read of a library on L: waited out the operating system's timeout;
and it listed Z: as Disconnected while Azure Files answered in 0.16 s.

COST. A reachable server answers in a fraction of a second (Azure Files 0.16
s, measured 17 Dec 2026); only one that does not answer costs the timeout. An
answer, and the `net use` output, are reused for REUSE_SECONDS, so one
command asks a server once rather than once per library on it, and a skip
never rests on an old reading.

SETTINGS AND TEST SEAMS, environment variables read on every call:
  DATALIB_PROBE_TIMEOUT  whole seconds, default 2 (a fraction is rounded
                         up); 0 turns the check off
  DTLB_NETUSE            a file of canned `net use` output, read instead of
                         running it, on any platform
  DTLB_MOUNTS            a file of canned mount lines, either format
  DTLB_PROBE_PORT        connect to this port instead
__dtlb_reach.ado passes the Stata settings and seams (globals) as arguments,
which win over the environment.

The commands run are fixed (`net use`, `mount`) and take no outside input.
"""

from __future__ import annotations

import math
import os
import re
import socket
import subprocess
import sys
import threading
import time

DEFAULT_TIMEOUT = 2.0
REUSE_SECONDS = 10.0
_SMB = {"smbfs", "cifs", "smb3", "smb"}
_NFS = {"nfs", "nfs4"}
_cache: dict = {}


def timeout_seconds(value=None) -> float:
    """The limit in whole seconds: `value`, else $DATALIB_PROBE_TIMEOUT, else
    2. A fraction is rounded up, because R's socketConnection() takes whole
    seconds (0.5 there means no limit at all: measured, 21 s), and all three
    legs must wait the same and say the same. Anything that is not a number
    means the default; 0 or less turns the check off."""
    raw = os.environ.get("DATALIB_PROBE_TIMEOUT", "") if value in (None, "") else value
    try:
        t = float(raw) if str(raw).strip() != "" else DEFAULT_TIMEOUT
    except ValueError:
        t = DEFAULT_TIMEOUT
    return float(math.ceil(t)) if t > 0 else 0.0


def _read(path) -> str:
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return fh.read()
    except OSError:
        return ""


def _run(cmd) -> str:
    try:
        out = subprocess.run(cmd, capture_output=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return ""
    return out.stdout.decode("utf-8", errors="replace")


def _netuse_text(netuse=None) -> str:
    canned = netuse if netuse not in (None, "") else os.environ.get("DTLB_NETUSE", "")
    if canned:
        return _read(canned)
    if os.name != "nt":
        return ""
    # `net use` takes 0.1 to 0.6 s; reused like an answer, so a listing of
    # many libraries on one drive runs it once.
    hit = _cache.get("net use")
    if hit is not None and time.monotonic() - hit[1] < REUSE_SECONDS:
        return hit[0]
    text = _run(["net", "use"])
    _cache["net use"] = (text, time.monotonic())
    return text


def _mounts_text(mounts=None) -> str:
    canned = mounts if mounts not in (None, "") else os.environ.get("DTLB_MOUNTS", "")
    if canned:
        return _read(canned)
    if sys.platform == "darwin":
        return _run(["mount"])
    if sys.platform.startswith("linux"):
        return _read("/proc/mounts")
    return ""


def letter_remote(text: str, letter: str):
    r"""The \\server\share Windows maps drive `letter` to, from `net use`
    output, or None. The letter is matched as a whole token ("Z:"); the status
    word in front of it, in whatever language, is not read."""
    tag = letter.upper() + ":"
    for line in text.splitlines():
        toks = line.split()
        if any(t.upper() == tag for t in toks):
            for t in toks:
                if t.startswith("\\\\"):
                    return t
            return None
    return None


def _unescape(s: str) -> str:
    # /proc/mounts writes a space as \040, a tab as \011
    return re.sub(r"\\([0-7]{3})", lambda m: chr(int(m.group(1), 8)), s)


def mount_entries(text: str):
    """(mount point, source, file system) for each line of macOS `mount`
    output ("//u@server/share on /Volumes/x (smbfs, ...)") or of
    /proc/mounts ("//server/share /mnt/x cifs rw,... 0 0")."""
    out = []
    for line in text.splitlines():
        if " on " in line and " (" in line:
            src, rest = line.split(" on ", 1)
            mp, _sep, opts = rest.rpartition(" (")
            fs = opts.split(",")[0].strip(" )")
        else:
            f = line.split()
            if len(f) < 3:
                continue
            src, mp, fs = _unescape(f[0]), _unescape(f[1]), f[2]
        out.append((mp, src.strip(), fs.strip().lower()))
    return out


def _host_of(src: str, fs: str):
    if fs in _SMB:
        host = src.lstrip("/").split("/")[0].split("@")[-1]
        return (host, 445) if host else None
    if fs in _NFS and ":" in src:
        host = src.split(":")[0]
        return (host, 2049) if host else None
    return None


def server_for(path, *, netuse=None, mounts=None):
    """(server, port) behind `path`, or None when there is none to ask."""
    p = str(path).replace("\\", "/")
    m = re.match(r"^([A-Za-z]):", p)
    if m:
        letter = m.group(1).upper()
        if letter == "C":
            return None
        remote = letter_remote(_netuse_text(netuse), letter)
        if not remote:
            return None
        host = remote.lstrip("\\").split("\\")[0]
        return (host, 445) if host else None
    if p.startswith("//"):
        host = p[2:].split("/")[0]
        return (host, 445) if host else None
    if not p.startswith("/"):
        return None
    best = None
    for mp, src, fs in mount_entries(_mounts_text(mounts)):
        mp = mp.rstrip("/") or "/"
        under = p == mp or p.startswith(mp + "/") or mp == "/"
        if under and (best is None or len(mp) > len(best[0])):
            best = (mp, src, fs)
    return _host_of(best[1], best[2]) if best else None


def probe(server: str, port: int, timeout: float):
    """("reachable" or "unreachable", seconds taken). The name lookup runs in
    a thread so that it, too, is limited to `timeout`; each address is then
    given what is left of a second `timeout`."""
    t0 = time.monotonic()
    box: dict = {}

    def resolve():
        try:
            box["addrs"] = socket.getaddrinfo(server, port, type=socket.SOCK_STREAM)
        except OSError:
            box["addrs"] = []

    th = threading.Thread(target=resolve, daemon=True)
    th.start()
    th.join(timeout)
    addrs = box.get("addrs") or []
    deadline = time.monotonic() + timeout
    for fam, typ, proto, _canon, sockaddr in addrs:
        left = deadline - time.monotonic()
        if left <= 0:
            break
        try:
            with socket.socket(fam, typ, proto) as s:
                s.settimeout(left)
                s.connect(sockaddr)
            return "reachable", time.monotonic() - t0
        except OSError:
            continue
    return "unreachable", time.monotonic() - t0


def check(path, *, timeout=None, netuse=None, mounts=None, port=None) -> dict:
    """state ("reachable", "unreachable" or "unknown"), server, port,
    seconds and timeout for the root `path`."""
    t = timeout_seconds(timeout)
    res = {"state": "unknown", "server": "", "port": 0, "seconds": 0.0, "timeout": t}
    if t <= 0:
        return res
    sp = server_for(path, netuse=netuse, mounts=mounts)
    if sp is None:
        return res
    server, prt = sp
    over = port if port not in (None, "") else os.environ.get("DTLB_PROBE_PORT", "")
    if str(over).strip():
        try:
            prt = int(str(over).strip())
        except ValueError:
            pass
    res.update(server=server, port=prt)
    key = (server.lower(), prt)
    hit = _cache.get(key)
    if hit is not None and time.monotonic() - hit[1] < REUSE_SECONDS:
        res["state"] = hit[0]
        return res
    state, secs = probe(server, prt, t)
    _cache[key] = (state, time.monotonic())
    res.update(state=state, seconds=round(secs, 3))
    return res


def forget() -> None:
    """Drop every reused answer (tests, and a caller that wants a fresh one)."""
    _cache.clear()


def message(path, res: dict) -> str:
    """The sentence all three legs use for a root that was skipped."""
    return (f"{path} was not read: its server {res['server']} did not answer "
            f"on port {res['port']} within {res['timeout']:g} s.")


def stata_check() -> None:
    """Run check() for __dtlb_reach.ado: read its locals, set the answer as
    locals _r_state, _r_server, _r_port, _r_seconds, _r_timeout."""
    from sfi import Macro  # only inside Stata

    g = Macro.getLocal
    if g("forget") == "1":
        forget()
    res = check(g("path"), timeout=g("timeout"), netuse=g("netuse"),
                mounts=g("mounts"), port=g("port"))
    Macro.setLocal("_r_state", res["state"])
    Macro.setLocal("_r_server", res["server"])
    Macro.setLocal("_r_port", str(res["port"]))
    Macro.setLocal("_r_seconds", f"{res['seconds']:g}")
    Macro.setLocal("_r_timeout", f"{res['timeout']:g}")
