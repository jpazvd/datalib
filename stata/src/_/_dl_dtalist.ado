*! v2.3.0 17Dec2026  the .dta files a vintage holds, said when a load finds nothing to open (#245)
*******************************************************************************
* _dl_dtalist -- what Data/Stata holds, after a load found nothing to open
*
*   _dl_dtalist , dir(string) stem(string)
*
* Prints, as errors, the lines that end every "nothing to open" of the
* loader (#245), after the caller's own line saying what was looked for:
*
*   It holds 3 .dta files: AFHR70FL.DTA, XAA_2015_XHS_v01_M_hh.dta, notes.dta.
*   To open a file not named XAA_2015_XHS_v01_M_<module>.dta, give its name: filename(AFHR70FL.DTA) data
*
* or, for a folder with none, "It holds no .dta files." The second line is
* there only when a file is neither <stem>.dta nor <stem>_<anything>.dta,
* which no module() opens.
*
* Returns
*   r(n)        how many .dta files the folder holds
*   r(listing)  the first sentence
*   r(hint)     the second, or empty
*   r(file)     the file the hint names, or empty
*
* ONE WORDING IN ALL THREE LEGS: dl_dta_listing() in R/R/load_engine.R and
* _dta_listing() in python/datalib/load.py build the same sentences. Only the
* call in the hint is each language's own: filename(F) data here, filename =
* "F" in R, filename="F" in Python.
*
* WHICH FILES. Every file whose name ends in .dta, in any case: AFHR70FL.DTA
* is one. -: dir ... files "*.dta", respectcase- leaves that file out on
* Windows (measured 17 Dec 2026), so every file is read and the extension
* tested here. -respectcase- keeps the names as they are on disk, which is
* what filename() has to be given on Linux and macOS. Names that start with
* "." are left out, as R lists none.
*
* ORDER. Byte order (-: list sort-), which is also Python's sorted() and R's
* sort(method = "radix"), so the three name the same ten files. Upper case
* sorts before lower case.
*
* AT MOST TEN are named, then "and N more". The hint names the first file in
* that order that no module() opens, whether or not it is among the ten.
*******************************************************************************
program define _dl_dtalist, rclass
    version 15
    syntax , DIR(string) STEM(string)

    local fl ""
    capture local fl : dir `"`dir'"' files "*", respectcase
    local dtas ""
    foreach f of local fl {
        if (substr(`"`f'"', 1, 1)==".") continue
        if (lower(substr(`"`f'"', -4, .))!=".dta") continue
        local dtas `"`dtas' `"`f'"'"'
    }
    local dtas : list sort dtas
    local n : list sizeof dtas

    local lstem = lower(`"`stem'"')
    local shown ""
    local file ""
    local i 0
    foreach f of local dtas {
        local ++i
        if (`i'==1)       local shown `"`f'"'
        else if (`i'<=10) local shown `"`shown', `f'"'
        if (`"`file'"'=="") {
            local lf = lower(`"`f'"')
            if (`"`lf'"'!=`"`lstem'.dta"') & (substr(`"`lf'"', 1, length(`"`lstem'_"'))!=`"`lstem'_"') {
                local file `"`f'"'
            }
        }
    }

    if (`n'==0) local listing "It holds no .dta files."
    else {
        local s "files"
        if (`n'==1) local s "file"
        local more ""
        if (`n'>10) local more ", and `=`n'-10' more"
        local listing `"It holds `n' .dta `s': `shown'`more'."'
    }
    local hint ""
    if (`"`file'"'!="") {
        local hint `"To open a file not named `stem'_<module>.dta, give its name: filename(`file') data"'
    }

    noisily di as err `"{p}`listing'{p_end}"'
    if (`"`hint'"'!="") noisily di as err `"{p}`hint'{p_end}"'

    return scalar n = `n'
    return local listing `"`listing'"'
    return local hint `"`hint'"'
    return local file `"`file'"'
end
