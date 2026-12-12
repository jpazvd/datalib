"""Typed errors for datalib.

The classes mirror the Stata return codes and the R condition classes so that
the same failure is recognisable in all three languages. The authority for the
mapping is ``config/error_taxonomy.csv``:

    InvalidArgumentError   Stata 198   input_invalid       datalib_error_input
    NotFoundError          Stata 198/601 not_found         datalib_error_not_found
      CountryNotFound, SurveyNotFound, VintageNotFound, FileNotFoundInLibrary
    MergeKeyError          Stata 111/459 merge_key_invalid datalib_error_mergekey
    ConfigFileNotFound     Stata 601   config_file_missing datalib_error_config_missing
    UserBlockNotFound      Stata 459   user_block_missing  datalib_error_user_missing
    DatalibRootNotSet      Stata 198   root_unset          datalib_error_root_unset
    IntegrityError         Stata 459   integrity_failed    datalib_error_integrity

Provenance: the contract classes (InvalidArgumentError, NotFoundError and its
four children) are ported from unicef-drp/datalib-unicef-dev @ v0.9.33
(a66b6b6), python/src/datalib/errors.py, names verbatim. Two local additions,
both deliberate:

* Each also inherits the builtin a pre-contract caller would already catch:
  ``InvalidArgumentError`` is a ``ValueError`` and ``NotFoundError`` a
  ``FileNotFoundError``. ``datalib.get`` raised bare ``FileNotFoundError``
  before it became a wrapper over the contract loader, and callers wrote that
  handler; the same reasoning already made ``DatalibRootNotSet`` a
  ``ValueError`` (see its docstring). Upstream's classes do not do this.
* ``MergeKeyError`` is the taxonomy's ``merge_key_invalid`` row, which
  upstream folds into ``InvalidArgumentError``. It subclasses that class, so
  upstream's golden load cases -- which catch ``InvalidArgumentError`` --
  still hold.
"""


class DatalibError(Exception):
    """Base class for every error this package raises deliberately."""


class InvalidArgumentError(DatalibError, ValueError):
    """An argument is invalid or an operation is not supported.

    Contract error "invalid input" (Stata exit 198). Raised for malformed
    vintages/years/names, unknown kinds/sections/engines, contradictory
    requests (master with a collection), and refused merges.
    """


class NotFoundError(DatalibError, FileNotFoundError):
    """A requested library object does not exist on disk.

    Contract error "not found" (Stata exit 198/601). Parent of the specific
    CountryNotFound, SurveyNotFound, VintageNotFound and FileNotFoundInLibrary.
    Also raised directly when the library root itself does not exist.
    """


class CountryNotFound(NotFoundError):
    """The country folder does not exist under the library root."""


class SurveyNotFound(NotFoundError):
    """No survey folder matches the request (exact-suffix match on survey)."""


class VintageNotFound(NotFoundError):
    """No master/adaptation vintage folder matches the request."""


class FileNotFoundInLibrary(NotFoundError):
    """A data file expected inside a vintage folder is missing."""


class MergeKeyError(InvalidArgumentError):
    """A join key is absent from a module, or does not identify its rows.

    Stata exits 111 for a key that is not in the data and 459 for keys that do
    not identify rows uniquely (``_dtlb_mergeplan_check``); both are one
    condition to a caller -- the declared join cannot be trusted -- so Python
    raises one class and the message says which.
    """


class ConfigFileNotFound(DatalibError):
    """No configuration file was found where one was expected."""


class UserBlockNotFound(DatalibError):
    """A configuration file exists but carries no block for this user."""


class DatalibRootNotSet(DatalibError, ValueError):
    """No library root could be resolved.

    Inherits ``ValueError`` as well as ``DatalibError`` on purpose. Before the
    configuration seam, ``get_root`` raised a bare ``ValueError``, and callers
    wrote ``except ValueError``. Those callers keep working, while new code can
    catch the specific class. Dropping ``ValueError`` here would be a silent
    breaking change for anyone who had already written the obvious handler.
    """


class IntegrityError(DatalibError):
    """A file could not be shown to match the checksum its library records.

    Contract error "integrity failed" (Stata exit 459), raised by
    ``datalib_clone`` after it has attempted and reported every file: a copy
    that differs from its manifest row, a file the manifest has no usable row
    for, or one that could not be copied. ``result`` carries the per-file
    report (a DataFrame), so a caller can see what did succeed.
    """

    result = None
