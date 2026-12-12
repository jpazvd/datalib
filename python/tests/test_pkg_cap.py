"""datalib.pkg lists no more files than `net install` accepts.

Stata's `net install` reads at most 100 f/F lines from a package file; at 101
it stops with r(640) "package file too long" and installs nothing (measured by
bisection; the cap is on count, not length). Every other check stays green,
because the suites run from src/ on the adopath: in 2.0.1 a new helper took the
manifest to 101 and only the install acceptance run, minutes later, failed.

scripts/gen_pkg.py refuses to write past the cap; this catches a manifest
edited by hand, and runs wherever the tests ship.
"""

from pathlib import Path

PKG = Path(__file__).resolve().parents[2] / "datalib.pkg"
MAX_FILES = 100


def test_pkg_lists_at_most_100_files():
    lines = PKG.read_text(encoding="utf-8").splitlines()
    n = sum(1 for line in lines if line[:2] in ("f ", "F "))
    assert n > 0, "datalib.pkg lists no files -- has the manifest moved?"
    assert n <= MAX_FILES, (
        f"datalib.pkg lists {n} files; net install accepts at most {MAX_FILES} "
        f'and fails with r(640) "package file too long". Fold a helper into its '
        f"caller, or list a file under not_shipped: in config/surface.yml."
    )
