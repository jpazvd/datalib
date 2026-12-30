import os
import sys

import pandas as pd
import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))
import datalib
from datalib import taxonomy as tx


def test_survey_id_uppercases_and_pads():
    assert tx.survey_id("bra", 2019, "mics") == "BRA_2019_MICS"


def test_version_name_master_vs_harmonized():
    assert tx.version_name("BRA", 2023, "SAEB") == "BRA_2023_SAEB_v01_M"
    assert tx.version_name("BRA", 2023, "SAEB", collection="gmd") == \
        "BRA_2023_SAEB_v01_M_v01_A_GMD"


def test_parse_id():
    h = tx.parse_id("BRA_2023_SAEB_v01_M_v01_A_GMD")
    assert h["harmonized"] and h["clct"] == "GMD" and h["kind"] == "harmonized"
    assert tx.parse_id("BRA_2023_SAEB_v01_M")["kind"] == "master"
    assert tx.parse_id("not_an_id") is None


def test_put_get_check_roundtrip(tmp_path):
    root = str(tmp_path)
    df = pd.DataFrame({"id": [1, 2, 3], "x": [10, 20, 30]})
    path = datalib.put(df, country="BRA", year=2023, survey="SAEB", root=root)
    assert os.path.isfile(path)
    got = datalib.get(country="BRA", year=2023, survey="SAEB", root=root)
    # get() is the contract loader now: the data comes back unmutated, plus the
    # ctrycode/year provenance columns contract v1 adds when they are absent.
    assert list(got.columns) == ["id", "x", "ctrycode", "year"] and len(got) == 3
    assert got.attrs["datalib"]["idno"] == "BRA_2023_SAEB_v01_M"
    assert datalib.check(root=root) == []


def test_master_is_immutable(tmp_path):
    root = str(tmp_path)
    df = pd.DataFrame({"id": [1]})
    datalib.put(df, country="BRA", year=2023, survey="SAEB", root=root)
    with pytest.raises(FileExistsError):
        datalib.put(df, country="BRA", year=2023, survey="SAEB", root=root)


# put's refusals carry the taxonomy's classes (2.4.0, config/error_taxonomy.csv).
# Each also inherits what put raised before, so the test above still holds.

def test_put_refuses_an_archived_file_with_target_exists(tmp_path):
    root = str(tmp_path)
    df = pd.DataFrame({"id": [1]})
    datalib.put(df, country="BRA", year=2023, survey="SAEB", root=root)
    with pytest.raises(datalib.TargetExists) as ei:
        datalib.put(df, country="BRA", year=2023, survey="SAEB", root=root)
    assert isinstance(ei.value, datalib.DatalibError) and isinstance(ei.value, FileExistsError)
    assert "already archived" in str(ei.value)


def test_put_over_a_read_only_file_is_file_unreadable(tmp_path):
    # Without the check, pyreadstat ends the interpreter here (exit 127), and
    # the test run with it.
    import stat
    root = str(tmp_path)
    df = pd.DataFrame({"id": [1]})
    path = datalib.put(df, country="BRA", year=2023, survey="SAEB", root=root)
    os.chmod(path, stat.S_IREAD)
    try:
        with pytest.raises(datalib.FileUnreadable) as ei:
            datalib.put(df, country="BRA", year=2023, survey="SAEB", root=root,
                        overwrite=True)
        assert isinstance(ei.value, OSError) and "read-only" in str(ei.value)
    finally:
        os.chmod(path, stat.S_IREAD | stat.S_IWRITE)


def test_put_where_a_folder_cannot_be_made_is_file_unreadable(tmp_path):
    # A file stands where the survey folder goes, so no vintage folder can be made.
    (tmp_path / "BRA").mkdir()
    (tmp_path / "BRA" / "BRA_2023_SAEB").write_text("not a folder")
    with pytest.raises(datalib.FileUnreadable) as ei:
        datalib.put(pd.DataFrame({"id": [1]}), country="BRA", year=2023,
                    survey="SAEB", root=str(tmp_path))
    assert "cannot create the vintage folder" in str(ei.value)


def test_strict_put_into_a_nonconformant_tree_is_conformance_error(tmp_path):
    # A stray folder whose name is not an IHSN version sits in the survey folder.
    (tmp_path / "BRA" / "BRA_2023_SAEB" / "notes").mkdir(parents=True)
    with pytest.raises(datalib.ConformanceError) as ei:
        datalib.put(pd.DataFrame({"id": [1]}), country="BRA", year=2023,
                    survey="SAEB", root=str(tmp_path))
    assert isinstance(ei.value, RuntimeError) and "notes" in str(ei.value)


def test_harmonized_separate_from_master(tmp_path):
    root = str(tmp_path)
    df = pd.DataFrame({"id": [1, 2]})
    m = datalib.put(df, country="BRA", year=2023, survey="SAEB", root=root)
    h = datalib.put(df, country="BRA", year=2023, survey="SAEB",
                    collection="GMD", module="adult", root=root)
    assert "_M_v01_A_GMD" in h and "_M_v01_A_GMD" not in os.path.basename(m)
    assert datalib.check(root=root) == []
