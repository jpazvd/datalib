"""What datalib says to the operator, and the one switch that silences it.

Every announcement, note, join report and enumerator receipt goes through
``say``: one line or block to stderr, the counterpart of the Stata leg's
``noisily display as text``. stderr rather than stdout so it lands in a log and
never in data a caller is printing; it is the stream R's ``message()`` uses.

``quiet()`` is the counterpart of Stata's ``quietly`` prefix, which suppresses
these lines without changing what is returned: ``datalib_load(verbose=False)``
runs its body inside it. Return values never depend on whether anything was
said -- what a script needs is in the result (``df.attrs["datalib"]``).
"""

from __future__ import annotations

import sys
from contextlib import contextmanager
from contextvars import ContextVar

__all__ = ["say", "quiet"]

_VERBOSE: ContextVar[bool] = ContextVar("datalib_verbose", default=True)


def say(text: str) -> None:
    """Print ``text`` to stderr unless inside ``quiet()``."""
    if _VERBOSE.get():
        print(text, file=sys.stderr)


@contextmanager
def quiet(active: bool = True):
    """Silence ``say`` for the duration; a no-op when ``active`` is False."""
    if not active:
        yield
        return
    token = _VERBOSE.set(False)
    try:
        yield
    finally:
        _VERBOSE.reset(token)
