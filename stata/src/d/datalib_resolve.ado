*******************************************************
* datalib_resolve: contract v1 path resolution (pure — touches no data)
* Author: Joao Pedro Azevedo
*! Version: 1.16.0      Date: <2026-12-06>
* Resolves (country, year, survey, kind, collection, vintages) -> paths,
* following config/grammar.md: uppercase-once, exact matching, numeric latest.
*******************************************************

capture program drop datalib_resolve
program define datalib_resolve, rclass

    version 15

    syntax , country(string)              ///
        [                                 ///
            year(string)                  ///
            survey(string)                ///
            KINd(string)                  ///
            collection(string)            ///
            master_version(string)        ///
            adaptation_version(string)    ///
            root(string)                  ///
        ]

    quietly {

        * ---- root resolution: root() arg -> ${datalib} -> env DATALIB_ROOT ----
        if ("`root'"=="") local root "${datalib}"
        if ("`root'"=="") local root : environment DATALIB_ROOT
        if ("`root'"=="") {
            di as err "datalib root not set: pass root(), set global datalib, or set DATALIB_ROOT."
            exit 198
        }

        * ---- normalize inputs once at the boundary ----
        local country = upper(trim("`country'"))
        local survey  = upper(trim("`survey'"))
        local collection = upper(trim("`collection'"))

        * WHICH COORDINATES DID THE CALLER ACTUALLY SUPPLY?
        *
        * Recorded BEFORE the defaults below overwrite them, because the error
        * paths need it. `datalib resolve, country(XAA)' used to fail with
        *
        *   No HLT adaptation found under XAA_2021_XSA for master v01.
        *
        * naming a collection, a survey folder and a vintage the caller never
        * typed -- all three supplied on their behalf. The failure was accurate
        * and unreadable. See internal/console_feedback_plan.md section 1: a
        * failure states what was asked, WHAT THE COMMAND SUPPLIED ITSELF, and
        * the way out.
        *
        * The defaults themselves are NOT touched. internal/divergence_register.md
        * row 6 records them as ported verbatim from
        * unicef-drp/datalib-unicef-dev and says neither may change, because
        * datalib_resolve is contract v1 and a script written against either
        * package must resolve the same way. What was wrong here was the
        * message, not the behaviour.
        local _kind_given = ("`kind'"!="")
        local _clct_given = ("`collection'"!="")

        if ("`kind'"=="") local kind "adaptation"
        local kind = lower(trim("`kind'"))
        if !inlist("`kind'", "master", "adaptation") {
            di as err "kind() must be master or adaptation."
            exit 198
        }
        if ("`kind'"=="adaptation") & ("`collection'"=="") local collection "HLT"
        if ("`kind'"=="master") & ("`collection'"!="") {
            di as err "collection() applies only to kind(adaptation)."
            exit 198
        }

        * vintages: accept 1 / 01 / v01 / V01 -> v01
        foreach v in master_version adaptation_version {
            if ("``v''" != "") {
                local raw = lower(trim("``v''"))
                if (substr("`raw'",1,1)=="v") local raw = substr("`raw'",2,.)
                capture confirm integer number `raw'
                if _rc {
                    di as err "`v'() must be a vintage number such as 01 or v01."
                    exit 198
                }
                local nn : display %02.0f `raw'
                local `v' "v`nn'"
            }
        }

        * not_found legitimately reaches 601 when the library itself is absent
        * (config/grammar.md section 6); this makes that deliberate. The rc is
        * the same either way -- `: dir` on a missing directory raises 601 on
        * its own, measured -- so what this buys is the MESSAGE: which path was
        * looked for, and that it was the library root rather than some file.
        mata: st_local("_dlok", strofreal(direxists(st_local("root"))))
        if ("`_dlok'"!="1") {
            di as err "datalib library root not found: `root'."
            exit 601
        }

        * ---- country: exact folder match ----
        local hit : dir "`root'/" dirs "`country'"
        if (`"`hit'"'=="") {
            di as err "Country `country' not found in datalib (`root')."
            exit 198
        }

        * ---- survey folders (exact suffix), latest-year default ----
        if ("`survey'"!="") local flist : dir "`root'/`country'" dirs "*_`survey'"
        else                local flist : dir "`root'/`country'" dirs "*"
        if (`"`flist'"'=="") {
            di as err "`survey' for `country' not available."
            exit 198
        }
        if ("`survey'"=="") {
            * pick numerically latest year, then that folder's survey
            local ymax = -1
            foreach f in `flist' {
                local yr = real(word(subinstr("`f'","_"," ",.),2))
                if (`yr'<.) & (`yr'>`ymax') {
                    local ymax = `yr'
                    local survey = upper(word(subinstr("`f'","_"," ",.),3))
                }
            }
            if ("`year'"=="") local year "`ymax'"
        }
        if ("`year'"=="") {
            local ymax = -1
            foreach f in `flist' {
                local yr = real(word(subinstr("`f'","_"," ",.),2))
                if (`yr'<.) & (`yr'>`ymax') local ymax = `yr'
            }
            if (`ymax'<0) {
                di as err "Could not determine the survey year for `country'."
                exit 198
            }
            local year "`ymax'"
        }

        local svyfld "`country'_`year'_`survey'"
        local hit : dir "`root'/`country'" dirs "`svyfld'"
        if (`"`hit'"'=="") {
            di as err "Survey folder `svyfld' not found."
            exit 198
        }

        * ---- vintage defaults: numeric latest on disk ----
        local vdirs : dir "`root'/`country'/`svyfld'" dirs "`svyfld'_*"
        if ("`master_version'"=="") {
            local best = -1
            foreach d in `vdirs' {
                local D = upper("`d'")
                local toks = subinstr("`D'","_"," ",.)
                if (wordcount("`toks'")==5) & (word("`toks'",5)=="M") {
                    local n = real(substr(word("`toks'",4),2,.))
                    if (`n'<.) & (`n'>`best') local best = `n'
                }
            }
            if (`best'<0) {
                di as err "No master vintage found under `svyfld'."
                exit 198
            }
            local nn : display %02.0f `best'
            local master_version "v`nn'"
        }
        if ("`kind'"=="adaptation") & ("`adaptation_version'"=="") {
            local best = -1
            local VM = upper("`master_version'")
            foreach d in `vdirs' {
                local D = upper("`d'")
                local toks = subinstr("`D'","_"," ",.)
                if (wordcount("`toks'")==8) & (word("`toks'",4)=="`VM'") & (word("`toks'",8)=="`collection'") {
                    local n = real(substr(word("`toks'",6),2,.))
                    if (`n'<.) & (`n'>`best') local best = `n'
                }
            }
            if (`best'<0) {
                di as err "No `collection' adaptation found under `svyfld' for master `master_version'."
                _dtlb_resolve_assumed, kind(`kind') collection(`collection') ///
                    kindgiven(`_kind_given') clctgiven(`_clct_given')        ///
                    country(`country') year(`year') survey(`survey')
                exit 198
            }
            local nn : display %02.0f `best'
            local adaptation_version "v`nn'"
        }

        * ---- vintage folder + existence check ----
        if ("`kind'"=="adaptation") local vfolder "`svyfld'_`master_version'_M_`adaptation_version'_A_`collection'"
        else                        local vfolder "`svyfld'_`master_version'_M"
        local hit : dir "`root'/`country'/`svyfld'" dirs "`vfolder'"
        if (`"`hit'"'=="") {
            di as err "Vintage folder `vfolder' not found under `svyfld'."
            _dtlb_resolve_assumed, kind(`kind') collection(`collection') ///
                kindgiven(`_kind_given') clctgiven(`_clct_given')        ///
                country(`country') year(`year') survey(`survey')
            exit 198
        }

        * ---- publish ----
        local base "`root'/`country'/`svyfld'/`vfolder'"
        return local root           "`root'"
        return local country        "`country'"
        return local year           "`year'"
        return local survey         "`survey'"
        return local kind           "`kind'"
        return local collection     "`collection'"
        return local master_version     = real(substr("`master_version'",2,.))
        return local adaptation_version = cond("`adaptation_version'"=="", "", ///
                                          string(real(substr("`adaptation_version'",2,.))))
        return local survey_folder  "`svyfld'"
        return local vintage_folder "`vfolder'"
        return local file_stem      "`vfolder'"
        return local data_stata     "`base'/Data/Stata"
        return local data_original  "`base'/Data/Original"
        return local data_r         "`base'/Data/R"
        return local data_other     "`base'/Data/Other"
        return local data_dat       "`base'/Data/dat"
        return local doc            "`base'/Doc"
        return local programs       "`base'/Programs"
    }

end


*===============================================================================
* Say what was supplied on the caller's behalf.
*
* A sub-program of datalib_resolve.ado, so Stata autoloads it with the file that
* uses it -- the sole-caller rule (see stata/src/d/datalib.ado and
* stata/src/i/ibge.ado for the same pattern). One place, so the two error paths
* above cannot drift apart and a third cannot be added silently.
*
* Prints NOTHING when the caller supplied everything: a caller who typed
* kind(master) collection(HLT) already knows, and nada.ado:663-666 is the house
* rule -- "the hints only appear when they are actionable".
*===============================================================================
capture program drop _dtlb_resolve_assumed
program define _dtlb_resolve_assumed
    version 15
    syntax , kind(string) [ collection(string) kindgiven(integer 0) ///
             clctgiven(integer 0) country(string) year(string) survey(string) ]

    local applied ""
    if (`kindgiven'==0) local applied `"kind(`kind')"'
    if (`clctgiven'==0) & ("`kind'"=="adaptation") {
        local applied = trim("`applied'" + cond("`applied'"!="", " and ", "") + "collection(`collection')")
    }
    if ("`applied'"=="") exit

    local plural = (strpos("`applied'", " and ") > 0)
    local vb  = cond(`plural', "were", "was")
    local dfl = cond(`plural', "defaults", "the default")
    di as err `"  `applied' `vb' not given, and `vb' applied as `dfl'."'

    * The way out, spelled as a command rather than described. kind(master) is
    * the branch that does not need a collection at all, so it is the useful
    * suggestion whenever the adaptation hunt is what failed.
    if ("`kind'"=="adaptation") {
        local retry "datalib resolve, country(`country')"
        if ("`year'"!="")   & ("`year'"!="0")  local retry `"`retry' year(`year')"'
        if ("`survey'"!="")                    local retry `"`retry' survey(`survey')"'
        local retry `"`retry' kind(master)"'
        di as err `"  For the master vintage instead:  {stata `"`retry'"':`retry'}"'
    }
end

