*******************************************************
* datalib_countries: contract v1 country enumerator (pure r(), no data touched)
* Author: Joao Pedro Azevedo
*! Version: 1.13.1       Date: <2026-09-07>
*******************************************************

capture program drop datalib_countries
program define datalib_countries, rclass

    version 15

    syntax [, root(string) ]

    quietly {
        if ("`root'"=="") local root "${datalib}"
        if ("`root'"=="") local root : environment DATALIB_ROOT
        if ("`root'"=="") {
            di as err "datalib root not set: pass root(), set global datalib, or set DATALIB_ROOT."
            exit 198
        }

        * The root must EXIST before it is listed. A bare `: dir' on a missing
        * directory raises Stata's own rc 601 with an internal message, so the
        * only 601 a caller could observe was an unguarded leak. Contract error
        * not_found legitimately reaches 601 when the library itself is absent
        * (config/grammar.md section 6); this makes that deliberate.
        mata: st_local("_dlok", strofreal(direxists(st_local("root"))))
        if ("`_dlok'"!="1") {
            di as err "datalib library root not found: `root'."
            exit 601
        }
        local clist : dir "`root'/" dirs "*"
        local out ""
        foreach c in `clist' {
            * Machinery, not a country. datalib keeps its catalogue cache in a
            * dot-directory at the library root, and a leading dot is never an
            * ISO3 code, so it is skipped here rather than reported as data.
            if (substr("`c'", 1, 1)==".") continue
            local out "`out' `=upper("`c'")'"
        }
        local out : list sort out
        return local countries = trim("`out'")
        return local n = wordcount("`out'")
        return local root "`root'"

        * ------------------------------------------------------------------
        * SAY WHAT WAS FOUND. A silent run is a failure of the interface: this
        * command already has the answer and used to make the operator type
        * -return list- to see it. See internal/console_feedback_plan.md.
        *
        * `noi' escapes exactly ONE level of quietly (measured, Stata 17), so a
        * caller writing `quietly datalib <verb>' still gets silence and no
        * option is needed here.
        *
        * NOT `as input'. MEASURED, Stata 17: text styled `as input' is echoed
        * even under -quietly-, so the pointer below leaked out of every
        * suppressed call until this was caught. -quietly- suppresses OUTPUT;
        * input-styled text is not governed by it. The pointer is a {stata }
        * link on `as text' instead -- clickable, and silent when the caller
        * asked for silence.
        *
        * COUNT AND A POINTER, not the contents: r(countries) holds 104 codes on
        * a real archive and r(surveys) 20 folder names, which Stata's own
        * -return list- truncates. The contents stay in r() where a caller wants
        * them. The pointer names a command that SHIPS TODAY -- update it to
        * `datalib list' when that lands (PR-10), not before. -- DONE, #141.
        * ------------------------------------------------------------------
        * THE ACTION GOES ON ITS OWN LINE, not appended to the facts.
        * MEASURED: with this tree's root the single-line form rendered 79
        * characters and Stata wrapped it, cutting the pointer to `datalib '.
        * A root is arbitrarily long, so any receipt that appends to it is one
        * long path away from losing its tail. nada does the same thing --
        * :915-917 and :935-937 put `Explore:' and `Metadata:' on their own
        * lines rather than trailing them off a result.
        if (`=wordcount("`out'")' == 0) {
            noi di as text "  No country folders in " as result "`root'" as text "."
            noi di as text "    Expected CCC folders.  Build one to practise on:"
            noi di as text "    " `"{stata "datalib makelib, families(demo)":datalib makelib, families(demo)}"'
        }
        else {
            * THE TABLE, NOT A TALLY. This printed "104 countries in s:/datalib"
            * and a pointer, which answers "how many" and leaves "which, and
            * how much of each" to another command. datalib list draws that
            * table -- names, regions, income, survey and vintage counts, a
            * clickable code per row -- so this hands the question over rather
            * than growing a second renderer beside it.
            *
            * The receipt comment above said to point here "when datalib list
            * lands (PR-10), not before". It landed in #139.
            *
            * THE COST IS REAL AND WORTH NAMING: this used to answer from one
            * -dir- listing, and now pays a full catalogue scan (measured at
            * ~4s over 104 countries). The scan is cached per session, so it is
            * once rather than per call, and r() is unchanged -- a script
            * reading r(countries) sees exactly what it saw before.
            capture noisily datalib_list, country library("`root'")
            if (_rc) {
                * Never let the display cost the answer. The enumeration
                * succeeded; only the table failed.
                noi di as text "  " as result "`=wordcount("`out'")'" ///
                    as text " countries in " as result "`root'"
                noi di as text "    (the table could not be drawn: rc `=_rc')"
            }
        }
    }

end
