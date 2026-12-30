"""datalib access layer: get / put / check over the IHSN archive."""
import os
import re
import shutil

try:
    import pyreadstat
except ImportError:  # pragma: no cover
    pyreadstat = None

from . import taxonomy as tx
from .config import get_root
from .errors import ConformanceError, FileUnreadable, TargetExists


def _need_pyreadstat():
    if pyreadstat is None:
        raise ImportError("pyreadstat is required: pip install pyreadstat")


def _subdirs(path):
    return [d for d in os.listdir(path) if os.path.isdir(os.path.join(path, d))] \
        if os.path.isdir(path) else []


# --------------------------------------------------------------------------- get
def get(country, year, survey, module=None, collection=None,
        vm=None, va=None, latest=False, root=None, master=False,
        adaptation=False, wrk=False, filename=None, nomerge=False,
        nowarning=False):
    """Load a dataset from the datalib archive: the front door.

    The Python form of ``datalib, country() year() survey() ...`` -- each
    argument is the Stata option of the same name -- and a thin wrapper over
    the engine behind ``datalib_load`` (see ``datalib/load.py``).

    MASTER by default; an ADAPTATION when ``collection`` is given or
    ``adaptation=True`` (collection HLT unless named). ``master=True`` means
    "a master or nothing": with no master on disk it errors instead of
    substituting an adaptation. An omitted ``vm``/``va`` resolves to the latest
    vintage and says so on stderr; a working vintage (vWRK) wins that default
    and ``wrk=True`` asks for it explicitly. ``module`` is one module, a list,
    or a space-separated string (``"household adult"``); omitted, every module
    of the vintage is loaded and joined. ``filename`` reads one file from
    Data/Stata directly. ``nomerge=True`` returns the finest (base)
    module alone and names the modules it did not join, as Stata's
    ``nomerge`` does; ``datalib_load(merge=False)`` returns them all.

    ``nowarning=True`` is Stata's ``nowarning``: it turns off the join report
    (the module/rows/distinct/key table _dtlb_mergeplan prints by default) and
    nothing else -- the vintage announcements and the unmatched-rows note
    still print, as they do in Stata.

    The front door needs ``country``, ``year`` and ``survey``, as Stata's
    does; ``latest=True`` lets ``year`` (and ``survey``) default to the latest
    on disk -- _dtlb_load's ``latest``.

    The parameters are Stata's load options, in the order the R leg's front
    door takes them too.

    Changed when this became a wrapper: ``vm``/``va`` used to default to 1;
    they now default to the latest, announced, as Stata's do. Pass ``vm=1``
    to keep the old pin. ``metadata=`` is gone: Stata has no such option and
    nothing called it; value and variable labels remain readable with
    ``datalib.io.read_dta``. Errors are the typed classes in
    ``datalib.errors``, which remain ``FileNotFoundError`` / ``ValueError``
    subclasses.
    """
    from .errors import InvalidArgumentError
    from .load import _load

    missing = [n for n, v in (("year", year), ("survey", survey)) if v in (None, "")]
    if missing and not latest:
        raise InvalidArgumentError(
            "this is not a complete specification for a load: "
            f"{' and '.join(missing)} {'is' if len(missing) == 1 else 'are'} "
            "missing. Give them, or pass latest=True to load the latest on disk."
        )
    return _load(
        country, year, survey,
        modules=module, collection=collection, adaptation=adaptation,
        master=master, vm=vm, va=va, wrk=wrk, filename=filename,
        merge=not nomerge, nomerge_base=True, engine="auto", root=root,
        report=not nowarning,
        vm_name="vm", va_name="va",
    )


# --------------------------------------------------------------------------- put
def put(data, country, year, survey, module=None, collection=None,
        vm=1, va=1, root=None, original=None, overwrite=False,
        ddi=True, strict=True, label=None,
        column_labels=None, value_labels=None):
    """Deposit a pandas DataFrame into the datalib archive, IHSN-compliant.

    - MASTER (no ``collection``): original data as provided - immutable once archived.
    - HARMONIZED (``collection=...``): an adaptation, written to its own sibling folder.

    Builds the IHSN skeleton, writes ``<version>[_<module>].dta``, optionally copies
    the raw ``original`` file into ``Data/Original`` (master only), generates DDI +
    Dublin Core + codebook, then validates conformance. Returns the written path.

    Guardrails: refuses to overwrite an already-archived file unless ``overwrite=True``
    (MASTER data is immutable - bump ``vm``/``va`` for a new version instead).

    Raises ``TargetExists`` for that refusal, ``FileUnreadable`` when a folder
    cannot be made or the file to overwrite is read-only, and
    ``ConformanceError`` when ``strict`` finds the tree non-conformant after
    the write (config/error_taxonomy.csv).
    """
    _need_pyreadstat()
    root = get_root(root)
    vdir = tx.version_dir(root, country, year, survey, vm, collection, va)
    ver = os.path.basename(vdir)

    # IHSN skeleton
    for sub in tx.SKELETON:
        try:
            os.makedirs(f"{vdir}/{sub}", exist_ok=True)
        except OSError as e:
            raise FileUnreadable(f"cannot create the vintage folder {vdir}/{sub}: {e}") from e

    name = ver + (f"_{module}" if module else "") + ".dta"
    target = f"{vdir}/Data/Stata/{name}"

    if os.path.exists(target) and not overwrite:
        kind = "HARMONIZED" if collection else "MASTER"
        raise TargetExists(
            f"{kind} file already archived: {target}\n"
            f"  {kind} data is immutable - bump the version (vm=/va=) or pass overwrite=True.")
    # Before writing, not after: pyreadstat ends the process, uncatchably, when
    # it writes over a read-only file (1.3.3; Python exits with code 127).
    if os.path.exists(target) and not os.access(target, os.W_OK):
        raise FileUnreadable(f"cannot overwrite {target}: the file is read-only")

    pyreadstat.write_dta(data, target, file_label=label or ver,
                         column_labels=column_labels,
                         variable_value_labels=value_labels)

    # Preserve the raw original (master deposits only)
    if original and not collection and os.path.isfile(original):
        shutil.copy2(original, f"{vdir}/Data/Original/{os.path.basename(original)}")

    if ddi:
        from .metadata import write_metadata
        write_metadata(target)

    if strict:
        v = check(root=root, country=country,
                  survey=tx.survey_id(country, year, survey))
        if v:
            raise ConformanceError("IHSN conformance failed after put:\n  " + "\n  ".join(v))

    return target


# ------------------------------------------------------------------------- check
def check(root=None, country=None, survey=None):
    """Validate the archive; return a list of violation strings ([] == conformant).

    Enforces the IHSN skeleton and MASTER (_M) vs HARMONIZED (_A_) separation.
    Mirrors the Stata command ``datalib check`` (``_dtlb_check``).
    """
    root = get_root(root)
    viol = []
    countries = [country.upper()] if country else _subdirs(root)
    for c in countries:
        cdir = f"{root}/{c}"
        surveys = [survey] if survey else _subdirs(cdir)
        for s in surveys:
            sdir = f"{cdir}/{s}"
            if not os.path.isdir(sdir):
                continue
            if not re.match(r"^[A-Z]{3}_\d{4}_[A-Z0-9]+$", s.upper()):
                viol.append(f"{s}: survey name not CCC_YYYY_SSSS")
            has_master = False
            for v in _subdirs(sdir):
                vdir = f"{sdir}/{v}"
                info = tx.parse_id(v)
                if info is None:
                    viol.append(f"{s}/{v}: version name not IHSN-conformant")
                    continue
                if not info["harmonized"]:
                    has_master = True
                for sub in tx.SKELETON:
                    if not os.path.isdir(f"{vdir}/{sub}"):
                        viol.append(f"{s}/{v}: missing /{sub}")
                stata_dir = f"{vdir}/Data/Stata"
                if os.path.isdir(stata_dir):
                    for f in os.listdir(stata_dir):
                        if not f.lower().endswith(".dta"):
                            continue
                        has_a = "_a_" in f.lower()
                        if not info["harmonized"] and has_a:
                            viol.append(f"{s}/{v}: HARMONIZED (_A_) file in MASTER folder -> {f}")
                        if info["harmonized"] and not has_a:
                            viol.append(f"{s}/{v}: non-harmonized file in HARMONIZED folder -> {f}")
            if not has_master:
                viol.append(f"{s}: no MASTER (_M) version")
    return viol
