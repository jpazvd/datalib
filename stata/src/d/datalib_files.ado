*******************************************************
* datalib_files: contract v1 file lister for a resolved vintage (pure r())
* Author: Joao Pedro Azevedo
*! Version: 2.3.0       Date: <2026-12-17>  doc and programs are listed with their sub-folders, as paths relative to the section (#242)
* Version: 1.16.3       Date: <2026-12-11>
* Sections: data (Data/Stata), data-original, data-r, data-other, data-dat,
* doc, programs. data-dat is Data/dat: original data a producer supplied as
* fixed-width files (IPUMS MICS), next to the zips in Data/Original.
* doc and programs include their sub-folders (Doc/Reports/x.pdf is listed as
* Reports/x.pdf); the data sections are flat by rule and list their top level.
*******************************************************

capture program drop datalib_files
program define datalib_files, rclass

    version 15

    syntax , country(string)              ///
        [                                 ///
            year(string)                  ///
            survey(string)                ///
            KINd(string)                  ///
            collection(string)            ///
            master_version(string)        ///
            adaptation_version(string)    ///
            SECtion(string)               ///
            pattern(string)               ///
            root(string)                  ///
            NOLIST                        ///
        ]

    quietly {
        if ("`section'"=="") local section "data"
        if ("`pattern'"=="") local pattern "*"

        datalib_resolve, country(`country') year(`year') survey(`survey') ///
            kind(`kind') collection(`collection') ///
            master_version(`master_version') adaptation_version(`adaptation_version') ///
            root("`root'")

        if ("`section'"=="data")               local dir "`r(data_stata)'"
        else if ("`section'"=="data-original") local dir "`r(data_original)'"
        else if ("`section'"=="data-r")        local dir "`r(data_r)'"
        else if ("`section'"=="data-other")    local dir "`r(data_other)'"
        else if ("`section'"=="data-dat")      local dir "`r(data_dat)'"
        else if ("`section'"=="doc")           local dir "`r(doc)'"
        else if ("`section'"=="programs")      local dir "`r(programs)'"
        else {
            di as err "section() must be data, data-original, data-r, data-other, data-dat, doc, or programs."
            exit 198
        }

        return add
        * a missing section directory is an empty listing, not an error
        * (contract: "zero rows when the section is empty or missing")
        mata: st_local("secok", strofreal(direxists(st_local("dir"))))
        * The names as stored (#159). Without -respectcase- Stata's -: dir-
        * returns every name lowercased on Windows, so r(files) disagreed with
        * R and Python and with the files' real names. -respectcase- also
        * makes the pattern case-sensitive on Windows, so the folder is listed
        * whole and pattern() is matched here, case-insensitively, as R and
        * Python match it. Elsewhere -respectcase- is ignored and names come
        * back as stored anyway.
        *
        * DOC AND PROGRAMS ARE TREES (#242). The folder convention files
        * documents in Doc/Questionnaires, Doc/Reports and Doc/Technical, which
        * -datalib create- makes, and allows sub-folders in Programs. Listed at
        * the top level only, a vintage laid out that way showed "doc exists
        * but holds no files". These two sections are walked by _dl_lstree,
        * which returns each file as a path relative to the section ("/"
        * between parts) and keeps the sidecars apart; R's datalib_files() and
        * Python's files() list them the same way. A flat folder lists exactly
        * as before. pattern() is matched on the file's own name, not on its
        * folders, so pattern(*.pdf) finds the PDFs at any depth.
        local flist ""
        local _pj ""
        if ("`secok'"=="1") {
            if inlist("`section'", "doc", "programs") {
                _dl_lstree `"`dir'"'
                local flist `"`r(files)'"'
                local _pj `"`r(sidecars)'"'
            }
            else local flist : dir "`dir'" files "*", respectcase
        }
        local _lpat = strlower(`"`pattern'"')
        local out ""
        foreach f of local flist {
            * Provenance sidecars (<file>.provenance.json) are machinery, not
            * files of the section: never listed, whatever pattern() says.
            * Case-insensitive, to match R and Python on any filesystem.
            * Kept aside BEFORE pattern() is applied: pattern(*.pdf) does not
            * match x.pdf.provenance.json, and the listing links each listed
            * file to its sidecar (1.16.3).
            if (strlower(substr(`"`f'"', -16, .))==".provenance.json") {
                local _pj `"`_pj' "`f'""'
                continue
            }
            local _b `"`f'"'
            local _sl = strrpos(`"`_b'"', "/")
            if (`_sl' > 0) local _b = substr(`"`_b'"', `_sl' + 1, .)
            if (!strmatch(strlower(`"`_b'"'), `"`_lpat'"')) continue
            local out `"`out' "`f'""'
        }
        return local files = trim(`"`out'"')
        * -: word count-, not wordcount(): the function splits on blanks and
        * ignores the quotes, so "final report.pdf" counted as two files.
        local _n : word count `out'
        return local n = `_n'
        return local dir "`dir'"
        return local section "`section'"
        * Additive: the only thing distinguishing "no R files here" from
        * "there is no R folder here". Already computed; was discarded.
        return local dir_exists "`secok'"

        * ------------------------------------------------------------------
        * SAY WHAT WAS FOUND -- internal/console_feedback_plan.md section 1.
        * `noi' escapes exactly ONE level of quietly (measured), so a caller
        * writing `quietly datalib <verb>' still gets silence and no option is
        * needed. NOT `as input': measured to be echoed even under -quietly-.
        * The action goes on its own line -- a long root wraps, and a pointer
        * appended to it loses its tail.
        * ------------------------------------------------------------------
        if ("`secok'"!="1") {
            noi di as text "  No " as result "`section'" ///
                as text " folder under this vintage."
        }
        else if (`_n' == 0) {
            noi di as text "  " as result "`section'" ///
                as text " exists but holds no files."
        }
        else if ("`nolist'"=="nolist") {
            local _s = cond(`_n'==1, "file", "files")
            noi di as text "  " as result "`_n'" as text " `_s' in " ///
                as result "`section'"
        }
        else {
            * THE FILES, NOT ONLY HOW MANY. "6 files in data" told a reader
            * there was something to open and gave no way to open it (Z:, 10
            * Dec 2026). The names are listed, each a click that does what
            * suits the file -- the listing every section view shares, in
            * _dl_fileaction. -nolist- keeps the count alone. r() is set
            * above and is not touched by the listing: a pending -return- of
            * this program survives the rclass call (measured). sidecars()
            * gives a listed file with a sidecar its [provenance] link.
            noi _dl_fileaction `"`dir'"', section("`section'") names(`out') ///
                sidecars(`_pj')
        }
    }

end
