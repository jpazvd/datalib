*******************************************************
* _dtlb_mergeplan: plan and execute a multi-module load
* Author: Joao Pedro Azevedo
* Co-author: Minh Cong Nguyen (World Bank)
*! v2.3.0 17Dec2026  a registry module with no file lists the .dta files there (#245)
* v2.1.0 12Dec2026  naming: help and messages say datalib <verb>
*! v1.17.0 2026-12-10
*******************************************************
* Loads one or more modules of a vintage, joined along the hierarchy they
* declare about themselves, and leaves the result in memory.
*
*   _dtlb_mergeplan, dir(<vintage dir>) stem(<file stem>) modules(<list>) ///
*                    [ strict nowarning ]
*
* Or, with collection(), joined on the COLLECTION REGISTRY (see the end of
* this header):
*
*   _dtlb_mergeplan, dir() stem() modules() collection(<name>) ///
*                    [ strict nowarning baseonly ]
*
* Returns:
*   r(plan)          the join actually performed, e.g. "student <- classroom"
*   r(spec_source)   where the declarations came from: yaml | char | legacy
*   r(n_modules)     how many modules were joined
*   r(unmatched)     total rows that failed to match a parent
*   r(base)          the finest module, which the result is one row per
*
* WHAT THIS REFUSES, AND WHY IT IS THE POINT
*
* teacher and student are both children of classroom. Asking for the two
* together is many-to-many, and merging it blindly returns 3 teachers x 30
* students = 90 rows that look exactly like data. This command errors instead,
* naming both modules and their common parent. That refusal is the single most
* valuable thing here: every other failure mode announces itself, and this one
* does not.
*
* A DECLARATION IS A CLAIM, NOT A FACT. Keys are checked against the data in
* hand -- the variables must exist, and they must actually identify rows --
* before anything is merged on them. A wrong declaration that is trusted
* produces a wrong answer silently, which is worse than no declaration at all.
* See internal/hierarchical_modules_implementation_plan.md section 5.
*
* ONE MODULE ON THE LEGACY TABLE IS NOT CHECKED (v1.14.0). The keys of the
* legacy household/person table are this package's guess about data that
* never declared itself, and with one module nothing is joined on them -- so
* refusing the load because they fail -isid- refused a master's household file
* (rc 459, golden cases l05, l06) over keys nobody used. Declared keys (yaml,
* char) are still checked on a single module: a declaration is a claim. Same
* rule as the R leg (load_engine.R) and the Python leg (load.py).
*
* THE REGISTRY JOIN, collection() (v1.14.0). For an adaptation of a registered
* collection (HLT, IPUMS) whose requested modules declare nothing, _dtlb_load
* passes collection() and the join is upstream's contract join instead of the
* planner's. Provenance: unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6)
* stata/src/_/_dlw.ado v1.10 (the merge block), with the registry read from
* collections.yml through _dtlb_modspec rather than typed into the program:
*
*   - every module must be one the collection ships (else 198);
*   - a person module whose registry linevar is not line_number has it renamed
*     to line_number (HLT hhmembers: hh_line_number) -- the one documented
*     normalisation, applied only when line_number is not already there;
*   - with two or more modules, keys are checked per module before anything is
*     joined: present (else 111), never missing and unique (else 459);
*   - person modules chain 1:1 on keys_person, in the order requested, then
*     household modules attach m:1 on keys_hh (1:1 when no person module was
*     asked for). Both are OUTER joins: a household with no interviewed person
*     is a row, and so is a person whose household file lacks them. Where a
*     variable is in both files, the data already joined keeps its value.
*
* That is what the R and Python legs do (divergence register P3), and it is
* why the planner's semantics -- the finest module as base, ancestor-only rows
* dropped -- do not apply here: they returned 3 rows for golden case l02 where
* the contract says 5. baseonly loads the base module alone (the first person
* module requested, else the first household module), renamed but not joined:
* -nomerge- on this path.
*
* THE BIRTH LEVEL (v1.17.0, registry contract 2). A birth module (IPUMS bh) is
* one row per birth, several per woman, keyed on keys_birth; its linevar (the
* mother's line) is renamed to line_number like a person module's. It is the
* base of its own join: household modules attach m:1 on keys_hh. Asked for
* with any person module it is refused (198) before anything is read: the
* person chain is 1:1, so each person row would be repeated once per birth --
* rc 459 from -isid- at best, a silently multiplied dataset at worst.
*******************************************************

capture program drop _dtlb_mergeplan
program define _dtlb_mergeplan, rclass

    version 16

    syntax , DIR(string) STEM(string) MODules(string) ///
        [ STRICT NOWARNing COLLection(string) BASEonly ]

    if (`"`collection'"'!="") {
        _dtlb_mergeplan_registry, dir(`"`dir'"') stem(`"`stem'"') ///
            modules(`"`modules'"') collection(`"`collection'"') ///
            `strict' `nowarning' `baseonly'
        return add
        exit
    }
    if ("`baseonly'"!="") {
        display as error "baseonly is an option of the registry join; give collection() too"
        exit 198
    }

    local dir = subinstr(`"`dir'"', "\", "/", .)
    local mods = lower("`modules'")
    local nm : word count `mods'
    if (`nm'==0) {
        display as error "modules() is empty"
        exit 198
    }

    * ---- resolve every declaration first ---------------------------------
    local srcs ""
    local i 0
    foreach m of local mods {
        local ++i
        _dtlb_modspec, dir(`"`dir'"') module(`m') stem(`stem')
        local lvl_`i'  `"`r(level)'"'
        local key_`i'  `"`r(keys)'"'
        local par_`i'  `"`r(parent)'"'
        local pky_`i'  `"`r(parentkeys)'"'
        local nam_`i'  "`m'"
        local srcs `"`srcs' `r(source)'"'

        if (`"`lvl_`i''"'=="") {
            display as error `"{p}Module {bf:`m'} declares no structure: no module_schema: entry in datalib.yaml, no datalib_* characteristics on the file, and it is not one of the legacy families.{p_end}"'
            display as error `"{p}Load it on its own, or add a {bf:module_schema:} block naming its {bf:level}, {bf:keys} and {bf:parent}.{p_end}"'
            exit 198
        }
    }

    * one source for the whole plan; "mixed" when a vintage is half-declared
    local src : word 1 of `srcs'
    foreach s of local srcs {
        if ("`s'"!="`src'") local src "mixed"
    }

    * ---- depth of each module in the declared hierarchy -------------------
    * Depth is how many parents lie above it. It orders the join and, more
    * usefully, decides ancestry without a graph walk at every comparison.
    forvalues a = 1/`nm' {
        local d 0
        local cur `"`par_`a''"'
        local guard 0
        while (`"`cur'"'!="" & `guard' < 20) {
            local ++d
            local ++guard
            local nxt ""
            forvalues b = 1/`nm' {
                if (`"`nam_`b''"'==`"`cur'"') local nxt `"`par_`b''"'
            }
            * a parent outside the requested set still counts toward depth,
            * but its own parent is unknown here, so stop climbing
            if (`"`nxt'"'==`"`cur'"') local nxt ""
            local cur `"`nxt'"'
        }
        if (`guard'>=20) {
            display as error `"{p}The declared parent chain for {bf:`nam_`a''} does not terminate -- it is cyclic.{p_end}"'
            exit 198
        }
        local dep_`a' = `d'
    }

    * ---- V5: the requested set must form a chain --------------------------
    * Same level AND same keys -> a 1:1 union of the same units (this is what
    * adult and children are). One an ancestor of the other -> m:1. Anything
    * else is two different levels hanging off a common parent, which is
    * many-to-many and is refused.
    forvalues a = 1/`nm' {
        local b = `a' + 1
        forvalues b = `b'/`nm' {
            local same = (`"`lvl_`a''"'==`"`lvl_`b''"') & (`"`key_`a''"'==`"`key_`b''"')
            local anc  = 0
            if (`"`par_`a''"'==`"`nam_`b''"') local anc 1
            if (`"`par_`b''"'==`"`nam_`a''"') local anc 1
            * non-contiguous ancestry: the deeper one carries the other's keys
            if (`dep_`a''!=`dep_`b'') {
                local deep = cond(`dep_`a''>`dep_`b'', `a', `b')
                local shal = cond(`dep_`a''>`dep_`b'', `b', `a')
                local ok 1
                foreach k in `key_`shal'' {
                    if (strpos(" `key_`deep'' ", " `k' ")==0) local ok 0
                }
                if (`ok') local anc 1
            }
            if (!`same' & !`anc') {
                * THIS is the refusal a caller actually reaches, because
                * naming both modules is the natural way to ask for both.
                * The message in _dtlb_load fires only when module() was left
                * empty, so until v1.10.1 the common path never mentioned
                * cross() -- and worse, told the reader the pairing was not a
                * thing you could have, which v1.10.0 had just made false.
                * Two refusal sites for one condition have to say the same
                * thing or the documentation is true of only one of them.
                display as error `"{p}Modules {bf:`nam_`a''} and {bf:`nam_`b''} are different levels of the same hierarchy -- {bf:`lvl_`a''} and {bf:`lvl_`b''} -- and neither contains the other.{p_end}"'
                if (`"`par_`a''"'==`"`par_`b''"' & `"`par_`a''"'!="") {
                    display as error `"{p}Both hang off {bf:`par_`a''}, so joining them is many-to-many: every row of one would repeat once per row of the other under the same parent. The default merge will not do that silently, because the result looks like a larger dataset rather than like an error.{p_end}"'
                    display as error `"{p}If the pair IS what you want, ask for it by name and the multiplication is measured and reported for you:{p_end}"'
                    display as error `"{p 8 8 2}{bf:cross(`nam_`a'' `nam_`b'')}{p_end}"'
                }
                display as error `"{p}Otherwise load one branch -- {bf:module(`nam_`a'')} -- or ask for a chain, for example {bf:module(`par_`a'' `nam_`a'')}.{p_end}"'
                exit 459
            }
        }
    }

    * ---- order finest to coarsest -----------------------------------------
    local order ""
    local remaining `mods'
    forvalues pass = 1/`nm' {
        local best 0
        local bestd -1
        forvalues a = 1/`nm' {
            if (strpos(" `order' ", " `nam_`a'' ")>0) continue
            if (`dep_`a'' > `bestd') {
                local bestd = `dep_`a''
                local best  = `a'
            }
        }
        local order `"`order' `nam_`best''"'
        local idx_`pass' = `best'
    }
    local order = trim(`"`order'"')

    * ---- load the finest, then join each ancestor onto it -----------------
    local b1 = `idx_1'
    local base `"`nam_`b1''"'
    local f `"`dir'/Data/Stata/`stem'_`base'.dta"'
    capture confirm file `"`f'"'
    if (_rc) {
        display as error `"{p}Module {bf:`base'} declares a structure but its file is missing: `f'{p_end}"'
        exit 601
    }
    use `"`f'"', clear

    * V1 + V2 on the base -- except for ONE module on the legacy table, which
    * joins nothing on keys nobody declared (see the header).
    if !(`nm'==1 & "`src'"=="legacy") {
        _dtlb_mergeplan_check, module(`base') keys(`"`key_`b1''"') file(`"`f'"')
    }

    local plan `"`base'"'
    local unmatched 0
    local base_n = _N
    return scalar rows_`base' = `base_n'

    * A join the user cannot see is a join they cannot check. The report is on
    * by DEFAULT and -nowarning- turns it off, rather than the other way round:
    * a silent merge that quietly returned the wrong shape is exactly the
    * failure this command exists to prevent, and defaults decide what most
    * people see.
    if ("`nowarning'"=="") {
        di as text ""
        di as text "  joining modules"
        di as text "  {hline 54}"
        di as text "  " %-12s "module" %10s "rows" %12s "distinct" "  join key"
        di as text "  {hline 54}"
        di as text "  " %-12s "`base'" %10.0f `base_n' %12s "-" "  (finest level)"
    }

    forvalues p = 2/`nm' {
        local a = `idx_`p''
        local mm `"`nam_`a''"'
        local mf `"`dir'/Data/Stata/`stem'_`mm'.dta"'
        capture confirm file `"`mf'"'
        if (_rc) {
            display as error `"{p}Module {bf:`mm'} declares a structure but its file is missing: `mf'{p_end}"'
            exit 601
        }

        * the join key is the ANCESTOR's own keys, which the finer module
        * carries -- which is what lets a non-contiguous request skip a level
        local jk `"`key_`a''"'
        foreach k in `jk' {
            capture confirm variable `k'
            if (_rc) {
                display as error `"{p}Cannot join {bf:`mm'}: the data in memory has no variable {bf:`k'}, which {bf:`mm'} declares as a key.{p_end}"'
                exit 111
            }
        }

        local same = (`"`lvl_`a''"'==`"`lvl_`b1''"') & (`"`key_`a''"'==`"`key_`b1''"')
        local mtype = cond(`same', "1:1", "m:1")

        * -quietly-: our own report supersedes merge's table, and printing
        * both puts two different summaries of one join on the screen.
        * -tempvar-, not a fixed name: if the base module happens to carry a
        * variable called _dtlb_merge, -merge- fails on the collision. A
        * loader must not impose a name on the data it loads.
        tempvar mflag
        capture quietly merge `mtype' `jk' using `"`mf'"', ///
            keep(master match) generate(`mflag')
        if (_rc) exit _rc

        * The informative number is not the ancestor's own unique count -- V2
        * has already proved its keys unique, so rows==distinct there by
        * construction. It is how many DISTINCT parent keys the finer module
        * carries: the fan-out. 400 persons over 120 households is a 1:many
        * join; 400 over 400 would be 1:1, and would mean something is wrong.
        if ("`nowarning'"=="") {
            tempvar dtag
            quietly egen byte `dtag' = tag(`jk')
            quietly count if `dtag'
            local ndist = r(N)
            drop `dtag'
            quietly describe using `"`mf'"'
            local anc_n = r(N)
            di as text "  " %-12s "`mm'" %10.0f `anc_n' %12.0f `ndist' "  `jk'"
            return scalar rows_`mm'     = `anc_n'
            return scalar distinct_`mm' = `ndist'
        }

        quietly count if `mflag'==1
        local miss = r(N)
        if (`miss' > 0) {
            local unmatched = `unmatched' + `miss'
            * NAME THE MODULE. A bare _merge tabulation tells the reader that
            * something did not match, not what, and a merge that drops rows
            * quietly is the failure this whole design exists to prevent.
            display as text `"{p}note: `miss' row(s) in {bf:`base'} have no match in {bf:`mm'}.{p_end}"'
            if ("`strict'"!="") {
                display as error "strict: unmatched rows are an error"
                exit 459
            }
        }
        drop `mflag'
        local plan `"`plan' <- `mm'"'
    }

    if ("`nowarning'"=="") {
        di as text "  {hline 54}"
        di as text "  " %-12s "joined" %10.0f _N "     one row per `lvl_`b1''"
        di as text ""
    }

    return local plan        `"`plan'"'
    return local spec_source "`src'"
    return local base        "`base'"
    return scalar n_modules  = `nm'
    return scalar unmatched  = `unmatched'
end


* --- V1 and V2, against the data in hand -------------------------------------
capture program drop _dtlb_mergeplan_check
program define _dtlb_mergeplan_check
    version 16
    syntax , MODule(string) KEYs(string) FILE(string)

    foreach k in `keys' {
        capture confirm variable `k'
        if (_rc) {
            display as error `"{p}Module {bf:`module'} declares key {bf:`k'}, which does not exist in `file'.{p_end}"'
            display as error `"{p}The declaration is wrong, or the file is not what the declaration describes.{p_end}"'
            exit 111
        }
    }
    capture isid `keys'
    if (_rc) {
        quietly duplicates report `keys'
        display as error `"{p}Module {bf:`module'} declares keys {bf:`keys'}, but they do not identify rows uniquely in `file'.{p_end}"'
        display as error `"{p}Merging on them would multiply rows silently.{p_end}"'
        exit 459
    }
end


* --- the registry join (collection()), see the header -------------------------
capture program drop _dtlb_mergeplan_registry
program define _dtlb_mergeplan_registry, rclass
    version 16
    syntax , DIR(string) STEM(string) MODules(string) COLLection(string) ///
        [ STRICT NOWARNing BASEonly ]

    local dir = subinstr(`"`dir'"', "\", "/", .)

    quietly _dtlb_modspec, collection(`"`collection'"')
    local clct "`r(collection)'"
    if ("`r(registered)'"!="1") {
        display as error `"{p}Collection {bf:`clct'} is not in the collection registry (`r(registry)'), so it has no registry keys to join on.{p_end}"'
        exit 198
    }
    local regmods "`r(modules)'"
    local khh     "`r(keys_hh)'"
    local kpe     "`r(keys_person)'"
    local kbi     "`r(keys_birth)'"
    local rhm     "`r(hh_modules)'"
    foreach m of local regmods {
        local lvl_`m' "`r(level_`m')'"
        local lv_`m'  "`r(linevar_`m')'"
    }

    local mods = lower(`"`modules'"')
    local mods : list uniq mods
    local unknown : list mods - regmods
    if ("`unknown'"!="") {
        local s = cond(wordcount("`unknown'")==1, "is", "are")
        display as error `"{p}{bf:`unknown'} `s' not part of collection {bf:`clct'}, which ships {bf:`regmods'}. This vintage declares no structure of its own, so the collection registry is all there is to join on.{p_end}"'
        display as error `"{p}Name modules of the collection, or declare the vintage's structure in a {bf:module_schema:} block of its {bf:datalib.yaml}.{p_end}"'
        exit 198
    }

    * person modules first, in the order requested, then birth modules, then
    * household modules
    local pl ""
    local bl ""
    local hl ""
    foreach m of local mods {
        if ("`lvl_`m''"=="person")     local pl `"`pl' `m'"'
        else if ("`lvl_`m''"=="birth") local bl `"`bl' `m'"'
        else                           local hl `"`hl' `m'"'
    }
    local ordered = trim(`"`pl' `bl' `hl'"')
    local pl = trim(`"`pl'"')
    local bl = trim(`"`bl'"')
    local hl = trim(`"`hl'"')

    * Births with persons, or two birth modules: no 1:1 chain exists between
    * them (see the header), so name what to do instead of joining.
    if ("`bl'"!="") & ("`pl'"!="" | wordcount("`bl'")>1) {
        local b1 : word 1 of `bl'
        local others : list bl - b1
        local others = trim("`pl' `others'")
        display as error `"{p}{bf:`b1'} is one row per birth -- several per woman -- and {bf:`others'} `=cond(wordcount("`others'")==1, "is", "are")' not, so joining them would repeat each row of {bf:`others'} once per birth. The {bf:`clct'} registry does not join them.{p_end}"'
        display as error `"{p}Load {bf:module(`b1')} alone, or {bf:module(`rhm' `b1')} to attach the household. For the mother's variables, load her person module on its own and join it many-to-one on {bf:`kpe'}: in {bf:`b1'}, line_number is the mother's line ({bf:`lv_`b1''}).{p_end}"'
        exit 198
    }
    local base : word 1 of `ordered'
    local nm : word count `ordered'

    * ---- load each module (the base alone for baseonly), rename, check -----
    local todo `"`ordered'"'
    if ("`baseonly'"!="") local todo "`base'"
    local nload : word count `todo'
    foreach m of local todo {
        local f `"`dir'/Data/Stata/`stem'_`m'.dta"'
        capture confirm file `"`f'"'
        if (_rc) {
            * #245: the words of every "nothing to open" of the loader, in
            * all three legs (R and Python read each module through one
            * reader that says this), then what the folder does hold.
            * -noisily-: the nomerge load calls this program -quietly-, and
            * the reason for an error is not something to swallow.
            noisily display as error `"{p}File `stem'_`m'.dta not found under `dir'/Data/Stata.{p_end}"'
            noisily _dl_dtalist, dir(`"`dir'/Data/Stata"') stem(`"`stem'"')
            exit 601
        }
        use `"`f'"', clear

        local lv "`lv_`m''"
        if (inlist("`lvl_`m''", "person", "birth") & "`lv'"!="" & "`lv'"!="line_number") {
            capture confirm variable `lv', exact
            local has_lv = (_rc==0)
            capture confirm variable line_number, exact
            if (`has_lv' & _rc) rename `lv' line_number
        }
        local rows_`m' = _N

        * Keys matter only when something is joined on them.
        if (`nload' > 1) {
            local k = cond("`lvl_`m''"=="person", "`kpe'", cond("`lvl_`m''"=="birth", "`kbi'", "`khh'"))
            foreach v of local k {
                capture confirm variable `v', exact
                if (_rc) {
                    display as error `"{p}Cannot join {bf:`m'} on the {bf:`clct'} registry keys ({bf:`k'}): it has no variable {bf:`v'}. Drop {bf:`m'} from module(), or load it alone with {bf:nomerge}.{p_end}"'
                    exit 111
                }
            }
            capture isid `k'
            if (_rc) {
                display as error `"{p}Cannot join {bf:`m'}: the {bf:`clct'} registry keys ({bf:`k'}) do not identify its rows uniquely (missing or duplicated identifiers in `f'). Joining on them would multiply rows silently. Drop {bf:`m'} from module(), or load it alone with {bf:nomerge}.{p_end}"'
                exit 459
            }
            tempfile t_`m'
            quietly save `"`t_`m''"'
        }
    }

    * the finest keys requested: births, else persons, else households
    local kfin `"`kpe'"'
    if ("`bl'"!="") local kfin `"`kbi'"'
    local keys `"`kfin'"'
    foreach v of local khh {
        if (strpos(" `keys' ", " `v' ")==0) local keys `"`keys' `v'"'
    }
    if ("`pl'`bl'"=="") local keys `"`khh'"'

    if (`nload'==1) {
        return local plan        = cond("`baseonly'"!="", "", "`base'")
        return local spec_source "registry"
        return local collection  "`clct'"
        return local base        "`base'"
        return local keys        "`keys'"
        return scalar n_modules  = 1
        return scalar unmatched  = 0
        return scalar rows_`base' = `rows_`base''
        exit
    }

    * ---- join: person modules 1:1, then household modules, all outer -------
    use `"`t_`base''"', clear
    if ("`nowarning'"=="") {
        di as text ""
        local _lead = cond("`bl'"!="", "births", "persons 1:1")
        di as text "  joining modules on the `clct' registry keys -- `_lead', households m:1,"
        di as text "  outer: rows without a match are kept"
        di as text "  {hline 70}"
        di as text "  " %-12s "module" %8s "rows" %10s "matched" "  join key"
        di as text "  {hline 70}"
        di as text "  " %-12s "`base'" %8.0f `rows_`base'' %10s "-" "  (first module)"
    }
    local plan "`base'"
    local unmatched 0
    foreach m of local ordered {
        if ("`m'"=="`base'") continue
        if ("`lvl_`m''"=="person") {
            local jk "`kpe'"
            local mtype "1:1"
        }
        else {
            local jk "`khh'"
            local mtype = cond("`pl'`bl'"=="", "1:1", "m:1")
        }
        tempvar mflag
        capture quietly merge `mtype' `jk' using `"`t_`m''"', generate(`mflag')
        if (_rc) exit _rc
        quietly count if `mflag'==3
        local nmatch = r(N)
        * What counts as UNMATCHED is the planner's sense of it: rows already
        * joined that found no household row. Persons in adult and in children
        * are different people, so a 1:1 person chain matching nothing is the
        * normal case, and a household with no interviewed person is a row of
        * the contract, not a defect.
        local miss 0
        if ("`lvl_`m''"=="hh") {
            quietly count if `mflag'==1
            local miss = r(N)
        }
        local unmatched = `unmatched' + `miss'
        drop `mflag'
        if ("`nowarning'"=="") {
            di as text "  " %-12s "`m'" %8.0f `rows_`m'' %10.0f `nmatch' "  `jk'"
        }
        if (`miss' > 0) {
            display as text `"{p}note: `miss' row(s) have no match in {bf:`m'}; kept, as the outer join keeps every row.{p_end}"'
        }
        local plan "`plan' <- `m'"
    }
    if ("`nowarning'"=="") {
        di as text "  {hline 70}"
        di as text "  " %-12s "joined" %8.0f _N "     rows"
        di as text ""
    }
    if ("`strict'"!="") & (`unmatched' > 0) {
        display as error "strict: `unmatched' row(s) have no household match"
        exit 459
    }
    * In key order, as the R and Python legs return it: -merge- leaves rows in
    * an order that depends on which side they came from.
    local skeys `"`kfin'"'
    if ("`pl'`bl'"=="") local skeys `"`khh'"'
    sort `skeys'

    return local plan        "`plan'"
    return local spec_source "registry"
    return local collection  "`clct'"
    return local base        "`base'"
    return local keys        "`keys'"
    return scalar n_modules  = `nm'
    return scalar unmatched  = `unmatched'
    foreach m of local ordered {
        return scalar rows_`m' = `rows_`m''
    }
end
