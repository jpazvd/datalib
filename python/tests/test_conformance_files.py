"""Shared ``datalib_files`` conformance cases (contract v1, #159).

``tests/cases_files.csv`` pins the file NAMES one section of a vintage lists,
spelled as stored, with ``pattern`` matched case-insensitively and provenance
sidecars never listed. R and Stata assert the same rows. The Stata leg used to
return every name lowercased on Windows (``: dir`` without ``respectcase``),
which no shared case caught because none compared file names.

The contract pins the value set, not the container: Python returns paths, R a
data frame, Stata a quoted list in ``r(files)``. Each leg normalises to the
file names, sorted, separated by one space. A file in a sub-folder of doc or
programs (#242) is named by its path relative to the section, ``/`` between
parts (``Reports/report.txt``), which is what R's ``file`` column and Stata's
``r(files)`` hold; for a flat section that is the file name.
"""

from __future__ import annotations

import pytest

import datalib as dl
from datalib.catalog import SECTIONS

from conftest import read_cases

CASES = read_cases("cases_files.csv")


def _opt(value: str) -> str | None:
    return value or None


@pytest.mark.parametrize("case", CASES, ids=[c["case_id"] for c in CASES])
def test_files_case(case, fixture_root) -> None:
    got = dl.files(
        case["country"],
        case["year"],
        case["survey"],
        section=case["section"],
        kind=_opt(case["kind"]),
        collection=_opt(case["collection"]),
        pattern=case["pattern"] or "*",
        root=fixture_root,
    )
    base = dl.resolve(
        case["country"],
        case["year"],
        case["survey"],
        kind=_opt(case["kind"]),
        collection=_opt(case["collection"]),
        root=fixture_root,
    ).vintage_dir.joinpath(*SECTIONS[case["section"]])
    names = " ".join(sorted(p.relative_to(base).as_posix() for p in got))
    assert names == case["expect_values"], (
        f"{case['case_id']}: expected {case['expect_values']!r}, got {names!r}"
    )


def test_cases_keep_the_case_checks() -> None:
    """A corpus that stops testing case is worse than none: keep a mixed-case
    name, an upper-case pattern and a lower-case pattern."""
    assert any(c["expect_values"] != c["expect_values"].lower() for c in CASES)
    assert any(any(ch.isupper() for ch in c["pattern"]) for c in CASES)
    assert any(any(ch.islower() for ch in c["pattern"]) for c in CASES)
