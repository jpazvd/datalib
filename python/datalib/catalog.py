"""Pure path logic over the library tree: enumerate, resolve, list files.

The contract-v1 discovery surface -- ``datalib_countries``, ``datalib_surveys``,
``datalib_vintages``, ``datalib_adaptations``, ``datalib_resolve`` and
``datalib_files`` -- with the same semantics as this repository's Stata
commands of those names (stata/src/d/datalib_<verb>.ado): uppercase once at
the boundary, exact matching for countries and exact-suffix matching for
survey folders (never substring), numeric latest for years and vintages, and
the resolved folder verified to exist. Nothing here reads data.

Provenance: ported from unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6),
python/src/datalib/catalog.py -- names, return structures and the resolve
algorithm verbatim. Where this repository's Stata leg behaves differently,
the Stata leg is followed, and each such place says so:

* The library root must exist: a missing one raises ``NotFoundError``
  ("datalib library root not found"), Stata rc 601, rather than reading as an
  empty library.
* ``surveys`` and ``vintages`` RAISE for an unknown country or survey folder,
  as datalib_surveys.ado / datalib_vintages.ado exit 198. Upstream's Python
  returns an empty result there.
* ``surveys`` takes the ``survey`` filter datalib_surveys.ado takes, and
  returns folder names uppercased, as the Stata command does.
* ``countries`` skips dot-directories (the ``.datalib`` catalogue cache), as
  datalib_countries.ado does: a leading dot is never an ISO3 code.
* ``resolve`` failures that followed a default the caller did not type say so
  and name the way out (``_dtlb_resolve_assumed`` in datalib_resolve.ado).

* The enumerators print the receipt the Stata command prints -- what was
  found, and where to go next -- to stderr through datalib/_console.py, the
  channel the load announcements use. Same wording as the .ado; a pointer
  names the Python call where one exists. Two places differ, both because the
  Stata target is not part of this leg: datalib_countries.ado draws the
  ``datalib list`` table, so Python prints the line that .ado prints when the
  table cannot be drawn ("N countries in ROOT"); and datalib_surveys.ado
  points at ``datalib browse``, so Python points one level down, at
  ``datalib_vintages`` for the latest survey. The return value is unchanged.

``browse`` and ``catalog`` are out of scope for this port and not included.
"""

from __future__ import annotations

import fnmatch
import os
from dataclasses import dataclass
from pathlib import Path

from . import _reach
from ._console import say
from .config import resolve_root
from .errors import (
    CountryNotFound,
    InvalidArgumentError,
    NotFoundError,
    SurveyNotFound,
    VintageNotFound,
)
from .grammar import (
    ParsedName,
    adaptation_folder,
    format_vintage,
    master_folder,
    parse_name,
    parse_vintage,
    parse_year,
    survey_folder,
)

__all__ = [
    "VintagePaths",
    "VintageCatalog",
    "AdaptationVintage",
    "AdaptationInfo",
    "SECTIONS",
    "countries",
    "surveys",
    "vintages",
    "adaptations",
    "resolve",
    "files",
]

#: datalib_files' section() vocabulary -> the folder under the vintage.
SECTIONS = {
    "data": ("Data", "Stata"),
    "data-original": ("Data", "Original"),
    "data-r": ("Data", "R"),
    "data-other": ("Data", "Other"),
    "data-dat": ("Data", "dat"),
    "doc": ("Doc",),
    "programs": ("Programs",),
}


# ---------------------------------------------------------------------------
# return structures
# ---------------------------------------------------------------------------


@dataclass(frozen=True)
class VintagePaths:
    """A resolved vintage: identity fields plus every standard path.

    The fields are datalib_resolve's r() results under the same names
    (``r(data_stata)`` is ``.data_stata``); ``survey_folder``,
    ``vintage_folder`` and ``file_stem`` are properties for the same reason.
    """

    root: Path
    country_dir: Path
    survey_dir: Path
    vintage_dir: Path
    data: Path
    data_stata: Path
    data_original: Path
    data_other: Path
    data_r: Path
    doc: Path
    programs: Path
    stem: str
    country: str
    year: int
    survey: str
    kind: str
    collection: str | None
    master_version: int
    adaptation_version: int | None
    data_dat: Path      # 1.16.0; last, so positional construction keeps its order

    @property
    def survey_folder(self) -> str:
        """``r(survey_folder)``: the on-disk survey folder name."""
        return self.survey_dir.name

    @property
    def vintage_folder(self) -> str:
        """``r(vintage_folder)``: the on-disk vintage folder name."""
        return self.stem

    @property
    def file_stem(self) -> str:
        """``r(file_stem)``: the prefix every module file of this vintage carries."""
        return self.stem


@dataclass(frozen=True)
class AdaptationVintage:
    """One adaptation vintage folder: (master, adaptation, collection)."""

    master_version: int
    adaptation_version: int
    collection: str


@dataclass(frozen=True)
class VintageCatalog:
    """Vintages available under one survey folder (datalib_vintages' r())."""

    masters: tuple[int, ...]
    adaptations: tuple[AdaptationVintage, ...]

    @property
    def has_master(self) -> bool:
        return bool(self.masters)

    @property
    def has_adaptation(self) -> bool:
        return bool(self.adaptations)

    @property
    def latest_master(self) -> int | None:
        """The numerically largest master vintage -- never the last listed."""
        return max(self.masters) if self.masters else None


@dataclass(frozen=True)
class AdaptationInfo:
    """One adaptation collection under a survey folder, with its vintage count."""

    name: str
    n_vintages: int


# ---------------------------------------------------------------------------
# scandir helpers (case-normalized exact matching)
# ---------------------------------------------------------------------------


def _scan_dirs(path: Path) -> list[str]:
    """Names of subdirectories of ``path`` (empty when path is missing)."""
    try:
        with os.scandir(path) as it:
            return [e.name for e in it if e.is_dir()]
    except (FileNotFoundError, NotADirectoryError):
        return []


def _match_dir(parent: Path, name: str) -> str | None:
    """Case-insensitive exact directory match; returns the on-disk name."""
    target = name.lower()
    for d in _scan_dirs(parent):
        if d.lower() == target:
            return d
    return None


def _norm_upper(value, what: str) -> str:
    """Trim and uppercase a required string input (contract semantics 1)."""
    if not isinstance(value, str) or not value.strip():
        raise InvalidArgumentError(f"{what} must be a non-empty string.")
    return value.strip().upper()


def _parse_dir(name: str) -> ParsedName | None:
    """parse_name() that returns None instead of raising on non-grammar names."""
    try:
        return parse_name(name)
    except InvalidArgumentError:
        return None


def _library_root(root) -> Path:
    """The resolved root, which must exist (Stata: rc 601 with this message).

    The file server behind it is asked first (#230, _reach.py): one that does
    not answer stops here in seconds, with the sentence of the Stata and R
    legs, instead of is_dir() waiting out the operating system's timeout.
    """
    rootp = Path(resolve_root(root))
    reach = _reach.check(rootp)
    if reach["state"] == "unreachable":
        raise NotFoundError(_reach.message(rootp, reach))
    if not rootp.is_dir():
        raise NotFoundError(f"datalib library root not found: {rootp}.")
    return rootp


def _country_dir(rootp: Path, country: str) -> Path:
    actual = _match_dir(rootp, country)
    if actual is None:
        raise CountryNotFound(f"Country {country} not found in datalib ({rootp}).")
    return rootp / actual


# ---------------------------------------------------------------------------
# enumerators
# ---------------------------------------------------------------------------


def countries(root: Path | str | None = None) -> list[str]:
    """The countries in the library: ``datalib_countries``.

    Sorted, uppercased country folder names directly under the root.
    Dot-directories are machinery, not countries, and are skipped.

    Raises ``NotFoundError`` when the root does not exist and
    ``DatalibRootNotSet`` when none can be resolved.
    """
    rootp = _library_root(root)
    out = sorted({d.upper() for d in _scan_dirs(rootp) if not d.startswith(".")})
    # datalib_countries.ado's receipt
    if not out:
        say(f"  No country folders in {rootp}.")
        say("    Expected CCC folders.")
    else:
        say(f"  {len(out)} countries in {rootp}")
    return out


def surveys(
    country: str, survey: str | None = None, *, root: Path | str | None = None
) -> list[str]:
    """The survey folders of one country: ``datalib_surveys``.

    ``survey`` narrows to folders ending ``_<SURVEY>`` (exact suffix, never
    substring). Returns the folder names uppercased and sorted; an empty list
    when the country holds none.

    Raises ``CountryNotFound`` for an unknown country (Stata rc 198).
    """
    rootp = _library_root(root)
    country = _norm_upper(country, "country")
    cdir = _country_dir(rootp, country)
    names = [d.upper() for d in _scan_dirs(cdir)]
    if survey not in (None, ""):
        suffix = "_" + _norm_upper(survey, "survey")
        names = [d for d in names if d.endswith(suffix)]
    else:
        # datalib_surveys.ado lists "*_*_*": survey-shaped folders only
        names = [d for d in names if d.count("_") >= 2]
    names = sorted(names)
    # datalib_surveys.ado's receipt: the latest is the numeric maximum year
    latest = None
    for d in names:
        parsed = _parse_dir(d)
        if parsed is not None and parsed.year is not None:
            if latest is None or parsed.year > latest.year:
                latest = parsed
    if not names:
        say(f"  {country} holds no survey folders in {rootp}")
        say("    Expected CCC_YYYY_SURVEY folders.")
        say("    datalib_countries()")
    else:
        word = "survey" if len(names) == 1 else "surveys"
        lat = f" (latest {latest.survey} {latest.year})" if latest else ""
        say(f"  {country}: {len(names)} {word}{lat}")
        if latest:
            say(f'    datalib_vintages("{country}", {latest.year}, "{latest.survey}")')
    return names


def _survey_dir(rootp: Path, country: str, year: int, survey: str) -> Path:
    cdir = _country_dir(rootp, country)
    svyfld = survey_folder(country, year, survey)
    actual = _match_dir(cdir, svyfld)
    if actual is None:
        raise SurveyNotFound(f"Survey folder {svyfld} not found.")
    return cdir / actual


def vintages(
    country: str,
    year: int | str,
    survey: str,
    *,
    root: Path | str | None = None,
) -> VintageCatalog:
    """The master and adaptation vintages of one survey: ``datalib_vintages``.

    Masters are integers sorted ascending (so v10 sorts above v09); adaptations
    are (master, adaptation, collection) triples sorted by collection, master,
    adaptation.

    Raises ``CountryNotFound`` / ``SurveyNotFound`` when the folder is absent,
    as datalib_vintages.ado exits 198.
    """
    rootp = _library_root(root)
    country = _norm_upper(country, "country")
    survey = _norm_upper(survey, "survey")
    year = parse_year(year)
    svy_dir = _survey_dir(rootp, country, year, survey)
    masters: list[int] = []
    adapts: list[AdaptationVintage] = []
    for d in _scan_dirs(svy_dir):
        parsed = _parse_dir(d)
        if parsed is None:
            continue
        if parsed.level == "master":
            masters.append(parsed.master_version)  # type: ignore[arg-type]
        elif parsed.level == "adaptation":
            adapts.append(
                AdaptationVintage(
                    master_version=parsed.master_version,  # type: ignore[arg-type]
                    adaptation_version=parsed.adaptation_version,  # type: ignore[arg-type]
                    collection=parsed.collection,  # type: ignore[arg-type]
                )
            )
    cat = VintageCatalog(
        masters=tuple(sorted(masters)),
        adaptations=tuple(
            sorted(
                adapts,
                key=lambda a: (a.collection, a.master_version, a.adaptation_version),
            )
        ),
    )
    # datalib_vintages.ado's receipt
    nm, na = len(cat.masters), len(cat.adaptations)
    if nm + na == 0:
        say(f"  {svy_dir.name.upper()} holds no vintage folders.")
        say("    Expected CCC_YYYY_SURVEY_vNN_M folders.")
    else:
        lm = f" (latest {format_vintage(cat.latest_master)})" if nm else ""
        say(
            f"  {svy_dir.name.upper()}: {nm} {'master' if nm == 1 else 'masters'}{lm}, "
            f"{na} {'adaptation' if na == 1 else 'adaptations'}"
        )
    return cat


def adaptations(
    country: str,
    year: int | str,
    survey: str,
    *,
    root: Path | str | None = None,
) -> list[AdaptationInfo]:
    """The adaptation collections of one survey: ``datalib_adaptations``.

    One entry per collection, sorted by name, with its vintage count; an empty
    list when there are none (no sentinels). Errors as ``vintages``.
    """
    cat = vintages(country, year, survey, root=root)
    counts: dict[str, int] = {}
    for a in cat.adaptations:
        counts[a.collection] = counts.get(a.collection, 0) + 1
    out = [AdaptationInfo(name=k, n_vintages=v) for k, v in sorted(counts.items())]
    # datalib_adaptations.ado's receipt (after datalib_vintages', which it
    # calls -- Stata prints both lines too)
    if not out:
        say("  No adaptation collections for this vintage.")
    else:
        word = "collection" if len(out) == 1 else "collections"
        say(f"  {len(out)} adaptation {word}: {' '.join(a.name for a in out)}")
    return out


# ---------------------------------------------------------------------------
# resolve
# ---------------------------------------------------------------------------


def _assumed(
    kind: str,
    collection: str | None,
    kind_given: bool,
    clct_given: bool,
    country: str,
    year,
    survey: str | None,
) -> str:
    """Say what was supplied on the caller's behalf, and the way out.

    Ported from ``_dtlb_resolve_assumed`` in datalib_resolve.ado. Empty when
    the caller supplied everything: the hint appears only when actionable.
    """
    applied = []
    if not kind_given:
        applied.append(f"kind={kind!r}")
    if not clct_given and kind == "adaptation":
        applied.append(f"collection={collection!r}")
    if not applied:
        return ""
    plural = len(applied) > 1
    text = (
        f"\n  {' and '.join(applied)} {'were' if plural else 'was'} not given, "
        f"and {'were' if plural else 'was'} applied as "
        f"{'defaults' if plural else 'the default'}."
    )
    if kind == "adaptation":
        retry = f"datalib_resolve({country!r}"
        if year not in (None, "", 0):
            retry += f", {year}"
        if survey:
            retry += f", {survey!r}"
        retry += ", kind='master')"
        text += f"\n  For the master vintage instead:  {retry}"
    return text


def resolve(
    country: str,
    year: int | str | None = None,
    survey: str | None = None,
    *,
    kind: str | None = None,
    collection: str | None = None,
    master_version: int | str | None = None,
    adaptation_version: int | str | None = None,
    root: Path | str | None = None,
) -> VintagePaths:
    """Resolve a vintage request to concrete paths: ``datalib_resolve``.

    Pure path logic; touches no data. Defaults, all numeric maxima: the latest
    year among the country's matching survey folders (and, with no survey, the
    survey of that latest-year folder), the latest master on disk, and the
    latest adaptation of the collection under that master.

    ``kind`` defaults to ``"adaptation"`` with ``collection="HLT"`` -- the
    contract-v1 default, ported verbatim and recorded as divergence row 6 in
    internal/divergence_register.md: the front door (``datalib.get``) and
    ``datalib_load`` are master-first instead.

    Raises ``InvalidArgumentError`` for malformed input, ``CountryNotFound``,
    ``SurveyNotFound`` or ``VintageNotFound`` when the folder is absent, and
    ``NotFoundError`` when the library root does not exist.
    """
    rootp = _library_root(root)

    # ---- normalize inputs once at the boundary ----
    country = _norm_upper(country, "country")
    survey = _norm_upper(survey, "survey") if survey not in (None, "") else None
    collection = (
        _norm_upper(collection, "collection") if collection not in (None, "") else None
    )
    kind_given = kind not in (None, "")
    clct_given = collection is not None
    kind = (kind or "adaptation").strip().lower()
    if kind not in ("master", "adaptation"):
        raise InvalidArgumentError("kind must be 'master' or 'adaptation'.")
    if kind == "adaptation" and collection is None:
        collection = "HLT"
    if kind == "master" and collection is not None:
        raise InvalidArgumentError("collection applies only to kind='adaptation'.")

    vm = None if master_version in (None, "") else parse_vintage(master_version)
    va = None if adaptation_version in (None, "") else parse_vintage(adaptation_version)
    year = None if year in (None, "") else parse_year(year)
    asked_year, asked_survey = year, survey

    def hint() -> str:
        return _assumed(kind, collection, kind_given, clct_given, country,
                        asked_year, asked_survey)

    # ---- country: exact folder match ----
    country_dir = _country_dir(rootp, country)

    # ---- survey folders (exact suffix), latest-year default ----
    all_folders = _scan_dirs(country_dir)
    if survey is not None:
        flist = [f for f in all_folders if f.upper().endswith(f"_{survey}")]
    else:
        flist = all_folders
    if not flist:
        raise SurveyNotFound(f"{survey or 'survey'} for {country} not available.")

    if survey is None:
        ymax = -1
        for f in flist:
            parsed = _parse_dir(f)
            if parsed is None or parsed.year is None:
                continue
            if parsed.year > ymax:
                ymax = parsed.year
                survey = parsed.survey
        if survey is None:
            raise SurveyNotFound(f"Could not determine the survey for {country}.")
        if year is None:
            year = ymax
    if year is None:
        ymax = -1
        for f in flist:
            parsed = _parse_dir(f)
            if parsed is not None and parsed.year is not None and parsed.year > ymax:
                ymax = parsed.year
        if ymax < 0:
            raise SurveyNotFound(f"Could not determine the survey year for {country}.")
        year = ymax

    svyfld = survey_folder(country, year, survey)
    actual_svy = _match_dir(country_dir, svyfld)
    if actual_svy is None:
        raise SurveyNotFound(f"Survey folder {svyfld} not found.")
    survey_dir = country_dir / actual_svy

    # ---- vintage defaults: numeric latest on disk ----
    vdirs = [
        d for d in _scan_dirs(survey_dir) if d.upper().startswith(f"{svyfld.upper()}_")
    ]
    if vm is None:
        best = -1
        for d in vdirs:
            parsed = _parse_dir(d)
            if parsed is not None and parsed.level == "master":
                best = max(best, parsed.master_version)  # type: ignore[type-var]
        if best < 0:
            raise VintageNotFound(f"No master vintage found under {svyfld}.")
        vm = best
    if kind == "adaptation" and va is None:
        best = -1
        for d in vdirs:
            parsed = _parse_dir(d)
            if (
                parsed is not None
                and parsed.level == "adaptation"
                and parsed.master_version == vm
                and parsed.collection == collection
            ):
                best = max(best, parsed.adaptation_version)  # type: ignore[type-var]
        if best < 0:
            raise VintageNotFound(
                f"No {collection} adaptation found under {svyfld} for master "
                f"{format_vintage(vm)}." + hint()
            )
        va = best

    # ---- vintage folder + existence check ----
    if kind == "adaptation":
        vfolder = adaptation_folder(
            country, year, survey, vm, va, collection  # type: ignore[arg-type]
        )
    else:
        vfolder = master_folder(country, year, survey, vm)
    actual_vintage = _match_dir(survey_dir, vfolder)
    if actual_vintage is None:
        raise VintageNotFound(
            f"Vintage folder {vfolder} not found under {svyfld}." + hint()
        )
    base = survey_dir / actual_vintage

    return VintagePaths(
        root=rootp,
        country_dir=country_dir,
        survey_dir=survey_dir,
        vintage_dir=base,
        data=base / "Data",
        data_stata=base / "Data" / "Stata",
        data_original=base / "Data" / "Original",
        data_other=base / "Data" / "Other",
        data_dat=base / "Data" / "dat",
        data_r=base / "Data" / "R",
        doc=base / "Doc",
        programs=base / "Programs",
        stem=actual_vintage,
        country=country,
        year=year,
        survey=survey,
        kind=kind,
        collection=collection if kind == "adaptation" else None,
        master_version=vm,
        adaptation_version=va if kind == "adaptation" else None,
    )


# ---------------------------------------------------------------------------
# files
# ---------------------------------------------------------------------------


def files(
    country: str,
    year: int | str | None = None,
    survey: str | None = None,
    *,
    section: str = "data",
    kind: str | None = None,
    collection: str | None = None,
    master_version: int | str | None = None,
    adaptation_version: int | str | None = None,
    pattern: str = "*",
    root: Path | str | None = None,
) -> list[Path]:
    """The files in one section of a resolved vintage: ``datalib_files``.

    Resolution is ``resolve``'s (same defaults and errors). ``section`` is one
    of data (Data/Stata, the default), data-original, data-r, data-other,
    data-dat (Data/dat: original data supplied as fixed-width .dat files, such
    as IPUMS MICS extracts; it sits on the master, so pass kind="master"), doc,
    programs. doc and programs are listed with their sub-folders: the folder
    convention files documents in Doc/Questionnaires, Doc/Reports and
    Doc/Technical, which the default folder plan creates. Their files come in
    tree order, the folder's own files first, then each sub-folder in turn
    (#242). The data sections are flat and list their top level. ``pattern``
    is matched case-insensitively on each file's own name, so "*.pdf" finds
    the PDFs at any depth. A missing or empty section is an empty list, not
    an error (contract: "zero rows when the section is empty or missing").
    """
    if section not in SECTIONS:
        raise InvalidArgumentError(
            f"section must be one of: {', '.join(SECTIONS)} (got {section!r})."
        )
    rp = resolve(
        country,
        year,
        survey,
        kind=kind,
        collection=collection,
        master_version=master_version,
        adaptation_version=adaptation_version,
        root=root,
    )
    base = rp.vintage_dir.joinpath(*SECTIONS[section])
    pat = (pattern or "*").lower()
    # Doc and Programs with their sub-folders (#242), as Stata's
    # datalib_files.ado (_dl_lstree) and R's datalib_files() list them.
    found = _tree_names(base) if section in ("doc", "programs") else _flat_names(base)
    if found is None:
        return []
    # Provenance sidecars (<file>.provenance.json) are machinery, not files of
    # the section: never listed, whatever ``pattern`` says (as Stata's
    # datalib_files.ado and R's datalib_files()).
    return [
        p
        for p in found
        if fnmatch.fnmatch(p.name.lower(), pat)
        and not p.name.lower().endswith(".provenance.json")
    ]


def _flat_names(base: Path) -> list[Path] | None:
    """The files directly in ``base``, sorted; None when it is not a folder."""
    try:
        with os.scandir(base) as it:
            names = [e.name for e in it if e.is_file()]
    except (FileNotFoundError, NotADirectoryError):
        return None
    return sorted(base / n for n in names)


def _tree_names(base: Path, depth: int = 0) -> list[Path] | None:
    """The files of ``base`` and of its sub-folders; None when it is not a folder.

    Tree order: the folder's own files, sorted as ``_flat_names`` sorts them
    (so a flat folder lists exactly as before), then each sub-folder in
    sorted order, walked the same way. A folder whose name starts with "." is
    machinery, like a library's .datalib/, and is not walked; the walk stops
    20 levels down. Stata's _dl_lstree and R's dl_list_tree() walk the same
    way (#242).

    A link to a folder -- a symbolic link, or a junction on Windows -- is
    walked like the folder it points to. Stata's ``: dir ... dirs`` lists one
    as a folder and cannot tell the difference, so following it is the rule
    all three languages can keep; the depth limit stops a link that points
    back up its own branch.
    """
    try:
        with os.scandir(base) as it:
            entries = list(it)
    except (FileNotFoundError, NotADirectoryError):
        return None
    out = sorted(base / e.name for e in entries if e.is_file())
    if depth >= 20:
        return out
    subs = sorted(
        base / e.name
        for e in entries
        if not e.name.startswith(".") and e.is_dir()
    )
    for sub in subs:
        out.extend(_tree_names(sub, depth + 1) or [])
    return out
