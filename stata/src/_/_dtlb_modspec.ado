*******************************************************
* _dtlb_modspec: resolve a module's declared structure
* Author: Joao Pedro Azevedo
* Co-author: Minh Cong Nguyen (World Bank)
*! v2.1.0 12Dec2026  naming: help and messages say datalib <verb>
*! v1.17.0 2026-12-10
*******************************************************
* Answers, for one module of one vintage: what is its unit of observation,
* which variables identify a row, and what does it hang off?
*
*   _dtlb_modspec, dir(<vintage dir>) module(<name>) [stem(<file stem>)]
*
* And, with collection() and no module(), reads the COLLECTION REGISTRY:
*
*   _dtlb_modspec, collection(<name>)
*
* which answers what a registered collection ships and how its modules join
* (see "The collection registry" below).
*
* Returns:
*   r(level)       unit of observation ("" when nothing is declared)
*   r(keys)        variables that uniquely identify a row
*   r(parent)      module one level up; empty at a root
*   r(parentkeys)  the parent's keys, which this module also carries
*   r(source)      where the answer came from: yaml | char | legacy | none
*
* RESOLUTION ORDER, and why it is this way round:
*
*   1. datalib.yaml   module_schema: is the AUTHORITY. It is language-neutral,
*                     so the R and Python clients read the same declaration and
*                     the golden conformance cases stay comparable.
*   2. _dta chars     the MIRROR, for a .dta that has left its folder. Chars are
*                     Stata-only, so they can never be the authority without
*                     making the three implementations disagree by construction.
*   3. legacy table   the hardcoded household/person keys, for archives
*                     predating any declaration -- masters and unregistered
*                     collections.
*
* Between 2 and 3 sits the collection registry, but not here: it speaks for a
* whole vintage rather than one module (an HLT/IPUMS adaptation none of whose
* requested modules declares anything), so _dtlb_load decides it and
* _dtlb_mergeplan, collection() executes it. This command only reads it.
*
* r(source) is reported for the same reason r(vintage_source) is: a resolver
* that will not say how it decided cannot be audited.
*
* A DECLARATION IS A CLAIM, NOT A FACT. This command reports what is declared;
* it does not verify that the named variables exist or that the keys are
* unique. That is _dtlb_mergeplan's job, against the data in hand. See
* internal/hierarchical_modules_implementation_plan.md section 5.
*
* THE COLLECTION REGISTRY (v1.14.0). collections.yml -- the same bytes the R
* and Python legs read (R/inst/, python/datalib/) -- ported from
* unicef-drp/datalib-unicef-dev @ v0.9.33 (a66b6b6) config/collections.yml.
* Upstream's Stata leg mirrors it by hand in _dlw.ado (allmodule, hh_modules,
* keys_hh, keys_person, linevar_<module>); here it is READ, so the three legs
* cannot drift apart by one of them being edited. Returned, for collection():
*
*   r(registered)      1 when the registry carries the collection, else 0
*   r(collection)      the name, uppercased
*   r(modules)         the modules it ships, in registry order
*   r(hh_modules)      those at household level
*   r(person_modules)  those at person level
*   r(birth_modules)   those at birth level (v1.17.0)
*   r(keys_hh)         household-level merge keys
*   r(keys_person)     person-level merge keys
*   r(keys_birth)      birth-level merge keys, where the collection has any
*   r(default_modules) what a load with no module() asks for (v1.17.0): the
*                      registry's default_modules, else every module
*   r(record_counters) variables that number records and identify nothing
*   r(level_<m>)       hh | person | birth, per module
*   r(linevar_<m>)     the person-line variable, where it is not line_number
*   r(contract_version), r(registry) (the file read)
*
* CONTRACT 2 (v1.17.0). The birth level, keys_birth, default_modules and
* record_counters arrived with the IPUMS keys verified on real deposits
* (sample cluster hhno, per-module line variables; serial is a record counter
* -- see collections.yml). A file declaring any other contract version stops
* the read: a reader that guessed at another version's semantics would join
* on keys it does not understand.
*
* WHERE THE FILE IS. Located relative to THIS .ado, as __dtlb_regname locates
* countries.yaml: in a source tree it is stata/src/registry/collections.yml;
* installed, net install puts this file in <dir>/_/ and collections.yml in
* <dir>/c/ (datalib.pkg ships it with F). -findfile collections.yml- is only
* the last resort, because the name is generic and the first one on the
* adopath could belong to another package. Not found is error 601, never a
* silent fall back to the legacy keys: those would load the same files into a
* different dataset with no sign that anything had gone wrong.
*
* HAND-PARSED, like datalib.yaml above, and for the same reason: the yaml
* library is an optional dependency, and the loader must not need it.
*******************************************************

capture program drop _dtlb_modspec
program define _dtlb_modspec, rclass

    version 15

    syntax , [ DIR(string) MODule(string) STEM(string) COLLection(string) ]

    * ---- registry mode: collection() and no module() -----------------------
    if (`"`module'"'=="") {
        if (`"`collection'"'=="") {
            display as error "_dtlb_modspec: give dir() and module(), or collection()"
            exit 198
        }
        _dtlb_modspec_registry, collection(`"`collection'"')
        return add
        exit
    }
    if (`"`dir'"'=="") {
        display as error "_dtlb_modspec: module() needs dir(), the vintage folder"
        exit 198
    }

    local m   = lower("`module'")
    local dir = subinstr(`"`dir'"', "\", "/", .)

    local level  ""
    local keys   ""
    local parent ""
    local pkeys  ""
    local src    "none"

    * ---- 1. datalib.yaml : module_schema: --------------------------------
    * Hand-parsed rather than handed to yaml_read: the YAML library is an
    * optional dependency (_dtlb_catalog degrades gracefully without it), and a
    * loader that cannot resolve keys unless an optional package is installed
    * would fail for a reason the user cannot see from the error.
    capture confirm file `"`dir'/datalib.yaml"'
    if (_rc==0) {
        tempname fh
        capture file close `fh'
        file open `fh' using `"`dir'/datalib.yaml"', read text

        local inblock 0
        local inmod   0
        file read `fh' line
        while (r(eof)==0) {
            local raw `"`macval(line)'"'
            local trimmed = trim(`"`raw'"')

            * a top-level key ends any block we were inside
            if (substr(`"`raw'"',1,1)!=" ") & (`"`trimmed'"'!="") {
                local inblock = (`"`trimmed'"'=="module_schema:")
                local inmod   0
            }
            else if (`inblock') {
                * two-space indent introduces a module; four-space is its fields
                if (regexm(`"`raw'"', "^  ([A-Za-z0-9_]+):[ ]*$")) {
                    local inmod = (lower(regexs(1))=="`m'")
                }
                else if (`inmod') {
                    if (regexm(`"`trimmed'"', "^level:[ ]*(.*)$"))      local level  = trim(regexs(1))
                    if (regexm(`"`trimmed'"', "^keys:[ ]*(.*)$"))       local keys   = trim(regexs(1))
                    if (regexm(`"`trimmed'"', "^parent:[ ]*(.*)$"))     local parent = trim(regexs(1))
                    if (regexm(`"`trimmed'"', "^parentkeys:[ ]*(.*)$")) local pkeys  = trim(regexs(1))
                }
            }
            file read `fh' line
        }
        file close `fh'
        * BOTH level and keys, not level alone. A module declared with a
        * level and no keys would be reported as fully declared, and the
        * planner would then fail on the missing key with an error that points
        * at the data rather than at the incomplete declaration. A partial
        * declaration is not a declaration.
        if ("`level'"!="" & "`keys'"!="") local src "yaml"
        else {
            local level "" 
            local keys  ""
        }
    }

    * ---- 2. _dta characteristics on the file itself ------------------------
    if ("`level'"=="" & `"`stem'"'!="") {
        local dta `"`dir'/Data/Stata/`stem'_`m'.dta"'
        capture confirm file `"`dta'"'
        if (_rc==0) {
            * -describe using- does not expose chars, so the file has to be
            * opened. -in 1- keeps that cheap: chars are dataset-level, so one
            * observation carries the whole declaration.
            preserve
            capture use in 1 using `"`dta'"', clear
            if (_rc==0) {
                local level  `"`: char _dta[datalib_level]'"'
                local keys   `"`: char _dta[datalib_keys]'"'
                local parent `"`: char _dta[datalib_parent]'"'
                local pkeys  `"`: char _dta[datalib_parentkeys]'"'
            }
            restore
            if ("`level'"!="" & "`keys'"!="") local src "char"
            else {
                local level ""
                local keys  ""
            }
        }
    }

    * ---- 3. the legacy hardcoded families ---------------------------------
    * Reproduces exactly what _dtlb_load's three duplicated if-blocks declared
    * for HLT and DTZ, so an archive predating module_schema: keeps working.
    * Since v1.14.0 an undeclared HLT or IPUMS ADAPTATION does not reach these
    * keys: _dtlb_load joins it on the collection registry, whose keys carry
    * cluster_id. They remain for masters and unregistered collections.
    if ("`level'"=="") {
        if ("`m'"=="household") {
            local level "household"
            local keys  "svy_id household_id"
            local src   "legacy"
        }
        else if (inlist("`m'","hhmembers","adult","children")) {
            local level  "person"
            local keys   "svy_id household_id line_number"
            local parent "household"
            local pkeys  "svy_id household_id"
            local src    "legacy"
        }
    }

    return local level      "`level'"
    return local keys       "`keys'"
    return local parent     "`parent'"
    return local parentkeys "`pkeys'"
    return local source     "`src'"
end


* --- the collection registry: locate and read collections.yml -----------------
* Called only by _dtlb_modspec above (so it is always loaded with it).
capture program drop _dtlb_modspec_registry
program define _dtlb_modspec_registry, rclass
    version 15
    syntax , COLLection(string)

    local want = upper(trim(`"`collection'"'))

    * ---- locate: beside this .ado first, the adopath last -----------------
    local f ""
    capture findfile _dtlb_modspec.ado
    if (_rc==0) {
        local here = subinstr(`"`r(fn)'"', "\", "/", .)
        * a source tree: stata/src/_/ -> stata/src/registry/
        local cut = strrpos(`"`here'"', "/stata/src/_/")
        if (`cut' > 0) {
            local cand = substr(`"`here'"', 1, `cut' - 1) + "/stata/src/registry/collections.yml"
            capture confirm file `"`cand'"'
            if (_rc==0) local f `"`cand'"'
        }
        * an installed tree: <dir>/_/_dtlb_modspec.ado -> <dir>/c/collections.yml
        if (`"`f'"'=="") {
            local cut = strrpos(lower(`"`here'"'), "/_/_dtlb_modspec.ado")
            if (`cut' > 0) {
                local cand = substr(`"`here'"', 1, `cut' - 1) + "/c/collections.yml"
                capture confirm file `"`cand'"'
                if (_rc==0) local f `"`cand'"'
            }
        }
    }
    if (`"`f'"'=="") {
        capture findfile collections.yml
        if (_rc==0) local f = subinstr(`"`r(fn)'"', "\", "/", .)
    }
    if (`"`f'"'=="") {
        display as error `"{p}The collection registry {bf:collections.yml} was not found. datalib ships it (datalib.pkg, {bf:F stata/src/registry/collections.yml}); reinstall the package. Without it an undeclared {bf:`want'} adaptation cannot be joined on its registry keys, and falling back to other keys would load a different dataset silently.{p_end}"'
        exit 601
    }

    * ---- read ---------------------------------------------------------------
    * Indentation carries the structure: 0 top-level keys, 2 a collection,
    * 4 its keys_hh / keys_person / modules, 6 a module, 8 the module's fields.
    * Comments run from # to the end of the line; lists are flow sequences.
    tempname fh
    capture file close `fh'
    file open `fh' using `"`f'"', read text

    local incoll 0
    local found  0
    local inmods 0
    local cur    ""
    local cv     ""
    local mods   ""
    local khh    ""
    local kpe    ""
    local kbi    ""
    local dflt   ""
    local rctr   ""
    file read `fh' line
    while (r(eof)==0) {
        local raw = subinstr(`"`macval(line)'"', char(13), "", .)
        local hp = strpos(`"`raw'"', "#")
        if (`hp' > 0) local raw = substr(`"`raw'"', 1, `hp' - 1)
        local t = trim(`"`raw'"')
        if (`"`t'"'!="") {
            local ind = length(`"`raw'"') - length(ltrim(`"`raw'"'))
            if (`ind'==0) {
                local incoll = (`"`t'"'=="collections:")
                local found 0
                local inmods 0
                if (regexm(`"`t'"', "^contract_version:[ ]*([0-9]+)")) local cv = regexs(1)
            }
            else if (`incoll' & `ind'==2) {
                local found 0
                local inmods 0
                local cur ""
                if (regexm(`"`t'"', "^([A-Za-z0-9_]+):$")) {
                    if (upper(regexs(1))=="`want'") local found 1
                }
            }
            else if (`found' & `ind'==4) {
                local inmods 0
                if (regexm(`"`t'"', "^([A-Za-z_]+):[ ]*(.*)$")) {
                    local k = regexs(1)
                    local v = regexs(2)
                    local v = subinstr(subinstr(subinstr(`"`v'"', "[", "", .), "]", "", .), ",", " ", .)
                    local v = itrim(trim(`"`v'"'))
                    if ("`k'"=="keys_hh")              local khh  `"`v'"'
                    else if ("`k'"=="keys_person")     local kpe  `"`v'"'
                    else if ("`k'"=="keys_birth")      local kbi  `"`v'"'
                    else if ("`k'"=="default_modules") local dflt = lower(`"`v'"')
                    else if ("`k'"=="record_counters") local rctr `"`v'"'
                    else if ("`k'"=="modules")         local inmods 1
                }
            }
            else if (`found' & `inmods' & `ind'==6) {
                local cur ""
                if (regexm(`"`t'"', "^([A-Za-z0-9_]+):$")) {
                    local cur = lower(regexs(1))
                    local mods `"`mods' `cur'"'
                }
            }
            else if (`found' & `inmods' & `ind'==8 & "`cur'"!="") {
                if (regexm(`"`t'"', "^level:[ ]*([A-Za-z_]+)"))      local lvl_`cur' = regexs(1)
                if (regexm(`"`t'"', "^linevar:[ ]*([A-Za-z0-9_]+)")) local lv_`cur'  = regexs(1)
            }
        }
        file read `fh' line
    }
    file close `fh'
    local mods = trim(`"`mods'"')

    * ---- check what was read, so a damaged file says so -------------------
    if ("`cv'"!="2") {
        display as error `"{p}The collection registry `f' declares contract_version `cv'; this datalib implements contract version 2.{p_end}"'
        exit 198
    }
    local registered = (`"`mods'"'!="")
    local hm ""
    local pm ""
    local bm ""
    if (`registered') {
        if ("`khh'"=="" | "`kpe'"=="") {
            display as error `"{p}The collection registry `f' gives {bf:`want'} no keys_hh or no keys_person.{p_end}"'
            exit 198
        }
        foreach m of local mods {
            if ("`lvl_`m''"=="hh")          local hm `"`hm' `m'"'
            else if ("`lvl_`m''"=="person") local pm `"`pm' `m'"'
            else if ("`lvl_`m''"=="birth")  local bm `"`bm' `m'"'
            else {
                display as error `"{p}The collection registry `f' gives module {bf:`m'} of {bf:`want'} the level "`lvl_`m''"; expected hh, person or birth.{p_end}"'
                exit 198
            }
        }
        if ("`bm'"!="" & "`kbi'"=="") {
            display as error `"{p}The collection registry `f' gives {bf:`want'} birth-level modules ({bf:`=trim("`bm'")'}) but no keys_birth.{p_end}"'
            exit 198
        }
        * A default naming a module the collection does not ship would load
        * nothing for it and say nothing; a damaged file says so instead.
        local _bad : list dflt - mods
        if ("`_bad'"!="") {
            display as error `"{p}The collection registry `f' lists {bf:`_bad'} in default_modules of {bf:`want'}, which ships {bf:`mods'}.{p_end}"'
            exit 198
        }
        if ("`dflt'"=="") local dflt "`mods'"
    }

    return local registry         `"`f'"'
    return local contract_version "`cv'"
    return local collection       "`want'"
    return local registered       "`registered'"
    if (`registered') {
        return local modules        "`mods'"
        return local hh_modules     = trim("`hm'")
        return local person_modules = trim("`pm'")
        return local birth_modules  = trim("`bm'")
        return local keys_hh        "`khh'"
        return local keys_person    "`kpe'"
        return local keys_birth     "`kbi'"
        return local default_modules = itrim(trim("`dflt'"))
        return local record_counters "`rctr'"
        foreach m of local mods {
            return local level_`m' "`lvl_`m''"
            if ("`lv_`m''"!="") return local linevar_`m' "`lv_`m''"
        }
    }
end
