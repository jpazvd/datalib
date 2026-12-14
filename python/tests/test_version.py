"""The version manifest must agree across every surface that carries it.

VERSION at the repository root is the single source of truth. Seven other
files repeat it (the README in its first table, once per language), and a
release where they disagree is worse than one where they are all wrong
together: an operator reading `datalib.pkg`, a `pip show`, and
`packageVersion("datalib")` would each get a different answer about what they
are running, and nothing would fail to tell them.
"""

import re
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
VERSION_FILE = ROOT / "VERSION"

SEMVER = re.compile(r"^\d+\.\d+\.\d+$")

#: (path, regex capturing the version) for every file that repeats VERSION.
SURFACES = [
    ("R/DESCRIPTION",             r"^Version:\s*(\S+)\s*$"),
    ("python/pyproject.toml",     r'^version\s*=\s*"([^"]+)"'),
    ("python/datalib/__init__.py", r'^__version__\s*=\s*"([^"]+)"'),
    ("datalib.pkg",               r"^d\s+Version\s+(\S+)"),
    ("stata.toc",                 r"^d\s+Version\s+(\S+)"),
    # Not `^version:` alone -- that also matches `cff-version:`, which is the
    # schema version and never moves with a release.
    ("CITATION.cff",              r"^version:\s*['\"]?([^'\"\s]+)"),
    # The first table of the README: one row per language, the version in the
    # third column (Component | Folder | Version | ...). A reader's first
    # answer to "which version is this?".
    ("README.md",                 r"^\|\s*\*\*Stata\*\*[^|]*\|[^|]*\|\s*([^|\s]+)\s*\|"),
    ("README.md",                 r"^\|\s*\*\*Python\*\*[^|]*\|[^|]*\|\s*([^|\s]+)\s*\|"),
    ("README.md",                 r"^\|\s*\*\*R\*\*[^|]*\|[^|]*\|\s*([^|\s]+)\s*\|"),
]


def declared_version() -> str:
    assert VERSION_FILE.is_file(), "VERSION is missing at the repository root"
    return VERSION_FILE.read_text(encoding="utf-8").strip()


def test_version_file_is_semver():
    v = declared_version()
    assert SEMVER.match(v), f"VERSION must be MAJOR.MINOR.PATCH, got {v!r}"


@pytest.mark.parametrize("relpath,pattern", SURFACES,
                         ids=[s[0] for s in SURFACES])
def test_surface_matches_version_file(relpath, pattern):
    path = ROOT / relpath
    assert path.is_file(), f"{relpath} is missing"
    text = path.read_text(encoding="utf-8", errors="replace")
    m = re.search(pattern, text, flags=re.M)
    assert m, f"{relpath} carries no version matching {pattern!r}"
    assert m.group(1) == declared_version(), (
        f"{relpath} says {m.group(1)}, VERSION says {declared_version()}"
    )


def test_no_surface_is_silently_missing():
    """A file dropping its version line must fail loudly.

    The parametrised test above only checks files it is told about. This one
    guards the other direction: if someone removes the version line rather than
    changing it, the surface would simply stop being checked.
    """
    missing = []
    for relpath, pattern in SURFACES:
        text = (ROOT / relpath).read_text(encoding="utf-8", errors="replace")
        if not re.search(pattern, text, flags=re.M):
            missing.append(relpath)
    assert not missing, f"version line disappeared from: {missing}"

# ---------------------------------------------------------------- pairing rule
#
# A command's `.ado` and its `.sthlp` are one artefact in two files: the help
# describes the syntax the code implements, so a version that differs between
# them says the pair was edited apart, which is exactly how a help file drifts
# out of date without anyone noticing.
#
# This is the ONLY equality this package enforces between version numbers.
# `VERSION` and the manifests above move on a release; every command carries its
# own version and is free to diverge from the package -- `ibge` is at 3.x while
# the package is at 1.x, and that is correct, not a defect. `datalib.ado` used to
# be pinned to `VERSION` as if it were a manifest; it is a command, and it is
# not pinned any more.
#
# THIRTEEN PAIRS ALREADY DISAGREE. They are listed rather than fixed here,
# because reconciling them means deciding, per command, whether the help or the
# code is the one that moved -- a reading task, not a mechanical one. The list is
# enforced in BOTH directions: a pair that comes into agreement must leave the
# list, so the debt can only shrink.
PAIRS_ALLOWED_TO_DIFFER = {
    "_dtlb_adaptcheck", "_dtlb_ctrycheck",
    "_dtlb_svycheck", "_dtlb_vcheck",
}

_ADO_STAMP = [
    re.compile(r"^\s*\*!\s*Version:\s*v?(\d+\.\d+(?:\.\d+)?)", re.M),
    re.compile(r"^\s*\*!\s*v\s*(\d+\.\d+(?:\.\d+)?)", re.M),
]
_HLP_STAMP = [
    re.compile(r"\{right:\s*(?:Version\s+)?v?(\d+\.\d+(?:\.\d+)?)\s*\}"),
    re.compile(r"^\s*\{\*\s*\*!\s*v?(\d+\.\d+(?:\.\d+)?)", re.M),
]


def _stamp(path, patterns):
    text = path.read_text(encoding="utf-8", errors="replace")
    for pat in patterns:
        m = pat.search(text)
        if m:
            return m.group(1)
    return None


def _pairs():
    for ado in sorted(ROOT.glob("stata/src/*/*.ado")):
        if ado.parent.name == "y":          # vendored: not our contract
            continue
        hlp = ado.with_suffix(".sthlp")
        if hlp.is_file():
            yield ado, hlp


@pytest.mark.parametrize("ado,hlp", list(_pairs()), ids=lambda p: p.stem if hasattr(p, "stem") else "")
def test_ado_and_its_help_carry_the_same_version(ado, hlp):
    """The one version equality this package enforces."""
    va, vh = _stamp(ado, _ADO_STAMP), _stamp(hlp, _HLP_STAMP)
    if va is None or vh is None:
        pytest.skip(f"{ado.stem}: no parsable stamp on one side")
    if ado.stem in PAIRS_ALLOWED_TO_DIFFER:
        assert va != vh, (
            f"{ado.stem} is declared in PAIRS_ALLOWED_TO_DIFFER but its .ado and "
            f".sthlp now agree ({va}). Remove it from the list -- the exemption "
            f"has served its purpose and an exemption that outlives its exception "
            f"stops being a record and starts being permission."
        )
        return
    assert va == vh, (
        f"{ado.stem}: .ado says {va}, .sthlp says {vh}. A command and its help are "
        f"one artefact; bump them together, or if this pair is a known pre-existing "
        f"divergence add it to PAIRS_ALLOWED_TO_DIFFER."
    )
