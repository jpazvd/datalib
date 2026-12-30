"""datalib - access the IHSN-organized survey archive from Python.

    import datalib
    df = datalib(country="BRA", year=2019, survey="MICS")  # the front door
    df = datalib.get(country="BRA", year=2019, survey="MICS",
                     collection="GMD", module="adult")     # the same, by its verb
    datalib.put(df, country="BRA", year=2023, survey="SAEB",
                collection="GMD", module="adult")          # deposit (IHSN-checked)
    datalib.check()                                        # validate the archive
    datalib.clone("WLD_2023_TIMSS_v01_M/Data/Original", to="data/_datalib",
                  root="L:/datalib-edu")                   # local copies, each checked

The archive root is resolved in a fixed order that touches no disk:
a `root=` argument, then DATALIB_ROOT, then the `datalib:` key in
~/.config/user_config.yml, then ~/.config/datalib_config.yml. The first
non-empty candidate wins and is returned as given -- a configured root that is
momentarily unreachable fails at the file operation rather than resolving
somewhere else. `resolve_root(..., report=True)` says which stage supplied it.

Master (original) and harmonized (adaptation) versions are kept in separate
IHSN folders; `put` enforces that separation.
"""
from .config import (RootResolution, UserConfig, datalib_config, datalib_root,
                     get_root, getuserconfig, resolve_root)
from .errors import (ConfigFileNotFound, ConformanceError, CountryNotFound,
                     DatalibError, DatalibRootNotSet, FileNotFoundInLibrary,
                     FileUnreadable, IntegrityError, InvalidArgumentError,
                     MergeKeyError, NotFoundError, SurveyNotFound, TargetExists,
                     UserBlockNotFound, VintageNotFound)
from .grammar import ParsedName, format_vintage, parse_name, parse_vintage
from .catalog import (AdaptationInfo, AdaptationVintage, VintageCatalog,
                      VintagePaths, adaptations, countries, files, resolve,
                      surveys, vintages)
from .load import load
from .access import get, put, check
from .clone import clone
from .saved import datalib_catalog, datalib_index
from . import taxonomy

# ---- contract-v1 names (stata/src/d/datalib_<verb>.ado) ------------------
# The canonical cross-language tokens, exported as aliases of the idiomatic
# names exactly as unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6) does in
# python/src/datalib/__init__.py, so the same name works in Stata, R and
# Python. config/surface.yml declares the python column of each.
datalib_countries = countries
datalib_surveys = surveys
datalib_vintages = vintages
datalib_adaptations = adaptations
datalib_resolve = resolve
datalib_files = files
datalib_load = load
datalib_clone = clone

# ---- the front door and the three verbs (2.1.0) ---------------------------
# Stata's front door is bare `datalib` and R's is `datalib()`; here it is
# `datalib()` too, in two spellings, both the same function as `get`:
#
#     from datalib import datalib; datalib("XAA", 2015, "XHS")
#     import datalib;              datalib("XAA", 2015, "XHS")
#
# The second works because the package object is made callable below. A
# package cannot be called otherwise, and static checkers (Pylance, mypy) do
# not know about this one: they flag the call though it runs. The first
# spelling, and `datalib.get(...)`, are clean everywhere.
#
# datalib_get / datalib_put / datalib_check are R's full verb names, carried
# here like the other datalib_<verb> names above so one name works in R and
# Python. Each is assigned, not wrapped, so nothing can drift.
datalib = get
datalib_get = get
datalib_put = put
datalib_check = check

# ---- root and config: Stata's -datalib root- and -datalib config- -----------
# The two verbs whose short names were missing, so every datalib_<verb> here
# now has its datalib.<verb> (test_verbs.py holds the rule). `config` covers
# the attribute of the config submodule, as `load` and `clone` already do
# theirs; `from datalib.config import ...` still reaches the module.
root = datalib_root
config = datalib_config

# ---- the saved catalogue and index: Stata's -datalib catalog- and
# -datalib, index use- (2.2.0, plan phase E). `catalog` covers the attribute
# of the catalog submodule, as `config`, `load` and `clone` cover theirs;
# `from datalib.catalog import ...` still reaches the module.
catalog = datalib_catalog
index = datalib_index


def _callable_package():
    import sys
    import types

    class _DatalibPackage(types.ModuleType):
        """The datalib package, callable as its own front door."""

        def __call__(self, *args, **kwargs):
            return get(*args, **kwargs)

    sys.modules[__name__].__class__ = _DatalibPackage


_callable_package()
del _callable_package

__all__ = [
    "datalib", "get", "put", "check", "taxonomy",
    "datalib_get", "datalib_put", "datalib_check",
    # discovery (contract v1)
    "countries", "surveys", "vintages", "adaptations", "resolve", "files",
    "load", "datalib_load",
    # local copies, each checked against the library's manifest
    "clone", "datalib_clone",
    # the saved catalogue and index, read back
    "catalog", "datalib_catalog", "index", "datalib_index",
    "datalib_countries", "datalib_surveys", "datalib_vintages",
    "datalib_adaptations", "datalib_resolve", "datalib_files",
    "VintagePaths", "VintageCatalog", "AdaptationVintage", "AdaptationInfo",
    "ParsedName", "parse_name", "parse_vintage", "format_vintage",
    # root and configuration
    "get_root", "resolve_root", "getuserconfig",
    "root", "config", "datalib_root", "datalib_config",
    "RootResolution", "UserConfig",
    # errors
    "DatalibError", "InvalidArgumentError", "NotFoundError",
    "CountryNotFound", "SurveyNotFound", "VintageNotFound",
    "FileNotFoundInLibrary", "MergeKeyError", "IntegrityError",
    "ConfigFileNotFound", "UserBlockNotFound", "DatalibRootNotSet",
    "ConformanceError", "TargetExists", "FileUnreadable",
]
__version__ = "2.4.0"
