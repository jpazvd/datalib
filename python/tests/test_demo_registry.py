"""The four demo countries are registered, and the registry agrees with the builder.

WHY THIS TEST EXISTS

`datalib_makelib, families(demo)` builds four fictional countries, and until
they were registered in `stata/src/registry/countries.yaml` a demo library
showed four blank rows: no name, no region, no income, no UNICEF region, and a
footer reading "region/income known for 0 of 4 countries". The demo is the
first thing a new user meets, and it demonstrated the columns being empty.

Registering them fixes that, but creates a way for two files to disagree. The
builder decides which codes exist; the registry decides what they mean. Nothing
connects the two except a comment, so this test is the connection: the set of
country codes the demo branch builds must equal the set of demo codes the
registry carries, and each one's grouping must be what the design settled on.

THE GROUPINGS ARE NOT ARBITRARY, and the assertions below pin the properties
rather than only the values, because the values are only worth having while the
properties hold:

  * `region` and `income_level` are DIFFERENT partitions of the same four
    countries, so `region() x income()` is a full 2x2 with exactly one country
    per cell. Every filter and every pair of filters then has a distinct,
    predictable answer to assert against elsewhere.
  * there are exactly three UNICEF regions, and each nests under the country's
    region the way it does upstream -- WCARO and ESARO under SSA, LACRO under
    LAC -- so the demo teaches a true containment rather than an invented one.
  * XAA and ZZA are the two vintages-with-adaptations countries. They differ on
    BOTH axes, so a filter test cannot pass by accidentally selecting "the ones
    with adaptations".

WHY THE REGISTRY ENTRIES SURVIVE REGENERATION. `countries.yaml` is generated
from the UNICEF API by `scripts/update_countries_registry.do`, which carries
forward verbatim every top-level key the API did not return
(`_dtlb_carryfwd`). These four codes come from ISO 3166-1's permanently
user-assigned alpha-3 ranges, which the API can never return, so they are
always carried. That is asserted here too -- it is the whole reason no separate
file was needed.
"""

from __future__ import annotations

import re
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
REGISTRY = ROOT / "stata" / "src" / "registry" / "countries.yaml"
MAKELIB = ROOT / "stata" / "src" / "d" / "datalib_makelib.ado"

#: The settled design. Kept here as data so a change to it is a change to a
#: test, which is the point: these four are a contract the suites rely on.
EXPECTED: dict[str, dict[str, str]] = {
    "QMA": {"name": "Ruritania", "region": "SSA", "income_level": "LIC", "unicef_region": "WCARO"},
    "XAA": {"name": "Arcadia",   "region": "SSA", "income_level": "UMC", "unicef_region": "ESARO"},
    "XBB": {"name": "Borduria",  "region": "LAC", "income_level": "UMC", "unicef_region": "LACRO"},
    "ZZA": {"name": "Syldavia",  "region": "LAC", "income_level": "LIC", "unicef_region": "LACRO"},
}

#: UNICEF region -> the World Bank region it sits inside, as the API reports it
#: for real countries. Asserted so the demo cannot drift into a nesting that
#: does not exist upstream.
NESTS_UNDER = {"WCARO": "SSA", "ESARO": "SSA", "LACRO": "LAC"}

#: ISO 3166-1 permanently user-assigned alpha-3 ranges, as
#: datalib_makelib.ado's own comment states them.
USER_ASSIGNED = (("AAA", "AAZ"), ("QMA", "QZZ"), ("XAA", "XZZ"), ("ZZA", "ZZZ"))


def _parse_registry() -> dict[str, dict[str, str]]:
    """Top-level `CODE:` blocks with their indented scalars.

    Hand-parsed rather than via PyYAML: this file is also read by a Stata
    parser that accepts a constrained subset, and a test that accepts more than
    the shipped reader does would pass on a file the package cannot use.
    """
    entries: dict[str, dict[str, str]] = {}
    current: str | None = None
    for raw in REGISTRY.read_text(encoding="utf-8").splitlines():
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        if not raw[0].isspace():
            m = re.match(r"^([A-Za-z0-9_]+):\s*$", raw)
            current = m.group(1) if m else None
            if current:
                entries[current] = {}
            continue
        if current is None:
            continue
        m = re.match(r"^\s+([A-Za-z0-9_]+):\s*(.*?)\s*$", raw)
        if m:
            entries[current][m.group(1)] = m.group(2)
    return entries


def _codes_the_demo_builds() -> set[str]:
    """Country codes passed to _dl_mklib_survey inside the demo branch."""
    text = MAKELIB.read_text(encoding="utf-8", errors="replace")
    start = text.index('" demo "')
    end = text.index('" qa "', start)
    return set(re.findall(r"country\(([A-Z]{3})\)", text[start:end]))


REG = _parse_registry()


@pytest.mark.parametrize("code", sorted(EXPECTED))
def test_demo_country_is_registered(code: str) -> None:
    assert code in REG, (
        f"{code} is built by datalib_makelib's demo family but is not in "
        f"countries.yaml, so a demo library shows it as a blank row."
    )
    for field, want in EXPECTED[code].items():
        got = REG[code].get(field)
        assert got == want, f"{code}.{field}: registry says {got!r}, the design says {want!r}"


def test_registry_and_builder_agree_on_which_codes_exist() -> None:
    """The two files that between them define the demo cannot drift apart."""
    built = _codes_the_demo_builds()
    assert built == set(EXPECTED), (
        f"datalib_makelib's demo family builds {sorted(built)} but this test "
        f"and the registry describe {sorted(EXPECTED)}. Whichever moved, the "
        f"other has to move with it."
    )


def test_region_and_income_are_different_partitions() -> None:
    """A full 2x2 with one country per cell -- the property the design turns on."""
    cells: dict[tuple[str, str], list[str]] = {}
    for code, e in EXPECTED.items():
        cells.setdefault((e["region"], e["income_level"]), []).append(code)
    assert len(cells) == 4, f"region x income is not a full 2x2: {cells}"
    assert all(len(v) == 1 for v in cells.values()), f"a cell holds more than one country: {cells}"
    assert len({e["region"] for e in EXPECTED.values()}) == 2
    assert len({e["income_level"] for e in EXPECTED.values()}) == 2


def test_three_unicef_regions_nesting_truthfully() -> None:
    ureg = {e["unicef_region"] for e in EXPECTED.values()}
    assert len(ureg) == 3, f"expected three UNICEF regions, got {sorted(ureg)}"
    for code, e in EXPECTED.items():
        assert NESTS_UNDER[e["unicef_region"]] == e["region"], (
            f"{code}: {e['unicef_region']} does not sit inside {e['region']} upstream"
        )


def test_the_adaptation_countries_differ_on_both_axes() -> None:
    """XAA and ZZA carry the two harmonized adaptations.

    If they shared a region or an income group, a filter on that field would
    select exactly the countries that have adaptations, and a test asserting
    "the filter worked" could be reading the adaptation instead.
    """
    a, b = EXPECTED["XAA"], EXPECTED["ZZA"]
    assert a["region"] != b["region"], "XAA and ZZA share a region"
    assert a["income_level"] != b["income_level"], "XAA and ZZA share an income group"


@pytest.mark.parametrize("code", sorted(EXPECTED))
def test_codes_are_user_assigned_so_the_api_can_never_return_them(code: str) -> None:
    """This is why no separate registry file was needed.

    The generator carries forward every key the API does not list. That keeps
    these four only for as long as the API cannot possibly return them, which
    is guaranteed by ISO reserving the range -- not by anyone remembering.
    """
    assert any(lo <= code <= hi for lo, hi in USER_ASSIGNED), (
        f"{code} is outside ISO 3166-1's user-assigned alpha-3 ranges, so the "
        f"API could one day return it and overwrite the demo entry."
    )


def test_names_are_ascii() -> None:
    """The registry has shipped mojibake once; the demo need not risk it again."""
    for code, e in EXPECTED.items():
        assert e["name"].isascii(), f"{code}: {e['name']!r} is not ASCII"
