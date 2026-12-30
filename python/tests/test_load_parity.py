"""Where datalib_load / datalib.get follow THIS repository's Stata loader.

The golden cases (test_conformance_load.py) pin the contract on upstream's
fixture. These pin _dtlb_load.ado's user experience -- the latest-vintage
announcement, the working vintage, the adaptation fallback, the
self-describing join of _dtlb_mergeplan.ado -- on this repository's own demo
library (qa/fixtures/library) and on scratch copies of the contract fixture.
"""

from __future__ import annotations

import shutil
from pathlib import Path

import pytest

pd = pytest.importorskip("pandas")

import datalib as dl  # noqa: E402
from datalib.errors import (FileNotFoundInLibrary, InvalidArgumentError,  # noqa: E402
                            MergeKeyError, VintageNotFound)

DEMO = Path(__file__).resolve().parents[2] / "qa" / "fixtures" / "library"


# ------------------------------------------------------------- announcements


def test_latest_vintage_is_chosen_and_announced(capsys) -> None:
    df = dl.get("XAA", 2015, "XHS", module="household", root=DEMO)
    err = capsys.readouterr().err
    assert "Loading the latest master vintage: v02" in err
    assert "Master vintages available for XAA 2015 XHS: v01 v02 -- loaded v02." in err
    prov = df.attrs["datalib"]
    assert (prov["vintage"], prov["vintage_source"]) == ("v02", "latest")
    assert prov["idno"] == "XAA_2015_XHS_v02_M"
    assert prov["mastervintages"] == "v01 v02"


def test_an_explicit_vintage_is_not_announced(capsys) -> None:
    df = dl.get("XAA", 2015, "XHS", module="household", vm="v01", root=DEMO)
    assert "latest" not in capsys.readouterr().err
    assert df.attrs["datalib"]["vintage_source"] == "explicit"


def test_contract_verb_names_its_own_parameter(capsys) -> None:
    dl.datalib_load("XAA", 2015, "XHS", modules="household", root=DEMO)
    assert "master_version=NN" in capsys.readouterr().err


# ------------------------------------------------------------- provenance


def test_the_data_names_its_library(tmp_path) -> None:
    """2.4.0: the root, the vintage folder relative to it and the marker's id,
    as Stata's datalib_root / datalib_relpath / datalib_library_id chars
    (DET-10j2, DET-10j3)."""
    df = dl.get("XAA", 2015, "XHS", module="household", vm="v01", root=DEMO)
    prov = df.attrs["datalib"]
    assert prov["relpath"] == "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
    assert Path(prov["source"]) == Path(prov["root"]) / prov["relpath"]
    assert Path(prov["root"]) == DEMO
    assert prov["library_id"] == ""  # the committed marker carries none

    lib = tmp_path / "lib"
    shutil.copytree(DEMO, lib, ignore=shutil.ignore_patterns("catalog.*", "scans.csv"))
    marker = lib / ".datalib" / "marker"
    marker.write_text(marker.read_text(encoding="utf-8")
                      + 'id: "4c1d2e3f-0000-4000-8000-00000000f240"\n', encoding="utf-8")
    parts = dl.datalib_load("XAA", 2015, "XHS", master_version=1, merge=False,
                            root=lib, verbose=False)
    for df in parts.values():
        prov = df.attrs["datalib"]
        assert prov["library_id"] == "4c1d2e3f-0000-4000-8000-00000000f240"
        assert prov["relpath"] == "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
        assert Path(prov["root"]) == lib


# ------------------------------------------------------- self-describing join


def test_default_joins_every_module_onto_the_finest(capsys) -> None:
    df = dl.get("XAA", 2015, "XHS", root=DEMO)
    prov = df.attrs["datalib"]
    assert len(df) == 400  # one row per person, as Stata's demo (N=400)
    assert prov["mergeplan"] == "roster <- household"
    assert "joining modules" in capsys.readouterr().err


def test_yaml_declaration_is_read_when_present() -> None:
    df = dl.get("XAA", 2015, "XHS", module="roster household", vm=1, root=DEMO)
    assert df.attrs["datalib"]["mergespec_source"] == "yaml"


def test_dta_characteristics_are_read_when_no_yaml() -> None:
    """v02 carries no datalib.yaml; its files carry datalib_* chars."""
    df = dl.get("XAA", 2015, "XHS", module="roster household", vm=2, root=DEMO)
    assert df.attrs["datalib"]["mergespec_source"] == "char"


def test_two_leaves_are_refused_not_multiplied() -> None:
    with pytest.raises(InvalidArgumentError, match="finest level of their own branch"):
        dl.get("XAA", 2021, "XSA", root=DEMO)
    with pytest.raises(InvalidArgumentError, match="many-to-many"):
        dl.get("XAA", 2021, "XSA", module="teacher student", root=DEMO)


def test_a_chain_joins_through_skipped_levels() -> None:
    df = dl.get("XAA", 2021, "XSA", module="school student", root=DEMO)
    assert len(df) == 900
    assert df.attrs["datalib"]["mergeplan"] == "student <- school"


def test_front_door_nomerge_loads_the_base_alone_and_says_so(capsys) -> None:
    """_dtlb_load.ado: nomerge is the finest module alone, ancestors named."""
    df = dl.get("XAA", 2015, "XHS", nomerge=True, root=DEMO)
    assert len(df) == 400 and "hh_size" not in df.columns  # roster, not joined
    assert df.attrs["datalib"]["base"] == "roster"
    err = capsys.readouterr().err
    assert ("note: nomerge -- loaded roster alone. Not joined: household. Load one "
            "of those instead with module=, or drop nomerge to have them joined "
            "onto roster.") in err


def test_front_door_nomerge_refuses_what_the_join_refuses() -> None:
    """Stata runs the planner to find the base, so many-to-many still stops."""
    with pytest.raises(InvalidArgumentError, match="many-to-many"):
        dl.get("XAA", 2021, "XSA", module="teacher student", nomerge=True, root=DEMO)


def test_contract_merge_false_returns_every_module() -> None:
    out = dl.datalib_load("XAA", 2021, "XSA", modules="teacher student",
                          merge=False, root=DEMO)
    assert set(out) == {"teacher", "student"}
    assert all("ctrycode" in df.columns for df in out.values())


def test_undeclared_modules_are_not_row_order_merged(tmp_path, fixture_root) -> None:
    """The legacy `merge using` is not ported: no keys, no join."""
    lib = tmp_path / "lib"
    shutil.copytree(fixture_root / "BRA", lib / "BRA")
    stata = lib / "BRA" / "BRA_2015_PNAD" / "BRA_2015_PNAD_v10_M" / "Data" / "Stata"
    for m in ("persons", "visits"):
        shutil.copy(stata / "BRA_2015_PNAD_v10_M_household.dta",
                    stata / f"BRA_2015_PNAD_v10_M_{m}.dta")
    with pytest.raises(InvalidArgumentError, match="declare no structure"):
        dl.datalib_load("BRA", 2015, "PNAD", modules=["persons", "visits"], root=lib)
    out = dl.datalib_load("BRA", 2015, "PNAD", modules=["persons", "visits"],
                          merge=False, root=lib)
    assert set(out) == {"persons", "visits"}


# ----------------------------------------------------- vintage edge cases


def _copy(fixture_root: Path, tmp_path: Path) -> Path:
    lib = tmp_path / "lib"
    shutil.copytree(fixture_root, lib)
    return lib


def test_working_vintage_wins_the_default_loudly(tmp_path, fixture_root, capsys) -> None:
    lib = _copy(fixture_root, tmp_path)
    svy = lib / "BRA" / "BRA_2015_PNAD"
    wrk = svy / "BRA_2015_PNAD_vWRK_M"
    shutil.copytree(svy / "BRA_2015_PNAD_v10_M", wrk)
    stata = wrk / "Data" / "Stata"
    (stata / "BRA_2015_PNAD_v10_M_household.dta").rename(
        stata / "BRA_2015_PNAD_vWRK_M_household.dta")
    df = dl.get("BRA", 2015, "PNAD", module="household", nomerge=True, root=lib)
    assert "WORKING vintage (vWRK)" in capsys.readouterr().err
    assert df.attrs["datalib"]["vintage_source"] == "wrk-default"
    # an explicit vintage is a reproducibility claim: vWRK does not override it
    df = dl.get("BRA", 2015, "PNAD", module="household", vm=9, nomerge=True, root=lib)
    assert df.attrs["datalib"]["idno"] == "BRA_2015_PNAD_v09_M"
    # and wrk asks for it by name
    df = dl.get("BRA", 2015, "PNAD", module="household", wrk=True, nomerge=True, root=lib)
    assert df.attrs["datalib"]["vintage_source"] == "wrk-forced"


def test_wrk_without_a_working_vintage_is_not_found(fixture_root) -> None:
    with pytest.raises(VintageNotFound, match="No working vintage"):
        dl.get("BRA", 2015, "PNAD", module="household", wrk=True, root=fixture_root)


def test_sole_adaptation_is_loaded_when_there_is_no_master(tmp_path, fixture_root, capsys) -> None:
    lib = _copy(fixture_root, tmp_path)
    shutil.rmtree(lib / "KEN" / "KEN_2014_DHS" / "KEN_2014_DHS_v01_M")
    df = dl.get("KEN", 2014, "DHS", module="household", root=lib)
    err = capsys.readouterr().err
    assert "loading the HLT adaptation instead" in err
    assert (df.attrs["datalib"]["kind"], df.attrs["datalib"]["collection"]) == ("adaptation", "HLT")
    # master=True: "a master or nothing"
    with pytest.raises(VintageNotFound, match="master was asked for explicitly"):
        dl.get("KEN", 2014, "DHS", module="household", master=True, root=lib)


def test_several_adaptations_and_no_master_is_ambiguous(tmp_path, fixture_root) -> None:
    lib = _copy(fixture_root, tmp_path)
    svy = lib / "ZWE" / "ZWE_2019_MICS"
    for d in ("ZWE_2019_MICS_v01_M", "ZWE_2019_MICS_v02_M"):
        shutil.rmtree(svy / d)
    with pytest.raises(InvalidArgumentError, match="no latest among them"):
        dl.get("ZWE", 2019, "MICS", root=lib)


def test_missing_adaptation_names_what_exists() -> None:
    with pytest.raises(VintageNotFound, match="v01 of master v01"):
        dl.get("XAA", 2015, "XHS", collection="HCL", root=DEMO)
    df = dl.get("XAA", 2015, "XHS", collection="hcl", vm=1, module="household", root=DEMO)
    assert df.attrs["datalib"]["idno"] == "XAA_2015_XHS_v01_M_v01_A_HCL"


# ------------------------------------------------------------- front door


def test_front_door_needs_a_full_specification() -> None:
    with pytest.raises(InvalidArgumentError, match="year is missing"):
        dl.get("XAA", None, "XHS", root=DEMO)
    df = dl.get("QMA", None, None, latest=True, module="household", root=DEMO)
    assert df.attrs["datalib"]["year"] == 2014


def test_master_and_collection_contradict(fixture_root) -> None:
    with pytest.raises(InvalidArgumentError, match="Name one"):
        dl.get("ZWE", 2019, "MICS", master=True, collection="HLT", root=fixture_root)


def test_filename_reads_one_file_directly(fixture_root) -> None:
    df = dl.get("ZWE", 2019, "MICS", collection="IPUMS",
                filename="ZWE_2019_MICS_v02_M_v01_A_IPUMS_wm.dta", root=fixture_root)
    assert len(df) == 2
    with pytest.raises(FileNotFoundInLibrary):
        dl.get("ZWE", 2019, "MICS", filename="nope.dta", root=fixture_root)


def test_loaders_never_mutate_values(fixture_root) -> None:
    """_dtlb_load's legacy `recode windex5 8=.` is deliberately not ported."""
    df = dl.get("ZWE", 2019, "MICS", collection="HLT", module="household", root=fixture_root)
    assert int((df["windex5"] == 8).sum()) == 1


def test_a_declared_key_that_does_not_identify_rows_is_refused(tmp_path) -> None:
    lib = tmp_path / "lib"
    shutil.copytree(DEMO / "QMA", lib / "QMA")
    yml = lib / "QMA" / "QMA_2014_XLF" / "QMA_2014_XLF_v01_M" / "datalib.yaml"
    yml.write_text(yml.read_text(encoding="utf-8").replace("keys: hhid pid", "keys: hhid"),
                   encoding="utf-8")
    with pytest.raises(MergeKeyError, match="do not identify rows uniquely"):
        dl.get("QMA", 2014, "XLF", root=lib)


def test_verbose_false_silences_without_changing_the_result(capsys) -> None:
    """datalib_load(verbose=False) is Stata's `quietly datalib_load`."""
    loud = dl.datalib_load("XAA", 2015, "XHS", root=DEMO)
    assert "Loading the latest master vintage" in capsys.readouterr().err
    hush = dl.datalib_load("XAA", 2015, "XHS", root=DEMO, verbose=False)
    assert capsys.readouterr().err == ""
    assert loud.shape == hush.shape
    assert hush.attrs["datalib"]["vintage_source"] == "latest"


def test_nowarning_drops_the_join_report_and_nothing_else(capsys) -> None:
    """Stata's nowarning gates _dtlb_mergeplan's table, not the announcements."""
    dl.get("XAA", 2015, "XHS", root=DEMO, nowarning=True)
    err = capsys.readouterr().err
    assert "joining modules" not in err
    assert "Loading the latest master vintage" in err


# ------------------------------------------- a vintage deposited without a module


def test_a_moduleless_vintage_loads_its_one_file(tmp_path) -> None:
    # put() with no module writes <stem>.dta. This leg always read it; the
    # R and Stata legs did not (#201), so all three now pin it (LD-10).
    target = dl.put(pd.DataFrame({"hhid": [1, 2, 3, 4], "poor": [0, 1, 1, 0]}),
                    country="XAA", year=2020, survey="XNM", root=tmp_path, ddi=False)
    assert Path(target).name == "XAA_2020_XNM_v01_M.dta"
    for kw in ({}, {"vm": 1}):
        df = dl.get("XAA", 2020, "XNM", root=tmp_path, **kw)
        assert len(df) == 4
        assert {"hhid", "poor", "ctrycode", "year"} <= set(df.columns)
        assert df.attrs["datalib"]["modules"] == ""


def test_a_vintage_with_no_data_file_is_not_found(tmp_path) -> None:
    # LD-11: an empty Data/Stata is an error in every leg, never an empty frame.
    target = dl.put(pd.DataFrame({"hhid": [1, 2]}),
                    country="XAA", year=2020, survey="XNM", root=tmp_path, ddi=False)
    Path(target).unlink()
    with pytest.raises(FileNotFoundInLibrary):
        dl.get("XAA", 2020, "XNM", root=tmp_path)
