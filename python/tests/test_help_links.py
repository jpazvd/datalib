"""Every {help}/{helpb} target in a shipped page resolves to something.

WHY THIS EXISTS

`help datalib_surveys` was a dead end for as long as the subcommand table
existed. Eight of the fourteen verbs -- resolve, countries, surveys, vintages,
adaptations, files, catalog, load -- are documented COLLECTIVELY in
datalib_api.sthlp (config/surface.yml, `collective_help`), so no
datalib_surveys.sthlp is written and none ships. The table linked to it anyway.

Nothing caught it, and the reason is worth stating because it generalises:

  qa/verify_install.do V2 walks datalib.pkg and asserts every listed .sthlp
  installs. It checks MANIFEST -> INSTALL. A link whose target was never
  written is absent from the manifest too, so V2 passes while the link is dead.

This checks the other direction: LINK -> TARGET. It is the cheap half of the
pair, and it is the half that was missing.

WHAT COUNTS AS RESOLVING

  - a .sthlp or .ihlp shipped from stata/src/  (whether or not it is packaged;
    an unpackaged page is test_surface's business, not this file's)
  - a Stata built-in or official command, listed below
  - a documented third-party dependency, listed below

Anything else is a dead link. The allowlists are explicit rather than a
heuristic: a rule like "assume anything without an underscore is built-in"
would have silently absolved `datalib_surveys` of nothing while hiding the next
one.
"""
from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

#: Official Stata help topics these pages point at. Verified present in Stata 17.
STATA_BUILTINS = {
    "break", "copy", "datasignature", "export", "file", "frames", "import",
    "import delimited", "infile", "merge", "tabdisp", "tabulate", "use", "view",
    # linked from the vendored yaml.sthlp (yaml v3.0.0)
    "char", "checksum", "findfile", "regexm()",
}

#: Third-party packages this repository documents as dependencies. Their help
#: exists only if the user installed them, which is the documented contract --
#: see ibge.sthlp, which says so.
THIRD_PARTY = {"datazoom_pnad", "datazoom_pnadcontinua",
               # named in the vendored yaml.sthlp as consumers of yaml
               "unicefdata", "wbopendata"}

#: Pages that reference a helper with no page of its own. Each entry is a debt,
#: not an exemption in principle: the link should either gain a page or become
#: plain text. Listed so the count can only shrink.
KNOWN_PAGELESS = {
    "_dl_islib", "_dlw", "_uc_init", "mapzdrive",
}

_LINK = re.compile(r"\{help(?:b)?\s+([^:}]+?)(?:##[^:}]*)?(?::[^}]*)?\}")

#: {vieweralsosee "label" "help target"} -- the "Also see" strip at the top of a
#: page. A DIFFERENT syntax from {help}/{helpb}, and _LINK does not match it.
#: Four dead links hid behind that gap: datalib_create.sthlp pointed at
#: datalib_resolve, datalib_vintages and datalib_adaptations, and
#: datalib_explorer/_index at datalib_files -- all collective-help commands with
#: no page of their own. Raised on #131 after the first version of this file
#: shipped, which is the whole argument for scanning both forms.
_ALSOSEE = re.compile(r'\{vieweralsosee\s+"[^"]*"\s+"help\s+([^"]+)"\}')


def _shipped_pages() -> set[str]:
    src = ROOT / "stata" / "src"
    return {p.stem for p in src.glob("*/*.sthlp")} | {p.stem for p in src.glob("*/*.ihlp")}


def _source_pages() -> list[Path]:
    """Every shipped page that can CONTAIN a link -- .sthlp and .ihlp alike."""
    src = ROOT / "stata" / "src"
    return sorted(list(src.glob("*/*.sthlp")) + list(src.glob("*/*.ihlp")))


def _targets(path: Path):
    text = path.read_text(encoding="utf-8", errors="replace")
    for m in _ALSOSEE.finditer(text):
        yield m.group(1).strip()
    for m in _LINK.finditer(text):
        raw = m.group(1).strip()
        if not raw or raw.startswith(("[", "http")):
            continue
        yield raw.split()[0].strip('"')


def test_every_help_link_resolves():
    pages = _shipped_pages()
    known = pages | STATA_BUILTINS | THIRD_PARTY | KNOWN_PAGELESS
    dead: dict[str, set[str]] = {}
    for f in _source_pages():
        for tgt in _targets(f):
            if tgt not in known:
                dead.setdefault(tgt, set()).add(f.name)
    assert not dead, "help links with no resolvable target:\n" + "\n".join(
        f"  {t}  <- {', '.join(sorted(s))}" for t, s in sorted(dead.items())
    )


def test_collective_help_verbs_are_not_linked_as_pages():
    """The eight collective-help verbs must never be linked as if they had pages.

    This is the specific regression. `{helpb datalib_surveys}` renders as a link
    and dies on click; `{helpb datalib_api##surveys:...}` does not. The first
    form is what shipped, so it is the form this forbids.
    """
    import yaml

    surface = yaml.safe_load((ROOT / "config" / "surface.yml").read_text(encoding="utf-8"))
    verbs = surface["collective_help"]["commands"]
    offenders: list[str] = []
    for f in _source_pages():
        text = f.read_text(encoding="utf-8", errors="replace")
        for cmd in verbs:
            # a bare link to the command name, i.e. no ## anchor into the
            # collective page
            for m in re.finditer(r"\{helpb?\s+" + re.escape(cmd) + r"(?![_a-z0-9#])", text):
                offenders.append(f"{f.name}: {text[m.start():m.start()+60]!r}")
    assert not offenders, (
        "these link to a collective-help command as though it had its own page "
        "(use {helpb datalib_api##<verb>:datalib <verb>}):\n  " + "\n  ".join(offenders)
    )


def _packaged_pages() -> set[str]:
    """The help pages datalib.pkg installs -- what a user can actually open."""
    pkg = ROOT / "datalib.pkg"
    out = set()
    for line in pkg.read_text(encoding="utf-8").splitlines():
        if line[:2] in ("f ", "F ") and line.rstrip().endswith((".sthlp", ".ihlp")):
            out.add(Path(line[2:].strip()).stem)
    return out


def test_an_installed_page_links_only_to_installed_pages():
    """A page datalib.pkg installs must not link to one it does not.

    test_every_help_link_resolves accepts any page in the source tree, which is
    right for the source but not for an install: in v1.15.0 two internal pages
    (__dtlb_userhome, __dtlb_extensions_probe) left datalib.pkg for the
    100-file limit while three installed pages still linked to them -- links
    that open nothing once installed. Raised in review of #153.
    """
    packaged = _packaged_pages()
    known = packaged | STATA_BUILTINS | THIRD_PARTY | KNOWN_PAGELESS
    dead: dict[str, set[str]] = {}
    for f in _source_pages():
        if f.stem not in packaged:
            continue
        for tgt in _targets(f):
            if tgt not in known:
                dead.setdefault(tgt, set()).add(f.name)
    assert not dead, "installed pages link to pages the package does not install:\n" + "\n".join(
        f"  {t}  <- {', '.join(sorted(s))}" for t, s in sorted(dead.items())
    )
