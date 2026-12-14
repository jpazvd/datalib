"""The front door and the three verbs under every Python spelling (2.1.0).

    datalib(...)            the package itself, callable
    from datalib import datalib; datalib(...)
    datalib.get(...)        the verb
    datalib.datalib_get / datalib_put / datalib_check   R's full names
    datalib.root / datalib.config   short names for datalib_root / datalib_config

All of them are the same functions as get/put/check -- assigned, not wrapped --
so they cannot drift. Stata: qa/test_dispatch.do DSP-9/10; R:
R/tests/testthat/test-verbs.R.
"""

from __future__ import annotations

from pathlib import Path

import pytest

pd = pytest.importorskip("pandas")

import datalib  # noqa: E402

DEMO = Path(__file__).resolve().parents[2] / "qa" / "fixtures" / "library"


def test_every_spelling_is_the_same_function() -> None:
    from datalib import datalib as front

    assert front is datalib.get
    assert datalib.datalib is datalib.get
    assert datalib.datalib_get is datalib.get
    assert datalib.datalib_put is datalib.put
    assert datalib.datalib_check is datalib.check


def test_every_full_verb_name_has_its_short_name() -> None:
    """The naming rule: datalib.<verb> is the spelling to learn, and every
    datalib.datalib_<verb> (the R and Stata name) is the same object."""
    full = [n for n in dir(datalib) if n.startswith("datalib_")]
    assert {"datalib_root", "datalib_config"} <= set(full)
    for name in full:
        short = name[len("datalib_"):]
        assert getattr(datalib, short, None) is getattr(datalib, name), (
            f"datalib.{name} has no datalib.{short}")
        assert short in datalib.__all__ and name in datalib.__all__


def test_config_still_reaches_its_module() -> None:
    # datalib.config is the verb now; the submodule stays importable by name.
    from datalib.config import resolve_root

    assert datalib.config is datalib.datalib_config
    assert resolve_root is datalib.resolve_root


def test_the_package_is_callable_as_the_front_door(capsys) -> None:
    assert callable(datalib)
    a = datalib.get("XAA", 2015, "XHS", root=DEMO)
    said_get = capsys.readouterr().err
    b = datalib("XAA", 2015, "XHS", root=DEMO)
    said_call = capsys.readouterr().err

    assert len(a) > 0
    pd.testing.assert_frame_equal(b, a)
    # the same provenance but for the load time, which is to the second: two
    # loads that straddle a second differ there (#208's CI, 14 Dec 2026)
    assert a.attrs["datalib"]["loaded"] and b.attrs["datalib"]["loaded"]
    assert ({k: v for k, v in b.attrs["datalib"].items() if k != "loaded"}
            == {k: v for k, v in a.attrs["datalib"].items() if k != "loaded"})
    assert b.attrs["datalib"]["vintage"] == "v02"
    # the same announcements, so a log reads the same whichever was typed
    assert said_call == said_get
    assert "Loading the latest master vintage: v02." in said_call


def test_calling_the_package_passes_errors_through() -> None:
    from datalib.errors import InvalidArgumentError

    with pytest.raises(InvalidArgumentError):
        datalib("XAA", None, None, root=DEMO)


def test_the_package_keeps_its_attributes() -> None:
    # Making the package callable must not cost it anything else.
    assert datalib.__name__ == "datalib"
    assert isinstance(datalib.__version__, str)
    for name in datalib.__all__:
        assert hasattr(datalib, name), name


def test_check_answers_the_same_under_both_names() -> None:
    assert datalib.datalib_check(root=DEMO) == datalib.check(root=DEMO)
