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
    ConformanceError       Stata 459   conformance_failed  datalib_error_conformance
    TargetExists           Stata 602   target_exists       datalib_error_exists
    FileUnreadable         Stata 603/693 file_unreadable   datalib_error_unreadable

Two rows of the taxonomy have no class here. ``data_would_be_lost`` (Stata 4)
is ``stata_only``: it guards data held in Stata's memory, and Python returns a
DataFrame instead. ``transport_failed`` (677) is ``planned``: only Stata has a
remote catalogue client so far.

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

The three ``put`` classes (2.4.0) follow the first rule too: each inherits
what ``put`` raised before it had a class, so a handler written then still
fires.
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


class ConformanceError(DatalibError, RuntimeError):
    """A deposit or tree breaks the IHSN grammar.

    Contract error "conformance failed" (Stata exit 459). Raised by ``put``
    under ``strict=True`` when ``check`` finds violations after the write; the
    message lists them. Inherits ``RuntimeError``, which ``put`` raised before.
    """


class TargetExists(DatalibError, FileExistsError):
    """Refusing to overwrite a published vintage.

    Contract error "target exists" (Stata exit 602). Raised by ``put`` when
    the file is already archived and ``overwrite`` is not given: master data is
    immutable, so a new version takes a new ``vm``/``va``. Also raised by
    ``index(saving=...)`` when the file or its sidecar exists and ``replace``
    is not given (the rows walked are on the error as ``.rows``). Inherits
    ``FileExistsError``, which ``put`` raised before.
    """


class FileUnreadable(DatalibError, OSError):
    """A file or folder is there and cannot be opened or written.

    Contract error "file unreadable" (Stata exit 603; 693 for a folder that
    could not be created). Raised by ``put`` when a vintage folder cannot be
    made, or when the archived file it is told to overwrite is read-only, and
    by ``catalog(refresh=True)`` when no copy of the scanned catalogue could
    be saved, and by ``index(saving=...)`` when that file could not be
    written (603; the rows are on the error as ``.rows``). Inherits ``OSError``, which ``put`` let through before. The read-only case
    is checked before writing because pyreadstat ends the Python process,
    uncatchably, when it writes over a read-only file (pyreadstat 1.3.3).
    """
