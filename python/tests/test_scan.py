"""The catalogue, scanned and saved: datalib.catalog(refresh=True) (2.4.0,
plan phase E2b).

The Python leg of the scan cases of qa/test_catalog.do: TEST 11-15b (a scan
saves the catalogue beside the library, with a sidecar and a scan log, newest
row first, old rows carried by column name), 12 and 12c (a marker left as a
file is not written beside, and a folder that is not a library is not made
one), 12e and 21 (a failed copy is a warning, no copy saved stops), 16c (a
copy of a library shares its cached catalogue, and is told so), 19 (the
package version is recorded) and 20 (an empty walk is not saved over a
catalogue that lists vintages).

What a Python scan writes is held to what the Stata leg wrote for the same
library: STATA_ROWS is qa/fixtures/library/.datalib/catalog.csv as Stata 17
saved it on 2026-12-28 (datalib 2.4.0, qa/test_catalog.do), without its
walk_id column and its carriage returns. Every library is a copy in pytest's
tmp folder, and the home and configuration folders point into it.
"""
from __future__ import annotations

import os
import shutil
from pathlib import Path
from types import SimpleNamespace

import pytest

pd = pytest.importorskip("pandas")

import datalib  # noqa: E402
from datalib import saved, scan  # noqa: E402
from datalib.errors import (FileUnreadable, InvalidArgumentError,  # noqa: E402
                            NotFoundError)

REPO = Path(__file__).resolve().parents[2]
FXLIB = REPO / "qa" / "fixtures" / "library"
FXPORT = REPO / "qa" / "fixtures" / "portable"
FXID = "5e1f7a2c-0b3d-4c6e-9f81-a2b4c6d8e0f1"

STATA_ROWS = [
    "country,year,survey,version,kind,adaptation,aversion,relpath,has_yaml,"
    "producer,license,modules,library",
    "QMA,2014,XLF,v01,master,,,QMA/QMA_2014_XLF/QMA_2014_XLF_v01_M,1,"
    "datalib_makelib,synthetic data - no restrictions,household roster,library",
    "XAA,2015,XHS,v01,adaptation,HCL,v01,"
    "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M_v01_A_HCL,0,,,,library",
    "XAA,2015,XHS,v01,master,,,XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M,1,"
    "datalib_makelib,synthetic data - no restrictions,household roster,library",
    "XAA,2015,XHS,v02,master,,,XAA/XAA_2015_XHS/XAA_2015_XHS_v02_M,0,,,,library",
    "XAA,2021,XSA,v01,master,,,XAA/XAA_2021_XSA/XAA_2021_XSA_v01_M,1,"
    "datalib_makelib,synthetic data - no restrictions,"
    "school classroom teacher student,library",
    "XBB,2019,XHS,v01,master,,,XBB/XBB_2019_XHS/XBB_2019_XHS_v01_M,1,"
    "datalib_makelib,synthetic data - no restrictions,household roster,library",
    "ZZA,2022,XHS,v01,adaptation,HCL,v01,"
    "ZZA/ZZA_2022_XHS/ZZA_2022_XHS_v01_M_v01_A_HCL,0,,,,library",
    "ZZA,2022,XHS,v01,master,,,ZZA/ZZA_2022_XHS/ZZA_2022_XHS_v01_M,1,"
    "datalib_makelib,synthetic data - no restrictions,household roster,library",
]


def fwd(p) -> str:
    return str(p).replace("\\", "/")


# ------------------------------------------------------------------ setup


@pytest.fixture
def env(tmp_path, monkeypatch):
    """A home, a configuration folder and a working folder of the test's own,
    and no root configured anywhere."""
    home = tmp_path / "home"
    cfg = tmp_path / "cfg"
    home.mkdir()
    cfg.mkdir()
    for k in ("DATALIB_ROOT", "DATALIB_CONFIG"):
        monkeypatch.delenv(k, raising=False)
    monkeypatch.setenv("USERPROFILE", str(home))
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("DATALIB_CONFIG_DIR", str(cfg))
    monkeypatch.setenv("USERNAME", "qa")
    monkeypatch.setenv("USER", "qa")
    monkeypatch.chdir(tmp_path)
    saved._UNC_MEMO.clear()
    return SimpleNamespace(tmp=tmp_path, home=home, cfg=cfg,
                           cache=fwd(home) + "/.datalib/catalog_cache")


def fixture_lib(env, name="library") -> Path:
    """A copy of the fixture library (eight vintages, a marker with no id),
    without the catalogue a Stata run of the QA suite leaves beside it."""
    dst = env.tmp / name
    shutil.copytree(FXLIB, dst)
    for f in ("catalog.csv", "catalog.yml", "scans.csv"):
        (dst / ".datalib" / f).unlink(missing_ok=True)
    return dst


@pytest.fixture
def lib(env):
    return fixture_lib(env)


@pytest.fixture
def idlib(env):
    """A copy of the portable fixture library: four vintages, and a marker
    carrying an id, so the per-user copy is keyed by it."""
    dst = env.tmp / "idlib"
    shutil.copytree(FXPORT / "lib", dst)
    return dst


def text(p) -> str:
    return Path(p).read_bytes().decode("utf-8")


def lines(p) -> list[str]:
    return text(p).rstrip("\n").split("\n")


def write(path, body: str) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(body.encode("utf-8"))


def copies(root) -> dict:
    """Where the two copies of root's catalogue are."""
    return saved._cachedirs(fwd(root), saved._libkey(fwd(root))[2])


def refresh(root, capsys=None, **kw):
    df = datalib.catalog(root=str(root), refresh=True, **kw)
    err = capsys.readouterr().err if capsys else ""
    return df, err


# ------------------------------------------------- what is found and saved


def test_scan_saves_the_rows_stata_saves(lib, capsys) -> None:
    """TEST 11 and 13: the catalogue beside the library is Stata's, row for
    row, apart from the walk that made it; the per-user copy is the same
    file; and the result is the catalogue read back."""
    df, err = refresh(lib, capsys)
    d = copies(lib)
    got = lines(d["libcsv"])
    assert [r.rsplit(",", 1)[0] for r in got] == STATA_ROWS
    walk = got[1].rsplit(",", 1)[1]
    assert got[0].endswith(",walk_id") and all(r.endswith("," + walk) for r in got[1:])
    assert Path(d["libcsv"]).read_bytes() == Path(d["loccsv"]).read_bytes()
    assert b"\r" not in Path(d["libcsv"]).read_bytes()
    assert f"8 vintages from {lib}, scanned now" in err
    assert "Warning" not in err and "Note" not in err
    prov = df.attrs["datalib"]
    assert (prov["source"], prov["by"], prov["walk_id"]) == ("scan", "scan", walk)
    back = datalib.catalog(root=str(lib))
    cols = [c for c in back.columns if c != "abspath"]
    pd.testing.assert_frame_equal(df[cols], back[cols])
    assert list(df["abspath"]) == [f"{fwd(lib)}/{r}" for r in df["relpath"]]


def test_the_sidecar_pairs_its_csv(lib) -> None:
    """TEST 16d and 19: the sidecar names the walk every row carries, the
    rows, bytes and SHA-256 of the CSV, and the package that wrote it; and a
    reader takes the pair."""
    datalib.catalog(root=str(lib), refresh=True)
    d = copies(lib)
    for csv in (d["libcsv"], d["loccsv"]):
        yml = csv[:-4] + ".yml"
        sc = saved._sidecar(yml)
        assert sc["format"] == "1" and sc["kind"] == "catalog"
        assert sc["platform"].startswith("Python ")
        assert sc["datalib"] == datalib.__version__
        assert sc["library_root"] == fwd(lib)
        assert sc["walk_complete"] == "true" and sc["walk_n_vintages"] == "8"
        assert sc["file_rows"] == "8"
        assert sc["file_bytes"] == str(os.path.getsize(csv))
        assert sc["file_sha256"] == saved._sha256(csv)
        assert sc["file_columns"] == "[" + ", ".join(f'"{c}"' for c in scan.CAT_COLS) + "]"
        df, ryml, why = saved._readpair(csv, saved._rnorm(lib))
        assert df is not None and (ryml, why) == ("", "")
        assert set(df["walk_id"]) == {sc["walk_id"]}
    assert not list(Path(d["libdir"]).glob("*.tmp"))


def test_the_scan_log_is_newest_first_and_names_what_it_replaced(lib) -> None:
    """TEST 14 and 15: one row per scan, the newest first, under the
    format-3 header; the second scan names the library stamp it replaced."""
    datalib.catalog(root=str(lib), refresh=True)
    d = copies(lib)
    first = lines(d["libinfo"])
    assert first[0] == scan.LOG_HEADER and len(first) == 2
    row = dict(zip(first[0].split(","), first[1].split(",")))
    assert row["user"] == "qa" and row["format"] == "3"
    assert row["platform"].startswith("Python ") and row["n_vintages"] == "8"
    assert row["root"] == fwd(lib) and row["replaces"] == ""
    assert saved._day(row["scanned_at"]) is not None
    # a second scan, a second later at least: stamps are to the second
    import time
    time.sleep(1.1)
    datalib.catalog(root=str(lib), refresh=True)
    second = lines(d["libinfo"])
    assert len(second) == 3 and second[2] == first[1]
    new = dict(zip(second[0].split(","), second[1].split(",")))
    assert new["replaces"] == row["scanned_at"]
    assert lines(d["locinfo"])[1] == second[1]


def test_old_log_rows_keep_their_columns(lib) -> None:
    """TEST 15b (#161): rows under an older header are moved to their
    columns by name, and a format-1 row's Stata version becomes its
    platform."""
    old = ("scanned_at,user,host,os,platform,datalib,format,root,n_vintages,"
           "seconds,root_unc,walk_id,library_id")
    write(lib / ".datalib" / "scans.csv", "\n".join([
        old,
        "2026-12-01T09:00:00,ann,HOST-A,Windows,Stata 17,2.2.0,2,X:/lib,8,0.4,,W1,",
        "2026-11-01T09:00:00,bob,HOST-B,Windows,17,1.15.0,1,8,0.5",
    ]) + "\n")
    datalib.catalog(root=str(lib), refresh=True)
    got = lines(copies(lib)["libinfo"])
    assert got[0] == scan.LOG_HEADER and len(got) == 4
    h = got[0].split(",")
    r2 = dict(zip(h, got[2].split(",")))
    r3 = dict(zip(h, got[3].split(",")))
    assert (r2["user"], r2["walk_id"], r2["replaces"]) == ("ann", "W1", "")
    assert (r3["user"], r3["platform"], r3["n_vintages"], r3["root"]) == \
        ("bob", "Stata 17", "8", "")
    assert dict(zip(h, got[1].split(",")))["replaces"] == "2026-12-01T09:00:00"


def test_the_log_keeps_two_hundred_rows(lib) -> None:
    row = "2026-12-01T09:00:00,ann,HOST-A,Windows,Stata 17,2.2.0,3,X:/lib,8,0.4,,W,,"
    write(lib / ".datalib" / "scans.csv",
          scan.LOG_HEADER + "\n" + "\n".join([row] * 250) + "\n")
    datalib.catalog(root=str(lib), refresh=True)
    assert len(lines(copies(lib)["libinfo"])) == 201


def test_yaml_values_are_read_as_text(tmp_path) -> None:
    """datalib.yaml is read as Stata's yaml reads it: every value is text, a
    list of modules is joined with spaces, and a comment is not a value."""
    y = tmp_path / "datalib.yaml"
    write(y, "producer: yes\nlicense: public # public | restricted\n"
             "modules:\n  - dom # the household\n  - pes\n  - both\n")
    assert scan._read_meta(str(y)) == ("yes", "public", "dom pes both")
    write(y, "producer: [unclosed\n")
    assert scan._read_meta(str(y)) == ("", "", "")
    write(y, "- a\n- b\n")
    assert scan._read_meta(str(y)) == ("", "", "")


def test_folder_names_are_matched_without_regard_to_case(env) -> None:
    root = env.tmp / "datalib"
    for rel in ("xaa/xaa_2015_xhs/xaa_2015_xhs_v01_m",
                "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M_v02_A_hcl",
                "XAA/XAA_2015_XHS/not_a_vintage",
                "XAA/notasurvey/XAA_2015_XHS_v01_M",
                "1AB/1AB_2015_XHS/1AB_2015_XHS_v01_M"):
        (root / rel).mkdir(parents=True, exist_ok=True)
    rows, nm, na = scan._walk(fwd(root))
    assert (nm, na) == (1, 1)
    assert [(r["country"], r["survey"], r["kind"], r["version"], r["aversion"],
             r["adaptation"], r["library"]) for r in rows] == [
        ("XAA", "XHS", "adaptation", "v01", "v02", "HCL", "datalib"),
        ("XAA", "XHS", "master", "v01", "", "", "datalib"),
    ]
    assert rows[1]["relpath"] == "xaa/xaa_2015_xhs/xaa_2015_xhs_v01_m"


# ------------------------------------------------ what is not written, and why


def test_a_folder_that_is_not_a_library_is_not_made_one(env, capsys) -> None:
    """TEST 12c: nothing is written into a folder that is not a library;
    this user's copy is, and the note says so. A folder that is a library by
    its name alone gets its shared catalogue."""
    plain = env.tmp / "notalibrary"
    plain.mkdir()
    write(plain / "somefile.txt", "not a library\n")
    df, err = refresh(plain, capsys)
    assert len(df) == 0
    assert not (plain / ".datalib").exists() and not saved._islib(plain)
    assert Path(copies(plain)["loccsv"]).is_file()
    assert "does not look like a datalib library" in err
    assert "Your own copy is cached" in err

    named = env.tmp / "datalib"
    named.mkdir()
    refresh(named, capsys)
    assert (named / ".datalib" / "catalog.csv").is_file()


def test_a_marker_file_is_left_alone(lib, capsys) -> None:
    """TEST 12: a marker kept as a file named .datalib cannot become a
    folder; it is reported, not converted, and this user's copy is saved."""
    marker = (lib / ".datalib" / "marker").read_bytes()
    shutil.rmtree(lib / ".datalib")
    (lib / ".datalib").write_bytes(marker)
    df, err = refresh(lib, capsys)
    assert len(df) == 8
    assert (lib / ".datalib").read_bytes() == marker
    assert "keeps its marker as a FILE" in err
    assert "Your own copy is still cached" in err
    assert Path(copies(lib)["loccsv"]).is_file()


def test_an_empty_walk_is_not_saved_over_vintages(lib, capsys) -> None:
    """TEST 20 (#231): a walk that finds nothing leaves a catalogue that
    lists vintages as it was, and says so; a library that really is empty
    is saved."""
    refresh(lib, capsys)
    d = copies(lib)
    before = {f: Path(f).read_bytes() for f in
              (d["libcsv"], d["libinfo"], d["loccsv"], d["locinfo"])}
    for c in ("QMA", "XAA", "XBB", "ZZA"):
        shutil.move(str(lib / c), str(lib.parent / f"moved_{c}"))
    df, err = refresh(lib, capsys)
    assert len(df) == 0
    assert "found no vintages, but the catalogue saved for it lists 8 vintages" in err
    assert d["libcsv"] in err
    assert all(Path(f).read_bytes() == b for f, b in before.items())

    empty = lib.parent / "datalib"
    empty.mkdir()
    df, err = refresh(empty, capsys)
    assert len(df) == 0 and "found no vintages" not in err
    assert lines(empty / ".datalib" / "catalog.csv")[0].startswith("country,")


def test_one_copy_that_fails_is_a_warning(lib, capsys) -> None:
    """TEST 21 (#235): the shared copy cannot be put in place (a folder sits
    where the file goes); the warning names it, this user's copy is saved
    and read, and nothing is left behind."""
    (lib / ".datalib" / "catalog.csv").mkdir()
    df, err = refresh(lib, capsys)
    assert len(df) == 8
    assert "Warning: the shared catalogue could not be put in place" in err
    assert "Your own copy was saved" in err
    assert not list((lib / ".datalib").glob("*.tmp"))
    assert (lib / ".datalib" / "catalog.csv").is_dir()
    assert not (lib / ".datalib" / "catalog.yml").exists()
    assert datalib.catalog(root=str(lib)).attrs["datalib"]["by"] == "mirror"


def test_a_copy_that_does_not_read_back_is_not_put_in_place(
        lib, capsys, monkeypatch) -> None:
    """Plan 6.1: a write is not done until it reads back. The shared copy's
    temporary file reads back wrong; the pair that was there is kept, as is
    its log, and the temporary file is removed."""
    refresh(lib, capsys)
    d = copies(lib)
    before = {f: Path(f).read_bytes() for f in
              (d["libcsv"], d["libcsv"][:-4] + ".yml", d["libinfo"])}
    real = scan._get
    monkeypatch.setattr(scan, "_get", lambda p: b"" if (
        p.startswith(d["libcsv"]) and p.endswith(".tmp")) else real(p))
    df, err = refresh(lib, capsys)
    assert len(df) == 8
    assert "did not read back as written" in err and "unchanged" in err
    assert all(Path(f).read_bytes() == b for f, b in before.items())
    assert not list(Path(d["libdir"]).glob("*.tmp"))
    assert len(lines(d["locinfo"])) == 3


def test_no_copy_saved_stops_with_the_rows_on_the_error(lib, capsys) -> None:
    """TEST 12e and 21: neither copy can be written; both are named, and
    the call stops with FileUnreadable (Stata's r(603)) carrying the rows in
    the catalogue's own columns."""
    (lib / ".datalib" / "catalog.csv").mkdir()
    Path(copies(lib)["loccsv"]).mkdir(parents=True)
    with pytest.raises(FileUnreadable, match="No copy of the catalogue") as e:
        datalib.catalog(root=str(lib), refresh=True)
    err = capsys.readouterr().err
    assert "the shared catalogue could not be put in place" in err
    assert "your own copy of the catalogue could not be written either" in err
    assert "so the command stops with an error" in err
    assert "err.rows.to_csv" in err
    rows = e.value.rows
    assert list(rows.columns) == scan.CAT_COLS and len(rows) == 8


def test_a_copy_of_a_library_is_told_it_shares_a_cache(idlib, capsys) -> None:
    """TEST 16c: two folders with one id share one cached catalogue on this
    computer; scanning the second says so and names the first."""
    twin = idlib.parent / "twin"
    shutil.copytree(idlib, twin)
    refresh(idlib, capsys)
    _df, err = refresh(twin, capsys)
    assert "carries the same library id as another library folder" in err
    assert fwd(idlib) in err


def test_the_first_save_under_a_key_takes_over_the_copy_named_by_the_root(
        idlib, env) -> None:
    """A per-user copy left under the root's name (before the library had
    an id) is carried into the keyed copy and removed -- only when its log
    names this root, since a name made from a root can belong to another."""
    d = copies(idlib)
    assert d["loccsv"] != d["legcsv"]
    hdr = ("scanned_at,user,host,os,platform,datalib,format,root,"
           "n_vintages,seconds,root_unc,walk_id,library_id\n")

    def legacy(root):
        write(d["leginfo"], hdr + "2026-11-01T09:00:00,qa,HOST,Windows,"
              f"Stata 17,2.1.0,2,{root},4,0.3,,W0,\n")
        write(d["legcsv"], "country\n")

    legacy("Z:/another/library")
    datalib.catalog(root=str(idlib), refresh=True)
    assert Path(d["legcsv"]).exists() and Path(d["leginfo"]).exists()
    assert len(lines(d["locinfo"])) == 2

    Path(d["locinfo"]).unlink()
    legacy(fwd(idlib))
    datalib.catalog(root=str(idlib), refresh=True)
    assert not Path(d["legcsv"]).exists() and not Path(d["leginfo"]).exists()
    log = lines(d["locinfo"])
    assert len(log) == 3 and log[2].split(",")[0] == "2026-11-01T09:00:00"


def test_an_empty_copy_of_a_library_is_not_refused_its_save(
        idlib, capsys) -> None:
    """TEST 16c: a near-empty copy of a library carries its id, and so finds
    the original's per-user catalogue under its own key. That copy describes
    the original, not this folder, so it does not stop this scan's save."""
    refresh(idlib, capsys)
    twin = idlib.parent / "twin"
    (twin / ".datalib").mkdir(parents=True)
    shutil.copyfile(idlib / ".datalib" / "marker", twin / ".datalib" / "marker")
    df, err = refresh(twin, capsys)
    assert len(df) == 0 and "found no vintages" not in err
    assert lines(twin / ".datalib" / "catalog.csv")[0].startswith("country,")


# ------------------------------------------------------------- the arguments


def test_refresh_needs_the_library(env) -> None:
    with pytest.raises(NotFoundError, match="library root not found"):
        datalib.catalog(root=str(env.tmp / "nowhere"), refresh=True)
    with pytest.raises(InvalidArgumentError, match="choose one"):
        datalib.catalog(root=str(env.tmp), refresh=True, using="x.csv")


def test_refresh_keeps_one_country(lib) -> None:
    df = datalib.catalog("xaa", root=str(lib), refresh=True)
    assert list(df["country"].unique()) == ["XAA"] and len(df) == 4
    assert len(lines(copies(lib)["libcsv"])) == 9
