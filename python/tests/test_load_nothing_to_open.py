"""#245: a load that finds nothing to open says what the vintage holds.

It names the call that opens a file no module opens. The same cases and the
same sentences as Stata's LD-12 to LD-17 (qa/test_loaddefaults.do) and R's
test-load-nothing-to-open.R; only the call in the hint is Python's own.
"""
from __future__ import annotations

import shutil
from pathlib import Path

import pytest

pd = pytest.importorskip("pandas")

import datalib as dl  # noqa: E402
from datalib.errors import FileNotFoundInLibrary  # noqa: E402

S15 = "XAA_2015_XHS_v01_M"
FIVE = ("It holds 5 .dta files: AFHR70FL.DTA, Zeta.dta, alpha.dta, my file.dta, "
        "producer_file.dta.")
HINT = (f"To open a file not named {S15}_<module>.dta, give its name: "
        'filename="AFHR70FL.DTA"')


@pytest.fixture
def root(tmp_path: Path) -> Path:
    """A scratch library: each vintage's Data/Stata holds copies of one small
    .dta under the names given, plus what must not be listed."""
    src = tmp_path / "src.dta"
    pd.DataFrame({"x": [1, 2, 3]}).to_stata(src, write_index=False)
    lib = tmp_path / "lib"

    def fill(folder: str, names) -> Path:
        d = lib / "XAA" / folder.split("_v01_M")[0] / folder / "Data" / "Stata"
        d.mkdir(parents=True)
        for n in names:
            shutil.copyfile(src, d / n)
        return d

    d15 = fill(S15, ["AFHR70FL.DTA", "Zeta.dta", "alpha.dta", "my file.dta",
                     "producer_file.dta", ".hidden.dta"])
    (d15 / "notes.txt").write_text("not data\n")
    (d15 / "sub.dta").mkdir()
    fill("XAA_2016_XHS_v01_M", ["XAA_2016_XHS_v01_M_hh.dta"])
    fill("XAA_2018_XHS_v01_M",
         [f"XAA_2018_XHS_v01_M_m{j:02d}.dta" for j in range(1, 12)] + ["zz_other.dta"])
    (fill("XAA_2019_XHS_v01_M", []) / "notes.txt").write_text("not data\n")
    fill("XAA_2017_XHS_v01_M_v01_A_IPUMS", ["producer.dta"])
    fill("XAA_2020_XHS_v01_M", ["XAA_2020_XHS_v01_M.dta"])
    return lib


def _lines(root: Path, year: int, **kw) -> list[str]:
    with pytest.raises(FileNotFoundInLibrary) as ei:
        dl.load("XAA", year, "XHS", master_version=1, root=root, verbose=False, **kw)
    return str(ei.value).split("\n  ")


def test_no_module_asked_for_lists_the_files_and_names_filename(root) -> None:
    lines = _lines(root, 2015)
    assert len(lines) == 3
    assert lines[0].startswith(f"No data for {S15} available: ")
    assert lines[0].endswith(f" holds neither {S15}.dta nor any {S15}_<module>.dta.")
    assert lines[1:] == [FIVE, HINT]


def test_a_module_that_is_not_there_gets_the_same_listing(root) -> None:
    lines = _lines(root, 2015, modules="producer_file")
    assert len(lines) == 3
    assert lines[0].startswith(f"File {S15}_producer_file.dta not found under ")
    assert lines[1:] == [FIVE, HINT]


def test_the_call_the_hint_names_opens_the_file(root) -> None:
    df = dl.load("XAA", 2015, "XHS", master_version=1, root=root, verbose=False,
                 filename="AFHR70FL.DTA")
    assert len(df) == 3


def test_one_module_file_not_the_one_asked_for_has_no_hint(root) -> None:
    lines = _lines(root, 2016, modules="hl")
    assert lines[1:] == ["It holds 1 .dta file: XAA_2016_XHS_v01_M_hh.dta."]


def test_ten_are_named_then_and_n_more_and_the_hint_may_name_an_eleventh(root) -> None:
    lines = _lines(root, 2018, modules="zz")
    ten = ", ".join(f"XAA_2018_XHS_v01_M_m{j:02d}.dta" for j in range(1, 11))
    assert lines[1:] == [
        f"It holds 12 .dta files: {ten}, and 2 more.",
        "To open a file not named XAA_2018_XHS_v01_M_<module>.dta, give its name: "
        'filename="zz_other.dta"',
    ]


def test_a_data_stata_with_no_dta_at_all_says_so(root) -> None:
    assert _lines(root, 2019)[1:] == ["It holds no .dta files."]


def test_an_ipums_adaptation_gives_the_registry_line_then_the_listing(root) -> None:
    stem = "XAA_2017_XHS_v01_M_v01_A_IPUMS"
    tail = ["It holds 1 .dta file: producer.dta.",
            f"To open a file not named {stem}_<module>.dta, give its name: "
            'filename="producer.dta"']
    kw = {"collection": "IPUMS", "adaptation_version": 1}
    lines = _lines(root, 2017, **kw)
    assert lines[0].startswith(
        "No module the IPUMS registry loads by default (hh hl) is in this vintage")
    assert lines[1:] == tail
    lines = _lines(root, 2017, modules="hl", **kw)
    assert lines[0].startswith(f"File {stem}_hl.dta not found under ")
    assert lines[1:] == tail


def test_a_vintage_holding_only_its_stem_file_still_loads(root) -> None:
    # #201: the one <stem>.dta is the vintage's data, with no listing.
    df = dl.load("XAA", 2020, "XHS", master_version=1, root=root, verbose=False)
    assert len(df) == 3
    assert df.attrs["datalib"]["files"] == ["XAA_2020_XHS_v01_M.dta"]
