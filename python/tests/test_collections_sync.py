"""The three copies of the collection registry must be byte-identical.

Each leg ships its own copy of collections.yml, because each installs on its
own: datalib.pkg can only ship files under stata/src/, an R package only what
is under R/, a wheel only what is under python/datalib/. All three read it for
the same decision -- how an undeclared HLT or IPUMS adaptation joins -- so a
copy that drifts makes the legs load the same files differently, which is the
divergence the registry exists to remove.

BYTE identity, not payload identity (contrast test_registry_sync.py, whose two
catalogs.yaml copies deliberately carry different headers). These copies share
one header that names all three, so there is no reason for any byte to differ,
and comparing bytes also catches a key-order or formatting edit that a YAML
parser would forgive.
"""

from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
COPIES = [
    ROOT / "stata" / "src" / "registry" / "collections.yml",
    ROOT / "R" / "inst" / "collections.yml",
    ROOT / "python" / "datalib" / "collections.yml",
]


def test_every_copy_exists():
    missing = [str(p.relative_to(ROOT)) for p in COPIES if not p.is_file()]
    assert not missing, f"collection registry copy missing: {missing}"


def test_copies_are_byte_identical():
    present = [p for p in COPIES if p.is_file()]
    if len(present) < 2:
        pytest.skip("fewer than two copies in this tree")
    first = present[0].read_bytes()
    differ = [str(p.relative_to(ROOT)) for p in present[1:] if p.read_bytes() != first]
    assert not differ, (
        f"{differ} differ from {present[0].relative_to(ROOT)}. The three "
        "collections.yml copies must be byte-identical: edit one and copy it "
        "over the others."
    )


def test_stata_copy_is_shipped():
    """The Stata leg reads its copy at run time, so datalib.pkg must ship it,
    and with capital F: lowercase f silently drops a .yml (the catalogs.yaml bug)."""
    pkg = ROOT / "datalib.pkg"
    if not pkg.is_file():
        pytest.skip("no datalib.pkg in this tree")
    lines = pkg.read_text(encoding="utf-8").splitlines()
    assert "F stata/src/registry/collections.yml" in lines, (
        "datalib.pkg does not ship stata/src/registry/collections.yml with F; "
        "run python scripts/gen_pkg.py"
    )


def test_ipums_entry_is_the_verified_one():
    """Registry contract 2: the IPUMS keys verified on the real deposits
    (BLR/BGD 2019 MICS v04_A_IPUMS, 2026-12-10). serial is a record counter
    -- _n-1 in each file -- and must never be a key."""
    pytest.importorskip("yaml")
    from datalib.registry import CONTRACT_VERSION, contract_version, get_collection

    assert contract_version() == CONTRACT_VERSION == 2
    c = get_collection("IPUMS")
    assert c.keys_hh == ("sample", "cluster", "hhno")
    assert c.keys_person == ("sample", "cluster", "hhno", "line_number")
    assert c.keys_birth == ("sample", "cluster", "hhno", "line_number", "linenobh")
    assert c.default_modules == ("hh", "hl")
    assert c.record_counters == ("serial",)
    assert {m.name: (m.level, m.linevar) for m in c.modules} == {
        "hh": ("hh", "line_number"),
        "hl": ("person", "lineno"),
        "ch": ("person", "linech"),
        "fs": ("person", "linech"),
        "wm": ("person", "linewm"),
        "mn": ("person", "linemn"),
        "bh": ("birth", "linewm"),
    }
    for keys in (c.keys_hh, c.keys_person, c.keys_birth):
        assert "serial" not in keys
    # HLT keeps every module as its default and has no birth level
    h = get_collection("HLT")
    assert h.default_modules == h.module_names and h.keys_birth == ()
