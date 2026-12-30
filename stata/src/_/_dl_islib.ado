*******************************************************
** _dl_islib
* Joao Pedro Azevedo
*! v2.4.0 28Dec2026  a local disk is never recorded as offline, and a record that says it is gets dropped
* v2.3.0 17Dec2026  ask the file server behind the root first, and let its answer decide (#230)
* v2.3.0 15Dec2026  a skip rests on a reading taken now: a drive read as disconnected or reconnecting is asked again on every call, and is no longer marked dead (#226)
* v2.1.0 12Dec2026  naming: help and messages say datalib <verb>
*! v1.15.1  2026-09-07
*******************************************************
* Normalise a path and decide whether it is a datalib LIBRARY (not merely an
* existing directory). Used by datalib_root's -find- mode so that a missing
* library fails loudly instead of resolving to whatever directory happens to
* exist at the candidate path.
*
* Returns:
*   r(path)   normalised path (forward slashes, no trailing separator except
*             on a drive root such as Z:/)
*   r(exists) 1 if the directory exists
*   r(skipped_unreachable), r(volstate)
*             set when the root was NOT read: its file server did not answer
*             (r(volstate) "no answer", since 2.3.0, #230), or the operating
*             system reports its drive disconnected or reconnecting and the
*             server could not be asked. r(volstate) carries which it was.
*             r(skipped_disconnected) is the older name for the table's skip,
*             kept for callers that read it.
*   r(probe), r(server), r(port), r(timeout)
*             what the file server behind the root answered (__dtlb_reach):
*             r(probe) "unreachable" on a skip, "reachable" when it answered,
*             absent when there was no server to ask
*   r(skipped_offline), r(skipped_dead)
*             set when the skip came from ${datalib_offline} or from the
*             session/persisted memo instead
*   r(islib)  1 if it exists AND looks like a library, by any of three tests:
*             it is named "datalib", or it carries a .datalib entry -- the
*             library's own dot-directory, or the marker FILE of that name an
*             earlier release wrote; __dtlb_libdir answers for both -- or it
*             holds a <CCC>/<CCC>_* GRANDCHILD PAIR -- a 3-character child that
*             itself contains a "<child>_*" folder. The name and marker tests
*             let a freshly created, still-empty library qualify.
*
*             The third test deliberately checks the grandchild, not just "a
*             3-character child": the weaker test passes on ordinary
*             directories (C:/ has c:/ado), which is exactly how a missing
*             library could resolve to its parent and have that parent's
*             subfolders read as country codes. See the comment at the test.
*
* Provenance: ported verbatim from unicef-drp/datalib-unicef-dev @ v0.9.33
* (a66b6b6) stata/src/_/_dl_islib.ado. Generalized: nothing -- the test is
* structural and carries no deployment assumptions.
*******************************************************

capture program drop _dl_islib
program define _dl_islib, rclass

    version 15

    args p

    quietly {
        * ---- normalise -----------------------------------------------------
        local p = subinstr(`"`p'"', "\", "/", .)
        while (substr(`"`p'"', -1, 1)=="/" & strlen(`"`p'"')>1 & substr(`"`p'"', -2, 1)!=":") {
            local p = substr(`"`p'"', 1, strlen(`"`p'"')-1)
        }
        return local path `"`p'"'

        * ---- is this root even reachable? ----------------------------------
        * -direxists()- on a disconnected network share BLOCKS on the OS, and
        * Stata offers no way to bound a filesystem call. The resolver walks
        * several candidates, so one dead drive is not one pause -- it is one
        * per candidate, which is why Stata appears frozen rather than slow.
        * (Observed 2026-08-08: ${datalib} = Z:/datalib with the VPN down,
        * _dl_islib "Z:/datalib" then "Z:/datalib/datalib", Stata "not
        * responding". A bare -ls- on the same share hung identically, so this
        * is the OS, not Stata.)
        *
        * We cannot make the FIRST probe safe. We can stop it becoming the
        * tenth, and skip it entirely when the operator has said they are
        * offline. Three guards, in that order.
        *
        * WHY THE SESSION MEMO IS NOT ENOUGH (2026-08-09)
        * Guard (2) works, and a -set trace on- run proves it: with
        * ${datalib} = Z:/datalib and the share disconnected, the FIRST
        * candidate cost the full OS timeout and the remaining two were
        * skipped by the memo. Measured end to end: t=366.90 -- six minutes
        * and seven seconds for one -datalib- that then failed with a clear
        * "No datalib library at: Z:/datalib".
        *
        * So the probe does return; it just returns slowly, and Stata cannot
        * bound a filesystem call. What the session memo cannot do is remember
        * anything, so EVERY new session pays those six minutes again -- which
        * is what "still getting stuck" means in practice.
        *
        * Guard (0) therefore PERSISTS the finding, so a volume that failed
        * once is skipped in every later session without being touched.
        * Nothing here probes: it reads one small file in the user's home.
        * The memo key. A drive letter is its own key; a UNC path is keyed by
        * SERVER_SHARE, not by the bare word "UNC".
        *
        * Keying every UNC path alike meant one unreachable \\a\x marked every
        * other UNC root dead, hiding a perfectly reachable \\b\y -- a
        * pre-existing scoping bug that persisting the memo would have turned
        * from a session annoyance into a durable one. Found in review.
        *
        * -isletter- is kept separately from -vol- because only a real drive
        * letter may be handed to __dtlb_volstate: "UNC" would be truncated to
        * "U" there and answer for an unrelated U: drive.
        local vol      = ""
        local isletter = 0
        if (regexm(`"`p'"', "^([A-Za-z]):")) {
            local vol      = upper(regexs(1))
            local isletter = 1
        }
        else if (substr(`"`p'"',1,2)=="//") {
            * //server/share/... -> UNC_SERVER_SHARE, with anything that is not
            * A-Z, 0-9 or _ folded to _ so the result is a legal global name.
            local unc = substr(`"`p'"', 3, .)
            local sv  = upper(word(subinstr(`"`unc'"', "/", " ", .), 1))
            local sh  = upper(word(subinstr(`"`unc'"', "/", " ", .), 2))
            local key = "UNC_`sv'_`sh'"
            local key = subinstr("`key'", "-", "_", .)
            local key = subinstr("`key'", ".", "_", .)
            local key = subinstr("`key'", " ", "_", .)
            local vol = substr("`key'", 1, 30)
        }

        * (0) load the persisted dead-volume list, once per session
        if ("${dtlb_deadmemo_loaded}"!="1") {
            global dtlb_deadmemo_loaded 1
            capture __dtlb_userhome
            if (_rc==0) {
                local dhome `"`r(datalib_home)'"'
                local dhome = subinstr(`"`dhome'"', "\", "/", .)
                global dtlb_deadmemo_file `"`dhome'/offline_volumes.txt"'
                capture confirm file `"${dtlb_deadmemo_file}"'
                if (_rc==0) {
                    tempname mh
                    file open `mh' using `"${dtlb_deadmemo_file}"', read text
                    file read `mh' mline
                    while (r(eof)==0) {
                        local mv = strtrim(upper(`"`macval(mline)'"'))
                        if (`"`mv'"'!="" & substr(`"`mv'"',1,1)!="*") {
                            global dtlb_dead_`mv' = 1
                        }
                        file read `mh' mline
                    }
                    file close `mh'
                }
            }
        }

        * (1) offline: skip network roots without touching them
        if ("`vol'"!="" & "`vol'"!="C" & "${datalib_offline}"=="1") {
            noi di as text `"{p}note: skipping {bf:`p'} -- \${datalib_offline} is set and this root is not on the system drive.{p_end}"'
            return scalar exists = 0
            return scalar islib  = 0
            return scalar skipped_offline = 1
            exit
        }

        * (1a) ASK THE SERVER (#230). Find the file server behind the root
        * and try to open a TCP connection to it, limited to 2 s by default
        * (__dtlb_reach). Its answer decides, whatever the table of mappings
        * below says:
        *   unreachable  skip the root now -- on any platform, for a drive
        *                letter, a //server/share path or a macOS or Linux
        *                mount alike. The table only ever knew about letters.
        *   reachable    read it, even when Windows lists the drive as
        *                Disconnected, as it does for an idle share; touching
        *                it reconnects the drive. A record of an earlier
        *                failure is cleared.
        *   unknown      no server to ask, or the check could not run: the
        *                guards below decide, as before.
        * Measured 17 Dec 2026: Windows listed L: as OK while the NAS behind
        * it answered nothing, so every library on L: waited out the
        * operating system's timeout, and a reinstall took 31 minutes; and it
        * listed Z: as Disconnected while Azure Files answered in 0.16 s.
        * Not marked dead: the answer is cheap to ask for again, and is
        * reused for 10 seconds.
        local _probe ""
        if ("`vol'"!="C") {
            capture __dtlb_reach, path(`"`p'"')
            if (_rc==0) {
                local _probe  "`r(state)'"
                local _server `"`r(server)'"'
                local _port   "`r(port)'"
                local _tmo    "`r(timeout)'"
            }
        }
        if ("`_probe'"=="unreachable") {
            noi di as text `"{p}note: `p' was not read: its server `_server' did not answer on port `_port' within `_tmo' s.{p_end}"'
            return scalar exists = 0
            return scalar islib  = 0
            return scalar skipped_unreachable = 1
            return local  volstate "no answer"
            return local  probe    "unreachable"
            return local  server   `"`_server'"'
            return local  port     "`_port'"
            return local  timeout  "`_tmo'"
            exit
        }
        local _reached = ("`_probe'"=="reachable")
        if (`_reached') {
            return local probe  "reachable"
            return local server `"`_server'"'
        }

        * (1b) ASK THE OS FIRST. Windows already knows a mapped drive is
        * disconnected and will say so in ~0.1s from local state, without
        * touching the network -- while probing the same drive costs its full
        * timeout (measured: t=366.90 for one -datalib-). One cheap question
        * replaces a very expensive one.
        *
        * Only ever used to SKIP: a state this cannot classify returns
        * "unknown" and we fall through to the probe exactly as before. Being
        * wrong here must never make a reachable library invisible.
        *
        * WHEN TO ASK (#226). An answer that lets the caller through --
        * "connected", or "unknown" -- is kept for the session: it costs
        * nothing to be wrong about, because the probe that follows is the
        * real test. An answer that SKIPS is never reused. "disconnected" and
        * "reconnecting" are asked again on every call, so a skip always rests
        * on what Windows says now.
        *
        * Until 2.3.0 every answer was kept, the skipping ones included. A
        * drive read as disconnected once stayed skipped for the rest of the
        * session -- while -net use- said OK and the folder listed in under a
        * second -- and the message then said the operating system had just
        * reported it. Found twice on live machines (Z:, then L: on 15 Dec
        * 2026); the first time the remedy was only to point at
        * -datalib config, retryvolumes-. Asking again costs ~0.1s, and only
        * while a drive reads as disconnected.
        * Not asked when the server answered at (1a): its answer is the one
        * that counts.
        if (!`_reached' & `isletter' & "`vol'"!="C" & inlist("${dtlb_volstate_`vol'}", "", "disconnected", "reconnecting")) {
            capture __dtlb_volstate, volume("`vol'")
            if (_rc==0) global dtlb_volstate_`vol' `"`r(state)'"'
            else        global dtlb_volstate_`vol' "unknown"
        }

        * (1c) A LOCAL DISK IS NEVER A DEAD VOLUME (2.4.0). The memo exists
        * because a drive that does not answer costs the operating system's
        * timeout on every lookup. A fixed, removable, optical or RAM disk
        * answers at once, so a folder missing there is only a missing folder.
        * But -net use- knows mapped letters only and calls every other letter
        * "unknown", so one lookup of an absent folder on a local disk recorded
        * the whole drive, and only "connected" ever cleared the record. Found
        * on a live machine on 28 Dec 2026: F:, a local disk holding the
        * checkout, had been recorded since 10 Aug, every session skipped it,
        * and the gate's own CFG-94 recorded it again.
        * GetDriveTypeW reads the local volume table and touches no share:
        * 2 removable, 3 fixed, 5 optical and 6 RAM disk are local; 4 (remote),
        * 1 (no such root) and 0 (unknown) keep the rules below. Without Python
        * (Stata 15, or $DTLB_NOPYTHON) nothing changes. $DTLB_DRIVETYPE is the
        * test seam, like $DTLB_NETUSE: a canned answer. Never set outside the
        * tests.
        local _dtype `"$DTLB_DRIVETYPE"'
        if (`"`_dtype'"'=="" & `isletter' & "`vol'"!="C" & c(os)=="Windows" & c(stata_version)>=16 & `"$DTLB_NOPYTHON"'=="") {
            capture version 16: python: import ctypes as _dtc, sfi as _dtf; _dtf.Macro.setLocal("_dtype", str(_dtc.windll.kernel32.GetDriveTypeW(_dtf.Macro.getLocal("vol") + ":" + chr(92))))
        }
        local _local = (`isletter' & "`vol'"!="C" & inlist(`"`_dtype'"', "2", "3", "5", "6"))

        * Checked on every call rather than only when the state was just
        * fetched: the invalidation should react to what the state SAYS, not to
        * where it came from, and a string comparison costs nothing.
        * #230: a server that answered at (1a) clears the record too, for a
        * //server/share root as well as a drive letter. So does a local disk
        * (1c): a record that says it did not answer is wrong by construction.
        local _back = (`isletter' & "`vol'"!="C" & "${dtlb_volstate_`vol'}"=="connected") | (`_reached' & "`vol'"!="") | `_local'
        if (`_back') {
            * A volume the OS reports CONNECTED is not dead, whatever an
            * earlier session recorded. Without this the memo is a one-way
            * door: guard (0) loads it, this guard asks the OS and is told
            * the drive is fine, and guard (2) skips the drive anyway --
            * the cheap authoritative answer obtained and then ignored.
            *
            * Found on a live machine: S: had been recorded during a
            * VPN-down session, and every later session reported
            * "No datalib library at: S:/datalib" for a share that was
            * mounted, healthy, and named datalib. Persisting the finding
            * is what makes the guard worth having; never revisiting it is
            * what turns a slow drive into a permanently invisible one.
            *
            * Only "connected" clears it. "unknown" must not: that is the
            * answer for a shell we could not run or a status word we did
            * not recognise, and it is no evidence at all.
            if ("${dtlb_dead_`vol'}"=="1") {
                global dtlb_dead_`vol' ""

                * Drop it from the file too, or the next session reloads it.
                * Rewrite rather than truncate: other volumes on that list
                * may still be dead and their memo is still worth having.
                if (`"${dtlb_deadmemo_file}"'!="") {
                    capture confirm file `"${dtlb_deadmemo_file}"'
                    if (_rc==0) {
                        tempname kh
                        local keep ""
                        file open `kh' using `"${dtlb_deadmemo_file}"', read text
                        file read `kh' kline
                        while (r(eof)==0) {
                            local kv = strtrim(upper(`"`macval(kline)'"'))
                            if (`"`kv'"'!="" & "`kv'"!="`vol'") local keep `"`keep' `kv'"'
                            file read `kh' kline
                        }
                        file close `kh'

                        capture file open `kh' using `"${dtlb_deadmemo_file}"', write text replace
                        if (_rc==0) {
                            foreach kv of local keep {
                                file write `kh' "`kv'" _n
                            }
                            file close `kh'
                        }
                    }
                }

                if (`_local')        noi di as text `"{p}note: drive {bf:`vol':} is a local disk, which is never offline; the record that said it was has been cleared.{p_end}"'
                else if (`isletter') noi di as text `"{p}note: drive {bf:`vol':} is connected again; the offline record for it has been cleared.{p_end}"'
                else            noi di as text `"{p}note: the server behind {bf:`p'} answers again; the offline record for it has been cleared.{p_end}"'
            }
        }
        * A drive that is DISCONNECTED or RECONNECTING is dropped now, not
        * waited on. Reconnecting is the case that motivated this: the share is
        * coming back, so a probe may eventually succeed -- after the operating
        * system's timeout, which is the cost this whole guard exists to avoid.
        * Waiting on a maybe is worse than failing on a certainty, because the
        * caller can retry cheaply and cannot un-wait six minutes.
        *
        * NOT MARKED DEAD (#226). Until 2.3.0 this also set dtlb_dead_<V>,
        * so the drive "stayed dropped for the session": guard (2) went on
        * skipping it even after Windows said it was back, and only
        * -datalib config, retryvolumes- or a restart brought it back. That
        * flag means "a probe of this volume failed" -- what guard (2) and the
        * persisted memo record -- and Windows' answer is not a probe. It is
        * asked again at (1b) on the next call instead.
        local _vstate "${dtlb_volstate_`vol'}"
        if (!`_reached' & `isletter' & inlist("`_vstate'", "disconnected", "reconnecting")) {
            noi di as text `"{p}note: drive {bf:`vol':} is mapped but {bf:`_vstate'}, so {bf:`p'} was not read. The operating system reported this without contacting the share; probing it would have cost minutes.{p_end}"'
            return scalar exists = 0
            return scalar islib  = 0
            return scalar skipped_unreachable = 1
            return local  volstate "`_vstate'"

            * Kept because it was the name before "reconnecting" existed, and a
            * caller may still read it. It is no longer accurate on its own --
            * r(volstate) says which state it actually was -- so new code should
            * read r(skipped_unreachable). (Copilot, PR #62.)
            return scalar skipped_disconnected = 1
            exit
        }

        * (2) memoise: one dead volume is probed ONCE per session, not once
        * per candidate. This is what turns "frozen" into "one pause, then a
        * clear answer".
        if ("`vol'"!="" & "${dtlb_dead_`vol'}"=="1") {
            return scalar exists = 0
            return scalar islib  = 0
            return scalar skipped_dead = 1
            exit
        }

        * ---- exists? -------------------------------------------------------
        mata: st_local("ok", strofreal(direxists(st_local("p"))))
        if ("`ok'"!="1") {
            * A volume that failed once will fail for every remaining
            * candidate, and each of those failures costs another OS timeout.
            *
            * But ONLY if the volume is what failed. -direxists- returns 0 for
            * two entirely different facts -- "this drive did not answer" and
            * "this drive answered, and there is no such directory" -- and
            * condemning the volume for the second is how a healthy drive gets
            * a permanent record. That is how S: came to be memoised on the
            * author's machine: one lookup of a path that was not there, and
            * every later session skipped a mounted, healthy share.
            *
            * So: if the OS says the drive is CONNECTED, a missing directory is
            * an ordinary missing directory. Nothing timed out, there is
            * nothing to remember, and the caller gets exists=0 as it should.
            * A server that answered at (1a) counts as connected (#230), and so
            * does a local disk (1c).
            local vconn = ("${dtlb_volstate_`vol'}"=="connected") | `_reached' | `_local'
            if ("`vol'"!="" & "`vol'"!="C" & !`vconn') {
                global dtlb_dead_`vol' = 1

                * Record it, so the next session does not pay this again. The
                * probe above cost minutes; writing one line costs nothing,
                * and it is the difference between "slow once" and "slow every
                * time you open Stata".
                local wrote 0
                if (`"${dtlb_deadmemo_file}"'!="") {
                    capture mkdir `"`=substr("${dtlb_deadmemo_file}", 1, strrpos("${dtlb_deadmemo_file}","/")-1)'"'
                    tempname wh
                    capture file open `wh' using `"${dtlb_deadmemo_file}"', write text append
                    if (_rc==0) {
                        file write `wh' "`vol'" _n
                        file close `wh'
                        global dtlb_dead_`vol' = 1
                        local wrote 1
                    }
                }

                noi di as text `"{p}note: {bf:`vol':} did not respond, after the operating system's own timeout. Further candidates on that volume are skipped.{p_end}"'
                if (`wrote') {
                    noi di as text `"{p}It is now recorded in {bf:${dtlb_deadmemo_file}}, so later sessions skip it without waiting. When the drive is back, run {bf:datalib config, retryvolumes} to forget it.{p_end}"'
                }
                else {
                    noi di as text `"{p}If it is a network drive, connect it (or set {bf:global datalib_offline 1}) and restart.{p_end}"'
                }
            }
            return scalar exists = 0
            return scalar islib  = 0
            exit
        }
        return scalar exists = 1

        * ---- does it look like a library? ----------------------------------
        local base = word(subinstr(`"`p'"', "/", " ", .), -1)
        if (lower(`"`base'"')=="datalib") {
            return scalar islib = 1
            exit
        }
        * The marker. <p>/.datalib is the library's own dot-directory, holding
        * the marker, the catalogue cache and in time the survey registry.
        * A library built before 1.15.1 carries a FILE of that name instead
        * and is still a library. __dtlb_libdir answers for both, and creates
        * nothing here.
        *
        * This does NOT make _rc meaningful to a caller: every -capture- in
        * this program writes it, so after a bare call it reports whichever
        * probe ran last. r(islib) is the answer; a test that read _rc was
        * passing by accident.
        capture __dtlb_libdir, root(`"`p'"')
        if (_rc==0 & "`r(layout)'"!="none") {
            return scalar islib = 1
            exit
        }
        * Structural test: a library holds <CCC>/<CCC>_<YYYY>_<SURVEY>/... So
        * require a 3-character child that itself holds a "<child>_*" folder.
        * Testing the grandchild matters -- a bare "3-character folder" test
        * passes on ordinary directories (C:/ has c:/ado), which would let a
        * missing library resolve to whatever exists at the candidate path.
        * Case is not usable here: Stata's -dir- lowercases names on Windows.
        local ccs ""
        capture local ccs : dir `"`p'"' dirs "???"
        local hits 0
        foreach d of local ccs {
            local subs ""
            capture local subs : dir `"`p'/`d'"' dirs `"`d'_*"'
            local ns : word count `subs'
            if (`ns' > 0) {
                local hits 1
                continue, break
            }
        }
        return scalar islib = (`hits' > 0)
    }

end
