*******************************************************************************
* __dtlb_reach
*! v2.3.0 17Dec2026  ask the file server behind a root, not Windows' table of mappings (#230)
* Is the file server behind a library root answering?
*
*   __dtlb_reach , path(string) [forget]
*   -> r(state)    "reachable" | "unreachable" | "unknown"
*      r(server)   the server asked, when there was one
*      r(port)     its port: 445 (SMB) or 2049 (NFS)
*      r(seconds)  how long the question took
*      r(timeout)  the limit it was given, in seconds
*
* The work is done by __dtlb_reach.py, run through Stata's Python. That file
* is python/datalib/_reach.py, byte for byte (python/tests/test_reach.py
* fails otherwise), so the Stata and Python legs ask the same question in the
* same way; R's dl_reach() follows the same rules. Its header has the rule:
* find the server -- -net use- for a drive letter, the path for //server/share,
* the mount table on macOS and Linux -- and open a TCP connection to it, the
* name lookup and the connection each limited to the timeout.
*
* WHY. -direxists()- on a share whose server does not answer waits out the
* operating system's timeout, and Stata cannot bound a filesystem call. The
* old guard asked Windows' table of mappings (__dtlb_volstate), which does not
* know: on 17 Dec 2026 it listed L: as OK while the NAS behind it answered
* nothing, and a reinstall that read four libraries on L: took 31 minutes.
* A connection attempt answers in 2 s at most.
*
* FAIL-SAFE. "unknown" -- Stata older than 16, $DTLB_NOPYTHON set, Python not
* configured, the file not found, no server behind the path, or the check
* turned off -- changes nothing: the caller behaves as it did before.
*
* SETTINGS. The limit is $datalib_probe_timeout, else the environment
* variable DATALIB_PROBE_TIMEOUT, else 2 seconds; 0 turns the check off.
* An answer is reused for 10 seconds; -forget- drops the reused answers.
*
* TEST SEAMS, as globals: $DTLB_NETUSE (canned -net use- output, as for
* __dtlb_volstate), $DTLB_MOUNTS (canned mount lines), $DTLB_PROBE_PORT (the
* port to connect to instead). Never set outside the tests.
*******************************************************************************

program define __dtlb_reach, rclass
    version 15
    syntax , PATH(string) [FORGET]

    return local state   "unknown"
    return local server  ""
    return local port    ""
    return local seconds ""
    return local timeout ""

    if (c(stata_version) < 16) exit
    if (`"$DTLB_NOPYTHON"'!="") exit
    capture findfile __dtlb_reach.py
    if (_rc) exit
    local _pydir = subinstr(`"`r(fn)'"', "\", "/", .)
    local _pydir = substr(`"`_pydir'"', 1, strrpos(`"`_pydir'"', "/") - 1)

    * Read by stata_check() through sfi.Macro.getLocal, so a path is never
    * pasted into Python source.
    local timeout `"$datalib_probe_timeout"'
    local netuse  `"$DTLB_NETUSE"'
    local mounts  `"$DTLB_MOUNTS"'
    local port    `"$DTLB_PROBE_PORT"'
    local forget  = cond("`forget'"!="", "1", "")
    local _r_state ""

    capture version 16: python: import sys as _drs, sfi as _drf; _drd = _drf.Macro.getLocal("_pydir"); (_drd in _drs.path) or _drs.path.insert(0, _drd); import __dtlb_reach as _dr; _dr.stata_check()
    if (_rc) exit
    if (!inlist(`"`_r_state'"', "reachable", "unreachable", "unknown")) exit

    return local state   `"`_r_state'"'
    return local server  `"`_r_server'"'
    return local port    `"`_r_port'"'
    return local seconds `"`_r_seconds'"'
    return local timeout `"`_r_timeout'"'
end
