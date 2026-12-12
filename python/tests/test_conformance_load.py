"""Golden load cases (shared tests/cases_load.csv) — must pass unmodified.

Row counts pin the merge semantics (person 1:1 outer chain, then hh m:1
outer keeping unmatched hh rows); the expect_windex8 column pins the
no-mutation contract (windex5 == 8 must SURVIVE loading — the pre-contract
Stata loader silently recoded it to missing).

Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6),
python/tests/test_conformance_load.py; the cases run unmodified. The only
change: pandas is skipped-if-absent rather than imported, so the rest of the
suite runs where pandas is not installed.
"""

from __future__ import annotations

import pytest

pd = pytest.importorskip("pandas")

from conftest import read_cases

import datalib as dl
from datalib.errors import InvalidArgumentError, NotFoundError

CASES = read_cases("cases_load.csv")


def _counts(result) -> tuple[int, int]:
    """(row count, windex5==8 count) over a DataFrame or a module dict."""
    frames = list(result.values()) if isinstance(result, dict) else [result]
    n = sum(len(df) for df in frames)
    w8 = sum(
        int((df["windex5"] == 8).sum())
        for df in frames
        if "windex5" in df.columns
    )
    return n, w8


@pytest.mark.parametrize("case", CASES, ids=[c["case_id"] for c in CASES])
def test_load_case(case: dict[str, str], fixture_root) -> None:
    kwargs = dict(
        country=case["country"],
        year=case["year"] or None,
        survey=case["survey"] or None,
        kind=case["kind"] or "adaptation",
        collection=case["collection"] or None,
        modules=case["modules"].split() or None,
        master_version=case["master_version"] or None,
        merge=not case["nomerge"],
        root=fixture_root,
    )
    if case["expect_error"]:
        with pytest.raises((InvalidArgumentError, NotFoundError)):
            dl.load(**kwargs)
        return

    result = dl.load(**kwargs)
    if case["nomerge"]:
        assert isinstance(result, dict)
    else:
        assert isinstance(result, pd.DataFrame)

    n, w8 = _counts(result)
    assert n == int(case["expect_n"]), f"row count for {case['case_id']}"
    if case["expect_windex8"]:
        assert w8 == int(case["expect_windex8"]), (
            f"windex5==8 count for {case['case_id']} (no-mutation contract)"
        )

    # provenance columns are always present after load
    frames = list(result.values()) if isinstance(result, dict) else [result]
    for df in frames:
        assert "ctrycode" in df.columns
        assert "year" in df.columns
        assert (df["ctrycode"] == case["country"].upper()).all()


# v1.14.1, registry contract 2: module omitted on an undeclared adaptation of a
# registered collection loads the registry's DEFAULT modules the vintage has
# (IPUMS: hh hl), names the absent ones in one note and the vintage's other
# registry modules in a second -- the same words as _dtlb_load.ado
# (qa/test_conformance.do CONF-D) and R/R/load_engine.R (test-conformance-load.R).
IPUMS = "ZWE_2019_MICS_v02_M_v01_A_IPUMS"
EXTRA_NOTE_IPUMS = (
    "note: the IPUMS default is hh hl; this vintage also has ch wm bh, "
    "loaded only when you name them."
)
SERIAL_NOTE_IPUMS = (
    "note: serial is a record counter (each IPUMS file numbers its own rows), "
    "not an identifier: never join on it. IPUMS households are identified by "
    "sample cluster hhno."
)
REGISTRY_NOTE_IPUMS = (
    "note: the IPUMS registry loads 2 modules by default; this vintage has 1 "
    "(hh). Not found: hl."
)


def _ipums(fixture_root, **kw):
    return dl.load(country="ZWE", year=2019, survey="MICS", kind="adaptation",
                   collection="IPUMS", root=fixture_root, **kw)


def _bad_refs(df, a: str, b: str) -> int:
    """Rows where two module refs are both present and differ: a wrong pairing."""
    both = df[a].notna() & df[b].notna()
    return int((df.loc[both, a] != df.loc[both, b]).sum())


def _lib_with(fixture_root, tmp_path, modules):
    """A copy of the fixture library whose IPUMS vintage holds only `modules`."""
    import shutil

    lib = tmp_path / "lib"
    shutil.copytree(fixture_root, lib)
    sdir = lib / "ZWE" / "ZWE_2019_MICS" / IPUMS / "Data" / "Stata"
    for f in sdir.glob(f"{IPUMS}_*.dta"):
        if f.stem[len(IPUMS) + 1:] not in modules:
            f.unlink()
    return lib


def test_registry_default_ipums_loads_hh_hl_and_names_the_rest(fixture_root, capsys) -> None:
    df = _ipums(fixture_root)
    err = [line.strip() for line in capsys.readouterr().err.splitlines()]
    assert EXTRA_NOTE_IPUMS in err
    assert SERIAL_NOTE_IPUMS in err
    assert len(df) == 7
    info = df.attrs["datalib"]
    assert info["modules"] == "hh hl"
    assert info["mergeplan"] == "hl <- hh"
    assert info["mergespec_source"] == "registry"
    assert "line_number" in df.columns and "lineno" not in df.columns
    assert _bad_refs(df, "hl_ref", "hh_ref") == 0


def test_registry_default_full_hlt_prints_no_note(fixture_root, capsys) -> None:
    df = dl.load(country="ZWE", year=2019, survey="MICS", kind="adaptation",
                 collection="HLT", root=fixture_root)
    err = capsys.readouterr().err
    assert "registry loads" not in err and "default is" not in err
    assert "record counter" not in err
    assert len(df) == 6


def test_registry_default_explicit_missing_module_still_errors(fixture_root) -> None:
    with pytest.raises(NotFoundError):
        _ipums(fixture_root, modules=["hh", "fs"])


def test_registry_default_absent_default_module_is_named(fixture_root, tmp_path, capsys) -> None:
    df = _ipums(_lib_with(fixture_root, tmp_path, {"hh"}))
    assert REGISTRY_NOTE_IPUMS in [line.strip() for line in capsys.readouterr().err.splitlines()]
    assert len(df) == 3


def test_registry_default_no_default_module_present(fixture_root, tmp_path) -> None:
    with pytest.raises(NotFoundError, match=r"No module the IPUMS registry loads by default \(hh hl\)"):
        _ipums(_lib_with(fixture_root, tmp_path, {"wm"}))


def test_registry_default_note_silenced_by_verbose_false(fixture_root, capsys) -> None:
    df = _ipums(fixture_root, verbose=False)
    assert capsys.readouterr().err == ""
    assert len(df) == 7


# Registry contract 2, the IPUMS join (qa/test_conformance.do CONF-I): the keys
# verified on the real deposits, the serial trap, and the birth level.
def test_ipums_fixture_serial_is_a_trap(fixture_root) -> None:
    """Joined on (sample serial) -- unique in every file -- ch lands on other
    households: the fixture would catch a registry keyed on serial."""
    from datalib.io import read_dta

    sdir = fixture_root / "ZWE" / "ZWE_2019_MICS" / IPUMS / "Data" / "Stata"
    ch, _ = read_dta(sdir / f"{IPUMS}_ch.dta")
    hh, _ = read_dta(sdir / f"{IPUMS}_hh.dta")
    wrong = ch.merge(hh, on=["sample", "serial"], how="inner")
    assert len(wrong) == len(ch) > 0
    assert _bad_refs(wrong, "ch_ref", "hh_ref") == len(wrong)


def test_ipums_children_join_their_own_household(fixture_root) -> None:
    df = _ipums(fixture_root, modules=["hh", "ch"], verbose=False)
    assert len(df) == 3  # 2 children + household A, which has none (outer)
    assert _bad_refs(df, "ch_ref", "hh_ref") == 0
    assert "linemc" in df.columns and "linech" not in df.columns


def test_ipums_person_modules_chain_on_the_person_keys(fixture_root) -> None:
    df = _ipums(fixture_root, modules=["hh", "hl", "ch", "wm"], verbose=False)
    assert len(df) == 7
    for ref in ("ch_ref", "wm_ref", "hh_ref"):
        assert _bad_refs(df, "hl_ref", ref) == 0


def test_ipums_births_alone(fixture_root) -> None:
    df = _ipums(fixture_root, modules=["bh"], verbose=False)
    assert len(df) == 4
    assert {"line_number", "linenobh"} <= set(df.columns)
    assert "linewm" not in df.columns


def test_ipums_births_with_the_household(fixture_root) -> None:
    df = _ipums(fixture_root, modules=["hh", "bh"], verbose=False)
    assert len(df) == 5  # 4 births + household B, which has none (outer)
    assert df.attrs["datalib"]["mergeplan"] == "bh <- hh"
    assert _bad_refs(df, "bh_ref", "hh_ref") == 0


def test_ipums_births_with_a_person_module_are_refused(fixture_root) -> None:
    with pytest.raises(InvalidArgumentError, match=r"bh is one row per birth"):
        _ipums(fixture_root, modules=["wm", "bh"], verbose=False)


# The adaptation menu on a master load (2.0.1). The fixture's ZWE 2019 MICS
# holds an HLT v01 and an IPUMS v01 on master v02: Stata used to print that
# menu as "v01 v01". Every leg now names each adaptation with its collection
# and master, in the same words (qa/test_det.do DET-09k; R test below).
MENU_ZWE = ("Adaptation vintages available: HLT v01 (master v02), "
            "IPUMS v01 (master v02).")


def test_master_load_names_each_adaptation(fixture_root, capsys) -> None:
    df = dl.load(country="ZWE", year=2019, survey="MICS", kind="master",
                 root=fixture_root)
    err = [line.strip() for line in capsys.readouterr().err.splitlines()]
    assert MENU_ZWE in err
    assert df.attrs["datalib"]["adaptationvintages"] == "v01"
