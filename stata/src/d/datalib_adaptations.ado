*******************************************************
* datalib_adaptations: contract v1 collection enumerator for a survey (pure r())
* Author: Joao Pedro Azevedo
*! Version: 1.16.3       Date: <2026-12-10>
* Returns the unique adaptation collections; empty list when none (no sentinels).
*******************************************************

capture program drop datalib_adaptations
program define datalib_adaptations, rclass

    version 15

    syntax , country(string) year(string) survey(string) [ root(string) ]

    quietly {
        * -nolist- (1.16.3): skip the per-vintage rows -datalib vintages- now
        * prints, and the file counting behind them. Nothing of datalib_vintages
        * reaches this screen anyway -- its -noi- escapes one level of quietly,
        * and this block is a second (VIEW-65g2) -- so the work would be wasted.
        datalib_vintages, country(`country') year(`year') survey(`survey') root("`root'") nolist
        local out ""
        foreach t in `r(adaptations)' {
            local cl = substr("`t'", 1, strpos("`t'", ":")-1)
            local out : list out | cl
        }
        local out : list sort out
        return local collections = trim(`"`out'"')
        return local n = wordcount(`"`out'"')

        * ------------------------------------------------------------------
        * SAY WHAT WAS FOUND -- internal/console_feedback_plan.md section 1.
        * `noi' escapes exactly ONE level of quietly (measured), so a caller
        * writing `quietly datalib <verb>' still gets silence and no option is
        * needed. NOT `as input': measured to be echoed even under -quietly-.
        * The action goes on its own line -- a long root wraps, and a pointer
        * appended to it loses its tail.
        * ------------------------------------------------------------------
        local _n = wordcount(`"`out'"')
        if (`_n' == 0) {
            noi di as text "  No adaptation collections for this vintage."
        }
        else {
            local _s = cond(`_n'==1, "collection", "collections")
            noi di as text "  " as result "`_n'" as text " adaptation `_s': " ///
                as result `"`=trim(`"`out'"')'"'
        }
    }

end
