"""The integrity record formats are specified, and the examples obey the spec.

WHY THIS TEST EXISTS
--------------------
`00_documentation/provenance.md` specifies the manifest row and the
`<file>.provenance.json` sidecar that the NAS library has carried since
22 Nov 2026. The commands that will write and check them (deposit, verify,
mirror, retire, repair) are not built yet. Until they are, the spec is prose,
and prose drifts. This test pins it three ways:

1. A reference checker, below, written from the spec's tables. Every valid
   example in `qa/fixtures/integrity/sidecars/` passes it, and every broken one
   fails it for the reason `index.tsv` gives. The commands' own checkers must
   reach the same verdicts.
2. The field table in the spec names exactly the fields the checker knows, so a
   field added to one and not the other fails here.
3. The shared case list, `qa/fixtures/integrity/cases.csv`, is well-formed:
   unique ids, known commands, an expected result for each. Every leg will be
   tested against those ids.

Nothing in the package is changed or imported: this is the contract, recorded
before the code.
"""

from __future__ import annotations

import csv
import json
import re
from pathlib import Path

import pytest

REPO = Path(__file__).resolve().parents[2]
SPEC = REPO / "00_documentation" / "provenance.md"
FIX = REPO / "qa" / "fixtures" / "integrity"

SCHEMA = "datalib-provenance/1"
STATUSES = {"verified", "baseline", "damaged"}
READS = {"uncached", "server", "cached"}
HEX64 = re.compile(r"^[0-9a-f]{64}$")
DRIVE = re.compile(r"^[A-Za-z]:")
UTC = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$")
TOP = ["schema", "path", "format", "size_bytes", "mtime", "sha256", "integrity", "source", "copies"]
INTEGRITY = ["status", "checks", "verified_against", "hashed_at", "hashed_by"]
SOURCE = ["publisher", "collection", "origin"]
OPTIONAL = ["build"]
MANIFEST_COLS = ["path", "size_bytes", "sha256", "status", "action", "origin", "recorded_utc"]
COMMANDS = {"deposit", "verify", "mirror", "retire", "repair", "clone"}


def sidecar_problems(sc: dict) -> list[str]:
    """Everything wrong with a sidecar, per 00_documentation/provenance.md."""
    p: list[str] = []
    for k in TOP:
        if k not in sc:
            p.append(f"missing field: {k}")
    if p:
        return p
    if sc["schema"] != SCHEMA:
        p.append("schema is not datalib-provenance/1")
    path = sc["path"]
    if (not isinstance(path, str) or not path or path.startswith("/") or "\\" in path
            or DRIVE.match(path) or any(part in ("", ".", "..") for part in path.split("/"))):
        p.append("path is not a relative /-separated path")
        return p
    ext = path.rsplit("/", 1)[-1]
    want_fmt = ext.rsplit(".", 1)[-1].lower() if "." in ext else ""
    if sc["format"] != want_fmt:
        p.append("format is not the lower-case extension without the dot")
    if not isinstance(sc["size_bytes"], int) or isinstance(sc["size_bytes"], bool) or sc["size_bytes"] < 0:
        p.append("size_bytes is not a non-negative integer")
    if not isinstance(sc["mtime"], str) or not UTC.match(sc["mtime"]):
        p.append("mtime is not YYYY-MM-DDTHH:MM:SSZ")
    integ = sc["integrity"]
    for k in INTEGRITY:
        if k not in integ:
            p.append(f"missing field: integrity.{k}")
    if any(x.startswith("missing field: integrity.") for x in p):
        return p
    if not isinstance(integ["checks"], list) or not all(isinstance(x, str) for x in integ["checks"]):
        p.append("integrity.checks is not a list of strings")
    if not isinstance(integ["verified_against"], list) or not all(isinstance(v, dict) for v in integ["verified_against"]):
        p.append("integrity.verified_against is not a list of objects")
        return p
    if not isinstance(integ["hashed_by"], str) or not integ["hashed_by"]:
        p.append("integrity.hashed_by is not a non-empty string")
    status = integ["status"]
    if status not in STATUSES:
        p.append("integrity.status is not verified, baseline or damaged")
    if status == "damaged":
        if sc["sha256"] is not None:
            p.append("a damaged file records no hash")
        if not integ.get("note"):
            p.append("a damaged file needs integrity.note")
    elif not isinstance(sc["sha256"], str) or not HEX64.match(sc["sha256"]):
        p.append("sha256 is not 64 lower-case hex characters")
    if status == "verified" and not any(
        v.get("matched") is True and v.get("type") != "copy_check" for v in integ["verified_against"]
    ):
        p.append("verified needs a matched comparison other than copy_check")
    for v in integ["verified_against"]:
        if not {"type", "ref", "matched"} <= set(v):
            p.append("verified_against entry lacks type, ref or matched")
    if not isinstance(integ["hashed_at"], str) or not UTC.match(integ["hashed_at"]):
        p.append("integrity.hashed_at is not YYYY-MM-DDTHH:MM:SSZ")
    for k in SOURCE:
        if not isinstance(sc["source"].get(k), str):
            p.append(f"missing field: source.{k}")
    if not sc["source"].get("origin"):
        p.append("source.origin is empty")
    if not isinstance(sc["copies"], list):
        p.append("copies is not a list")
        return p
    for c in sc["copies"]:
        if not isinstance(c, dict) or not {"store", "path", "at", "by", "read", "sha256_matched"} <= set(c):
            p.append("copies entry lacks a field")
        elif c["read"] not in READS:
            p.append("copies[].read is not uncached, server or cached")
        elif c["sha256_matched"] is not True:
            p.append("copies[] records a copy whose hash did not match")
    if "build" in sc and not isinstance(sc["build"], dict):
        p.append("build is not an object")
    return p


def row_agrees(sc: dict, row: dict) -> list[str]:
    """A sidecar must say what its manifest row says."""
    p = []
    if sc["path"] != row["path"]:
        p.append("path differs from the row")
    if str(sc["size_bytes"]) != row["size_bytes"]:
        p.append("size differs from the row")
    if (sc["sha256"] or "") != row["sha256"]:
        p.append("sha256 differs from the row")
    if sc["integrity"]["status"] != row["status"]:
        p.append("status differs from the row")
    return p


def _index() -> list[dict]:
    with open(FIX / "sidecars" / "index.tsv", encoding="utf-8", newline="") as fh:
        return list(csv.DictReader(fh, delimiter="\t"))


def _load(name: str) -> dict:
    return json.loads((FIX / "sidecars" / name).read_text(encoding="utf-8"))


@pytest.mark.parametrize("case", _index(), ids=lambda c: c["file"])
def test_example_sidecars_get_the_expected_verdict(case: dict) -> None:
    problems = sidecar_problems(_load(case["file"]))
    if case["valid"] == "1":
        assert problems == [], f"{case['file']} should be valid: {problems}"
    else:
        assert problems == [case["expected_problem"]], (
            f"{case['file']} should fail for exactly one reason, "
            f"'{case['expected_problem']}'; got {problems}"
        )


def test_every_example_file_is_indexed() -> None:
    on_disk = {p.name for p in (FIX / "sidecars").glob("*.json")}
    assert on_disk == {c["file"] for c in _index()}


def test_the_example_manifest_is_well_formed_and_agrees_with_its_sidecars() -> None:
    raw = (FIX / "xlib.tsv").read_bytes()
    assert b"\r" not in raw, "the manifest must use LF line endings"
    rows = list(csv.DictReader(raw.decode("utf-8").splitlines(), delimiter="\t"))
    assert list(rows[0].keys()) == MANIFEST_COLS
    paths = [r["path"] for r in rows]
    assert paths == sorted(paths, key=lambda s: s.encode("utf-8")), "rows must be sorted by path"
    assert len(paths) == len(set(paths)), "one row per path"
    by_path = {r["path"]: r for r in rows}
    valid = [c["file"] for c in _index() if c["valid"] == "1"]
    for name in valid:
        sc = _load(name)
        assert row_agrees(sc, by_path[sc["path"]]) == [], name
    for r in rows:
        assert (r["status"] == "damaged") == (r["sha256"] == ""), f"{r['path']}: hash and status disagree"


def test_a_sidecar_rewritten_with_its_file_is_caught_by_the_row() -> None:
    """Rule 3: file and sidecar agreeing with each other is not enough."""
    rows = {r["path"]: r for r in csv.DictReader(
        (FIX / "xlib.tsv").read_text(encoding="utf-8").splitlines(), delimiter="\t")}
    sc = _load("valid_baseline.json")
    sc["sha256"] = "0" * 64
    assert sidecar_problems(sc) == []
    assert row_agrees(sc, rows[sc["path"]]) == ["sha256 differs from the row"]


def _spec_table_fields() -> set[str]:
    """Field names in the spec's sidecar table (first column, back-quoted)."""
    text = SPEC.read_text(encoding="utf-8")
    table = text.split("| Field | Required | Content |", 1)[1].split("\n\n", 1)[0]
    out = set()
    for line in table.splitlines()[2:]:
        for name in re.findall(r"`([a-z_.0-9]+)`", line.split("|")[1]):
            out.add(name)
    return out


def test_the_spec_table_names_exactly_the_checked_fields() -> None:
    known = (set(TOP) - {"integrity", "source"}) | {f"integrity.{k}" for k in INTEGRITY + ["note"]} \
        | {f"source.{k}" for k in SOURCE} | set(OPTIONAL)
    assert _spec_table_fields() == known


def test_the_spec_lists_the_manifest_columns_in_order() -> None:
    text = SPEC.read_text(encoding="utf-8")
    table = text.split("| Column | Content |", 1)[1].split("\n\n", 1)[0]
    cols = [re.search(r"`([a-z_0-9]+)`", ln.split("|")[1]).group(1) for ln in table.splitlines()[2:]]
    assert cols == MANIFEST_COLS


def test_the_shared_cases_are_well_formed() -> None:
    with open(FIX / "cases.csv", encoding="utf-8", newline="") as fh:
        cases = list(csv.DictReader(fh))
    ids = [c["case_id"] for c in cases]
    assert len(ids) == len(set(ids)), "case ids must be unique"
    assert all(re.fullmatch(r"INT-\d{2}", i) for i in ids)
    assert ids == sorted(ids)
    for c in cases:
        assert c["command"] in COMMANDS, c
        assert c["setup"].strip() and c["expected"].strip(), c
