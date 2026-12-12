"""The dispatcher's namespace is declared, and the declaration is enforced.

``datalib <sub>`` runs ``datalib_<sub>``. That single line of Stata creates
three obligations this module holds:

1. **Every declared subcommand has a target.** The dispatcher builds the
   command name by concatenation, so a name in the list without a
   ``datalib_<name>.ado`` beside it fails at runtime with Stata's bare "command
   not found" instead of the dispatch guard -- and the conformance suite would
   be certifying a command the package does not ship. Upstream's list contains
   ``map_drive``, which this package has no target for; catching that by hand
   once is luck, catching it every time is this test.

2. **The subcommand namespace and the option namespace stay disjoint** --
   for NEW names. ``gettoken`` reads the first token: if it matches a
   subcommand it dispatches, otherwise the option parser runs. A collision is
   therefore silent and position-dependent, which is the worst shape a name
   clash can take.

   The rule is not "disjoint, always", because that would be a lie about the
   surface we ported: upstream declares ``files`` BOTH as a subcommand and as
   an explorer passthrough option. Inherited overlaps live in a declared
   allowlist with their reason, enforced in both directions so the allowlist
   cannot quietly outlive the overlap it excuses.

3. **Confusable pairs are surfaced when a name is declared, not when a user
   trips on one.** The first draft of this rule specified edit-distance 1.
   Measured against the four pairs it was written for, that metric fails on
   half of them::

       surveys/survey          distance 1   caught
       adaptations/adaptation  distance 1   caught
       countries/country       distance 3   MISSED
       files/filename          distance 4   MISSED

   A shared prefix of four or more characters catches all four, because these
   pairs are not typos of each other -- they are the singular and plural of the
   same word, and pluralisation appends. So the metric is prefix, not distance.
   This is an advisory: it reports, it does not fail, because ``surveys`` and
   ``survey()`` are both correct names that must coexist.
"""

from __future__ import annotations

import re
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[2]
SURFACE = yaml.safe_load((ROOT / "config" / "surface.yml").read_text(encoding="utf-8"))

SUBCOMMANDS: list[str] = SURFACE["stata_subcommands"]
OPTION_MODES: dict = SURFACE["stata_option_modes"]
OVERLAP_ALLOWED: dict = SURFACE.get("stata_subcommand_option_overlap") or {}
DATALIB_OPTIONS: set[str] = set(SURFACE["commands"]["datalib"]["stata"])

#: Two names are confusable when they share this many leading characters.
#: Four, because `files`/`filename` share exactly four and is the closest pair
#: that matters; three would start reporting `root`/`row`-shaped noise.
PREFIX_CONFUSABLE = 4


def _shared_prefix(a: str, b: str) -> int:
    n = 0
    for x, y in zip(a, b):
        if x != y:
            break
        n += 1
    return n


def _dispatcher_list() -> list[str]:
    """The subcommand list as the .ado actually declares it.

    Parsed rather than trusted: the whole point is that the declaration and the
    code cannot drift apart.
    """
    text = (ROOT / "stata" / "src" / "d" / "datalib.ado").read_text(encoding="utf-8")
    m = re.search(r"^\s*local subcmds\s+(.+?)(?=^\s*\*|\n\s*if\b)", text, re.M | re.S)
    assert m, "no `local subcmds` line found in datalib.ado"
    body = m.group(1).replace("///", " ")
    return [tok for tok in body.split() if re.fullmatch(r"[a-z_]+", tok)]


def test_declared_subcommands_match_the_dispatcher() -> None:
    """surface.yml and the .ado name the same subcommands."""
    in_ado = _dispatcher_list()
    assert sorted(in_ado) == sorted(SUBCOMMANDS), (
        f"config/surface.yml and datalib.ado disagree on the subcommand list: "
        f"only-in-ado={sorted(set(in_ado) - set(SUBCOMMANDS))} "
        f"only-declared={sorted(set(SUBCOMMANDS) - set(in_ado))}"
    )


@pytest.mark.parametrize("sub", sorted(SUBCOMMANDS))
def test_every_subcommand_has_a_target(sub: str) -> None:
    """`datalib <sub>` builds `datalib_<sub>`, so that file must exist."""
    hits = list((ROOT / "stata" / "src").glob(f"*/datalib_{sub}.ado"))
    assert hits, (
        f"`datalib {sub}` would dispatch to datalib_{sub}, which does not exist. "
        f"Either ship datalib_{sub}.ado or drop `{sub}` from stata_subcommands -- "
        f"a declared subcommand with no target fails with Stata's own "
        f"'command not found', bypassing the dispatch guard entirely."
    )


def test_option_modes_are_not_subcommands() -> None:
    """explorer and index run BEFORE the library gate, so they are options.

    Declaring one as a subcommand would route it through the dispatcher and
    hence through library resolution -- applying the very check the mode exists
    to bypass.
    """
    collisions = sorted(set(OPTION_MODES) & set(SUBCOMMANDS))
    assert not collisions, (
        f"option-mode(s) {collisions} are also declared as subcommands. They walk "
        f"arbitrary trees and must dispatch before the library root is resolved; "
        f"as subcommands they would be gated by it."
    )
    for mode, spec in OPTION_MODES.items():
        assert mode in DATALIB_OPTIONS, f"option-mode {mode} is not a declared datalib option"
        missing = sorted(set(spec["passthrough"]) - DATALIB_OPTIONS)
        assert not missing, (
            f"{mode} forwards option(s) {missing} that datalib does not declare; "
            f"they would be empty at the call site"
        )
        target = list((ROOT / "stata" / "src").glob(f"*/{spec['command']}.ado"))
        assert target, f"option-mode {mode} forwards to {spec['command']}, which does not exist"


def test_new_subcommands_do_not_collide_with_options() -> None:
    """Exact collisions are refused unless inherited and declared."""
    collisions = set(SUBCOMMANDS) & DATALIB_OPTIONS
    undeclared = sorted(collisions - set(OVERLAP_ALLOWED))
    assert not undeclared, (
        f"subcommand(s) {undeclared} are also datalib options. `gettoken` reads the "
        f"first token, so which one wins depends on position -- a silent, "
        f"position-dependent name clash. Rename, or if the overlap is inherited "
        f"from upstream declare it in stata_subcommand_option_overlap with the "
        f"reason."
    )
    stale = sorted(set(OVERLAP_ALLOWED) - collisions)
    assert not stale, (
        f"stata_subcommand_option_overlap declares {stale}, which no longer "
        f"overlap. Delete the entries -- an allowlist that outlives its exception "
        f"stops being a record and starts being permission."
    )


def test_confusable_names_are_reported() -> None:
    """Advisory: name pairs a user could mistype into each other.

    Not a failure. `surveys` (the subcommand) and `survey()` (the option) are
    both right and must coexist -- the point is that the NEXT name is chosen
    with this list in view.
    """
    pairs = [
        (s, o)
        for s in SUBCOMMANDS
        for o in DATALIB_OPTIONS
        if s != o and _shared_prefix(s, o) >= PREFIX_CONFUSABLE
    ]
    # Pinned so the set cannot grow unnoticed: a new confusable pair changes
    # this count and the diff shows which name introduced it.
    expected = {
        ("adaptations", "adaptation"),
        ("countries", "country"),
        ("surveys", "survey"),
        ("files", "filename"),
    }
    found = {(s, o) for s, o in pairs}
    new = sorted(found - expected)
    assert not new, (
        f"new confusable subcommand/option pair(s) {new} (shared prefix >= "
        f"{PREFIX_CONFUSABLE}). If both names are deliberate, add them to the "
        f"expected set here; if not, rename before they ship."
    )
