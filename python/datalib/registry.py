"""Collection registry loaded from the bundled copy of collections.yml.

Used by the loader for adaptations of a registered collection (HLT, IPUMS):
the default module list, the person-line normalisation, and the merge keys.

Provenance: ported verbatim from unicef-drp/datalib-unicef-dev @ v0.9.33
(a66b6b6), python/src/datalib/registry.py, with one change: ``yaml`` is
imported when the registry is first read rather than at module import, so
``import datalib`` and the pure path functions keep working without PyYAML.

Upstream keeps the authority in ``config/collections.yml`` and syncs package
copies to it. This repository has no such file: each leg ships its own copy
(``stata/src/registry/``, ``R/inst/``, this package), the three byte-identical
and held so by ``tests/test_collections_sync.py``. Every leg consults it only
when a vintage declares nothing about itself (``datalib.yaml`` module_schema
and ``_dta`` chars come first). See ``load.py``.

Contract 2 (2026-12-10) adds the birth level (``keys_birth``),
``default_modules`` and ``record_counters``, with the IPUMS keys verified on
real deposits; this reader pins it and refuses any other version, as
``_dtlb_modspec.ado`` and ``R/R/utils-collections.R`` do.
"""

from __future__ import annotations

from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path

from .errors import InvalidArgumentError

__all__ = [
    "ModuleSpec",
    "Collection",
    "CONTRACT_VERSION",
    "registry_path",
    "contract_version",
    "collections",
    "get_collection",
]


#: The registry contract this implementation reads (collections.yml).
CONTRACT_VERSION = 2

_LEVELS = ("hh", "person", "birth")


@dataclass(frozen=True)
class ModuleSpec:
    """A module a collection ships: its level and person-line variable.

    Attributes
    ----------
    name : str
        Module name (lowercase), e.g. ``hh`` or ``wm``.
    level : str
        Merge level: "hh" (household), "person", or "birth" (one row per
        birth, several per woman).
    linevar : str
        The person-line variable in the raw file (for a birth module, the
        mother's line); when it differs from ``line_number`` the loader
        renames it on load (the single documented normalization).
    """

    name: str
    level: str  # "hh" | "person" | "birth"
    linevar: str = "line_number"


@dataclass(frozen=True)
class Collection:
    """A collection: module list (in registry order) and merge keys.

    Attributes
    ----------
    name : str
        Collection token (uppercase), e.g. ``HLT``.
    keys_hh : tuple of str
        Household-level merge keys.
    keys_person : tuple of str
        Person-level merge keys.
    modules : tuple of ModuleSpec
        The modules the collection ships, in registry order.
    keys_birth : tuple of str
        Birth-level merge keys (empty when the collection has no birth
        module).
    default_modules : tuple of str
        What a load with no module list asks for; every module when the
        registry names none.
    record_counters : tuple of str
        Variables that number a file's records and identify nothing (IPUMS
        ``serial``); never keys, and the loader says so when one is loaded.
    """

    name: str
    keys_hh: tuple[str, ...]
    keys_person: tuple[str, ...]
    modules: tuple[ModuleSpec, ...]
    keys_birth: tuple[str, ...] = ()
    default_modules: tuple[str, ...] = ()
    record_counters: tuple[str, ...] = ()

    @property
    def module_names(self) -> tuple[str, ...]:
        """The module names, in registry order."""
        return tuple(m.name for m in self.modules)

    def keys_for(self, level: str) -> tuple[str, ...]:
        """The merge keys of a module level (hh, person or birth)."""
        return {"hh": self.keys_hh, "person": self.keys_person,
                "birth": self.keys_birth}[level]

    def module(self, name: str) -> ModuleSpec:
        """Look up one module of this collection by exact name.

        Parameters
        ----------
        name : str
            Module name, e.g. ``hh`` (exact registry match, no aliasing).

        Returns
        -------
        ModuleSpec
            The module's registry entry.

        Raises
        ------
        InvalidArgumentError
            If the collection has no module of that name.
        """
        for m in self.modules:
            if m.name == name:
                return m
        raise InvalidArgumentError(
            f"module {name!r} is not part of collection {self.name} "
            f"(expected one of: {', '.join(self.module_names)})."
        )


def registry_path() -> Path:
    """Path of the bundled collections.yml copy.

    Returns
    -------
    Path
        The collections.yml shipped next to this module (kept
        byte-identical to the Stata and R copies).
    """
    return Path(__file__).with_name("collections.yml")


@lru_cache(maxsize=1)
def _raw() -> dict:
    """The bundled collections.yml parsed once (cached); typed error if malformed."""
    import yaml  # deferred: see the module docstring

    with open(registry_path(), "r", encoding="utf-8") as fh:
        data = yaml.safe_load(fh)
    if not isinstance(data, dict) or "collections" not in data:
        raise InvalidArgumentError("bundled collections.yml is malformed.")
    cv = data.get("contract_version")
    if str(cv) != str(CONTRACT_VERSION):
        raise InvalidArgumentError(
            f"The collection registry {registry_path()} declares contract_version "
            f"{cv}; this datalib implements contract version {CONTRACT_VERSION}."
        )
    return data


def contract_version() -> int:
    """The contract version pinned by the registry.

    Returns
    -------
    int
        The ``contract_version`` value from the bundled collections.yml
        (2 since 2026-12-10).
    """
    return int(_raw()["contract_version"])


@lru_cache(maxsize=1)
def collections() -> dict[str, Collection]:
    """All collections defined by the registry.

    Parsed once from the bundled collections.yml and cached; modules keep
    registry order, and an omitted ``linevar`` defaults to
    ``line_number``.

    Returns
    -------
    dict of str to Collection
        Collections keyed by (uppercase) name, in registry order.
    """
    out: dict[str, Collection] = {}
    for name, spec in _raw()["collections"].items():
        modules = tuple(
            ModuleSpec(
                name=mod,
                level=str(mspec["level"]),
                linevar=str(mspec.get("linevar", "line_number")),
            )
            for mod, mspec in spec["modules"].items()
        )
        names = tuple(m.name for m in modules)
        for m in modules:
            if m.level not in _LEVELS:
                raise InvalidArgumentError(
                    f"The collection registry gives module {m.name} of {name} the "
                    f"level {m.level!r}; expected hh, person or birth."
                )
        keys_birth = tuple(spec.get("keys_birth") or ())
        if any(m.level == "birth" for m in modules) and not keys_birth:
            raise InvalidArgumentError(
                f"The collection registry gives {name} birth-level modules but no keys_birth."
            )
        default = tuple(str(m).lower() for m in (spec.get("default_modules") or names))
        bad = [m for m in default if m not in names]
        if bad:
            raise InvalidArgumentError(
                f"The collection registry lists {' '.join(bad)} in default_modules "
                f"of {name}, which ships {' '.join(names)}."
            )
        out[name] = Collection(
            name=name,
            keys_hh=tuple(spec["keys_hh"]),
            keys_person=tuple(spec["keys_person"]),
            modules=modules,
            keys_birth=keys_birth,
            default_modules=default,
            record_counters=tuple(spec.get("record_counters") or ()),
        )
    return out


def get_collection(name: str) -> Collection:
    """Look up a collection by name.

    The name is trimmed and uppercased before the (exact) registry
    lookup, matching the boundary normalization used everywhere else.

    Parameters
    ----------
    name : str
        Collection token, e.g. ``hlt`` or ``HLT``.

    Returns
    -------
    Collection
        The registry entry for the collection.

    Raises
    ------
    InvalidArgumentError
        If the registry has no collection of that name.
    """
    key = str(name).strip().upper()
    reg = collections()
    if key not in reg:
        raise InvalidArgumentError(
            f"unknown collection {name!r} (registry: {', '.join(reg)})."
        )
    return reg[key]
