"""A tree, walked and saved: datalib.index() without use (2.4.0, plan
phase E2b).

The Python leg of qa/test_catalog.do TEST 17, check by check: a complete
walk is saved beside the library and per user, each copy with its sidecar
and a history row; a capped, interrupted or narrowed walk is saved as
.partial and never replaces a complete one, and a complete walk removes the
partial; a subtree is saved under its slug; a copy that does not read back
is not put in place; a plain folder is never written into; progress is
printed on a clock and the walk opens with the rate of the last one;
saving= writes one more pair, and refuses to overwrite without replace.

What a Python walk finds is held to what the Stata leg found in the same
tree: STATA_WALK is the SHA-256 of the rows Stata 17 saved walking
qa/fixtures/library with dirs (datalib 2.4.0, 2026-12-28), without their
walk_id and with bytes left empty, since file sizes can change with a
checkout's line endings and names and order cannot. Every tree is a copy in
pytest's tmp folder, and the home and configuration folders point into it.
"""
from __future__ import annotations

import hashlib
import shutil
from pathlib import Path
from types import SimpleNamespace

import pytest

pd = pytest.importorskip("pandas")

import datalib  # noqa: E402
from datalib import saved, walk  # noqa: E402
from datalib.errors import (FileUnreadable, InvalidArgumentError,  # noqa: E402
                            NotFoundError, TargetExists)

FXLIB = Path(__file__).resolve().parents[2] / "qa" / "fixtures" / "library"
STATA_WALK = "1cdfd4b2c926d0bfa0a309e425df623875fe3b180dddee819c37a7889fdcce69"
STATA_ROWS, STATA_DIRS, STATA_FILES = 127, 58, 69


def fwd(p) -> str:
    return str(p).replace("\\", "/")


@pytest.fixture
def env(tmp_path, monkeypatch):
    """A home, a configuration folder and a working folder of the test's own,
    no root configured anywhere, and progress lines only once a minute."""
    home = tmp_path / "home"
    cfg = tmp_path / "cfg"
    home.mkdir()
    cfg.mkdir()
    for k in ("DATALIB_ROOT", "DATALIB_CONFIG", "DTLB_INDEX_TICK"):
        monkeypatch.delenv(k, raising=False)
    monkeypatch.setenv("USERPROFILE", str(home))
    monkeypatch.setenv("HOME", str(home))
    monkeypatch.setenv("DATALIB_CONFIG_DIR", str(cfg))
    monkeypatch.setenv("USERNAME", "qa")
    monkeypatch.setenv("USER", "qa")
    monkeypatch.chdir(tmp_path)
    saved._UNC_MEMO.clear()
    return SimpleNamespace(tmp=tmp_path, home=home, cfg=cfg)


@pytest.fixture
def lib(env):
    """A copy of the fixture library, without the catalogue a Stata run of
    the QA suite leaves beside it."""
    dst = env.tmp / "library"
    shutil.copytree(FXLIB, dst, ignore=shutil.ignore_patterns(
        "catalog.csv", "catalog.yml", "scans.csv", "index"))
    return dst


def lines(p) -> list[str]:
    return Path(p).read_bytes().decode("utf-8").rstrip("\n").split("\n")


def dirs_of(root) -> dict:
    return saved._indexdirs(fwd(root))


def run(capsys, *a, **kw):
    df = datalib.index(*a, **kw)
    return df, capsys.readouterr().err


def history(f) -> list[dict]:
    rows = lines(f)
    h = rows[0].split(",")
    return [dict(zip(h, r.split(","))) for r in rows[1:]]


# ---------------------------------------------------- a complete walk, saved


def test_a_walk_finds_what_stata_finds(lib, capsys) -> None:
    """The rows Stata 17 saved for the same tree, in the same order."""
    df, err = run(capsys, root=str(lib), dirs=True)
    got = lines(dirs_of(lib)["idxlib"] + "/index.csv")
    assert got[0] == ",".join(walk.IDX_COLS)
    rows = []
    for r in got[1:]:
        f = r.split(",")[1:]
        f[6] = ""
        rows.append(",".join(f))
    assert len(rows) == STATA_ROWS
    assert hashlib.sha256("\n".join(rows).encode()).hexdigest() == STATA_WALK
    assert (df["is_dir"] == 1).sum() == STATA_DIRS
    assert (df["is_dir"] == 0).sum() == STATA_FILES
    assert f"{59:6d} folders walked, {69:7d} files indexed" in err


def test_a_complete_walk_is_saved_beside_the_library_and_per_user(
        lib, capsys) -> None:
    """TEST 17: index.csv in both places, each paired with its sidecar, the
    note naming both, and the result what a reader reads back."""
    df, err = run(capsys, root=str(lib), sizes=True)
    d = dirs_of(lib)
    for csv in (d["idxlib"] + "/index.csv", d["idxloc"] + "/index.csv"):
        back, yml, why = saved._readidx(csv)
        assert back is not None and why == ""
        sc = saved._sidecar(yml)
        assert sc["kind"] == "index" and sc["walk_complete"] == "true"
        assert sc["walk_path"] == "." and sc["walk_stopped_by"] == ""
        assert sc["walk_sizes"] == "true" and sc["walk_dirs"] == "false"
        assert sc["walk_nodes"] == "59" and sc["walk_n_files"] == "69"
        assert sc["platform"].startswith("Python ")
        assert int(sc["walk_bytes"]) == int(df["bytes"].sum())
    assert "index saved beside the library:" in err and "your own copy:" in err
    prov = df.attrs["datalib"]
    assert (prov["source"], prov["partial"], prov["nodes"]) == ("walk", False, 59)
    use = datalib.index(root=str(lib), use=True)
    pd.testing.assert_frame_equal(df, use.drop(columns="abspath"))
    assert use.attrs["datalib"]["walk_id"] == prov["walk_id"]


def test_the_history_names_the_walk_newest_first(lib) -> None:
    datalib.index(root=str(lib))
    datalib.index(root=str(lib), maxnodes=3)
    d = dirs_of(lib)
    assert lines(d["idxlib"] + "/scans.csv")[0] == walk.IDX_HEADER
    h = history(d["idxlib"] + "/scans.csv")
    assert len(h) == 2
    assert (h[0]["file"], h[0]["complete"], h[0]["stopped_by"], h[0]["nodes"]) \
        == ("index.partial.csv", "0", "maxnodes", "3")
    assert (h[1]["file"], h[1]["complete"], h[1]["path"]) == ("index.csv", "1", "")
    assert h[1]["root"] == fwd(lib) and h[1]["format"] == "1"
    assert history(d["idxloc"] + "/scans.csv")[0]["walk_id"] == h[0]["walk_id"]


def test_columns_and_names(env, capsys) -> None:
    """ext is lowercased, "none" without a dot, "" for a folder;
    looks_grammar is the name's own prefix; depth starts at 1."""
    t = env.tmp / "tree"
    (t / "XAA_2015_xhs-b").mkdir(parents=True)
    for f in ("README", "Data.DTA", "x.tar.GZ", "XAA_2015_HH.dta"):
        (t / "XAA_2015_xhs-b" / f).write_bytes(b"12345")
    df, _err = run(capsys, root=str(t), dirs=True, sizes=True)
    got = {r.name: (r.ext, r.depth, r.is_dir, r.looks_grammar, r.parent)
           for r in df.itertuples()}
    assert got == {
        "XAA_2015_xhs-b": ("", 1, 1, 1, "."),
        "Data.DTA": ("dta", 2, 0, 0, "XAA_2015_xhs-b"),
        "README": ("none", 2, 0, 0, "XAA_2015_xhs-b"),
        "x.tar.GZ": ("gz", 2, 0, 0, "XAA_2015_xhs-b"),
        "XAA_2015_HH.dta": ("dta", 2, 0, 1, "XAA_2015_xhs-b"),
    }
    assert df.loc[df["is_dir"] == 0, "bytes"].tolist() == [5.0] * 4
    assert df.loc[df["is_dir"] == 1, "bytes"].isna().all()


# --------------------------------------------- partial walks, and what they keep


def test_a_capped_walk_is_partial_and_leaves_the_complete_index(
        lib, capsys) -> None:
    """TEST 17: the cap is announced, the walk is saved as
    index.partial.csv, and the complete index is not touched."""
    run(capsys, root=str(lib))
    d = dirs_of(lib)
    before = Path(d["idxlib"] + "/index.csv").read_bytes()
    df, err = run(capsys, root=str(lib), maxnodes=3)
    assert "STOPPED at the maxnodes cap of 3 folders." in err
    assert "maxnodes=12" in err
    assert "saved as index.partial.csv" in err
    assert Path(d["idxlib"] + "/index.csv").read_bytes() == before
    sc = saved._sidecar(d["idxlib"] + "/index.partial.yml")
    assert (sc["walk_complete"], sc["walk_stopped_by"], sc["walk_nodes"]) == \
        ("false", "maxnodes", "3")
    assert df.attrs["datalib"]["partial"] and df.attrs["datalib"]["truncated"]
    # the reader serves the complete walk
    assert not datalib.index(root=str(lib), use=True).attrs["datalib"]["partial"]


def test_ctrl_c_saves_what_was_walked(lib, capsys, monkeypatch) -> None:
    """TEST 17: Break (Ctrl+C) saves the folders walked as partial, then
    stops the call."""
    real, seen = walk._listing, []

    def listing(here, pattern):
        seen.append(here)
        if len(seen) == 4:
            raise KeyboardInterrupt
        return real(here, pattern)

    monkeypatch.setattr(walk, "_listing", listing)
    with pytest.raises(walk.WalkInterrupted, match="saved as partial"):
        datalib.index(root=str(lib))
    err = capsys.readouterr().err
    assert "STOPPED with Ctrl+C after 4 folders." in err
    sc = saved._sidecar(dirs_of(lib)["idxloc"] + "/index.partial.yml")
    assert (sc["walk_stopped_by"], sc["walk_complete"]) == ("break", "false")


def test_a_complete_walk_removes_the_partial(lib) -> None:
    datalib.index(root=str(lib), maxnodes=3)
    d = dirs_of(lib)
    assert Path(d["idxlib"] + "/index.partial.csv").is_file()
    datalib.index(root=str(lib))
    for f in ("index.partial.csv", "index.partial.yml"):
        assert not Path(d["idxlib"] + "/" + f).exists()
        assert not Path(d["idxloc"] + "/" + f).exists()


def test_a_narrowed_walk_is_not_complete(lib) -> None:
    """Review of #198: a walk narrowed by maxdepth or pattern runs to its
    end but does not cover the tree; its sidecar and history say so."""
    d = dirs_of(lib)
    for kw in ({"maxdepth": 2}, {"pattern": "*.dta"}):
        df = datalib.index(root=str(lib), **kw)
        sc = saved._sidecar(d["idxlib"] + "/index.partial.yml")
        assert (sc["walk_complete"], sc["walk_stopped_by"]) == ("false", "")
        assert history(d["idxlib"] + "/scans.csv")[0]["complete"] == "0"
        assert not Path(d["idxlib"] + "/index.csv").exists()
    assert set(df["ext"]) == {"dta"}
    assert datalib.index(root=str(lib), maxdepth=2)["depth"].max() == 2


def test_a_subtree_is_saved_under_its_slug(lib) -> None:
    datalib.index(root=str(lib))
    d = dirs_of(lib)
    before = Path(d["idxlib"] + "/index.csv").read_bytes()
    df = datalib.index("XAA/", root=str(lib))
    name = f"index__{saved._indexslug('XAA')}.csv"
    assert Path(d["idxlib"] + "/" + name).is_file()
    assert Path(d["idxlib"] + "/index.csv").read_bytes() == before
    assert df["relpath"].str.startswith("XAA/").all()
    assert saved._sidecar(d["idxlib"] + "/" + name[:-4] + ".yml")["walk_path"] == "XAA"
    assert len(datalib.index("XAA", root=str(lib), use=True)) == len(df)


# ------------------------------------------------ what is not written, and why


def test_a_library_copy_that_does_not_read_back_is_not_put_in_place(
        lib, capsys, monkeypatch) -> None:
    run(capsys, root=str(lib))
    d = dirs_of(lib)
    before = Path(d["idxlib"] + "/index.csv").read_bytes()
    real = walk._c._get
    monkeypatch.setattr(walk._c, "_get", lambda p: b"" if (
        p.startswith(d["idxlib"]) and p.endswith(".tmp")) else real(p))
    _df, err = run(capsys, root=str(lib), sizes=True)
    assert "did not read back as written" in err and "unchanged" in err
    assert "your own copy:" in err
    assert Path(d["idxlib"] + "/index.csv").read_bytes() == before
    assert not list(Path(d["idxlib"]).glob("*.tmp"))
    assert saved._sidecar(d["idxloc"] + "/index.yml")["walk_sizes"] == "true"


def test_a_plain_folder_is_never_written_into(env, capsys) -> None:
    """TEST 17: an index never makes a folder a library; the walk is kept in
    this user's copy, and the note says why."""
    plain = env.tmp / "downloads"
    (plain / "a").mkdir(parents=True)
    (plain / "a" / "f.txt").write_bytes(b"x")
    df, err = run(capsys, root=str(plain))
    assert len(df) == 1
    assert not (plain / ".datalib").exists() and not saved._islib(plain)
    assert "it is not a datalib library, and an index never makes one" in err
    assert Path(dirs_of(plain)["idxloc"] + "/index.csv").is_file()


def test_a_marker_file_is_left_alone(lib, capsys) -> None:
    marker = (lib / ".datalib" / "marker").read_bytes()
    shutil.rmtree(lib / ".datalib")
    (lib / ".datalib").write_bytes(marker)
    _df, err = run(capsys, root=str(lib))
    assert (lib / ".datalib").read_bytes() == marker
    assert "keeps its marker as a FILE" in err
    assert Path(dirs_of(lib)["idxloc"] + "/index.csv").is_file()


# ------------------------------------------------- progress and the estimate


def test_progress_is_on_a_clock(lib, capsys, monkeypatch) -> None:
    monkeypatch.setenv("DTLB_INDEX_TICK", "0")
    _df, err = run(capsys, root=str(lib))
    prog = [x for x in err.split("\n") if " queued" in x]
    assert prog and "folders," in prog[0] and "files," in prog[0]
    assert "Progress every 0 s." in err


def test_the_walk_opens_with_the_last_rate(lib, capsys) -> None:
    """The estimate uses the newest walk of the path of 25 folders or more,
    not a walk of a few folders, which times the start-up."""
    d = dirs_of(lib)
    hdr = walk.IDX_HEADER.split(",")

    def row(**v):
        return ",".join(str(v.get(c, "")) for c in hdr)

    Path(d["idxloc"]).mkdir(parents=True)
    Path(d["idxloc"] + "/scans.csv").write_text("\n".join([
        walk.IDX_HEADER,
        row(walked_at="2026-12-20T10:00:00", path="", nodes=3, seconds=9),
        row(walked_at="2026-12-19T10:00:00", path="", nodes=100, seconds=35),
        row(walked_at="2026-12-18T10:00:00", path="XAA", nodes=200, seconds=10),
    ]) + "\n", encoding="utf-8")
    _df, err = run(capsys, root=str(lib))
    assert ("last walk of this folder on this computer: 0.350 s per folder "
            "(100 folders in 35 s, 2026-12-19).") in err
    assert "the cap of 400 folders is at most 2m 20s away" in err
    assert walk._last(fwd(lib), "xaa")["nodes"] == 200


def test_durations_read_as_stata_writes_them() -> None:
    assert [walk._dur(s) for s in (0, 32.4, 59.5, 65, 3600, 3725, None)] == \
        ["0 s", "32 s", "1m 00s", "1m 05s", "1h 00m", "1h 02m", "unknown"]


# ------------------------------------------------------------- saving=


def test_saving_writes_one_more_pair(lib, env, capsys) -> None:
    out = env.tmp / "out" / "tree.csv"
    out.parent.mkdir()
    df, err = run(capsys, root=str(lib), saving=str(out))
    back, _yml, why = saved._readidx(fwd(out))
    assert why == "" and len(back) == len(df)
    assert "saved to:" in err
    with pytest.raises(TargetExists, match="already exists") as e:
        datalib.index(root=str(lib), saving=str(out))
    # the walk now finds the index the first one saved beside the library
    assert list(e.value.rows.columns) == walk.IDX_COLS[1:]
    assert len(e.value.rows) > len(df)
    out.unlink()
    with pytest.raises(TargetExists, match="tree.yml already exists"):
        datalib.index(root=str(lib), saving=str(out))
    datalib.index(root=str(lib), saving=str(out), replace=True)
    assert out.is_file()


def test_a_saving_file_that_cannot_be_written_is_an_error(lib, env) -> None:
    out = env.tmp / "tree.csv"
    out.mkdir()
    with pytest.raises(FileUnreadable, match="could not be saved") as e:
        datalib.index(root=str(lib), saving=str(out), replace=True)
    assert len(e.value.rows) > 0


# ------------------------------------------------------------- the arguments


def test_the_arguments(lib, env) -> None:
    with pytest.raises(NotFoundError, match="Not a directory"):
        datalib.index("NOPE", root=str(lib))
    with pytest.raises(InvalidArgumentError, match="takes a .csv name"):
        datalib.index(root=str(lib), saving=str(env.tmp / "x.dta"))
    with pytest.raises(InvalidArgumentError, match="belong to a walk"):
        datalib.index(root=str(lib), use=True, dirs=True)
