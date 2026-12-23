*==============================================================================*
*! make_fixtures.do — (re)generate the synthetic conformance fixture library
*
* Builds tests/fixtures/library/: a tiny, committed datalib tree that every
* implementation (Stata, R, Python) runs the golden cases against.
* Regenerate only when the contract changes; fixture .dta files are committed
* binaries so all languages consume identical bytes.
*
* Tree:
*   ZWE/ZWE_2019_MICS/  v01_M (empty Data/Stata)  v02_M (household master file)
*                       v02_M_v01_A_HLT (4 modules)
*                       v02_M_v01_A_IPUMS (hh hl ch wm bh; see below)
*   KEN/KEN_2014_DHS/   v01_M + v01_M_v01_A_HLT (4 modules)
*   KEN/KEN_2022_MICS/  v01_M_v01_A_HLT (4 modules; vintage has NO Doc/ dir)
*   BRA/BRA_2015_PNAD/  v09_M + v10_M (master household files; v09 saved via
*                       saveold version(11), which emits dta format 115);
*                       v10_M also holds Doc/Reports/report.txt (with its
*                       sidecar) and Programs/clean/make.do (#242)
*     -> pins numeric latest (v10 > v09), latest-year (KEN -> 2022), master loads
*
* HLT synthetic data (3 households A=(c1,h1) B=(c1,h2) C=(c2,h1); C has no
* interviewed persons): household 3 rows / hhmembers 6 / adult 3 / children 2.
* windex5 includes a value 8 (pins the no-recode contract) and is value-labelled.
* hhmembers carries hh_line_number (registry linevar), populated.
*
* IPUMS synthetic data, named as the real IPUMS MICS deposits are (verified on
* BLR_2019_MICS and BGD_2019_MICS v04_A_IPUMS, 2026-12-10): households keyed
* sample cluster hhno -- A=(c1,h1) B=(c1,h2) C=(c2,h1), so hhno alone repeats
* across clusters -- and one line variable per module: hl lineno, ch linech
* (plus linemc, the mother's line: not a key), wm linewm, bh linewm linenobh.
*   hh 3 rows / hl 7 (A 1-3, B 1-2, C 1-2) / ch 2 (B2, C2) / wm 2 (A2, C1) /
*   bh 4 (two births for each woman in wm)
* THE SERIAL TRAP. serial = _n-1 in every file, as the IPUMS syntax sets it
* (a record counter, not an identifier). ch holds no child of household A and
* wm no woman of B, so joining on (sample serial) passes isid and pairs ch's B
* with hh's A, wm's C with hh's B. Each module carries its own <m>_ref =
* 100*cluster+hhno: after a correct join, every matched row has equal refs.
* (Note: -input- is not allowed inside programs, so rows are built with gen/cond.)
*==============================================================================*

version 15
clear all
set more off

* Run from the repo root or tests/fixtures — locate the library dir
capture confirm file "tests/fixtures/make_fixtures.do"
if !_rc     local LIB "tests/fixtures/library"
else        local LIB "library"

capture mkdir "`LIB'"

program define _fx_keep
    * git cannot track empty directories: drop a .gitkeep sentinel so the
    * committed fixture tree is identical on a fresh clone (CI!)
    args f
    tempname h
    capture file close `h'
    file open `h' using "`f'/.gitkeep", write replace
    file close `h'
end

program define _fx_dirs
    args base doc
    capture mkdir "`base'"
    capture mkdir "`base'/Data"
    foreach s in Original Stata R Other {
        capture mkdir "`base'/Data/`s'"
        _fx_keep "`base'/Data/`s'"
    }
    if ("`doc'"!="nodoc") {
        capture mkdir "`base'/Doc"
        _fx_keep "`base'/Doc"
    }
    capture mkdir "`base'/Programs"
    _fx_keep "`base'/Programs"
end

program define _fx_household
    args svy stem out old
    clear
    set obs 3
    gen str12 svy_id     = "`svy'"
    gen cluster_id       = cond(_n<=2, 1, 2)
    gen household_id     = cond(_n==2, 2, 1)
    gen line_number      = 1
    gen windex5          = cond(_n==1, 1, cond(_n==2, 8, 3))
    gen hh_size          = cond(_n==1, 3, cond(_n==2, 2, 1))
    gen str3 source      = "TST"
    label define wq5 1 "poorest" 3 "middle" 5 "richest" 8 "dk", replace
    label values windex5 wq5
    if ("`old'"=="old") saveold "`out'/`stem'_household.dta", version(11) replace
    else                save    "`out'/`stem'_household.dta", replace
end

program define _fx_hhmembers
    args svy stem out
    clear
    set obs 6
    gen str12 svy_id     = "`svy'"
    gen cluster_id       = cond(_n<=5, 1, 2)
    gen household_id     = cond(_n<=3, 1, cond(_n<=5, 2, 1))
    gen hh_line_number   = cond(_n<=3, _n, cond(_n<=5, _n-3, 1))
    gen sex              = cond(mod(_n,2)==1, 1, 2)
    gen str3 source      = "TST"
    save "`out'/`stem'_hhmembers.dta", replace
end

program define _fx_adult
    args svy stem out
    clear
    set obs 3
    gen str12 svy_id     = "`svy'"
    gen cluster_id       = 1
    gen household_id     = cond(_n<=2, 1, 2)
    gen line_number      = cond(_n==1, 1, cond(_n==2, 2, 1))
    gen age_in_years     = cond(_n==1, 34, cond(_n==2, 31, 46))
    gen str3 source      = "TST"
    save "`out'/`stem'_adult.dta", replace
end

program define _fx_children
    args svy stem out
    clear
    set obs 2
    gen str12 svy_id     = "`svy'"
    gen cluster_id       = 1
    gen household_id     = cond(_n==1, 1, 2)
    gen line_number      = cond(_n==1, 3, 2)
    gen child_age_years  = cond(_n==1, 4, 2)
    gen str3 source      = "TST"
    save "`out'/`stem'_children.dta", replace
end

program define _fx_hlt
    args svy stem out
    _fx_household "`svy'" "`stem'" "`out'"
    _fx_hhmembers "`svy'" "`stem'" "`out'"
    _fx_adult     "`svy'" "`stem'" "`out'"
    _fx_children  "`svy'" "`stem'" "`out'"
end

program define _fx_ipums_ids
    * sample cluster hhno serial <m>_ref for the rows in memory; serial is
    * the record counter the IPUMS syntax writes (_n-1 in each file)
    args m
    gen int sample = 7161
    label define sample_lbl 7161 "Zimbabwe 2019 (synthetic)", replace
    label values sample sample_lbl
    gen int cluster = cond(hh=="C", 2, 1)
    gen int hhno    = cond(hh=="B", 2, 1)
    gen long serial = _n - 1
    gen int `m'_ref = 100*cluster + hhno
    drop hh
    order sample cluster hhno serial
end

program define _fx_ipums_hh
    args stem out
    clear
    set obs 3
    gen str1 hh = cond(_n==1, "A", cond(_n==2, "B", "C"))
    _fx_ipums_ids hh
    gen byte hh_size = cond(_n==1, 3, 2)
    save "`out'/`stem'_hh.dta", replace
end

program define _fx_ipums_hl
    args stem out
    clear
    set obs 7
    gen str1 hh = cond(_n<=3, "A", cond(_n<=5, "B", "C"))
    gen byte lineno = cond(_n<=3, _n, cond(_n<=5, _n-3, _n-5))
    _fx_ipums_ids hl
    gen byte age = cond(lineno==1, 40, cond(lineno==2, 30, 3))
    order sample cluster hhno lineno
    save "`out'/`stem'_hl.dta", replace
end

program define _fx_ipums_ch
    args stem out
    clear
    set obs 2
    gen str1 hh = cond(_n==1, "B", "C")
    gen byte linech = 2
    gen byte linemc = 1
    _fx_ipums_ids ch
    gen byte child_age = cond(_n==1, 2, 4)
    order sample cluster hhno linech linemc
    save "`out'/`stem'_ch.dta", replace
end

program define _fx_ipums_wm
    args stem out
    clear
    set obs 2
    gen str1 hh = cond(_n==1, "A", "C")
    gen byte linewm = cond(_n==1, 2, 1)
    _fx_ipums_ids wm
    gen byte age_in_years = cond(_n==1, 29, 41)
    order sample cluster hhno linewm
    save "`out'/`stem'_wm.dta", replace
end

program define _fx_ipums_bh
    args stem out
    clear
    set obs 4
    gen str1 hh = cond(_n<=2, "A", "C")
    gen byte linewm   = cond(_n<=2, 2, 1)
    gen byte linenobh = cond(mod(_n,2)==1, 1, 2)
    _fx_ipums_ids bh
    gen byte birth_order = linenobh
    order sample cluster hhno linewm linenobh
    save "`out'/`stem'_bh.dta", replace
end

program define _fx_ipums
    args stem out
    foreach m in hh hl ch wm bh {
        _fx_ipums_`m' "`stem'" "`out'"
    }
end

* ---------------- ZWE 2019 MICS ----------------
capture mkdir "`LIB'/ZWE"
capture mkdir "`LIB'/ZWE/ZWE_2019_MICS"
_fx_dirs "`LIB'/ZWE/ZWE_2019_MICS/ZWE_2019_MICS_v01_M"
_fx_dirs "`LIB'/ZWE/ZWE_2019_MICS/ZWE_2019_MICS_v02_M"
_fx_household "ZWE2019MICS" "ZWE_2019_MICS_v02_M" "`LIB'/ZWE/ZWE_2019_MICS/ZWE_2019_MICS_v02_M/Data/Stata"
_fx_dirs "`LIB'/ZWE/ZWE_2019_MICS/ZWE_2019_MICS_v02_M_v01_A_HLT"
_fx_hlt "ZWE2019MICS" "ZWE_2019_MICS_v02_M_v01_A_HLT" "`LIB'/ZWE/ZWE_2019_MICS/ZWE_2019_MICS_v02_M_v01_A_HLT/Data/Stata"
_fx_dirs "`LIB'/ZWE/ZWE_2019_MICS/ZWE_2019_MICS_v02_M_v01_A_IPUMS"
_fx_ipums "ZWE_2019_MICS_v02_M_v01_A_IPUMS" "`LIB'/ZWE/ZWE_2019_MICS/ZWE_2019_MICS_v02_M_v01_A_IPUMS/Data/Stata"

* ---------------- KEN 2014 DHS + 2022 MICS ----------------
capture mkdir "`LIB'/KEN"
capture mkdir "`LIB'/KEN/KEN_2014_DHS"
_fx_dirs "`LIB'/KEN/KEN_2014_DHS/KEN_2014_DHS_v01_M"
_fx_dirs "`LIB'/KEN/KEN_2014_DHS/KEN_2014_DHS_v01_M_v01_A_HLT"
_fx_hlt "KEN2014DHS" "KEN_2014_DHS_v01_M_v01_A_HLT" "`LIB'/KEN/KEN_2014_DHS/KEN_2014_DHS_v01_M_v01_A_HLT/Data/Stata"
capture mkdir "`LIB'/KEN/KEN_2022_MICS"
_fx_dirs "`LIB'/KEN/KEN_2022_MICS/KEN_2022_MICS_v01_M"
_fx_dirs "`LIB'/KEN/KEN_2022_MICS/KEN_2022_MICS_v01_M_v01_A_HLT" nodoc
_fx_hlt "KEN2022MICS" "KEN_2022_MICS_v01_M_v01_A_HLT" "`LIB'/KEN/KEN_2022_MICS/KEN_2022_MICS_v01_M_v01_A_HLT/Data/Stata"

* ---------------- BRA 2015 PNAD (v09 + v10 masters) ----------------
capture mkdir "`LIB'/BRA"
capture mkdir "`LIB'/BRA/BRA_2015_PNAD"
_fx_dirs "`LIB'/BRA/BRA_2015_PNAD/BRA_2015_PNAD_v09_M"
_fx_household "BRA2015PNAD" "BRA_2015_PNAD_v09_M" "`LIB'/BRA/BRA_2015_PNAD/BRA_2015_PNAD_v09_M/Data/Stata" old
_fx_dirs "`LIB'/BRA/BRA_2015_PNAD/BRA_2015_PNAD_v10_M"
_fx_household "BRA2015PNAD" "BRA_2015_PNAD_v10_M" "`LIB'/BRA/BRA_2015_PNAD/BRA_2015_PNAD_v10_M/Data/Stata"

* DOC AND PROGRAMS WITH SUB-FOLDERS (#242). The folder convention files
* documents in Doc/Questionnaires, Doc/Reports and Doc/Technical, so the shared
* files cases (tests/cases_files.csv f06-f09) pin a file one folder down --
* listed as Reports/report.txt, its sidecar never listed -- and a program in
* Programs/clean. Line ends are _char(10), not _n: in a text-mode -file
* write- _n is CR LF on Windows (measured), and these bytes must be the same
* on every machine and for every language.
local _v "`LIB'/BRA/BRA_2015_PNAD/BRA_2015_PNAD_v10_M"
capture mkdir "`_v'/Doc/Reports"
capture mkdir "`_v'/Programs/clean"
tempname h
file open `h' using "`_v'/Doc/Reports/report.txt", write text replace
file write `h' "qa fixture (#242): a document one folder down in Doc" _char(10)
file close `h'
file open `h' using "`_v'/Programs/clean/make.do", write text replace
file write `h' "* qa fixture (#242): a program one folder down in Programs" _char(10)
file close `h'
file open `h' using "`_v'/Doc/Reports/report.txt.provenance.json", write text replace
file write `h' "{" _char(10)
file write `h' `"  "schema": "datalib-provenance/1","' _char(10)
file write `h' `"  "path": "BRA/BRA_2015_PNAD/BRA_2015_PNAD_v10_M/Doc/Reports/report.txt","' _char(10)
file write `h' `"  "format": "txt","' _char(10)
file write `h' `"  "integrity": {"status": "verified"},"' _char(10)
file write `h' `"  "note": "qa fixture (#242): a sidecar one folder down, which datalib must never list or count""' _char(10)
file write `h' "}" _char(10)
file close `h'

di as result "Fixture library (re)generated under `LIB'."
