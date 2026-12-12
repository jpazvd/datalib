"""The recorded acceptance run must describe the tree being gated.

WHY THIS EXISTS

`qa/verify_install.ps1` launches its own Stata, so `qa/run_tests.do` cannot run
it; the runner scores INSTALL by reading `qa/logs/verify_install.log` back off
disk and labels it EXTERNAL. That means a log left over from an older tree is
indistinguishable from one just written, and the guard against it compared the
log's stamp to `VERSION`.

`VERSION` is the wrong quantity. It carries the PACKAGE version and deliberately
does not move between releases -- `scripts/check_versions.py:12-16` says so, and
exempts `.pkg`/`.toc` from the per-file bump rule for exactly that reason. So on
2026-08-19, PRs #131-#136 changed eighteen shipped files while `VERSION` sat at
1.12.0, and a log written the previous day satisfied the guard in every gate run
of that day. Nothing was actually broken -- a fresh run passed 35/35 -- but
"the gate says INSTALL passed" was not evidence about the tree.

WHAT IS COMPARED

`scripts/gen_pkg.py --digest` hashes the CONTENT of every file the manifest
ships, plus `datalib.pkg` and `stata.toc`. `verify_install.do` stamps it into
its log, `run_tests.do` copies it into the committed history record, and this
compares that record against a digest recomputed from source now.

The granularity is the point: it moves when a shipped body moves and stays put
for a docs-only or test-only change, so it does not demand a re-install for work
that could not possibly affect one. A HEAD sha would -- and would also never
match, because the gate runs BEFORE the commit that records it.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
HISTORY = ROOT / "qa" / "test_history.txt"

# scripts/ is a development tree and is not published: the public mirror has
# no gen_pkg.py and no history to compare against, so the check cannot apply
# there. Skip rather than error, as the R suite does for missing inputs.
if not (ROOT / "scripts" / "gen_pkg.py").is_file():
    pytest.skip("scripts/gen_pkg.py is not in this tree (public mirror)",
                allow_module_level=True)

sys.path.insert(0, str(ROOT / "scripts"))
import gen_pkg  # noqa: E402  (needs the sys.path line above)

SEP = "=" * 78


def last_record() -> str:
    """The final complete record in the history file.

    Records are separated by a rule of `=`; a run that died mid-write leaves a
    trailing fragment, so the last COMPLETE one is the last block carrying a
    `Result:` line.
    """
    if not HISTORY.is_file():
        pytest.skip("qa/test_history.txt does not exist yet")
    blocks = [b for b in HISTORY.read_text(encoding="utf-8", errors="ignore").split(SEP)
              if "Result:" in b]
    if not blocks:
        pytest.skip("qa/test_history.txt holds no complete record")
    return blocks[-1]


def test_recorded_install_digest_matches_the_tree():
    record = last_record()

    install_line = re.search(r"^\s*-\s*INSTALL\s+(\S+)", record, re.M)
    if install_line and install_line.group(1) == "not-run":
        # A gate that never installed is already a CI error in its own right
        # (.github/workflows/tests.yml). Failing here too would report one
        # problem twice and bury the more actionable message.
        pytest.skip("INSTALL was not run in the last recorded gate")

    stamped = re.search(r"^Install:\s+digest\s+(\S+)", record, re.M)
    assert stamped, (
        "The last gate record carries no `Install: digest' line. Re-run the "
        "acceptance test and then the gate:\n"
        "    powershell -File qa/verify_install.ps1\n"
        "    stata -b do qa/run_tests.do"
    )
    recorded = stamped.group(1)

    assert recorded != "unavailable", (
        "The acceptance run could not compute a digest -- python was not "
        "reachable from qa/verify_install.ps1 when it ran. Re-run it."
    )
    assert recorded != "none", (
        "The acceptance log carried no digest stamp, so it predates this "
        "check. Re-run it:\n"
        "    powershell -File qa/verify_install.ps1\n"
        "    stata -b do qa/run_tests.do"
    )

    actual = gen_pkg.shipped_digest()
    assert recorded == actual, (
        f"The recorded acceptance run installed a different tree.\n"
        f"  recorded : {recorded}\n"
        f"  current  : {actual}\n"
        f"A shipped file changed since the acceptance test last ran, so its "
        f"result says nothing about this tree. Re-run it:\n"
        f"    powershell -File qa/verify_install.ps1\n"
        f"    stata -b do qa/run_tests.do"
    )


def test_digest_is_stable_and_shaped_like_a_sha256():
    """A digest that varied between calls would fail the comparison at random."""
    first = gen_pkg.shipped_digest()
    assert re.fullmatch(r"[0-9a-f]{64}", first), f"not a sha256: {first!r}"
    assert first == gen_pkg.shipped_digest()


def test_digest_ignores_line_endings():
    """CRLF must not change it.

    `.ado`/`.sthlp` are text and `.gitattributes` pins only `*.dta`, so a
    Windows working tree holds CRLF where Linux CI holds LF. Hashing raw bytes
    would put the two permanently out of agreement and this check would never
    pass on one of them.
    """
    victim = ROOT / "stata" / "src" / "d" / "datalib_root.ado"
    original = victim.read_bytes()
    before = gen_pkg.shipped_digest()
    try:
        victim.write_bytes(original.replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))
        assert gen_pkg.shipped_digest() == before
    finally:
        victim.write_bytes(original)
    assert gen_pkg.shipped_digest() == before


def test_digest_notices_a_body_change():
    """The negative control for the check above: it must not ignore everything."""
    victim = ROOT / "stata" / "src" / "d" / "datalib_root.ado"
    original = victim.read_bytes()
    before = gen_pkg.shipped_digest()
    try:
        victim.write_bytes(original + b"\n* transient probe\n")
        assert gen_pkg.shipped_digest() != before
    finally:
        victim.write_bytes(original)
    assert gen_pkg.shipped_digest() == before


def test_toc_offers_every_package_present():
    """`net from` reads stata.toc; a package absent from it cannot be installed."""
    assert gen_pkg.toc_issues() == []
