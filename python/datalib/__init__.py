"""datalib - access the IHSN-organized survey archive from Python.

    import datalib
    df = datalib.get(country="BRA", year=2019, survey="MICS",
                     collection="GMD", module="adult")     # -> pandas.DataFrame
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
from .errors import (ConfigFileNotFound, CountryNotFound, DatalibError,
                     DatalibRootNotSet, FileNotFoundInLibrary, IntegrityError,
                     InvalidArgumentError, MergeKeyError, NotFoundError,
                     SurveyNotFound, UserBlockNotFound, VintageNotFound)
from .grammar import ParsedName, format_vintage, parse_name, parse_vintage
from .catalog import (AdaptationInfo, AdaptationVintage, VintageCatalog,
                      VintagePaths, adaptations, countries, files, resolve,
                      surveys, vintages)
from .load import load
from .access import get, put, check
from .clone import clone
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

__all__ = [
    "get", "put", "check", "taxonomy",
    # discovery (contract v1)
    "countries", "surveys", "vintages", "adaptations", "resolve", "files",
    "load", "datalib_load",
    # local copies, each checked against the library's manifest
    "clone", "datalib_clone",
    "datalib_countries", "datalib_surveys", "datalib_vintages",
    "datalib_adaptations", "datalib_resolve", "datalib_files",
    "VintagePaths", "VintageCatalog", "AdaptationVintage", "AdaptationInfo",
    "ParsedName", "parse_name", "parse_vintage", "format_vintage",
    # root and configuration
    "get_root", "resolve_root", "getuserconfig",
    "datalib_root", "datalib_config",
    "RootResolution", "UserConfig",
    # errors
    "DatalibError", "InvalidArgumentError", "NotFoundError",
    "CountryNotFound", "SurveyNotFound", "VintageNotFound",
    "FileNotFoundInLibrary", "MergeKeyError", "IntegrityError",
    "ConfigFileNotFound", "UserBlockNotFound", "DatalibRootNotSet",
]
__version__ = "2.0.0"
