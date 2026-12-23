*******************************************************
** _dl_lstree: the files of a folder and of its sub-folders
* Author: Joao Pedro Azevedo
*! v2.3.0  17Dec2026  new: Doc and Programs are listed with their sub-folders (#242)
*******************************************************
* Doc and Programs are not flat. The folder convention this package follows
* (internal/folder-convention-2014-source.md) files documents in
* Doc/Questionnaires, Doc/Reports and Doc/Technical, and allows sub-folders in
* each of them and in Programs; -datalib create- makes the three Doc folders by
* default. Every listing of these two sections read their top level only, so
* in a vintage laid out the standard way -datalib, doc-, -datalib files,
* section(doc)-, -datalib study- and -datalib vintages- said Doc held no files
* however many documents it held (#242). This is the one walk they share; R's
* dl_list_tree() and Python's catalog._tree_names() walk the same way.
*
* The Data sections do not use it: Data/Stata, Data/Original and the rest are
* flat by rule, and a sub-folder there is not part of the section.
*
* WHAT COMES BACK
*   r(files)       the files, as paths relative to the folder given, "/"
*                  between parts, each in double quotes so a name with spaces
*                  stays one word: "a.pdf" "Reports/b r.pdf"
*   r(sidecars)    the <file>.provenance.json sidecars, kept apart the same
*                  way. They are machinery, not files of the section, and the
*                  listing links each file to its own (_dl_filelist).
*   r(n)           how many files, sidecars not counted
*   r(dir_exists)  1 if the folder exists, else 0, with every list empty
*   r(capped)      1 if a branch went deeper than 20 levels and was not walked
*
* ORDER. A folder's own files first, in the order -: dir- gives them -- the
* order every listing used before, so a flat folder lists exactly as it did --
* then each sub-folder in turn, walked the same way. Names as stored
* (-respectcase-, #159). A folder whose name starts with "." is machinery,
* like a library's .datalib/, and is not walked; R's fs::dir_ls() and the
* Python walk skip it too.
*
* LINKS. -: dir ... dirs- lists a link to a folder -- a symbolic link, or a
* junction on Windows -- as a folder, and nothing here can tell the two apart,
* so a link is walked like the folder it points to. R's dl_list_tree() and
* Python's walk follow links too, so the three list the same files
* (measured on a junction, 17 Dec 2026).
*
* DEPTH. 20 levels, far beyond any document tree, so that a folder link that
* points back up its own branch cannot walk forever. A branch cut there is
* reported in r(capped), not dropped in silence.
*
* Recursion is through the program itself: each level returns its own r(),
* which the level above folds in before calling the next sub-folder.

capture program drop _dl_lstree
program define _dl_lstree, rclass
    version 15
    gettoken dir 0 : 0
    syntax [, PREfix(string) DEPth(integer 0)]

    local files ""
    local side ""
    local capped 0
    mata: st_local("_ok", strofreal(direxists(st_local("dir"))))
    if ("`_ok'"!="1") {
        return local files ""
        return local sidecars ""
        return local n = 0
        return local dir_exists "0"
        return local capped "0"
        exit
    }

    local fl : dir `"`dir'"' files "*", respectcase
    foreach f of local fl {
        if (strlower(substr(`"`f'"', -16, .))==".provenance.json") {
            local side `"`side' "`prefix'`f'""'
        }
        else local files `"`files' "`prefix'`f'""'
    }

    local dl : dir `"`dir'"' dirs "*", respectcase
    foreach d of local dl {
        if (substr(`"`d'"', 1, 1)==".") continue
        if (`depth' >= 20) {
            local capped 1
            continue
        }
        _dl_lstree `"`dir'/`d'"', prefix(`"`prefix'`d'/"') depth(`=`depth'+1')
        * Appended only when there is something: a blank run would be
        * harmless to -foreach- but shows in r(), and collapsing it after the
        * fact would also collapse a double space inside a name.
        if (`"`r(files)'"'!="")    local files `"`files' `r(files)'"'
        if (`"`r(sidecars)'"'!="") local side `"`side' `r(sidecars)'"'
        if ("`r(capped)'"=="1") local capped 1
    }

    local files = strtrim(`"`files'"')
    local side = strtrim(`"`side'"')
    * -: word count-, not wordcount(): the function splits on blanks and
    * ignores the quotes, so "final report.pdf" would count as two.
    local n : word count `files'
    return local files `"`files'"'
    return local sidecars `"`side'"'
    return local n = `n'
    return local dir_exists "1"
    return local capped "`capped'"
end
