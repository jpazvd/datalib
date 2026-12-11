"""datalib_clone: local copies of library files, each checked against the manifest.

Never touches a real library: every case builds a source library, a manifest
and a destination under pytest's tmp_path. The same cases, under the same ids,
are in R/tests/testthat/test-clone.R and qa/test_clone.do (CLN-*), so the three
legs are held to one behaviour. One case is Stata's alone: CLN-12, the r()
scalars and macros, which have no counterpart in a returned data frame.
"""

from __future__ import annotations

import hashlib
import os
from pathlib import Path

import pytest

import datalib as dl
from datalib.errors import IntegrityError, InvalidArgumentError

pd = pytest.importorskip("pandas")

LIB = "datalib-tst"
V = "XAA/XAA_2015_XHS/XAA_2015_XHS_v01_M"
#: a real survey acronym carries a hyphen (WLD_2017_PISA-D, EAP_2019_SEA-PLM)
W = "WLD/WLD_2017_PISA-D/WLD_2017_PISA-D_v01_M"

FILES = {
    f"{V}/Data/Original/a.zip": b"alpha payload\n",
    f"{V}/Data/Original/b.csv": b"id,x\n1,2\n",
    f"{V}/Doc/Reports/r.pdf": b"%PDF report\n",
    f"{V}/Doc/Reports/unrec.txt": b"not in the manifest\n",
    f"{V}/Programs/bad.do": b"the NAS copy is not what was recorded\n",
    f"{V}/Programs/dmg.do": b"damaged in the library\n",
    f"{V}/Doc/Sizes/nosize.txt": b"no size recorded\n",
    f"{W}/Data/x.csv": b"pisa-d\n",
}


def sha(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


@pytest.fixture
def lib(tmp_path: Path):
    """(root, manifest dir, destination) for a small library with a manifest."""
    root = tmp_path / "nas" / LIB
    for rel, b in FILES.items():
        p = root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(b)
    # a sidecar beside a file: machinery, never cloned
    (root / f"{V}/Data/Original/a.zip.provenance.json").write_text("{}", encoding="utf-8")
    man = tmp_path / "manifest"
    man.mkdir()
    rows = ["path\tsize_bytes\tsha256\tstatus\taction\torigin\trecorded_utc"]
    for rel, b in FILES.items():
        if rel.endswith("unrec.txt"):
            continue
        h, st = sha(b), "baseline"
        if rel.endswith("bad.do"):
            h = sha(b"what the file was when it was recorded\n")
        if rel.endswith("dmg.do"):
            h, st = "", "damaged"
        size = "" if rel.endswith("nosize.txt") else str(len(b))
        rows.append(f"{LIB}/{rel}\t{size}\t{h}\t{st}\tfingerprint\ttest\t2026-11-25T00:00:00Z")
    (man / f"{LIB}.tsv").write_text("\n".join(rows) + "\n", encoding="utf-8")
    return root, man, tmp_path / "local"


def run(lib, paths, **kw):
    root, man, to = lib
    kw.setdefault("manifest", man)
    return dl.clone(paths, to, root=root, **kw)


def parts_in(folder: Path) -> list[str]:
    """Any temporary copy left in a folder (``<file>.<pid>.part``)."""
    return sorted(p.name for p in folder.glob("*.part")) if folder.is_dir() else []


def manifest_plus(lib, tmp_path: Path, extra: str) -> Path:
    """A copy of the fixture manifest with ``extra`` rows appended."""
    man2 = tmp_path / "manifest2"
    man2.mkdir()
    text = (lib[1] / f"{LIB}.tsv").read_text(encoding="utf-8")
    (man2 / f"{LIB}.tsv").write_text(text + extra, encoding="utf-8")
    return man2


def test_signature_and_alias():
    assert dl.datalib_clone is dl.clone


def test_CLN1_copies_a_recorded_file(lib):
    out = run(lib, f"{V}/Data/Original/a.zip")
    assert list(out.columns) == ["path", "status", "check", "reason", "local", "bytes"]
    assert out.status.tolist() == ["copied"] and out.check.tolist() == ["sha256"]
    local = lib[2] / V / "Data/Original/a.zip"
    assert local.read_bytes() == FILES[f"{V}/Data/Original/a.zip"]
    assert parts_in(local.parent) == []
    assert out.bytes.tolist() == [len(FILES[f"{V}/Data/Original/a.zip"])]


def test_CLN2_a_matching_local_copy_is_kept(lib):
    run(lib, f"{V}/Data/Original/a.zip")
    assert run(lib, f"{V}/Data/Original/a.zip").status.tolist() == ["kept"]
    out = run(lib, f"{V}/Data/Original/a.zip", verify="size")
    assert out.status.tolist() == ["kept"] and out.check.tolist() == ["size"]


def test_CLN3_a_corrupt_local_copy_is_replaced_under_sha256(lib):
    run(lib, f"{V}/Data/Original/a.zip")
    local = lib[2] / V / "Data/Original/a.zip"
    good = local.read_bytes()
    local.write_bytes(bytes(len(good)))          # same size, different bytes
    # the size check cannot see it: that is its documented limit
    assert run(lib, f"{V}/Data/Original/a.zip", verify="size").status.tolist() == ["kept"]
    out = run(lib, f"{V}/Data/Original/a.zip")
    assert out.status.tolist() == ["copied"]
    assert "did not match" in out.reason[0]
    assert local.read_bytes() == good


def test_CLN4_a_source_that_differs_from_its_record_is_refused(lib):
    rel = f"{V}/Programs/bad.do"
    with pytest.raises(IntegrityError) as ei:
        run(lib, rel)
    res = ei.value.result
    assert res.status.tolist() == ["failed"]
    assert "does not match the recorded sha256" in res.reason[0]
    local = lib[2] / rel
    assert not local.exists() and parts_in(local.parent) == []


def test_CLN4b_a_mismatching_local_copy_is_moved_aside_when_it_cannot_be_refreshed(lib):
    rel = f"{V}/Programs/bad.do"
    local = lib[2] / rel
    local.parent.mkdir(parents=True)
    local.write_bytes(b"stale")
    with pytest.raises(IntegrityError) as ei:
        run(lib, rel)
    assert "moved to bad.do.mismatch" in ei.value.result.reason[0]
    assert not local.exists()
    assert Path(str(local) + ".mismatch").read_bytes() == b"stale"


def test_CLN5_an_unrecorded_file_is_refused_unless_asked(lib):
    rel = f"{V}/Doc/Reports/unrec.txt"
    with pytest.raises(IntegrityError) as ei:
        run(lib, rel)
    assert "no recorded checksum" in ei.value.result.reason[0]
    assert not (lib[2] / rel).exists()
    out = run(lib, rel, unrecorded=True)
    assert out.status.tolist() == ["copied"] and out.check.tolist() == ["none"]
    assert run(lib, rel, unrecorded=True).status.tolist() == ["kept"]


def test_CLN6_a_damaged_row_is_refused_even_with_unrecorded(lib):
    with pytest.raises(IntegrityError) as ei:
        run(lib, f"{V}/Programs/dmg.do", unrecorded=True)
    assert "damaged" in ei.value.result.reason[0]


def test_CLN7_a_folder_selects_its_files_and_the_shorthand_expands(lib):
    out = run(lib, "XAA_2015_XHS_v01_M/Data/Original")
    assert out.path.tolist() == [f"{V}/Data/Original/a.zip", f"{V}/Data/Original/b.csv"]
    assert out.status.tolist() == ["copied", "copied"]
    # the sidecar is machinery and is not cloned
    assert not (lib[2] / V / "Data/Original/a.zip.provenance.json").exists()
    out = run(lib, ["XAA_2015_XHS/XAA_2015_XHS_v01_M/Data/Original/a.zip",
                    f"{V}/Data/Original/b.csv"])
    assert out.status.tolist() == ["kept", "kept"]


def test_CLN7b_a_folder_mixing_good_and_bad_files_reports_every_one(lib):
    with pytest.raises(IntegrityError) as ei:
        run(lib, f"{V}/Programs")
    res = ei.value.result
    assert res.path.tolist() == [f"{V}/Programs/bad.do", f"{V}/Programs/dmg.do"]
    assert res.status.tolist() == ["failed", "failed"]


def test_CLN8_a_file_missing_at_the_source_fails(lib):
    rel = f"{V}/Data/Original/a.zip"
    (lib[0] / rel).unlink()
    with pytest.raises(IntegrityError) as ei:
        run(lib, rel)
    assert "not found at the source" in ei.value.result.reason[0]


def test_CLN8b_a_local_copy_is_kept_while_the_source_is_unreachable(lib):
    rel = f"{V}/Data/Original/a.zip"
    run(lib, rel)
    root, man, to = lib
    out = dl.clone(rel, to, root=root.parent / "offline" / LIB, manifest=man)
    assert out.status.tolist() == ["kept"]


def test_CLN9_the_manifest_is_required_and_must_name_the_library(lib, monkeypatch):
    monkeypatch.delenv("DATALIB_MANIFEST", raising=False)
    root, man, to = lib
    with pytest.raises(InvalidArgumentError, match="no manifest"):
        dl.clone(f"{V}/Data/Original/a.zip", to, root=root)
    with pytest.raises(InvalidArgumentError, match="datalib-tst.tsv"):
        dl.clone(f"{V}/Data/Original/a.zip", to, root=root, manifest=man.parent)
    monkeypatch.setenv("DATALIB_MANIFEST", str(man / f"{LIB}.tsv"))
    assert dl.clone(f"{V}/Data/Original/a.zip", to, root=root).status.tolist() == ["copied"]


def test_CLN10_paths_must_stay_inside_the_library(lib):
    for bad in ("C:/x/a.zip", "/abs/a.zip", f"{V}/../../etc", ""):
        with pytest.raises(InvalidArgumentError):
            run(lib, bad)


def test_CLN11_verify_takes_two_values(lib):
    with pytest.raises(InvalidArgumentError, match="verify"):
        run(lib, f"{V}/Data/Original/a.zip", verify="md5")


def test_CLN13_a_failed_final_rename_is_reported_and_leaves_no_part(lib):
    a, b = f"{V}/Data/Original/a.zip", f"{V}/Data/Original/b.csv"
    blocker = lib[2] / a                       # a folder where the file should land
    blocker.mkdir(parents=True)
    (blocker / "keep.txt").write_bytes(b"x")
    with pytest.raises(IntegrityError) as ei:
        run(lib, [a, b])
    res = ei.value.result
    assert res.status.tolist() == ["failed", "copied"]      # the next file still runs
    assert "could not move the verified copy into place" in res.reason[0]
    assert parts_in(blocker.parent) == []


def test_CLN14_a_manifest_row_that_leaves_the_library_is_ignored(lib, tmp_path):
    root, man, to = lib
    secret = b"outside\n"
    (root.parent / "outside.txt").write_bytes(secret)
    man2 = manifest_plus(lib, tmp_path, f"{LIB}/{V}/Data/../../../../../outside.txt\t"
                         f"{len(secret)}\t{sha(secret)}\tbaseline\tfingerprint\ttest\t"
                         f"2026-11-25T00:00:00Z\n")
    out = dl.clone(f"{V}/Data", to, root=root, manifest=man2)
    assert out.path.tolist() == [f"{V}/Data/Original/a.zip", f"{V}/Data/Original/b.csv"]
    assert out.status.tolist() == ["copied", "copied"]
    assert not (tmp_path / "outside.txt").exists()          # where the row pointed
    assert sorted(tmp_path.rglob("outside.txt")) == [root.parent / "outside.txt"]


def test_CLN15_to_must_lie_outside_the_library_root(lib):
    root, man, to = lib
    a = f"{V}/Data/Original/a.zip"
    bad = [root, Path(str(root) + "/"), root / "XAA", root.parent]
    if os.name == "nt":
        bad.append(Path(str(root).upper()))               # one folder, whatever the case
    for t in bad:
        with pytest.raises(InvalidArgumentError, match="outside the library"):
            dl.clone(a, t, root=root, manifest=man)
    # a sibling whose name merely starts with the root's is outside it
    out = dl.clone(a, root.parent / f"{LIB}-local", root=root, manifest=man)
    assert out.status.tolist() == ["copied"]


def test_CLN16_the_shorthand_takes_hyphenated_survey_names(lib):
    out = run(lib, "WLD_2017_PISA-D_v01_M/Data")
    assert out.path.tolist() == [f"{W}/Data/x.csv"] and out.status.tolist() == ["copied"]
    out = run(lib, "WLD_2017_PISA-D/WLD_2017_PISA-D_v01_M/Data/x.csv")
    assert out.path.tolist() == [f"{W}/Data/x.csv"] and out.status.tolist() == ["kept"]


def test_CLN17_a_path_matching_a_row_only_when_case_is_ignored_is_refused(lib):
    a = f"{V}/Data/Original/a.zip"
    for p in (a.lower(), a.replace("Original", "ORIGINAL")):
        with pytest.raises(IntegrityError) as ei:
            run(lib, p, unrecorded=True)                    # not even unverified
        res = ei.value.result
        assert res.status.tolist() == ["failed"]
        assert "the case differs" in res.reason[0] and a in res.reason[0]
    assert not (lib[2] / a).exists()


def test_CLN18_a_mismatching_local_copy_that_cannot_be_moved_aside_says_so(lib):
    rel = f"{V}/Programs/bad.do"
    local = lib[2] / rel
    local.parent.mkdir(parents=True)
    local.write_bytes(b"stale")
    aside = Path(str(local) + ".mismatch")                  # a folder in the way
    aside.mkdir()
    (aside / "keep.txt").write_bytes(b"x")
    with pytest.raises(IntegrityError) as ei:
        run(lib, rel)
    reason = ei.value.result.reason[0]
    assert "could not be moved aside" in reason and "was moved" not in reason
    assert local.read_bytes() == b"stale"


def test_CLN19_a_damaged_row_leaves_a_local_copy_in_place(lib):
    rel = f"{V}/Programs/dmg.do"
    local = lib[2] / rel
    local.parent.mkdir(parents=True)
    local.write_bytes(b"my earlier copy")
    with pytest.raises(IntegrityError) as ei:
        run(lib, rel)
    reason = ei.value.result.reason[0]
    assert "damaged" in reason and "left in place" in reason
    assert local.read_bytes() == b"my earlier copy"
    assert not Path(str(local) + ".mismatch").exists()


def test_CLN20_verify_ignores_case_and_a_missing_size_is_hashed(lib):
    assert run(lib, f"{V}/Data/Original/a.zip", verify="SHA256").status.tolist() == ["copied"]
    n = f"{V}/Doc/Sizes/nosize.txt"
    assert run(lib, n).status.tolist() == ["copied"]
    out = run(lib, n, verify="size")
    assert out.status.tolist() == ["kept"] and out.check.tolist() == ["sha256"]
    assert pd.isna(out.bytes[0])


def test_CLN21_a_manifest_that_lists_a_path_twice_is_refused(lib, tmp_path):
    root, man, to = lib
    man2 = manifest_plus(lib, tmp_path, f"{LIB}/{V}/Data/Original/a.zip\t13\t{'0' * 64}\t"
                         f"baseline\tfingerprint\ttest\t2026-11-25T00:00:00Z\n")
    with pytest.raises(InvalidArgumentError, match="twice"):
        dl.clone(f"{V}/Data/Original/a.zip", to, root=root, manifest=man2)


def test_CLN22_a_folder_is_reported_in_byte_order(lib):
    root = lib[0]
    for name in ("a.txt", "_c.txt", "Z.txt", "B.txt"):
        p = root / V / "Order" / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(name.encode())
    out = run(lib, f"{V}/Order", unrecorded=True)
    assert [x.rsplit("/", 1)[1] for x in out.path] == ["B.txt", "Z.txt", "_c.txt", "a.txt"]


def test_the_stata_leg_stops_loading_before_its_python_block_without_python():
    """datalib_clone.ado defines its Python half when it loads. A Stata whose
    Python link does not work fails that block with a bare r(7100) -- the load
    fails, and the command never reaches its rc-198 explanation (measured on
    Stata 17 with a Python it cannot load). So the file must stop reading
    before the block when Python is absent: the guard lines precede it."""
    ado = Path(__file__).resolve().parents[2] / "stata" / "src" / "d" / "datalib_clone.ado"
    lines = [x.strip() for x in ado.read_text(encoding="utf-8").splitlines()]
    top = lines.index("python:")                 # the one top-level block
    before = [x for x in lines[:top] if x and not x.startswith("*")][-4:]
    assert before == ["if (c(stata_version) < 16) exit", "version 16",
                      "capture python: import hashlib", "if (_rc) exit"]
