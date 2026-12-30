"""The loader: resolve a vintage, read its module files, join them.

``datalib_load`` (the contract verb) and ``datalib.get`` (the front door, the
Python counterpart of ``datalib, country() year() survey() ...``) are both thin
over ``_load`` below, which mirrors this repository's Stata engine
``_dtlb_load.ado`` and its two helpers ``_dtlb_modspec.ado`` and
``_dtlb_mergeplan.ado``.

Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6),
python/src/datalib/load.py -- the registry merge (``_validate_keys``,
``_stata_merge``, ``_add_provenance``) and the ``df.attrs["datalib"]``
provenance record are upstream's, verbatim in behaviour. The vintage
resolution, the announcements and the self-describing join are ported from
this repository's Stata leg, which is the reference where the two differ.

VINTAGE RESOLUTION (_dtlb_load.ado)

* An omitted vintage defaults to the latest -- numerically, so v10 beats v09 --
  and the choice is ANNOUNCED, so a log records which delivery produced the
  numbers. When there was a real choice the menu is announced too.
* A working vintage (``..._vWRK_M``) wins the master default, loudly, but never
  overrides an explicit ``vm``; ``wrk=True`` asks for it specifically.
* A survey folder holding no master but exactly one adaptation collection loads
  that adaptation, and says so; with several it stops, because there is no
  "latest" across different harmonizations. ``master=True`` turns the
  substitution into an error.
* What arrived is recorded in ``attrs["datalib"]`` (``kind``, ``collection``,
  ``vintage_source``...), the channel that survives a silenced stderr -- the
  counterpart of Stata's ``r(kind)``.

Announcements go to stderr, as R's ``message()`` does (datalib/_console.py);
``datalib_load(verbose=False)`` silences them -- the counterpart of Stata's
``quietly``.

HOW MODULES ARE JOINED -- one declaration per module, first source wins:

1. ``datalib.yaml`` ``module_schema:`` beside the vintage   (_dtlb_modspec 1)
2. ``datalib_*`` ``_dta`` characteristics on the file        (_dtlb_modspec 2)
3. the collection registry, for an adaptation of HLT/IPUMS   (upstream)
4. the legacy household/person table                          (_dtlb_modspec 3)

Sources 1, 2 and 4 drive ``_dtlb_mergeplan``'s join: the finest module is the
base, each ancestor attaches m:1 on its own keys, base rows are kept and
ancestor-only rows dropped, keys are checked against the data first, and two
modules hanging off a common parent are refused (many-to-many). Source 3 drives
upstream's contract join: person modules chain 1:1 and household modules
attach m:1, both outer, on the registry's keys. With ``modules`` omitted it
loads the registry's DEFAULT modules the vintage has (registry contract 2:
IPUMS defaults to hh and hl), in registry order, names the absent ones in one
note and the vintage's other registry modules in a second (the same words in
all three legs); none present raises, and a module named explicitly is never
dropped. A birth module (IPUMS bh, several rows per woman) is the base of its
own join, households attached m:1; asked for with a person module it is
refused. A record counter the registry names (IPUMS ``serial``) is announced
as one whenever it is loaded. It is consulted before the
legacy table because the legacy keys omit ``cluster_id`` and do not identify
households in contract-shaped data (tests/fixtures/library).

DELIBERATE DEPARTURES FROM THE STATA LEG, each because the Stata behaviour is
the pre-contract one that contract v1 replaced (internal/paper2_multilang_plan.md):

* No ``recode windex5 8=.``: loaders never mutate values (golden case l01).
* No unkeyed row-order ``merge using`` for modules nothing declares: such a
  request raises, naming the undeclared modules; ``merge=False`` loads them.
* Matching is exact for countries and exact-suffix for surveys, where
  ``_dtlb_load`` globs ``*<country>*`` and ``*<survey>*``.
* ``datalib_load(merge=False)`` returns every requested module as
  ``{module: DataFrame}``, upstream's contract shape. The front door's
  ``get(nomerge=True)`` follows Stata instead: the base module alone, with the
  ancestors named in a note.
* ``ctrycode``/``year`` provenance columns are added (when absent) on every
  path, not only the legacy one.
"""

from __future__ import annotations

import os
import re
from collections.abc import Sequence
from copy import deepcopy
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path

from ._console import quiet, say
from .catalog import _library_root, _match_dir, _norm_upper, _parse_dir, _scan_dirs
from .errors import (
    CountryNotFound,
    FileNotFoundInLibrary,
    InvalidArgumentError,
    MergeKeyError,
    SurveyNotFound,
    VintageNotFound,
)
from .grammar import format_vintage, parse_vintage, parse_year, survey_folder
from .io import dta_characteristics, read_dta
from .saved import _libdir

__all__ = ["load"]

_INDICATOR = "__datalib_merge__"
_WRK = "vWRK"


_say = say  # every announcement goes through datalib._console

def _pkgversion() -> str:
    try:
        from . import __version__

        return __version__
    except ImportError:  # pragma: no cover - partial import
        return "unknown"


# ---------------------------------------------------------------------------
# vintage resolution (_dtlb_load.ado)
# ---------------------------------------------------------------------------


@dataclass
class _Resolved:
    """What the resolver chose, and how -- the r() of _dtlb_load."""

    root: Path
    country: str
    year: int
    survey: str
    kind: str  # "master" | "adaptation"
    collection: str | None
    vm: str  # "v01" .. or "vWRK"
    va: str | None
    vintage_source: str
    avintage_source: str
    mastervintages: list[str]
    adaptationvintages: list[str]
    vintage_dir: Path = field(default=None)  # type: ignore[assignment]

    @property
    def stem(self) -> str:
        return self.vintage_dir.name

    @property
    def data_stata(self) -> Path:
        return self.vintage_dir / "Data" / "Stata"

    @property
    def master_version(self) -> int | None:
        return None if self.vm == _WRK else int(self.vm[1:])

    @property
    def adaptation_version(self) -> int | None:
        return None if self.va in (None, _WRK) else int(self.va[1:])


def _norm_vintage(value, name: str) -> str:
    """One spelling rule: 1/01/v01/V01 -> v01, and wrk/WRK/vwrk/vWRK -> vWRK."""
    if isinstance(value, str) and value.strip().lower().lstrip("v") == "wrk":
        return _WRK
    try:
        return format_vintage(parse_vintage(value))
    except InvalidArgumentError:
        raise InvalidArgumentError(
            f"{name} must be a vintage number such as 01 or v01, or wrk "
            f"(got {value!r})."
        ) from None


def _resolve(
    rootp: Path,
    country: str,
    year,
    survey,
    *,
    adaptation: bool,
    master: bool,
    collection: str | None,
    vm,
    va,
    wrk: bool,
    vm_name: str,
    va_name: str,
) -> _Resolved:
    if master and (adaptation or collection):
        raise InvalidArgumentError(
            "master asks for the master vintage and adaptation/collection asks "
            "for a harmonized one. Name one."
        )
    country = _norm_upper(country, "country")
    survey = _norm_upper(survey, "survey") if survey not in (None, "") else None
    collection = (
        _norm_upper(collection, "collection") if collection not in (None, "") else None
    )
    if collection and not adaptation:
        adaptation = True
    if adaptation and not collection:
        collection = "HLT"
    year = None if year in (None, "") else parse_year(year)

    cactual = _match_dir(rootp, country)
    if cactual is None:
        raise CountryNotFound(f"Country {country} not found in datalib ({rootp}).")
    cdir = rootp / cactual

    folders = [f for f in _scan_dirs(cdir) if (p := _parse_dir(f)) and p.level == "survey"]
    if survey is not None:
        folders = [f for f in folders if f.upper().endswith(f"_{survey}")]
        if not folders:
            raise SurveyNotFound(
                f"{survey} for {country} not available. Please select an eligible "
                "survey."
            )
    elif not folders:
        raise SurveyNotFound(f"No data for {country} available.")
    if year is None:
        _say("Year not specified. Latest available survey will be used.")
        parsed = [_parse_dir(f) for f in folders]
        best = max(parsed, key=lambda p: p.year)  # type: ignore[union-attr]
        year = best.year  # type: ignore[union-attr]
        if survey is None:
            survey = best.survey  # type: ignore[union-attr]
    if survey is None:
        cands = [_parse_dir(f) for f in folders]
        cands = [p for p in cands if p.year == year]  # type: ignore[union-attr]
        if not cands:
            raise SurveyNotFound(f"No survey folder for {country} {year}.")
        survey = sorted(p.survey for p in cands)[-1]  # type: ignore[union-attr]

    svyfld = survey_folder(country, year, survey)
    sactual = _match_dir(cdir, svyfld)
    if sactual is None:
        raise SurveyNotFound(f"Survey folder {svyfld} not found.")
    sdir = cdir / sactual

    # ---- what the survey folder holds ----
    masters: list[int] = []
    adapts: list[tuple[int, int, str]] = []
    haswrk = False
    for d in _scan_dirs(sdir):
        if d.upper() == f"{svyfld.upper()}_VWRK_M":
            haswrk = True
            continue
        p = _parse_dir(d)
        if p is None:
            continue
        if p.level == "master":
            masters.append(p.master_version)  # type: ignore[arg-type]
        elif p.level == "adaptation":
            adapts.append((p.master_version, p.adaptation_version, p.collection))  # type: ignore[arg-type]
    mvlist = [format_vintage(n) for n in sorted(set(masters))] + ([_WRK] if haswrk else [])

    # ---- master vintage ----
    vmsrc = ""
    vmauto = False
    if wrk:
        if not haswrk:
            raise VintageNotFound(
                f"No working vintage at: {sdir / (svyfld + '_vWRK_M')}\n"
                "wrk asks for vWRK specifically. Drop it to load a published "
                "vintage, or deposit a working copy first."
            )
        if vm not in (None, ""):
            _say(f"Note: wrk overrides {vm_name}={vm!r}.")
        vm, vmsrc = _WRK, "wrk-forced"
    elif vm not in (None, ""):
        vm, vmsrc = _norm_vintage(vm, vm_name), "explicit"
    elif haswrk:
        vm, vmsrc, vmauto = _WRK, "wrk-default", True
    elif masters:
        vm, vmsrc, vmauto = format_vintage(max(masters)), "latest", True
    else:
        # NO MASTER: look for adaptations (_dtlb_load's three guards)
        fbcls = sorted({c for _, _, c in adapts})
        if collection:
            fbcls = [c for c in fbcls if c == collection]
        if fbcls and master:
            raise VintageNotFound(
                f"No master vintage for {country} {year} {survey}, and master was "
                f"asked for explicitly. The survey folder holds only adaptations "
                f"({' '.join(fbcls)}). Drop master to load one, or name it with "
                "collection=NAME."
            )
        if len(fbcls) > 1:
            raise InvalidArgumentError(
                f"No master vintage for {country} {year} {survey}, and more than "
                f"one adaptation is available: {' '.join(fbcls)}. These are "
                "different harmonizations, not versions of one thing, so there is "
                "no latest among them. Name the one you want with collection=NAME."
            )
        if len(fbcls) == 1:
            collection, adaptation = fbcls[0], True
            vm = format_vintage(max(m for m, _, c in adapts if c == collection))
            vmsrc, vmauto = "adaptation-fallback", True
            _say(
                f"No master vintage for {country} {year} {survey}; loading the "
                f"{collection} adaptation instead. This is a different object "
                "from a master -- see attrs['datalib']['kind']."
            )
        else:
            raise VintageNotFound(
                f"No vintage found for {country} {year} {survey}.\n"
                f"Looked in: {sdir}\n"
                "The survey folder holds no master vintage (no ..._vNN_M and no "
                "..._vWRK_M) and no adaptation. Check the library root with "
                f"datalib_root, or name a vintage with {vm_name}=NN."
            )

    if vmsrc in ("wrk-default", "wrk-forced"):
        _say(
            "NOTE: loading the WORKING vintage (vWRK) -- a pre-release delivery, "
            "not a published one. Results from it are provisional and the folder "
            f"may change under you. Name a published vintage with {vm_name}=NN."
        )
    elif vmsrc == "adaptation-fallback":
        _say(f"Built from master {vm} (no master vintage is present).")
    elif vmauto:
        _say(
            f"Loading the latest master vintage: {vm}. Name one with "
            f"{vm_name}=NN to pin it."
        )

    # ---- adaptation vintage, resolved exactly as the master one is ----
    avlist: list[str] = []
    vasrc = ""
    vaauto = False
    if adaptation:
        if vm == _WRK and vmsrc == "wrk-default":
            raise VintageNotFound(
                f"{country} {year} {survey} has a working vintage (vWRK), which "
                "wins the master default -- but adaptations are built off "
                f"published masters, so ..._vWRK_M_..._A_{collection} does not "
                f"exist. Name the published master you want, for example "
                f"{vm_name}=NN. Published masters here: "
                f"{' '.join(v for v in mvlist if v != _WRK) or '(none)'}."
            )
        mnum = None if vm == _WRK else int(vm[1:])
        mine = sorted(a for m, a, c in adapts if c == collection and m == mnum)
        avlist = [format_vintage(n) for n in mine]
        if va not in (None, ""):
            va, vasrc = _norm_vintage(va, va_name), "explicit"
        elif mine:
            va, vasrc, vaauto = format_vintage(mine[-1]), "latest", True
        else:
            elsewhere = sorted((m, a) for m, a, c in adapts if c == collection)
            have = (
                f"\n{collection} adaptations here: "
                + ", ".join(f"{format_vintage(a)} of master {format_vintage(m)}"
                            for m, a in elsewhere)
                + f". Name the master with {vm_name}=NN."
                if elsewhere else ""
            )
            raise VintageNotFound(
                f"No {collection} adaptation vintage found for {country} {year} "
                f"{survey} on master {vm}.\nLooked in: {sdir}{have}\n"
                "Load the master instead by dropping adaptation/collection, or "
                f"name a vintage with {va_name}=NN."
            )
        if vaauto:
            _say(
                f"Loading the latest adaptation vintage: {va}. Name one with "
                f"{va_name}=NN to pin it."
            )
    else:
        va = None

    # ---- report the whole menu, not just the pick ----
    if vmauto and len(mvlist) > 1:
        _say(
            f"Master vintages available for {country} {year} {survey}: "
            f"{' '.join(mvlist)} -- loaded {vm}."
        )
    allav = [format_vintage(a) for a in sorted({a for _, a, _ in adapts})]
    if vaauto and len(avlist) > 1:
        _say(f"Adaptation vintages available: {' '.join(avlist)} -- loaded {va}.")
    elif not adaptation and len(adapts) > 1:
        # Each adaptation named with its collection and master, in folder
        # order (master, adaptation, collection): the same words in Stata
        # and R.
        _say(
            "Adaptation vintages available: "
            + ", ".join(f"{c} {format_vintage(a)} (master {format_vintage(m)})"
                        for m, a, c in sorted(adapts))
            + "."
        )

    vfolder = f"{svyfld}_{vm}_M" + (f"_{va}_A_{collection}" if adaptation else "")
    vactual = _match_dir(sdir, vfolder)
    if vactual is None:
        raise VintageNotFound(f"Vintage folder {vfolder} not found under {svyfld}.")
    return _Resolved(
        root=rootp,
        country=country,
        year=year,
        survey=survey,
        kind="adaptation" if adaptation else "master",
        collection=collection if adaptation else None,
        vm=vm,
        va=va,
        vintage_source=vmsrc,
        avintage_source=vasrc,
        mastervintages=mvlist,
        adaptationvintages=avlist if adaptation else allav,
        vintage_dir=sdir / vactual,
    )


# ---------------------------------------------------------------------------
# module declarations (_dtlb_modspec.ado)
# ---------------------------------------------------------------------------


@dataclass(frozen=True)
class _Spec:
    level: str
    keys: tuple[str, ...]
    parent: str
    parentkeys: tuple[str, ...]
    source: str  # "yaml" | "char" | "legacy"


def _yaml_schema(vdir: Path) -> dict[str, dict[str, str]]:
    """datalib.yaml's module_schema: block, hand-parsed as _dtlb_modspec does.

    Hand-parsed on purpose: a declaration must not become unreadable because
    an optional parser is missing, and this is the exact grammar the Stata leg
    reads, so the two cannot disagree about what a file says.
    """
    path = vdir / "datalib.yaml"
    if not path.is_file():
        return {}
    out: dict[str, dict[str, str]] = {}
    inblock, cur = False, None
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        trimmed = raw.strip()
        if raw[:1] not in (" ", "") and trimmed:
            inblock, cur = trimmed == "module_schema:", None
            continue
        if not inblock:
            continue
        m = re.match(r"^  ([A-Za-z0-9_]+):\s*$", raw)
        if m:
            cur = m.group(1).lower()
            out[cur] = {}
            continue
        m = re.match(r"^(level|keys|parent|parentkeys):\s*(.*)$", trimmed)
        if cur and m:
            out[cur][m.group(1)] = m.group(2).strip()
    return out


_LEGACY = {
    "household": ("household", "svy_id household_id", "", ""),
    "hhmembers": ("person", "svy_id household_id line_number", "household", "svy_id household_id"),
    "adult": ("person", "svy_id household_id line_number", "household", "svy_id household_id"),
    "children": ("person", "svy_id household_id line_number", "household", "svy_id household_id"),
}


def _declared(vdir: Path, stem: str, module: str, schema: dict) -> _Spec | None:
    """A module's declared structure from yaml, then chars; None if neither."""
    decl = schema.get(module, {})
    if decl.get("level") and decl.get("keys"):
        return _mkspec(decl, "yaml")
    f = vdir / "Data" / "Stata" / f"{stem}_{module}.dta"
    chars = dta_characteristics(f).get("_dta", {}) if f.is_file() else {}
    decl = {k[len("datalib_"):]: v for k, v in chars.items() if k.startswith("datalib_")}
    if decl.get("level") and decl.get("keys"):
        return _mkspec(decl, "char")
    return None


def _mkspec(d: dict, source: str) -> _Spec:
    return _Spec(
        level=d.get("level", "").strip(),
        keys=tuple(d.get("keys", "").split()),
        parent=d.get("parent", "").strip().lower(),
        parentkeys=tuple(d.get("parentkeys", "").split()),
        source=source,
    )


def _legacy(module: str) -> _Spec | None:
    if module not in _LEGACY:
        return None
    lvl, keys, par, pk = _LEGACY[module]
    return _mkspec({"level": lvl, "keys": keys, "parent": par, "parentkeys": pk}, "legacy")


# ---------------------------------------------------------------------------
# joins
# ---------------------------------------------------------------------------


def _check_keys(module: str, df, keys: Sequence[str], path) -> None:
    """V1 + V2 (_dtlb_mergeplan_check): keys exist, and identify rows."""
    missing = [k for k in keys if k not in df.columns]
    if missing:
        raise MergeKeyError(
            f"Module {module!r} declares key(s) {', '.join(missing)}, which do not "
            f"exist in {path}. The declaration is wrong, or the file is not what "
            "the declaration describes."
        )
    sub = df[list(keys)]
    if sub.isna().any().any() or sub.duplicated().any():
        raise MergeKeyError(
            f"Module {module!r} declares keys ({' '.join(keys)}), but they do not "
            f"identify rows uniquely in {path}. Merging on them would multiply "
            "rows silently. Load one module, or use merge=False."
        )


def _plan_join(specs: dict[str, _Spec], modules: list[str], defaulted: bool):
    """Order finest-to-coarsest and refuse many-to-many (_dtlb_mergeplan V5)."""
    def depth(m: str) -> int:
        d, cur, guard = 0, specs[m].parent, 0
        while cur and guard < 20:
            d += 1
            guard += 1
            nxt = specs[cur].parent if cur in specs else ""
            cur = "" if nxt == cur else nxt
        if guard >= 20:
            raise InvalidArgumentError(
                f"The declared parent chain for {m!r} does not terminate -- it is cyclic."
            )
        return d

    dep = {m: depth(m) for m in modules}
    if defaulted:
        leaves = [m for m in modules if not any(specs[o].parent == m for o in modules)]
        if len(leaves) > 1:
            l1, l2 = leaves[0], leaves[1]
            raise InvalidArgumentError(
                f"{' '.join(leaves)} are each the finest level of their own branch: "
                "no one of them is an ancestor of another, so none of them is "
                '"the" unit this survey describes. Merging them is not an '
                "extension of the data but a multiplication of it: every row of "
                f"{l1} would be repeated once for each row of {l2} under the same "
                "parent. Choose: modules=[" + repr(l1) + "] to load one branch "
                "(name its ancestors with it to have them joined on), or "
                "merge=False to load the modules side by side."
            )
    for i, a in enumerate(modules):
        for b in modules[i + 1:]:
            sa, sb = specs[a], specs[b]
            same = sa.level == sb.level and sa.keys == sb.keys
            anc = sa.parent == b or sb.parent == a
            if dep[a] != dep[b]:
                deep, shal = (a, b) if dep[a] > dep[b] else (b, a)
                if all(k in specs[deep].keys for k in specs[shal].keys):
                    anc = True
            if not same and not anc:
                msg = (
                    f"Modules {a!r} and {b!r} are different levels of the same "
                    f"hierarchy -- {sa.level} and {sb.level} -- and neither "
                    "contains the other."
                )
                if sa.parent and sa.parent == sb.parent:
                    msg += (
                        f" Both hang off {sa.parent!r}, so joining them is "
                        "many-to-many: every row of one would repeat once per row "
                        "of the other under the same parent. The default merge "
                        "will not do that silently."
                    )
                msg += (
                    f" Load one branch -- modules=[{a!r}] -- or ask for a chain, "
                    f"for example modules=[{sa.parent!r}, {a!r}]; or use merge=False."
                )
                raise InvalidArgumentError(msg)
    order: list[str] = []
    for _ in modules:
        best = max((m for m in modules if m not in order), key=lambda m: dep[m])
        order.append(best)
    return order


def _declared_merge(frames: dict, specs: dict[str, _Spec], order: list[str],
                    paths: dict, report: bool):
    """Join each ancestor onto the finest module (_dtlb_mergeplan)."""
    base = order[0]
    sb = specs[base]
    merged = frames[base]
    _check_keys(base, merged, sb.keys, paths[base])
    plan, unmatched = base, 0
    rows = {base: len(merged)}
    lines = ["", "  joining modules", "  " + "-" * 54,
             f"  {'module':<12}{'rows':>10}{'distinct':>12}  join key",
             "  " + "-" * 54,
             f"  {base:<12}{len(merged):>10}{'-':>12}  (finest level)"]
    for mm in order[1:]:
        sm = specs[mm]
        jk = list(sm.keys)
        missing = [k for k in jk if k not in merged.columns]
        if missing:
            raise MergeKeyError(
                f"Cannot join {mm!r}: the data has no variable {missing[0]!r}, "
                f"which {mm!r} declares as a key."
            )
        right = frames[mm]
        _check_keys(mm, right, jk, paths[mm])
        overlap = [c for c in right.columns if c in merged.columns and c not in jk]
        right = right.drop(columns=overlap)  # master wins, as Stata's merge
        ndist = len(merged[jk].drop_duplicates())
        out = merged.merge(right, on=jk, how="left", indicator=_INDICATOR)
        miss = int((out[_INDICATOR] == "left_only").sum())
        merged = out.drop(columns=[_INDICATOR])
        rows[mm] = len(frames[mm])
        lines.append(f"  {mm:<12}{len(frames[mm]):>10}{ndist:>12}  {' '.join(jk)}")
        if miss:
            unmatched += miss
            _say(f"note: {miss} row(s) in {base} have no match in {mm}.")
        plan += f" <- {mm}"
    lines += ["  " + "-" * 54, f"  {'joined':<12}{len(merged):>10}     one row per {sb.level}", ""]
    if report:
        _say("\n".join(lines))
    return merged, {"mergeplan": plan, "base": base, "unmatched": unmatched,
                    "rows": rows}


def registry_note(collection: str, regmods, have, miss) -> str:
    """The note printed when module is omitted and the vintage lacks some of
    the registry's default modules -- one wording in all three legs."""
    return (
        f"note: the {collection} registry loads {len(regmods)} modules by default; "
        f"this vintage has {len(have)} ({' '.join(have)}). Not found: {' '.join(miss)}."
    )


def registry_extra_note(collection: str, default, extra) -> str:
    """The note naming the registry modules the default leaves out that the
    vintage has -- one wording in all three legs."""
    return (
        f"note: the {collection} default is {' '.join(default)}; this vintage also "
        f"has {' '.join(extra)}, loaded only when you name them."
    )


def counter_note(collection: str, var: str, keys_hh) -> str:
    """The note printed when a registry record counter is loaded -- one
    wording in all three legs. IPUMS sets serial = _n-1 in each file, so a
    join on it pairs unrelated records; the values are left as they are."""
    return (
        f"note: {var} is a record counter (each {collection} file numbers its own "
        f"rows), not an identifier: never join on it. {collection} households are "
        f"identified by {' '.join(keys_hh)}."
    )


def birth_refusal(collection: str, birth: str, others, hh_modules, keys_person,
                  linevar: str) -> str:
    """Why a birth module is not joined with person modules -- one wording in
    all three legs (_dtlb_mergeplan.ado, R/R/load_engine.R)."""
    o = " ".join(others)
    verb = "is" if len(others) == 1 else "are"
    return (
        f"{birth} is one row per birth -- several per woman -- and {o} {verb} not, "
        f"so joining them would repeat each row of {o} once per birth. The "
        f"{collection} registry does not join them. Load {birth} alone, or with "
        f"{' '.join(hh_modules)} to attach the household. For the mother's "
        "variables, load her person module on its own and join it many-to-one on "
        f"{' '.join(keys_person)}: in {birth}, line_number is the mother's line "
        f"({linevar})."
    )


def _validate_keys(name: str, df, keys: Sequence[str]) -> None:
    """isid-equivalent: keys exist, are never missing, and identify rows."""
    missing_cols = [k for k in keys if k not in df.columns]
    if missing_cols:
        raise MergeKeyError(
            f"Cannot merge: module {name!r} lacks key column(s) "
            f"{', '.join(missing_cols)} (keys: {', '.join(keys)}). "
            "Drop that module from modules or use merge=False."
        )
    sub = df[list(keys)]
    if sub.isna().any().any() or sub.duplicated().any():
        raise MergeKeyError(
            f"Cannot merge: keys ({', '.join(keys)}) do not uniquely identify "
            f"rows of module {name!r} (missing or duplicated identifiers in "
            "the data). Drop that module from modules or use merge=False."
        )


def _stata_merge(left, right, keys: Sequence[str]):
    """Outer merge with Stata semantics for overlapping non-key columns:
    the master (left) values win; rows only in using (right) take its values.
    """
    keys = list(keys)
    overlap = [c for c in left.columns if c in right.columns and c not in keys]
    merged = left.merge(
        right,
        on=keys,
        how="outer",
        suffixes=("", "__using"),
        indicator=_INDICATOR,
    )
    right_only = merged[_INDICATOR] == "right_only"
    for col in overlap:
        using = f"{col}__using"
        merged[col] = merged[col].where(~right_only, merged[using])
        merged = merged.drop(columns=[using])
    return merged.drop(columns=[_INDICATOR])


def _add_provenance(df, country: str, year: int):
    """Add ctrycode/year provenance columns in place, only when absent."""
    if "ctrycode" not in df.columns:
        df["ctrycode"] = country
    if "year" not in df.columns:
        df["year"] = year
    return df


# ---------------------------------------------------------------------------
# the engine
# ---------------------------------------------------------------------------


def _module_list(modules) -> list[str] | None:
    if modules is None:
        return None
    items = modules.split() if isinstance(modules, str) else list(modules)
    out = [str(m).strip().lower() for m in items if str(m).strip()]
    if not out:
        raise InvalidArgumentError("modules must not be empty.")
    return out


def _dta_listing(data_stata: Path, stem: str) -> list[str]:
    """What a vintage's Data/Stata holds, said after a load that found nothing
    to open (#245): the lines after the one naming what was looked for.

    One wording in all three legs (_dl_dtalist.ado, R/R/load_engine.R
    dl_dta_listing); only the call in the hint is Python's own. Every file
    ending in .dta in any case (AFHR70FL.DTA is one), none whose name starts
    with "."; sorted in code-point order, which is Stata's -: list sort- and
    R's sort(method = "radix"); ten named at most. The hint names the first
    file that no module opens: neither <stem>.dta nor <stem>_<anything>.dta.
    """
    try:
        names = [e.name for e in os.scandir(data_stata) if e.is_file()]
    except (FileNotFoundError, NotADirectoryError):
        names = []
    dtas = sorted(n for n in names
                  if not n.startswith(".") and n.lower().endswith(".dta"))
    n = len(dtas)
    if not n:
        lines = ["It holds no .dta files."]
    else:
        more = f", and {n - 10} more" if n > 10 else ""
        lines = [f"It holds {n} .dta {'file' if n == 1 else 'files'}: "
                 f"{', '.join(dtas[:10])}{more}."]
    low = stem.lower()
    odd = [d for d in dtas
           if d.lower() != f"{low}.dta" and not d.lower().startswith(f"{low}_")]
    if odd:
        lines.append(f"To open a file not named {stem}_<module>.dta, give its "
                     f'name: filename="{odd[0]}"')
    return lines


def _nothing_to_open(first: str, data_stata: Path, stem: str) -> str:
    """The message of every load that finds nothing to open (#245): what was
    looked for, then _dta_listing -- one line each, as R's dl_lines()."""
    return "\n  ".join([first, *_dta_listing(data_stata, stem)])


def _on_disk(data_stata: Path, stem: str) -> list[str]:
    """Module names of <stem>_<module>.dta files, case-insensitively."""
    prefix = stem.lower() + "_"
    try:
        names = [e.name for e in os.scandir(data_stata) if e.is_file()]
    except (FileNotFoundError, NotADirectoryError):
        return []
    return sorted(
        n[len(prefix):-4].lower()
        for n in names
        if n.lower().startswith(prefix) and n.lower().endswith(".dta")
    )


def _load(
    country,
    year=None,
    survey=None,
    *,
    modules=None,
    collection=None,
    adaptation=False,
    master=False,
    vm=None,
    va=None,
    wrk=False,
    filename=None,
    merge=True,
    columns=None,
    convert_categoricals=False,
    engine="pandas",
    root=None,
    report=True,
    vm_name="master_version",
    va_name="adaptation_version",
    nomerge_base=False,
):
    rootp = _library_root(root)
    if country in (None, ""):
        raise InvalidArgumentError("Country needs to be specified.")
    rv = _resolve(
        rootp, country, year, survey,
        adaptation=adaptation, master=master, collection=collection,
        vm=vm, va=va, wrk=wrk, vm_name=vm_name, va_name=va_name,
    )
    provenance = {
        # upstream's keys
        "stem": rv.stem,
        "vintage_dir": str(rv.vintage_dir),
        "files": [],
        "engine": engine,
        "country": rv.country,
        "year": rv.year,
        "kind": rv.kind,
        "collection": rv.collection,
        "master_version": rv.master_version,
        "adaptation_version": rv.adaptation_version,
        # this repository's _dta chars (datalib_idno, _source, _loaded, _pkgversion)
        "idno": rv.stem,
        "source": str(rv.vintage_dir),
        "loaded": datetime.now().strftime("%d %b %Y %H:%M:%S"),
        "pkgversion": _pkgversion(),
        # ... and the library, in terms another machine can use (2.4.0):
        # datalib_root, datalib_relpath and datalib_library_id. The root
        # differs between machines; the id and the relative path do not.
        "root": str(rootp),
        "relpath": rv.vintage_dir.relative_to(rootp).as_posix(),
        "library_id": _libdir(rootp)[2],
        # this repository's r() of _dtlb_load
        "vintage": rv.vm,
        "vintage_source": rv.vintage_source,
        "adaptationvintage": rv.va or "",
        "avintage_source": rv.avintage_source,
        "mastervintages": " ".join(rv.mastervintages),
        "adaptationvintages": " ".join(rv.adaptationvintages),
        "harmonization": rv.stem,
    }
    def read(module: str, path: Path, named: bool = False):
        if not path.is_file():
            if named:  # filename=: a file named directly, worded as before
                raise FileNotFoundInLibrary(
                    f"Module file not found: {path.name} (in {path.parent})."
                )
            # A module asked for that is not there (#245): what the folder
            # holds, in the words of _dtlb_load.ado and load_engine.R.
            raise FileNotFoundInLibrary(_nothing_to_open(
                f"File {path.name} not found under {path.parent}.",
                path.parent, rv.stem))
        df, _meta = read_dta(path, columns=columns,
                             convert_categoricals=convert_categoricals, engine=engine)
        provenance["files"].append(path.name)
        return df

    def finish(result, extra=None):
        prov = dict(provenance, **(extra or {}))
        frames = result.values() if isinstance(result, dict) else [result]
        for df in frames:
            _add_provenance(df, rv.country, rv.year)
            df.attrs["datalib"] = deepcopy(prov)
        return result

    # ---- filename(): a file named directly, no module resolution ----
    if filename not in (None, ""):
        if modules is not None:
            raise InvalidArgumentError(
                "filename names a file directly and skips module resolution; "
                "give filename or modules, not both."
            )
        df = read(str(filename), rv.data_stata / str(filename), named=True)
        return finish(df, {"modules": "", "data1": str(rv.data_stata / str(filename))})

    wanted = _module_list(modules)
    defaulted = wanted is None
    schema = _yaml_schema(rv.vintage_dir)

    # A vintage deposited without a module -- datalib.put(module=None) writes
    # <stem>.dta -- has one file and no module token to resolve.
    single = rv.data_stata / f"{rv.stem}.dta"
    if defaulted and not _on_disk(rv.data_stata, rv.stem) and single.is_file():
        df = read("", single)
        return finish(df, {"modules": "", "mergeplan": ""})

    registry = None
    if rv.kind == "adaptation":
        from .registry import collections

        registry = collections().get(rv.collection or "")
    on_disk = _on_disk(rv.data_stata, rv.stem)
    if defaulted:
        wanted = on_disk
        if registry is not None and not schema:
            # The registry's DEFAULT modules this vintage has, in registry
            # order; the absent ones named in one note, the vintage's other
            # registry modules in a second, worded as in _dtlb_load.ado and
            # R/R/load_engine.R. None present is an error naming what was
            # expected. Upstream asks for every registry module and fails on
            # the first missing file (divergence register row 7).
            regmods = list(registry.default_modules)
            have = [m for m in regmods if m in on_disk]
            miss = [m for m in regmods if m not in have]
            if not have:
                raise FileNotFoundInLibrary(_nothing_to_open(
                    f"No module the {registry.name} registry loads by default "
                    f"({' '.join(regmods)}) is in this vintage: no "
                    f"{rv.stem}_<module>.dta for any of them in {rv.data_stata}.",
                    rv.data_stata, rv.stem))
            if miss:
                _say(registry_note(registry.name, regmods, have, miss))
            extra = [m for m in registry.module_names
                     if m not in regmods and m in on_disk]
            if extra:
                _say(registry_extra_note(registry.name, regmods, extra))
            wanted = have
        if not wanted:
            # Nothing to open (#201, #245), worded as _dtlb_load.ado and
            # load_engine.R.
            raise FileNotFoundInLibrary(_nothing_to_open(
                f"No data for {rv.stem} available: {rv.data_stata} holds neither "
                f"{rv.stem}.dta nor any {rv.stem}_<module>.dta.",
                rv.data_stata, rv.stem))

    declared = {m: _declared(rv.vintage_dir, rv.stem, m, schema) for m in wanted}
    use_registry = registry is not None and not any(declared.values())
    if use_registry:
        for m in wanted:
            registry.module(m)  # exact registry match; raises if unknown
        # A birth module with a person module (or a second birth module) has
        # no 1:1 chain: refused before anything is read, as in
        # _dtlb_mergeplan.ado (rc 198) and R/R/load_engine.R.
        births = [m for m in wanted if registry.module(m).level == "birth"]
        persons = [m for m in wanted if registry.module(m).level == "person"]
        if births and (persons or len(births) > 1):
            hh_mods = [m.name for m in registry.modules if m.level == "hh"]
            raise InvalidArgumentError(birth_refusal(
                registry.name, births[0], persons + births[1:], hh_mods,
                registry.keys_person, registry.module(births[0]).linevar))

    paths = {m: rv.data_stata / f"{rv.stem}_{m}.dta" for m in wanted}

    def read_mod(m: str):
        df = read(m, paths[m])
        if use_registry:
            spec = registry.module(m)
            if spec.level in ("person", "birth") and spec.linevar != "line_number" \
                    and spec.linevar in df.columns and "line_number" not in df.columns:
                df = df.rename(columns={spec.linevar: "line_number"})
        return df

    def counters(result):
        # _dtlb_load.ado: a record counter is announced, never altered.
        if use_registry:
            frames_ = result.values() if isinstance(result, dict) else [result]
            for v in registry.record_counters:
                if any(v in df.columns for df in frames_):
                    _say(counter_note(registry.name, v, registry.keys_hh))
        return result

    extra = {"modules": " ".join(wanted)}

    # ---- the front door's nomerge: the finest module alone ----
    # _dtlb_load.ado: Stata holds one dataset, so "do not join them" asks for
    # the base module -- the one whose rows the join would have preserved --
    # and the ancestors are NAMED rather than silently withheld. The base is
    # the planner's, so a request the join would refuse is refused here too.
    if nomerge_base and not merge:
        if len(wanted) == 1:
            return finish(counters(read_mod(wanted[0])), dict(extra, mergeplan=""))
        if use_registry:
            levels = {m: registry.module(m).level for m in wanted}
            base = ([m for m in wanted if levels[m] == "person"]
                    + [m for m in wanted if levels[m] == "birth"]
                    + [m for m in wanted if levels[m] == "hh"])[0]
        else:
            specs = {m: declared[m] or _legacy(m) for m in wanted}
            undeclared = [m for m in wanted if specs[m] is None]
            if undeclared:
                raise InvalidArgumentError(
                    "nomerge loads the finest module alone, and "
                    f"{', '.join(undeclared)} declare(s) no structure, so there is "
                    "no finest module to pick. Name one with module=."
                )
            base = _plan_join(specs, wanted, defaulted)[0]
        others = [m for m in wanted if m != base]
        say(
            f"note: nomerge -- loaded {base} alone. Not joined: {' '.join(others)}. "
            "Load one of those instead with module=, or drop nomerge to have "
            f"them joined onto {base}."
        )
        return finish(counters(read_mod(base)), dict(extra, mergeplan="", base=base))

    frames = {m: read_mod(m) for m in wanted}

    if not merge:
        return finish(counters(frames), dict(extra, mergeplan=""))

    # ---- registry join (upstream contract) ----
    if use_registry:
        if len(frames) == 1:
            return finish(counters(next(iter(frames.values()))),
                          dict(extra, mergeplan="", mergespec_source="registry"))
        level = {m: registry.module(m).level for m in wanted}
        person = [m for m in wanted if level[m] == "person"]
        birth = [m for m in wanted if level[m] == "birth"]
        hh = [m for m in wanted if level[m] == "hh"]
        for m in wanted:
            _validate_keys(m, frames[m], registry.keys_for(level[m]))
        # persons chain 1:1, or a birth module is the base; households m:1
        ordered = person + birth + hh
        merged = frames[ordered[0]]
        for m in person[1:]:
            merged = _stata_merge(merged, frames[m], registry.keys_person)
        for m in hh:
            if m == ordered[0]:
                continue
            merged = _stata_merge(merged, frames[m], registry.keys_hh)
        return finish(counters(merged), dict(extra, mergeplan=" <- ".join(ordered),
                                             mergespec_source="registry"))

    # ---- self-describing join (_dtlb_mergeplan) ----
    specs = {m: declared[m] or _legacy(m) for m in wanted}
    undeclared = [m for m in wanted if specs[m] is None]
    if len(frames) == 1:
        (m, df), = frames.items()
        if specs[m] is not None and specs[m].source in ("yaml", "char"):
            _check_keys(m, df, specs[m].keys, paths[m])  # a declaration is a claim
        return finish(df, dict(extra, mergeplan=m if specs[m] else "",
                               mergespec_source=specs[m].source if specs[m] else ""))
    if undeclared:
        raise InvalidArgumentError(
            f"Cannot merge: module(s) {', '.join(undeclared)} declare no structure "
            "-- no module_schema: entry in datalib.yaml, no datalib_* "
            "characteristics on the file, no collection registry entry -- so "
            "there is no key to join on. Load one module, add a module_schema: "
            "block naming its level, keys and parent, or use merge=False."
        )
    order = _plan_join(specs, wanted, defaulted)
    merged, info = _declared_merge(frames, specs, order, paths, report)
    srcs = {specs[m].source for m in wanted}
    return finish(merged, dict(extra, mergeplan=info["mergeplan"],
                               mergespec_source=srcs.pop() if len(srcs) == 1 else "mixed",
                               base=info["base"], unmatched=info["unmatched"],
                               **{f"rows_{k}": v for k, v in info["rows"].items()}))


def load(
    country: str,
    year: int | str | None = None,
    survey: str | None = None,
    *,
    modules: Sequence[str] | str | None = None,
    collection: str | None = None,
    kind: str | None = None,
    master_version: int | str | None = None,
    adaptation_version: int | str | None = None,
    filename: str | None = None,
    merge: bool = True,
    root: Path | str | None = None,
    verbose: bool = True,
    columns: Sequence[str] | None = None,
    convert_categoricals: bool = False,
    engine: str = "pandas",
):
    """Load (and by default join) module files of a vintage: ``datalib_load``.

    The Python form of stata/src/d/datalib_load.ado: ``modules`` is
    ``modules()``, ``kind`` is ``kind()``, ``master_version`` /
    ``adaptation_version`` are ``vm()`` / ``va()``, and ``merge=False`` is
    ``nomerge``. With no ``kind``, naming a collection asks for an adaptation
    and naming none asks for the master (master-first, as datalib_load.ado --
    unlike ``datalib_resolve``, which defaults to the HLT adaptation).

    Omitted vintages resolve to the latest and the choice is announced on
    stderr; see the module docstring for the defaults, the working vintage,
    the adaptation fallback and how modules are joined. Returns a DataFrame,
    or ``{module: DataFrame}`` with ``merge=False``. Every frame carries
    ``ctrycode``/``year`` columns (added only when absent) and its provenance
    in ``df.attrs["datalib"]``: among it ``source`` (the vintage folder on
    this machine), and ``root``, ``relpath`` (that folder relative to the
    root, with forward slashes) and ``library_id`` (the id in the library's
    marker, or ""), which find the same vintage on another machine.

    ``filename="F.dta"`` reads one file of the vintage's ``Data/Stata`` as it
    is, by its name: the way to open a file that no module opens, such as one
    filed under its producer's name. A load that finds nothing to open raises
    ``FileNotFoundInLibrary`` naming what it looked for, the ``.dta`` files
    the folder holds and, for such a file, this call (#245).

    ``verbose=False`` silences every announcement, note and join report --
    Stata's ``quietly datalib_load`` -- without changing what is returned.
    ``columns``, ``convert_categoricals`` and ``engine`` are pandas-only reader
    options with no Stata counterpart, so they come last.

    Raises ``InvalidArgumentError`` for malformed or contradictory input and
    refused joins, ``MergeKeyError`` (a subclass) for keys that are absent or
    do not identify rows, ``CountryNotFound`` / ``SurveyNotFound`` /
    ``VintageNotFound`` / ``FileNotFoundInLibrary`` when something is absent,
    and ``DatalibRootNotSet`` when no root can be resolved.
    """
    k = (kind or ("adaptation" if collection not in (None, "") else "master"))
    k = k.strip().lower()
    if k not in ("master", "adaptation"):
        raise InvalidArgumentError("kind must be 'master' or 'adaptation'.")
    if k == "master" and collection not in (None, ""):
        raise InvalidArgumentError("collection applies only to kind='adaptation'.")
    with quiet(not verbose):
        return _load(
            country, year, survey,
            modules=modules, collection=collection, adaptation=(k == "adaptation"),
            vm=master_version, va=adaptation_version, filename=filename,
            merge=merge, columns=columns,
            convert_categoricals=convert_categoricals, engine=engine, root=root,
        )
