*******************************************************
* datalib_catalog: contract v1 catalog — one-pass tree scan -> dataset
* Author: Joao Pedro Azevedo
*! Version: 1.12.2      Date: <2026-09-07>
* Scans the library and REPLACES the data in memory with one row per
* survey-vintage: country year survey kind master_version adaptation_version
* collection survey_folder vintage_folder. Requires -clear-.
*******************************************************

capture program drop datalib_catalog
program define datalib_catalog, rclass

    version 15

    syntax , clear [ root(string) country(string) ]

    quietly {

        if ("`root'"=="") local root "${datalib}"
        if ("`root'"=="") local root : environment DATALIB_ROOT
        if ("`root'"=="") {
            di as err "datalib root not set: pass root(), set global datalib, or set DATALIB_ROOT."
            exit 198
        }
        * not_found legitimately reaches 601 when the library itself is absent
        * (config/grammar.md section 6); this makes that deliberate.
        mata: st_local("_dlok", strofreal(direxists(st_local("root"))))
        if ("`_dlok'"!="1") {
            di as err "datalib library root not found: `root'."
            exit 601
        }

        local country = upper(trim("`country'"))

        tempname ph
        tempfile cat
        postfile `ph' str12 country int year str24 survey str12 kind ///
            byte master_version byte adaptation_version str24 collection ///
            str80 survey_folder str120 vintage_folder using `cat', replace

        if ("`country'"!="") local clist : dir "`root'/" dirs "`country'"
        else                 local clist : dir "`root'/" dirs "*"
        foreach c in `clist' {
            * Machinery, not a country. datalib keeps its catalogue cache in a
            * dot-directory at the library root, and a leading dot is never an
            * ISO3 code, so it is skipped here rather than reported as data.
            if (substr("`c'", 1, 1)==".") continue
            local C = upper("`c'")
            local slist : dir "`root'/`c'" dirs "*_*_*"
            foreach s in `slist' {
                local S = upper("`s'")
                local yr = real(word(subinstr("`S'","_"," ",.),2))
                local sv = word(subinstr("`S'","_"," ",.),3)
                local vlist : dir "`root'/`c'/`s'" dirs "`s'_*"
                foreach v in `vlist' {
                    local V = upper("`v'")
                    local toks = subinstr("`V'","_"," ",.)
                    local wc = wordcount("`toks'")
                    if (`wc'==5) & (word("`toks'",5)=="M") {
                        local vm = real(substr(word("`toks'",4),2,.))
                        post `ph' ("`C'") (`yr') ("`sv'") ("master") (`vm') (.) ("") ("`S'") ("`V'")
                    }
                    else if (`wc'==8) & (word("`toks'",8)!="") {
                        local vm = real(substr(word("`toks'",4),2,.))
                        local va = real(substr(word("`toks'",6),2,.))
                        local cl = word("`toks'",8)
                        post `ph' ("`C'") (`yr') ("`sv'") ("adaptation") (`vm') (`va') ("`cl'") ("`S'") ("`V'")
                    }
                }
            }
        }
        postclose `ph'
        use `cat', clear
        sort country year survey kind collection master_version adaptation_version
        return local n = _N
        return local root "`root'"

        * ------------------------------------------------------------------
        * SAY WHAT WAS FOUND -- internal/console_feedback_plan.md section 1.
        * `noi' escapes exactly ONE level of quietly (measured), so a caller
        * writing `quietly datalib <verb>' still gets silence and no option is
        * needed. NOT `as input': measured to be echoed even under -quietly-.
        * The action goes on its own line -- a long root wraps, and a pointer
        * appended to it loses its tail.
        * ------------------------------------------------------------------
        local _n = _N
        if (`_n' == 0) {
            noi di as text "  No vintages found under " as result "`root'" as text "."
        }
        else {
            local _s = cond(`_n'==1, "vintage", "vintages")
            noi di as text "  " as result "`_n'" as text " `_s' in memory from " ///
                as result "`root'"
        }
    }

end
