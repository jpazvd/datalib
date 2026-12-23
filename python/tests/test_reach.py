"""#230: ask the file server behind a library root, not the client's table.

The same cases as R's test-reach.R and Stata's V11-V17
(qa/test_config_seam.do). Nothing here touches a real share: Windows' table
and the mount table are canned (DTLB_NETUSE, DTLB_MOUNTS), an answering
server is a socket listening on 127.0.0.1, and a silent one is a port on
127.0.0.1 that nothing listens on (DTLB_PROBE_PORT). The limit is set to
1 s, since Windows takes about 2 s even to refuse a closed local port.
"""
from __future__ import annotations

import socket
import time
from pathlib import Path

import pytest

from datalib import _reach
from datalib.catalog import _library_root
from datalib.errors import NotFoundError

ROOT = Path(__file__).resolve().parents[2]

NETUSE = """New connections will be remembered.

Status       Local     Remote                    Network
-------------------------------------------------------------------------------
OK           Q:        \\\\127.0.0.1\\datalib     Microsoft Windows Network
Disconnected R:        \\\\files.test\\share
                                                Microsoft Windows Network
Unavailable  T:        \\\\gone.test\\x           Microsoft Windows Network
The command completed successfully.
"""

MOUNTS = """/dev/disk3s1s1 on / (apfs, sealed, local, read-only, journaled)
//jp@nas.test/datalib on /Volumes/datalib (smbfs, nodev, nosuid, mounted by jp)
nfs.test:/export/lib on /Volumes/nfs lib (nfs, nodev, nosuid)
//files.test/home /mnt/my\\040home cifs rw,relatime 0 0
nfs4.test:/srv /mnt/nfs4 nfs4 rw 0 0
/dev/sda1 /mnt/local ext4 rw 0 0
"""


@pytest.fixture(autouse=True)
def _clean(monkeypatch, tmp_path):
    for v in ("DTLB_NETUSE", "DTLB_MOUNTS", "DTLB_PROBE_PORT"):
        monkeypatch.delenv(v, raising=False)
    monkeypatch.setenv("DATALIB_PROBE_TIMEOUT", "1")
    nu = tmp_path / "netuse.txt"
    nu.write_text(NETUSE, encoding="utf-8")
    mt = tmp_path / "mounts.txt"
    mt.write_text(MOUNTS, encoding="utf-8")
    monkeypatch.setenv("DTLB_NETUSE", str(nu))
    monkeypatch.setenv("DTLB_MOUNTS", str(mt))
    _reach.forget()
    yield
    _reach.forget()


@pytest.fixture
def ports():
    """(a port something listens on, a port nothing listens on)."""
    lis = socket.socket()
    lis.bind(("127.0.0.1", 0))
    lis.listen(8)
    shut = socket.socket()
    shut.bind(("127.0.0.1", 0))
    closed = shut.getsockname()[1]
    shut.close()
    yield lis.getsockname()[1], closed, lis
    lis.close()


def test_the_stata_copy_is_the_same_file() -> None:
    a = (ROOT / "python" / "datalib" / "_reach.py").read_bytes()
    b = (ROOT / "stata" / "src" / "_" / "__dtlb_reach.py").read_bytes()
    assert a == b, "stata/src/_/__dtlb_reach.py must be a copy of python/datalib/_reach.py"


@pytest.mark.parametrize("path, want", [
    ("Q:/datalib", ("127.0.0.1", 445)),
    ("q:\\datalib\\XAA", ("127.0.0.1", 445)),
    ("R:/lib", ("files.test", 445)),        # the remote is read whatever the status word
    ("T:/x", ("gone.test", 445)),
    ("P:/x", None),                          # a letter Windows has not mapped
    ("C:/GitHub", None),                     # the system drive is never asked
    ("//srv.test/share/lib", ("srv.test", 445)),
    ("\\\\srv.test\\share", ("srv.test", 445)),
    ("/Volumes/datalib/XAA", ("nas.test", 445)),
    ("/Volumes/nfs lib/x", ("nfs.test", 2049)),
    ("/mnt/my home/lib", ("files.test", 445)),
    ("/mnt/nfs4", ("nfs4.test", 2049)),
    ("/mnt/local/lib", None),                # ext4: a local disk
    ("/Volumes/datalibX", None),             # not under /Volumes/datalib; / is apfs
    ("relative/lib", None),
])
def test_the_server_behind_a_path(path, want) -> None:
    assert _reach.server_for(path) == want


def test_an_answering_server_is_reachable_and_a_silent_one_is_not(ports, monkeypatch) -> None:
    open_, closed, _lis = ports
    monkeypatch.setenv("DTLB_PROBE_PORT", str(open_))
    assert _reach.check("Q:/datalib")["state"] == "reachable"
    _reach.forget()
    monkeypatch.setenv("DTLB_PROBE_PORT", str(closed))
    t0 = time.monotonic()
    res = _reach.check("Q:/datalib")
    assert res["state"] == "unreachable"
    assert res["server"] == "127.0.0.1" and res["port"] == closed
    assert time.monotonic() - t0 < 1.8        # the limit, not the OS's timeout


def test_a_name_that_does_not_resolve_is_unreachable() -> None:
    assert _reach.probe("nosuch.invalid", 445, 1)[0] == "unreachable"


@pytest.mark.parametrize("raw, want", [("2", 2.0), ("0.5", 1.0), ("1.2", 2.0), ("0", 0.0),
                                       ("-3", 0.0), ("soon", 2.0), ("", 2.0)])
def test_the_limit_is_whole_seconds_rounded_up(raw, want, monkeypatch) -> None:
    monkeypatch.setenv("DATALIB_PROBE_TIMEOUT", raw)
    assert _reach.timeout_seconds() == want


def test_a_limit_of_zero_turns_the_check_off(ports, monkeypatch) -> None:
    monkeypatch.setenv("DATALIB_PROBE_TIMEOUT", "0")
    monkeypatch.setenv("DTLB_PROBE_PORT", str(ports[1]))
    assert _reach.check("Q:/datalib")["state"] == "unknown"


def test_an_answer_is_reused_until_forgotten(ports, monkeypatch) -> None:
    open_, _closed, lis = ports
    monkeypatch.setenv("DTLB_PROBE_PORT", str(open_))
    assert _reach.check("Q:/datalib")["state"] == "reachable"
    lis.close()                                # the server goes away
    assert _reach.check("Q:/datalib")["state"] == "reachable"    # reused
    _reach.forget()
    assert _reach.check("Q:/datalib")["state"] == "unreachable"


def test_the_root_gate_stops_on_a_silent_server_with_the_shared_sentence(ports, monkeypatch) -> None:
    closed = ports[1]
    monkeypatch.setenv("DTLB_PROBE_PORT", str(closed))
    with pytest.raises(NotFoundError) as ei:
        _library_root("Q:/datalib")
    assert str(ei.value) == (f"{Path('Q:/datalib')} was not read: its server 127.0.0.1 "
                             f"did not answer on port {closed} within 1 s.")


def test_the_server_decides_over_a_disconnected_listing(ports, monkeypatch, tmp_path) -> None:
    # Windows lists Q: as Disconnected; its server answers, so the root is read
    # (and, Q: being unmapped, found missing at once) rather than skipped. Q:
    # is used because it is conventionally unmapped, as in the Stata suite.
    nu = tmp_path / "netuse_q.txt"
    nu.write_text("Disconnected Q:        \\\\127.0.0.1\\share\n", encoding="utf-8")
    monkeypatch.setenv("DTLB_NETUSE", str(nu))
    monkeypatch.setenv("DTLB_PROBE_PORT", str(ports[0]))
    with pytest.raises(NotFoundError, match="datalib library root not found"):
        _library_root("Q:/no_such_library")
