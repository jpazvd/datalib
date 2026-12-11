"""Where the Python discovery verbs follow THIS repository's Stata leg.

The golden cases (test_conformance_*.py) are shared with upstream and pin the
contract. These pin the places where stata/src/d/datalib_<verb>.ado behaves
differently from upstream's Python, which this port follows -- each test names
the .ado it mirrors, so a change to either side has a counterpart to check.
"""

from __future__ import annotations

import shutil

import pytest

import datalib as dl
from datalib.errors import (CountryNotFound, InvalidArgumentError, NotFoundError,
                            SurveyNotFound, VintageNotFound)


def test_missing_root_is_not_found_not_empty(tmp_path) -> None:
    """datalib_countries.ado: rc 601 'datalib library root not found'."""
    with pytest.raises(NotFoundError, match="library root not found"):
        dl.datalib_countries(root=tmp_path / "nowhere")


def test_countries_skip_dot_directories(tmp_path, fixture_root) -> None:
    """datalib_countries.ado skips the .datalib cache: a dot is never ISO3."""
    lib = tmp_path / "lib"
    shutil.copytree(fixture_root, lib)
    # exist_ok: a Stata gate run scans the fixture library and leaves its
    # (git-ignored) .datalib cache there, which copytree then carries along.
    (lib / ".datalib").mkdir(exist_ok=True)
    assert dl.datalib_countries(root=lib) == ["BRA", "KEN", "ZWE"]


def test_surveys_unknown_country_raises(fixture_root) -> None:
    """datalib_surveys.ado exits 198; upstream's Python returns []."""
    with pytest.raises(CountryNotFound):
        dl.datalib_surveys("XXX", root=fixture_root)


def test_surveys_survey_filter_is_exact_suffix(fixture_root) -> None:
    """datalib_surveys.ado's survey() option: `*_<SURVEY>`, never substring."""
    assert dl.datalib_surveys("ken", "mics", root=fixture_root) == ["KEN_2022_MICS"]
    assert dl.datalib_surveys("KEN", "MIC", root=fixture_root) == []


def test_vintages_missing_survey_folder_raises(fixture_root) -> None:
    """datalib_vintages.ado exits 198; upstream's Python returns empty."""
    with pytest.raises(SurveyNotFound):
        dl.datalib_vintages("ZWE", 2020, "MICS", root=fixture_root)


def test_vintages_latest_is_numeric(fixture_root) -> None:
    cat = dl.datalib_vintages("BRA", 2015, "PNAD", root=fixture_root)
    assert cat.masters == (9, 10)
    assert cat.latest_master == 10


def test_adaptations_none_is_an_empty_list(fixture_root) -> None:
    """'no sentinels': an empty list, not an error, not a placeholder."""
    assert dl.datalib_adaptations("BRA", 2015, "PNAD", root=fixture_root) == []


def test_resolve_returns_the_stata_r_names(fixture_root) -> None:
    rp = dl.datalib_resolve("ZWE", 2019, "MICS", root=fixture_root)
    assert rp.vintage_folder == rp.file_stem == "ZWE_2019_MICS_v02_M_v01_A_HLT"
    assert rp.survey_folder == "ZWE_2019_MICS"
    assert (rp.kind, rp.collection) == ("adaptation", "HLT")
    assert (rp.master_version, rp.adaptation_version) == (2, 1)
    assert rp.data_stata == rp.vintage_dir / "Data" / "Stata"


def test_resolve_names_the_defaults_it_applied(fixture_root) -> None:
    """_dtlb_resolve_assumed: a failure says what was supplied for the caller."""
    with pytest.raises(VintageNotFound) as exc:
        dl.datalib_resolve("BRA", 2015, "PNAD", root=fixture_root)
    msg = str(exc.value)
    assert "kind='adaptation' and collection='HLT' were not given" in msg
    assert "kind='master'" in msg


def test_resolve_is_silent_about_defaults_the_caller_typed(fixture_root) -> None:
    with pytest.raises(VintageNotFound) as exc:
        dl.datalib_resolve("BRA", 2015, "PNAD", kind="adaptation",
                           collection="HLT", root=fixture_root)
    assert "not given" not in str(exc.value)


def test_master_with_collection_is_a_contradiction(fixture_root) -> None:
    with pytest.raises(InvalidArgumentError):
        dl.datalib_resolve("ZWE", 2019, "MICS", kind="master",
                           collection="HLT", root=fixture_root)


@pytest.mark.parametrize("spelling", [2, "2", "02", "v02", "V02"])
def test_vintage_spellings(fixture_root, spelling) -> None:
    rp = dl.datalib_resolve("ZWE", 2019, "MICS", kind="master",
                            master_version=spelling, root=fixture_root)
    assert rp.stem == "ZWE_2019_MICS_v02_M"


def test_files_sections(fixture_root) -> None:
    got = dl.datalib_files("ZWE", 2019, "MICS", collection="IPUMS",
                           pattern="*_WM.DTA", root=fixture_root)
    assert [p.name for p in got] == ["ZWE_2019_MICS_v02_M_v01_A_IPUMS_wm.dta"]
    # a missing section is an empty listing, not an error (KEN_2022_MICS's
    # HLT adaptation has no Doc/ folder in the fixture)
    assert dl.datalib_files("KEN", 2022, "MICS", section="doc", root=fixture_root) == []
    with pytest.raises(InvalidArgumentError):
        dl.datalib_files("ZWE", 2019, "MICS", section="nope", root=fixture_root)


def test_files_hide_provenance_sidecars(fixture_root) -> None:
    """<file>.provenance.json is machinery, never a file of the section."""
    sc = (fixture_root / "ZWE" / "ZWE_2019_MICS"
          / "ZWE_2019_MICS_v02_M_v01_A_HLT" / "Data" / "Stata"
          / "ZWE_2019_MICS_v02_M_v01_A_HLT_household.dta.provenance.json")
    assert sc.is_file()  # the fixture carries one, as the NAS does
    got = dl.datalib_files("ZWE", 2019, "MICS", collection="HLT", root=fixture_root)
    assert len(got) == 4
    assert not any("provenance" in p.name.lower() for p in got)
    assert dl.datalib_files("ZWE", 2019, "MICS", collection="HLT",
                            pattern="*.JSON", root=fixture_root) == []


def test_files_data_dat_section(tmp_path, fixture_root) -> None:
    """data-dat is Data/dat: original fixed-width .dat files (IPUMS MICS)."""
    lib = tmp_path / "lib"
    shutil.copytree(fixture_root, lib)
    d = lib / "ZWE" / "ZWE_2019_MICS" / "ZWE_2019_MICS_v02_M" / "Data" / "dat"
    d.mkdir(parents=True, exist_ok=True)
    for name in ("zw2019a_hh.dat", "zw2019a_hh.dat.provenance.json", "zw2019b_hh.dat"):
        (d / name).write_text("P0001\n", encoding="utf-8")
    rp = dl.datalib_resolve("ZWE", 2019, "MICS", kind="master", root=lib)
    assert rp.data_dat == rp.vintage_dir / "Data" / "dat"
    got = dl.datalib_files("ZWE", 2019, "MICS", kind="master", section="data-dat", root=lib)
    assert sorted(p.name for p in got) == ["zw2019a_hh.dat", "zw2019b_hh.dat"]
    with pytest.raises(InvalidArgumentError, match="data-dat"):
        dl.datalib_files("ZWE", 2019, "MICS", kind="master", section="dat", root=lib)
    # the default resolution is the HLT adaptation, which has no Data/dat
    assert dl.datalib_files("ZWE", 2019, "MICS", section="data-dat", root=lib) == []
    # a master with no Data/dat: an empty listing, not an error
    for f in d.iterdir():
        f.unlink()
    d.rmdir()
    assert dl.datalib_files("ZWE", 2019, "MICS", kind="master", section="data-dat", root=lib) == []


def test_errors_keep_the_pre_contract_builtins() -> None:
    """get() raised bare FileNotFoundError before; those handlers still work."""
    assert issubclass(NotFoundError, FileNotFoundError)
    assert issubclass(InvalidArgumentError, ValueError)


# ---------------------------------------------------------------- receipts


def test_enumerators_print_the_stata_receipt(fixture_root, capsys) -> None:
    """datalib_<verb>.ado wording, on stderr; the return value is unchanged."""
    assert dl.datalib_countries(root=fixture_root) == ["BRA", "KEN", "ZWE"]
    assert f"  3 countries in {fixture_root}" in capsys.readouterr().err

    dl.datalib_surveys("KEN", root=fixture_root)
    err = capsys.readouterr().err
    assert "  KEN: 2 surveys (latest MICS 2022)" in err
    assert '    datalib_vintages("KEN", 2022, "MICS")' in err

    dl.datalib_surveys("KEN", "LSMS", root=fixture_root)
    err = capsys.readouterr().err
    assert f"  KEN holds no survey folders in {fixture_root}" in err
    assert "    datalib_countries()" in err

    dl.datalib_vintages("BRA", 2015, "PNAD", root=fixture_root)
    assert "  BRA_2015_PNAD: 2 masters (latest v10), 0 adaptations" in capsys.readouterr().err

    dl.datalib_adaptations("ZWE", 2019, "MICS", root=fixture_root)
    err = capsys.readouterr().err
    assert "  ZWE_2019_MICS: 2 masters (latest v02), 2 adaptations" in err
    assert "  2 adaptation collections: HLT IPUMS" in err

    dl.datalib_adaptations("BRA", 2015, "PNAD", root=fixture_root)
    assert "  No adaptation collections for this vintage." in capsys.readouterr().err


def test_receipts_are_silenced_by_the_same_switch(fixture_root, capsys) -> None:
    from datalib._console import quiet

    with quiet():
        dl.datalib_countries(root=fixture_root)
    assert capsys.readouterr().err == ""
