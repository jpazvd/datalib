"""The saved catalogue and index, read back: datalib.catalog() and
datalib.index(use=True) (2.2.0, plan phase E).

The Python leg of qa/test_catalog.do TEST 18, case by case where Python can
take part: Python reads and does not yet scan or walk, so the saved copies a
scan or a walk would write are put in place here from the cross-language
fixture (qa/fixtures/portable: a library, and its catalogue and index as a
computer called HOST-A saved them under X:/lib). Every library is a copy in
pytest's tmp folder, so the committed fixture is only ever read, and the home
folder, the configuration folder and DATALIB_ROOT are all pointed into it.

The names the per-user copies are kept under are pinned to the values the
Stata leg gives for the same roots and keys (_dtlb_catalog_cachedirs,
_dtlb_catalog_indexslug), because a Python reader must find the copy a Stata
writer left, and the other way round.
"""
from __future__ import annotations

import shutil
from pathlib import Path
from types import SimpleNamespace

import pytest

pd = pytest.importorskip("pandas")

import datalib  # noqa: E402
from datalib import saved  # noqa: E402
from datalib.errors import (IntegrityError, InvalidArgumentError,  # noqa: E402
                            NotFoundError)

FX = Path(__file__).resolve().parents[2] / "qa" / "fixtures" / "portable"
FXA = FX / "host-a"
FXID = "5e1f7a2c-0b3d-4c6e-9f81-a2b4c6d8e0f1"
CAT_STAMP = "2026-12-01T09:00:00"
CAT_WALK = "20261201T090000_HOST-A"
SCANS_HEADER = ("scanned_at,user,host,os,platform,datalib,format,root,"
                "n_vintages,seconds,root_unc,walk_id,library_id")
CAT_ORDER = [  # the rows in the order datalib catalog sorts them
    "XAA/XAA_2015_XHS/XAA_2015_XHS_v02_M_v01_A_EDU",
    "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M",
    "XAA/XAA_2015_XHS/XAA_2015_XHS_v02_M",
    "XAB/XAB_2018_XLF/XAB_2018_XLF_v01_M",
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


@pytest.fixture
def lib(env):
    """A copy of the portable fixture library: four vintages, and a marker
    carrying the id HOST-A's copies record."""
    dst = env.tmp / "lib"
    shutil.copytree(FX / "lib", dst)
    return dst


def write(path, text: str) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text.encode("utf-8"))


def config(env, text: str) -> None:
    write(env.cfg / "datalib_config.yml", text)


def pair(src, dst, *, top=None, library=None, walk=None) -> Path:
    """Copy a saved CSV and its sidecar (``src``/``dst`` without extension),
    replacing top-level fields, or fields of the library: or walk: section
    (values written as given, so quote strings). The CSV is copied as it is,
    so the pair still pairs."""
    top, library, walk = top or {}, library or {}, walk or {}
    dst = Path(dst)
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(f"{src}.csv", f"{dst}.csv")
    out, sect = [], ""
    for line in Path(f"{src}.yml").read_text(encoding="utf-8").split("\n"):
        if not line.startswith(" "):
            sect = line[:-1] if line.endswith(":") else ""
        k = line.strip().split(":", 1)[0]
        if not line.startswith(" ") and k in top:
            line = f"{k}: {top[k]}"
        elif sect == "library" and k in library:
            line = f"  {k}: {library[k]}"
        elif sect == "walk" and k in walk:
            line = f"  {k}: {walk[k]}"
        out.append(line)
    write(f"{dst}.yml", "\n".join(out))
    return dst


def scans(path, *, stamp=CAT_STAMP, root="X:/lib", unc="", lid=FXID,
          replaces=None) -> None:
    """A scan log of one row; replaces adds the column a scan since the
    review of #197 writes: the library stamp it replaced."""
    hdr, row = SCANS_HEADER, [stamp, "qa", "HOST-A", "Windows", "Stata 17",
                              "2.2.0", "2", root, "4", "0.4", unc, CAT_WALK, lid]
    if replaces is not None:
        hdr += ",replaces"
        row.append(replaces)
    write(path, hdr + "\n" + ",".join(row) + "\n")


def edit(path, frm: str, to: str) -> None:
    """Replace text in a file without changing its length: the bytes and
    rows its sidecar records still match, and only the SHA-256 does not."""
    assert len(frm.encode()) == len(to.encode())
    p = Path(path)
    b = p.read_bytes()
    assert frm.encode() in b
    p.write_bytes(b.replace(frm.encode(), to.encode()))


def other_lib(env, lib, name: str, lid: str | None) -> Path:
    """A copy of the library whose marker holds another id (lid), or none
    (lid None): a folder that is there but is not this library."""
    dst = env.tmp / name
    shutil.copytree(lib, dst)
    m = dst / ".datalib" / "marker"
    text = m.read_text(encoding="utf-8").replace(
        f"id: {FXID}", f"id: {lid}" if lid else "")
    m.write_bytes(text.encode("utf-8"))
    return dst


def save_lib_catalog(lib, stamp=CAT_STAMP) -> None:
    """The catalogue as a scan leaves it beside the library."""
    pair(FXA / "catalog", lib / ".datalib" / "catalog")
    scans(lib / ".datalib" / "scans.csv", stamp=stamp, root="X:/lib")


def save_mirror(env, root, *, stamp=CAT_STAMP, lid=FXID,
                name=f"id_{FXID.replace('-', '_')}_39") -> str:
    """This user's own copy, under the key the library's id gives it."""
    stem = f"{env.cache}/{name}"
    pair(FXA / "catalog", stem)
    scans(f"{stem}.scans.csv", stamp=stamp, root=fwd(root), lid=lid)
    return stem


# ----------------------------------------- names shared with the Stata leg


STATA_ROOTS = [  # _dtlb_catalog_cachedirs with ${datalib_catalog_cache} "D:/cc"
    ("C:/Users/qa/Lib", "D:/cc/c__users_qa_lib_15.csv"),
    ("C:\\Users\\qa\\Lib\\", "D:/cc/c__users_qa_lib__16.csv"),
    ("//host-a.invalid/share/lib", "D:/cc/__host_a_invalid_share_lib_26.csv"),
    ("C:/dados/ação/biblioteca", "D:/cc/c__dados_a__o_biblioteca_26.csv"),
    ("D:/a/very/long/path/that/goes/on/and/on/beyond/sixty/characters/for/sure/lib",
     "D:/cc/ath_that_goes_on_and_on_beyond_sixty_characters_for_sure_lib_76.csv"),
    # A POSIX root is absolute (review of #206): no working directory in front.
    ("/srv/lib", "D:/cc/_srv_lib_8.csv"),
]
STATA_KEYS = [  # the same name whichever spelling of the root it is asked for
    (f"id:{FXID}", "D:/cc/id_5e1f7a2c_0b3d_4c6e_9f81_a2b4c6d8e0f1_39.csv"),
    ("unc://host-a.invalid/share/lib", "D:/cc/unc___host_a_invalid_share_lib_30.csv"),
]
STATA_CACHE = ([(r, "", w) for r, w in STATA_ROOTS]
               + [(r, k, w) for r, _ in STATA_ROOTS for k, w in STATA_KEYS])

STATA_SLUG = [  # _dtlb_catalog_indexslug
    ("XAA/XAA_2015_XHS", "xaa_xaa_2015_xhs_d7fbfc13"),
    ("Spain\\1975 Vital Statistics", "spain_1975_vital_statistics_e5d02831"),
    ("Brasil/São Paulo/Município", "brasil_s_o_paulo_munic_pio_caf189c3"),
    ("a/very/long/path/that/goes/on/and/on/beyond/sixty/characters/for/sure/x",
     "a_very_long_path_that_goes_on_and_on_beyond_sixty_characters_111c14bc"),
    (".", "__48fc91ed"),
]


@pytest.mark.parametrize("root,key,want", STATA_CACHE)
def test_cache_names_are_the_stata_legs(env, root, key, want) -> None:
    config(env, 'qa:\n  catalog_cache: "D:/cc"\n')
    assert saved._cachedirs(root, key)["loccsv"] == want


def test_a_posix_root_is_absolute(env) -> None:
    d = saved._cachedirs("/srv/lib")
    assert d["root"] == "/srv/lib"
    assert d["libcsv"] == "/srv/lib/.datalib/catalog.csv"
    assert d["libinfo"] == "/srv/lib/.datalib/scans.csv"
    # a relative root is still given the working directory
    assert saved._cachedirs("lib")["root"] == fwd(env.tmp) + "/lib"


def test_a_folder_whose_last_word_is_datalib_is_a_library(env) -> None:
    # Stata takes the last word of the path, so a space splits too.
    (env.tmp / "My datalib").mkdir()
    (env.tmp / "notalib").mkdir()
    assert saved._islib(env.tmp / "My datalib")
    assert not saved._islib(env.tmp / "notalib")


@pytest.mark.parametrize("path,want", STATA_SLUG)
def test_index_slugs_are_the_stata_legs(path, want) -> None:
    assert saved._indexslug(path) == want


def test_hash1_is_statas() -> None:
    for s, h in [("xaa", 0xa194fc74), ("a", 0xca2e9443),
                 ("ação/brasil", 0x285bf204)]:
        assert saved._hash1(s) == h


def test_catalog_cache_is_a_key_of_the_users_block_only(env) -> None:
    config(env, "qa:\n  libraries:\n    catalog_cache: \"E:/not/this\"\n"
                "    portable: 'F:/lib'  # a comment\n"
                "other:\n  catalog_cache: \"G:/nor/this\"\n")
    d, libs = saved._cfgcache(saved._cfgfile())
    assert d == ""
    assert libs == [("catalog_cache", "E:/not/this"), ("portable", "F:/lib")]
    assert saved._cachehome()[0] == env.cache
    config(env, 'qa:\n  catalog_cache: "~/cc/"\n')
    assert saved._cachehome()[0] == fwd(env.home) + "/cc"


def test_the_sidecar_reader_undoes_the_writers_quoting(env) -> None:
    write(env.tmp / "s.yml", 'format: 1\nkind: "index"\nlibrary:\n'
          '  root: "C:\\\\a \\"b\\""\nwalk:\n  complete: true\n')
    sc = saved._sidecar(env.tmp / "s.yml")
    assert sc["kind"] == "index"
    assert sc["library_root"] == 'C:\\a "b"'
    assert sc["walk_complete"] == "true"


# ------------------------------------------------------------ the catalogue


def test_a_no_saved_catalogue_names_the_scan_and_runs_none(lib) -> None:
    with pytest.raises(NotFoundError, match="No saved catalogue of") as e:
        datalib.catalog(root=lib)
    assert "datalib catalog, clear refresh root(" in str(e.value)
    assert not (lib / ".datalib" / "catalog.csv").exists()
    assert not (lib / ".datalib" / "scans.csv").exists()


def test_c_the_copy_beside_the_library_is_read_back(lib, capsys) -> None:
    save_lib_catalog(lib)
    df = datalib.catalog(root=lib)
    err = capsys.readouterr().err
    assert list(df.columns) == [
        "country", "year", "survey", "kind", "master_version",
        "adaptation_version", "collection", "survey_folder", "vintage_folder",
        "relpath", "abspath", "has_yaml", "producer", "license", "modules"]
    assert list(df["relpath"]) == CAT_ORDER
    assert list(df["abspath"]) == [f"{fwd(lib)}/{r}" for r in CAT_ORDER]
    ad = df[df["kind"] == "adaptation"]
    assert len(ad) == 1 and ad["collection"].iloc[0] == "EDU"
    assert ad["adaptation_version"].iloc[0] == 1
    assert df.loc[df["kind"] == "master", "adaptation_version"].isna().all()
    assert list(df["master_version"]) == [2, 1, 2, 1]
    assert str(df["year"].dtype) == "Int64"
    assert (df["vintage_folder"] == df["relpath"].str.rsplit("/", n=1).str[-1]
            .str.upper()).all()
    assert list(df["survey_folder"]) == ["XAA_2015_XHS"] * 3 + ["XAB_2018_XLF"]
    prov = df.attrs["datalib"]
    assert prov["kind"] == "catalog" and prov["by"] == "library"
    assert prov["walk_id"] == CAT_WALK and prov["host"] == "HOST-A"
    assert prov["recorded_root"] == "X:/lib" and prov["library_id"] == FXID
    assert prov["nchk"] == 3 and prov["nmiss"] == 0 and prov["reachable"]
    assert prov["read_from"].endswith("/.datalib/catalog.csv")
    assert "4 vintages from" in err
    assert "read from the catalogue saved beside the library" in err
    assert "scanned on HOST-A from X:/lib; read here under" in err


def test_c_country_filters_the_rows(lib) -> None:
    save_lib_catalog(lib)
    df = datalib.catalog("xab", root=lib)
    assert list(df["country"]) == ["XAB"]
    assert datalib.catalog(country="XAA", root=lib).shape[0] == 3


def test_c_the_root_comes_from_the_configuration(lib, monkeypatch) -> None:
    save_lib_catalog(lib)
    monkeypatch.setenv("DATALIB_ROOT", str(lib))
    assert datalib.catalog().shape[0] == 4


def test_d_a_copy_from_host_a_is_rerooted_by_the_librarys_id(lib, capsys) -> None:
    df = datalib.catalog(using=FXA / "catalog.csv", root=lib)
    err = capsys.readouterr().err
    prov = df.attrs["datalib"]
    assert prov["by"] == "id"
    assert prov["host"] == "HOST-A" and prov["recorded_root"] == "X:/lib"
    assert prov["library_name"] == "portable"
    assert prov["nchk"] == 3 and prov["nmiss"] == 0
    assert list(df["relpath"]) == CAT_ORDER
    assert list(df["abspath"]) == [f"{fwd(lib)}/{r}" for r in CAT_ORDER]
    assert "scanned on HOST-A from X:/lib; read here under" in err


def test_e_rule_1_a_copy_made_here_is_read_under_its_own_root(lib, env) -> None:
    c = pair(FXA / "catalog", env.tmp / "c_host",
             top={"host": f'"{saved._hostname()}"'},
             library={"root": f'"{fwd(lib)}"'})
    df = datalib.catalog(using=f"{c}.csv")
    assert df.attrs["datalib"]["by"] == "host"
    assert fwd(df.attrs["datalib"]["root_used"]) == fwd(lib)


def test_e_a_named_root_comes_before_this_computers_own(lib, env) -> None:
    # Rule 0 (review of #200): root= is tried first, so a copy made here is
    # read under the root the caller named when that holds the library.
    copy = env.tmp / "lib_copy"
    shutil.copytree(lib, copy)
    c = pair(FXA / "catalog", env.tmp / "c_host",
             top={"host": f'"{saved._hostname()}"'},
             library={"root": f'"{fwd(lib)}"'})
    prov = datalib.catalog(using=f"{c}.csv", root=copy).attrs["datalib"]
    assert prov["by"] == "id" and fwd(prov["root_used"]) == fwd(copy)


def test_e_rule_1_a_root_that_now_holds_another_library_is_passed_over(lib, env) -> None:
    other = other_lib(env, lib, "lib_other", "33333333-3333-4333-8333-333333333333")
    c = pair(FXA / "catalog", env.tmp / "c_host2",
             top={"host": f'"{saved._hostname()}"'},
             library={"root": f'"{fwd(other)}"', "root_unc": '""', "name": '""'})
    with pytest.raises(NotFoundError, match="no folder on this machine"):
        datalib.catalog(using=f"{c}.csv")


def test_e_a_named_root_that_is_another_library_falls_to_the_configured_one(
        lib, env, monkeypatch) -> None:
    other = other_lib(env, lib, "lib_other", "33333333-3333-4333-8333-333333333333")
    monkeypatch.setenv("DATALIB_ROOT", str(lib))
    prov = datalib.catalog(using=FXA / "catalog.csv", root=other).attrs["datalib"]
    assert prov["by"] == "id" and fwd(prov["root_used"]) == fwd(lib)


def test_f_rule_2_a_named_root_for_a_copy_that_names_no_library(lib, env) -> None:
    c = pair(FXA / "catalog", env.tmp / "c_anon",
             library={"id": '""', "root_unc": '""', "name": '""'})
    assert datalib.catalog(using=f"{c}.csv", root=lib).attrs["datalib"]["by"] == "given"
    # ...but not for one that names another library: the id outranks the caller
    c = pair(FXA / "catalog", env.tmp / "c_other",
             library={"id": '"00000000-0000-4000-8000-000000000000"', "name": '""'})
    with pytest.raises(NotFoundError, match="no folder on this machine"):
        datalib.catalog(using=f"{c}.csv", root=lib)


def test_g_rule_3_the_libraries_block_by_name_then_by_id(lib, env) -> None:
    config(env, f'qa:\n  libraries:\n    portable: "{fwd(lib)}"\n')
    df = datalib.catalog(using=FXA / "catalog.csv")
    assert df.attrs["datalib"]["by"] == "name"
    assert fwd(df.attrs["datalib"]["root_used"]) == fwd(lib)
    config(env, f'qa:\n  libraries:\n    elsewhere: "{fwd(lib)}"\n')
    assert datalib.catalog(using=FXA / "catalog.csv").attrs["datalib"]["by"] == "libid"


def test_g_rule_3_a_name_for_a_folder_that_is_not_the_library(lib, env) -> None:
    # The copy records an id: a named folder whose marker holds another id,
    # or none, cannot be the library (review of #200).
    other = other_lib(env, lib, "lib_other", "33333333-3333-4333-8333-333333333333")
    config(env, f'qa:\n  libraries:\n    portable: "{fwd(other)}"\n')
    with pytest.raises(NotFoundError, match="no folder on this machine"):
        datalib.catalog(using=FXA / "catalog.csv")
    noid = other_lib(env, lib, "lib_noid", None)
    config(env, f'qa:\n  libraries:\n    portable: "{fwd(noid)}"\n')
    with pytest.raises(NotFoundError, match="no folder on this machine"):
        datalib.catalog(using=FXA / "catalog.csv")


def test_h_rule_4_a_recorded_address_that_can_be_reached(lib, env) -> None:
    c = pair(FXA / "catalog", env.tmp / "c_addr",
             library={"id": '""', "name": '""', "root_unc": f'"{fwd(lib)}"'})
    assert datalib.catalog(using=f"{c}.csv").attrs["datalib"]["by"] == "address"
    # with the id kept, the address is still this library
    c = pair(FXA / "catalog", env.tmp / "c_addr2",
             library={"name": '""', "root_unc": f'"{fwd(lib)}"'})
    assert datalib.catalog(using=f"{c}.csv").attrs["datalib"]["by"] == "address"


def test_h_rule_4_an_address_that_now_holds_another_library(lib, env) -> None:
    other = other_lib(env, lib, "lib_other", "33333333-3333-4333-8333-333333333333")
    c = pair(FXA / "catalog", env.tmp / "c_addr3",
             library={"name": '""', "root_unc": f'"{fwd(other)}"'})
    with pytest.raises(NotFoundError, match="no folder on this machine"):
        datalib.catalog(using=f"{c}.csv")


def test_i_rule_5_nothing_places_it(lib) -> None:
    with pytest.raises(NotFoundError) as e:
        datalib.catalog(using=FXA / "catalog.csv")
    msg = str(e.value)
    for s in ("HOST-A", "X:/lib", "//host-a.invalid/share/lib",
              "Point at the library with root="):
        assert s in msg


def test_j_a_copy_its_sidecar_does_not_describe_is_refused(lib, env) -> None:
    c = pair(FXA / "catalog", env.tmp / "c_bad")
    with open(f"{c}.csv", "ab") as fh:
        fh.write(b"XAC,2020,XHS,v01,master,,,XAC/XAC_2020_XHS/XAC_2020_XHS_v01_M,"
                 b"0,,,,lib,20261201T090000_HOST-A\n")
    with pytest.raises(IntegrityError) as e:
        datalib.catalog(using=f"{c}.csv", root=lib)
    msg = str(e.value)
    assert "c_bad.csv" in msg and "c_bad.yml" in msg and "bytes" in msg


def test_j_an_edit_that_keeps_the_length_is_caught_by_the_sha256(lib, env) -> None:
    # Bytes, rows and walk_id all still match; only the hash does not.
    c = pair(FXA / "catalog", env.tmp / "c_sha")
    edit(f"{c}.csv", "_v01_M", "_v02_M")
    with pytest.raises(IntegrityError, match="SHA-256") as e:
        datalib.catalog(using=f"{c}.csv", root=lib)
    assert "changed after it was saved" in str(e.value)
    # a sidecar that records no hash: the edit is not seen, as before
    c = pair(FXA / "catalog", env.tmp / "c_nosha")
    edit(f"{c}.csv", "_v01_M", "_v02_M")
    ymlp = Path(f"{c}.yml")
    ymlp.write_bytes(b"\n".join(ln for ln in ymlp.read_bytes().split(b"\n")
                               if not ln.strip().startswith(b"sha256:")))
    assert len(datalib.catalog(using=f"{c}.csv", root=lib)) == 4


def test_j_a_hash_written_in_upper_case_still_matches(lib, env) -> None:
    # Stata writes the hash in lower case; a sidecar written by another tool
    # may not, and the compare ignores case, as Stata's does (review of #206).
    c = pair(FXA / "catalog", env.tmp / "c_shaup")
    ymlp = Path(f"{c}.yml")
    lines = ymlp.read_bytes().split(b"\n")
    i = next(k for k, ln in enumerate(lines) if ln.strip().startswith(b"sha256:"))
    assert lines[i] != lines[i].upper().replace(b"SHA256:", b"sha256:")
    lines[i] = lines[i].upper().replace(b"SHA256:", b"sha256:")
    ymlp.write_bytes(b"\n".join(lines))
    assert len(datalib.catalog(using=f"{c}.csv", root=lib)) == 4


def test_a_year_that_is_not_a_number_keeps_the_column_as_text(lib, env) -> None:
    # A catalogue with no sidecar (2.1.2 and earlier) is read as it is; Stata
    # keeps year as a string when any value is not a number (review of #206).
    c = env.tmp / "c_year.csv"
    shutil.copyfile(FXA / "catalog.csv", c)
    edit(c, "XAB,2018,", "XAB,20x8,")
    df = datalib.catalog(using=c, root=lib)
    assert not pd.api.types.is_numeric_dtype(df["year"])
    assert sorted(df["year"]) == ["2015", "2015", "2015", "20x8"]


def test_j_a_refused_copy_falls_back_to_the_other(lib, env) -> None:
    mirror = save_mirror(env, lib)
    # The library's scan is newer, so its copy is chosen; refused, this
    # user's copy is read instead and says why.
    save_lib_catalog(lib, stamp="2026-12-02T08:00:00")
    with open(lib / ".datalib" / "catalog.csv", "ab") as fh:
        fh.write(b"x\n")
    prov = datalib.catalog(root=lib).attrs["datalib"]
    assert prov["source"] == "local mirror (library copy refused)"
    assert prov["by"] == "mirror"
    # One scan, so this user's copy is chosen; refused, the library's is read.
    save_lib_catalog(lib)
    with open(f"{mirror}.csv", "ab") as fh:
        fh.write(b"x\n")
    prov = datalib.catalog(root=lib).attrs["datalib"]
    assert prov["source"] == "library (local mirror refused)"
    assert prov["by"] == "library"
    # Both refused: nothing is served, and the refusal is named.
    with open(lib / ".datalib" / "catalog.csv", "ab") as fh:
        fh.write(b"x\n")
    with pytest.raises(IntegrityError, match="does not match its sidecar"):
        datalib.catalog(root=lib)


def test_k_a_vintage_the_library_lacks_is_a_warning(lib, capsys) -> None:
    shutil.rmtree(lib / "XAB")
    df = datalib.catalog(using=FXA / "catalog.csv", root=lib)
    err = capsys.readouterr().err
    assert len(df) == 4
    assert df.attrs["datalib"]["misses"] == ["XAB/XAB_2018_XLF/XAB_2018_XLF_v01_M"]
    assert "is in the catalogue but not under" in err


def test_l_the_library_out_of_reach_reads_this_users_copy(lib, env, capsys) -> None:
    save_lib_catalog(lib)
    save_mirror(env, lib)
    away = env.tmp / "lib_away"
    shutil.move(str(lib), str(away))
    df = datalib.catalog(root=lib)
    err = capsys.readouterr().err
    prov = df.attrs["datalib"]
    assert len(df) == 4 and prov["by"] == "mirror" and not prov["reachable"]
    assert prov["source"] == "local mirror (library not reachable)"
    assert "cannot be reached from here" in err


def test_the_mirror_and_the_library_on_one_scan_serve_the_mirror(lib, env) -> None:
    save_lib_catalog(lib)
    save_mirror(env, lib)
    assert datalib.catalog(root=lib).attrs["datalib"]["source"] == "local mirror"


def test_a_reachable_library_with_no_catalogue_says_so(lib, env) -> None:
    save_mirror(env, lib)
    src = datalib.catalog(root=lib).attrs["datalib"]["source"]
    assert src == "local mirror (library holds no catalogue)"


def test_a_mirror_proved_by_id_says_what_it_was_scanned_as(lib, env) -> None:
    save_mirror(env, lib, name="moved")  # found by its log, not its name
    scans(f"{env.cache}/moved.scans.csv", root="D:/gone/lib", lid=FXID)
    # the log no longer names this root: nothing finds it under another name
    with pytest.raises(NotFoundError):
        datalib.catalog(root=lib)
    stem = save_mirror(env, lib)
    scans(f"{stem}.scans.csv", root="D:/gone/lib", lid=FXID)
    src = datalib.catalog(root=lib).attrs["datalib"]["source"]
    assert src == "local mirror (library holds no catalogue) (scanned as D:/gone/lib)"


def test_a_mirror_of_a_copy_of_the_library_is_refused(lib, env) -> None:
    # Copying a library copies its id: a log naming the id under another
    # folder that is still a library describes that folder, not this one.
    other = env.tmp / "lib_copy"
    shutil.copytree(lib, other)
    stem = save_mirror(env, lib)
    scans(f"{stem}.scans.csv", root=fwd(other), lid=FXID)
    with pytest.raises(NotFoundError, match="No saved catalogue of"):
        datalib.catalog(root=lib)
    # Not because it was never found (review of #206): it is where the loader
    # looks, and its log proves it describes the copy, not this library.
    libid, libunc, key = saved._libkey(lib)
    d = saved._cachedirs(lib, key)
    assert d["loccsv"] == f"{stem}.csv" and Path(d["locinfo"]).is_file()
    st = saved._readstamp(d["locinfo"])
    ok, by, copyof = saved._mirrorok(saved._rnorm(lib), libid, libunc, st["root"],
                                     st["root_unc"], st["library_id"])
    assert (ok, by, copyof) == (False, "", fwd(other))


def test_a_newer_copy_of_this_users_is_served_over_the_one_it_replaced(lib, env) -> None:
    # A scan that could not write beside the library (a read-only share)
    # records the library stamp it replaced (review of #197).
    save_lib_catalog(lib)
    stem = save_mirror(env, lib, stamp="2026-12-03T10:00:00")
    scans(f"{stem}.scans.csv", stamp="2026-12-03T10:00:00", root=fwd(lib),
          replaces=CAT_STAMP)
    prov = datalib.catalog(root=lib).attrs["datalib"]
    assert prov["source"] == "local mirror (newer than the library copy)"
    assert prov["by"] == "mirror"
    # ...and replacing another scan, it is not: the library's copy is newer
    scans(f"{stem}.scans.csv", stamp="2026-12-03T10:00:00", root=fwd(lib),
          replaces="2026-11-30T10:00:00")
    assert datalib.catalog(root=lib).attrs["datalib"]["source"] == "library"
    # Its CSV gone, the library's copy is read
    scans(f"{stem}.scans.csv", stamp="2026-12-03T10:00:00", root=fwd(lib),
          replaces=CAT_STAMP)
    Path(f"{stem}.csv").unlink()
    assert datalib.catalog(root=lib).attrs["datalib"]["source"] == "library"


def test_a_newer_copy_of_this_users_refused_falls_back_to_the_library(lib, env) -> None:
    save_lib_catalog(lib)
    stem = save_mirror(env, lib, stamp="2026-12-03T10:00:00")
    scans(f"{stem}.scans.csv", stamp="2026-12-03T10:00:00", root=fwd(lib),
          replaces=CAT_STAMP)
    with open(f"{stem}.csv", "ab") as fh:
        fh.write(b"x\n")
    prov = datalib.catalog(root=lib).attrs["datalib"]
    assert prov["source"] == "library (local mirror refused)"


def test_an_older_catalogue_with_absolute_paths_is_converted(lib) -> None:
    rows = ["country,year,survey,version,kind,adaptation,aversion,path,"
            "has_yaml,producer,license,modules,library"]
    for r in CAT_ORDER[1:]:
        c, sv, v = r.split("/")
        rows.append(f"{c},{sv[4:8]},{sv[9:]},{v[len(sv) + 1:len(sv) + 4]},"
                    f"master,,,{fwd(lib)}/{r},0,,,,lib")
    write(lib / ".datalib" / "catalog.csv", "\n".join(rows) + "\n")
    scans(lib / ".datalib" / "scans.csv", root=fwd(lib))
    df = datalib.catalog(root=lib)
    assert sorted(df["relpath"]) == sorted(CAT_ORDER[1:])


def test_refresh_and_using_conflict_and_refresh_points_to_stata(lib) -> None:
    with pytest.raises(InvalidArgumentError, match="choose one"):
        datalib.catalog(root=lib, refresh=True, using=FXA / "catalog.csv")
    with pytest.raises(InvalidArgumentError, match="datalib catalog, clear refresh"):
        datalib.catalog(root=lib, refresh=True)


def test_a_missing_using_file_is_not_found(lib, env) -> None:
    with pytest.raises(NotFoundError, match="Catalogue file not found"):
        datalib.catalog(using=env.tmp / "nope.csv", root=lib)


# ---------------------------------------------------------------- the index


def save_lib_index(lib, **kw) -> Path:
    return pair(FXA / "index", lib / ".datalib" / "index" / "index", **kw)


def test_n_no_saved_index_names_the_walk(lib) -> None:
    with pytest.raises(NotFoundError, match="No saved index of") as e:
        datalib.index(use=True, root=lib)
    # datalib, index takes the root as library(); root() is r(198) there
    assert "datalib, index library(" in str(e.value)
    assert "root(" not in str(e.value)
    assert "Passed over your saved copy" not in str(e.value)


def test_n_the_index_beside_the_library_is_read_back(lib, capsys) -> None:
    save_lib_index(lib)
    df = datalib.index(use=True, root=lib)
    err = capsys.readouterr().err
    want = pd.read_csv(FXA / "index.csv", dtype=str, keep_default_na=False)
    assert list(df.columns) == ["relpath", "parent", "name", "ext", "depth",
                                "is_dir", "bytes", "looks_grammar", "abspath"]
    assert list(df["relpath"]) == list(want["relpath"])
    assert list(df["abspath"]) == [f"{fwd(lib)}/{r}" for r in want["relpath"]]
    assert str(df["depth"].dtype) == "Int64" and df["bytes"].isna().all()
    assert list(df["is_dir"]) == [0] * 5
    prov = df.attrs["datalib"]
    assert prov["kind"] == "index" and prov["by"] == "library"
    assert not prov["partial"] and prov["complete"] == "true"
    assert prov["nchk"] == 3 and prov["nmiss"] == 0
    assert "5 rows, the saved index of" in err
    assert "walked on HOST-A from X:/lib; read here under" in err


def test_n_index_using_rerooted_by_id(lib) -> None:
    df = datalib.index(using=FXA / "index.csv", root=lib)
    assert df.attrs["datalib"]["by"] == "id"
    assert df["abspath"].iloc[0] == f"{fwd(lib)}/.datalib/marker"


def test_o_newest_complete_wins_refused_passed_over_partial_last(lib, env, capsys) -> None:
    save_lib_index(lib)
    idxloc = saved._indexdirs(lib)["idxloc"]
    pair(FXA / "index", f"{idxloc}/index.partial",
         top={"created": '"2026-12-05T10:00:00"'},
         walk={"complete": "false", "stopped_by": '"maxnodes"'})
    df = datalib.index(use=True, root=lib)
    assert not df.attrs["datalib"]["partial"]
    assert df.attrs["datalib"]["by"] == "library"
    # the complete copy damaged: passed over, and the partial is served
    with open(lib / ".datalib" / "index" / "index.csv", "ab") as fh:
        fh.write(b"x\n")
    capsys.readouterr()
    df = datalib.index(use=True, root=lib)
    err = capsys.readouterr().err
    prov = df.attrs["datalib"]
    assert prov["partial"] and prov["nrefused"] == 1 and prov["by"] == "mirror"
    assert prov["complete_refused"] == 1
    assert "This index is PARTIAL" in err and "maxnodes() cap" in err
    # the copy passed over is named, and is said to be a complete walk saved
    assert "Note: passed over" in err and "index.csv, which does not match" in err
    assert "A complete walk is saved but could not be read" in err
    assert "No complete walk is saved" not in err


def test_o_a_partial_with_no_complete_walk_says_none_is_saved(lib, env, capsys) -> None:
    idxloc = saved._indexdirs(lib)["idxloc"]
    pair(FXA / "index", f"{idxloc}/index.partial",
         walk={"complete": "false", "stopped_by": '"maxnodes"'})
    capsys.readouterr()
    prov = datalib.index(use=True, root=lib).attrs["datalib"]
    err = capsys.readouterr().err
    assert prov["partial"] and prov["nrefused"] == 0 and prov["complete_refused"] == 0
    assert "No complete walk is saved; in Stata, datalib, index library(" in err
    assert "Note: passed over" not in err


def test_o_an_edited_partial_is_refused_and_not_counted_complete(lib, env, capsys) -> None:
    save_lib_index(lib)
    edit(lib / ".datalib" / "index" / "index.csv", "XAB_2018", "XAB_2019")
    idxloc = saved._indexdirs(lib)["idxloc"]
    p = pair(FXA / "index", f"{idxloc}/index.partial",
             walk={"complete": "false", "stopped_by": '"maxnodes"'})
    capsys.readouterr()
    prov = datalib.index(use=True, root=lib).attrs["datalib"]
    err = capsys.readouterr().err
    assert prov["nrefused"] == 1 and prov["complete_refused"] == 1
    assert "SHA-256" in prov["refused"][0]["why"]
    assert "A complete walk is saved but could not be read" in err
    # the partial edited too: both refused, nothing served
    edit(f"{p}.csv", "XAB_2018", "XAB_2019")
    with pytest.raises(IntegrityError, match="SHA-256"):
        datalib.index(use=True, root=lib)


def test_q_an_index_edited_after_it_was_saved_is_refused(lib, env) -> None:
    i = pair(FXA / "index", env.tmp / "i_sha")
    edit(f"{i}.csv", "XAB_2018", "XAB_2019")
    with pytest.raises(IntegrityError, match="SHA-256"):
        datalib.index(using=f"{i}.csv", root=lib)


def test_r_this_users_copy_walked_under_a_copy_of_the_library_is_named(lib, env) -> None:
    # Copying a library copies its id, so the copy shares its key here: an
    # index walked under the other folder is passed over, and said to be.
    copy = env.tmp / "lib_copy"
    shutil.copytree(lib, copy)
    idxloc = saved._indexdirs(copy)["idxloc"]
    assert idxloc == saved._indexdirs(lib)["idxloc"]
    pair(FXA / "index", f"{idxloc}/index",
         library={"root": f'"{fwd(lib)}"', "root_unc": '""'})
    res = saved._indexread(root=fwd(copy))
    assert not res["found"] and res["ndropped"] == 1 and res["nrefused"] == 0
    assert res["dropped"][0]["copyof"] == fwd(lib)
    assert "a copy of the other" in res["dropped"][0]["why"]
    with pytest.raises(NotFoundError) as e:
        datalib.index(use=True, root=copy)
    msg = str(e.value)
    assert "No saved index of" in msg and "Passed over your saved copy" in msg
    assert "one of the two is a copy of the other" in msg
    # under its own root it is served
    assert datalib.index(use=True, root=lib).attrs["datalib"]["by"] == "mirror"


def test_r_another_librarys_copy_is_passed_over_without_a_word(lib, env) -> None:
    # This library has no copy under its own key, so the other keys are
    # probed: nearly all of them hold other libraries' copies.
    locdir = saved._indexdirs(lib)["locdir"]
    pair(FXA / "index", f"{locdir}/index/id_someone_else/index",
         library={"id": '"44444444-4444-4444-8444-444444444444"',
                  "root": '"D:/elsewhere"', "root_unc": '""'})
    res = saved._indexread(root=fwd(lib))
    assert not res["found"] and res["ndropped"] == 0
    with pytest.raises(NotFoundError) as e:
        datalib.index(use=True, root=lib)
    assert "Passed over" not in str(e.value)


def test_using_and_path_together_are_refused(lib) -> None:
    with pytest.raises(InvalidArgumentError, match="Give one of them"):
        datalib.index("XAA", using=FXA / "index.csv", root=lib)


def test_o_every_copy_refused_is_named(lib) -> None:
    save_lib_index(lib)
    with open(lib / ".datalib" / "index" / "index.csv", "ab") as fh:
        fh.write(b"x\n")
    with pytest.raises(IntegrityError, match="index.csv does not match its sidecar"):
        datalib.index(use=True, root=lib)


def test_p_a_catalogue_scanned_after_the_walk_is_said(lib, capsys) -> None:
    save_lib_index(lib)
    save_lib_catalog(lib, stamp="2026-12-02T08:00:00")
    df = datalib.index(use=True, root=lib)
    assert df.attrs["datalib"]["catalog_newer"]
    assert "after this walk" in capsys.readouterr().err


def test_a_subtree_index_is_found_by_its_slug(lib) -> None:
    pair(FXA / "index", lib / ".datalib" / "index"
         / f"index__{saved._indexslug('XAA')}")
    assert len(datalib.index("XAA", use=True, root=lib)) == 5
    with pytest.raises(NotFoundError, match="path\\(XAB\\)"):
        datalib.index("XAB", use=True, root=lib)


def test_a_walk_points_to_stata_for_now(lib) -> None:
    with pytest.raises(InvalidArgumentError, match="datalib, index library\\("):
        datalib.index(root=lib)
