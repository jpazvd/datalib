"""Offline tests for pipelines/mics/py/mics_ddi.py (no network, temporary folders only).

Each test pins a behaviour that the PR #174 review found missing or wrong."""
import argparse
import calendar
import hashlib
import importlib.util
import json
import os
import time
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parents[2] / "pipelines" / "mics" / "py" / "mics_ddi.py"
# pipelines/ is private: the public mirror's sync copies python/tests but not
# pipelines/, then runs these tests there (sync-to-public.yml), as
# test_install_freshness does for scripts/.
if not SCRIPT.is_file():
    pytest.skip("pipelines/ is not shipped to the public mirror", allow_module_level=True)
_spec = importlib.util.spec_from_file_location("mics_ddi", SCRIPT)
m = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(m)

DDI = (b'<?xml version="1.0" encoding="UTF-8"?>\n'
       b'<codeBook ID="AFG_1997_MICS_v01_M" version="2.5" xmlns="ddi:codebook:2_5">'
       b'<stdyDscr><citation><titlStmt><titl>MICS 1997</titl></titlStmt></citation></stdyDscr>'
       b'</codeBook>\n')
IDNO = "AFG_1997_MICS_v01_M"
SDIR = "AFG/AFG_1997_MICS/AFG_1997_MICS_v01_M"
REL = f"{SDIR}/Doc/{IDNO}.ddi.xml"


# ------------------------------------------------------------------ registry
REGISTRY = """\
# comment line
wb:
  base_url: https://microdata.worldbank.org/index.php/api
  auth_type: x-api-key
mine:   # a mirror, with a comment on the section line
  base_url: http://127.0.0.1:1/api   # inline comment
  auth_type: none
Quoted:
  base_url: "https://quoted.example/api/"
  auth_type: 'none'
"""


def test_registry_section_with_comment_does_not_leak_into_previous_entry():
    assert m.parse_registry(REGISTRY, "wb")["base_url"] == "https://microdata.worldbank.org/index.php/api"
    assert m.parse_registry(REGISTRY, "wb")["auth_type"] == "x-api-key"
    assert m.parse_registry(REGISTRY, "mine")["base_url"] == "http://127.0.0.1:1/api"


def test_registry_strips_quotes_and_ignores_case(tmp_path, monkeypatch):
    reg = tmp_path / "catalogs.yaml"
    reg.write_text(REGISTRY, encoding="utf-8")
    monkeypatch.setattr(m, "REGISTRIES", [reg])
    assert m.resolve_catalog("quoted")[0] == "https://quoted.example/api"
    assert m.resolve_catalog("MINE")[0] == "http://127.0.0.1:1/api"
    with pytest.raises(SystemExit, match="needs auth"):
        m.resolve_catalog("wb")
    with pytest.raises(SystemExit, match="not found"):
        m.resolve_catalog("nope")


def test_bundled_registry_resolves_ihsn():
    assert m.resolve_catalog("ihsn")[0] == "https://catalog.ihsn.org/index.php/api"


# ------------------------------------------------------------------ XML check
def test_codebook_accepts_a_full_ddi(tmp_path):
    f = tmp_path / "ok.xml"
    f.write_bytes(DDI)
    assert m.codebook_root(f) == (IDNO, "2.5")


@pytest.mark.parametrize("body", [DDI[:120], b'<NotAcodeBook ID="X"/>', b""])
def test_codebook_rejects_truncated_wrong_or_empty(tmp_path, body):
    f = tmp_path / "bad.xml"
    f.write_bytes(body)
    with pytest.raises(Exception):
        m.codebook_root(f)


# ------------------------------------------------------------------ folder mapping
DIRS = {"SOM/SOM_2000_MICS/SOM_2000_MICS_v01_M", "VNM/VNM_2010_MICS/VNM_2010_MICS_v01_M",
        "XKX/XKX_2019_MICS/XKX_2019_MICS_v01_M", "GEO/GEO_1999_MICS/GEO_1999_MICS_v01_M"}


def _map(idno, ys, idnos):
    return m.map_to_folder(idno, ys, DIRS, m.claimed_folders(idnos, DIRS))


def test_no_match_on_a_neighbouring_year_alone():
    # SOM_1999 must not land in SOM_2000's folder, which its own record claims.
    idnos = ["SOM_1999_MICS_v01_M", "SOM_2000_MICS_v01_M"]
    assert _map("SOM_1999_MICS_v01_M", 1999, idnos) == ("none", "SOM/SOM_1999_MICS/SOM_1999_MICS_v01_M")
    assert _map("SOM_2000_MICS_v01_M", 2000, idnos)[0] == "exact"


def test_start_year_matches_only_an_unclaimed_folder():
    assert _map("VNM_2011_MICS_v01_M", 2010, ["VNM_2011_MICS_v01_M"]) == \
        ("year_start", "VNM/VNM_2010_MICS/VNM_2010_MICS_v01_M")
    claimed = ["VNM_2011_MICS_v01_M", "VNM_2010_MICS_v01_M"]
    assert _map("VNM_2011_MICS_v01_M", 2010, claimed)[0] == "none"


def test_alias_and_override():
    assert _map("KSV_2019_MICS_v01_M", 2019, ["KSV_2019_MICS_v01_M"]) == \
        ("alias", "XKX/XKX_2019_MICS/XKX_2019_MICS_v01_M")
    assert _map("GEO_2000_MICS_v01_M", 2000, ["GEO_2000_MICS_v01_M"]) == \
        ("override", "GEO/GEO_1999_MICS/GEO_1999_MICS_v01_M")


# ------------------------------------------------------------------ deposit
@pytest.fixture
def work(tmp_path, monkeypatch):
    w = tmp_path / "work"
    (w / "cache").mkdir(parents=True)
    (w / "cache" / f"{IDNO}.ddi.xml").write_bytes(DDI)
    h = hashlib.sha256(DDI).hexdigest()
    plan = {"idno": IDNO, "nation": "Afghanistan", "title": "MICS 1997", "year_start": "1997",
            "year_end": "1997", "catalog": "ihsn", "catalog_id": "1", "catalog_url": "u",
            "ddi_url": f"https://x/catalog/ddi/{IDNO}", "match": "exact", "survey_dir": SDIR,
            "dest_rel": REL}
    inv = {"idno": IDNO, "bytes": str(len(DDI)), "sha256": h, "ddi_url": plan["ddi_url"],
           "codebook_id": IDNO, "codebook_version": "2.5", "fetched_utc": "2026-12-10T00:00:00Z"}
    m.write_tsv(w / "ddi_plan.tsv", [plan], m.PLAN_FIELDS)
    m.write_tsv(w / "ddi_inventory.tsv", [inv], m.INV_FIELDS)
    monkeypatch.setattr(m, "W", w)
    lib = tmp_path / "lib" / "datalib"
    lib.mkdir(parents=True)
    return w, lib, plan, inv


def _deposit(lib, **kw):
    a = argparse.Namespace(to=[str(lib)], apply=True, workers=2, create_missing=False, only=None,
                           library_name=None, skip_manifest=None)
    for k, v in kw.items():
        setattr(a, k, v)
    return m.cmd_deposit(a)


def _manifest_rows(w):
    return [r for f in sorted(w.glob("manifest_rows_*.tsv")) for r in m.read_tsv(f)]


def _utc(p):
    """A file's modification time as dl_integrity.py writes and checks it (#238)."""
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(os.stat(p).st_mtime))


def test_copy_writes_file_sidecar_and_skeleton(work):
    w, lib, _, inv = work
    assert _deposit(lib) == 0
    dest = lib / REL
    assert hashlib.sha256(dest.read_bytes()).hexdigest() == inv["sha256"]
    raw = Path(str(dest) + ".provenance.json").read_bytes()
    side = json.loads(raw.decode("utf-8"))
    assert side["path"] == f"datalib/{REL}" and side["sha256"] == inv["sha256"]
    assert b"\r" not in raw                     # LF, like the sidecars dl_integrity.py writes
    # The placed file's time, which the library's verify compares to the second,
    # not the download time (#238); the download time stays in source.origin.
    assert side["mtime"] == _utc(dest)
    assert f"(fetched {inv['fetched_utc']})" in side["source"]["origin"]
    assert all((lib / SDIR / s).is_dir() for s in m.SKELETON)
    assert not list(lib.rglob("*.part"))
    assert [r["path"] for r in _manifest_rows(w)] == [f"datalib/{REL}"]


def test_resume_adds_a_missing_sidecar(work):
    w, lib, plan, inv = work
    _deposit(lib)
    dest = lib / REL
    side = Path(str(dest) + ".provenance.json")
    side.unlink()
    # A file placed by an earlier run, at a time that is neither the download
    # time nor now: the added sidecar must carry the file's own time (#238).
    t = calendar.timegm((2026, 12, 11, 12, 0, 0))
    os.utime(dest, (t, t))
    assert m.deposit_one(lib, "datalib", plan, inv, False, False, "h")[1].startswith("present, sidecar missing")
    assert _deposit(lib) == 0
    assert side.exists()
    raw = side.read_bytes()
    assert json.loads(raw.decode("utf-8"))["mtime"] == "2026-12-11T12:00:00Z" == _utc(dest)
    assert b"\r" not in raw


def test_rerun_on_another_day_adds_no_manifest_row(work):
    w, lib, _, _ = work
    _deposit(lib)
    (f,) = w.glob("manifest_rows_*.tsv")
    f.rename(f.with_name(f.name[:-15] + "_2000-01-01.tsv"))      # pretend it was an earlier day
    _deposit(lib)
    assert len(_manifest_rows(w)) == 1


def test_skip_manifest_suppresses_known_rows(work, tmp_path):
    w, lib, _, inv = work
    known = tmp_path / "datalib.tsv"
    m.write_tsv(known, [{"path": f"datalib/{REL}", "size_bytes": inv["bytes"], "sha256": inv["sha256"],
                         "status": "baseline", "action": "deposit", "origin": "o",
                         "recorded_utc": "t"}], m.MANIFEST_FIELDS)
    _deposit(lib, skip_manifest=[known])
    assert _manifest_rows(w) == []


def test_conflict_leaves_existing_file_alone(work):
    w, lib, plan, inv = work
    dest = lib / REL
    dest.parent.mkdir(parents=True)
    dest.write_bytes(b"someone else's file")
    assert _deposit(lib) == 1
    assert dest.read_bytes() == b"someone else's file"


def test_place_never_replaces(tmp_path):
    tmp, dest = tmp_path / "a.part", tmp_path / "a"
    tmp.write_bytes(b"new")
    dest.write_bytes(b"old")
    with pytest.raises(FileExistsError):
        m.place(tmp, dest)
    assert dest.read_bytes() == b"old"


def test_os_error_is_logged_against_its_own_path(work):
    w, lib, plan, inv = work
    (lib / SDIR).mkdir(parents=True)
    (lib / SDIR / "Doc").write_bytes(b"a file where the Doc folder should be")
    rel, status, _ = m.deposit_one(lib, "datalib", plan, inv, True, False, "h")
    assert rel == REL and status.startswith("FAILED")


def test_dry_run_names_the_subfolders_it_would_add(work):
    w, lib, plan, inv = work
    (lib / SDIR / "Doc").mkdir(parents=True)
    status = m.deposit_one(lib, "datalib", plan, inv, False, False, "h")[1]
    assert status.startswith("would copy (would add") and "Programs" in status
    assert not (lib / SDIR / "Programs").exists()


def test_none_match_needs_create_missing(work):
    w, lib, plan, inv = work
    plan = dict(plan, match="none")
    assert m.deposit_one(lib, "datalib", plan, inv, True, False, "h")[1].startswith("skipped")
    assert m.deposit_one(lib, "datalib", plan, inv, True, True, "h")[1] == "copied"


def test_root_without_a_name_needs_library_name(work):
    w, lib, _, _ = work
    with pytest.raises(SystemExit, match="library-name"):
        _deposit(Path(lib.anchor))
