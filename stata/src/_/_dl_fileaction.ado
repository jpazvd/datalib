*******************************************************
** _dl_fileaction
* Joao Pedro Azevedo and Minh Cong Nguyen
*! v1.16.3  11Dec2026   section listings link each file's provenance sidecar
*******************************************************
* Given a file path, decide what CLICKING it should do, and return the command that does
* it. Used by -datalib_explorer- to turn file names into working hyperlinks, and -- with
* section() -- to print the one file listing every section view shares (see the end of
* this file).
*
* WHY A LINK NEEDS AN ACTION AT ALL
*
* A hyperlink that merely looks like one is worse than plain text: it invites a click and
* then does nothing. So the action is chosen from what Stata can actually do with the
* file, and where Stata can do nothing the OS is asked instead.
*
* The buckets come from the real archive rather than from taste. Across the 55,703 files
* in Z:/_inventory the distribution is:
*
*   dta       31.5%   Stata's own format          -> describe using
*   text      ~22%    dct frq frw map as var ivd  -> view
*                     sps csv do txt log ...
*   opaque    ~36%    sav zip doc xls pdf         -> hand to the OS
*                     sas7bdat xlsx docx dat ...
*
* .dat IS TEXT AND STILL GOES TO THE OS (1.16.2). The IPUMS MICS extracts in Data/dat are
* fixed-width .dat files of hundreds of megabytes, and -view- reads the whole file before
* it shows a line: a click froze Stata. The OS opener is the owner's choice for them.
*
* -describe using- rather than -use-, deliberately. Clicking a name in a file browser
* should not silently replace the data in memory; -describe using- answers "what is in
* this?" which is the question someone exploring an archive is actually asking. Loading it
* is then one command away, and theirs to type.
*
* THE SHELL GUARD, AND WHY IT IS NARROWER THAN IT LOOKS
*
* The OS bucket builds a -shell- command around a path that came from the filesystem, so
* the first draft refused any name containing a quote, ampersand, pipe, angle bracket,
* caret, percent or backtick. Measured against the real archive that cost 406 of 55,703
* files -- 0.73%, almost all of them ampersands -- so it was worth checking whether the
* fear was justified. It was not: cmd treats those characters as syntax only OUTSIDE
* quotes, and the path is quoted. Probed rather than assumed, by echoing each through cmd
* and reading it back:
*
*   Health & Nutrition.xlsx   -> intact
*   50%25 sample.dta          -> intact
*   a^b.pdf                   -> intact
*
* So only a double quote is refused, because that is what would actually break the
* quoting -- and Windows forbids it in filenames anyway, leaving this a guard for POSIX.
* Refusing to link is the safe failure: the file is still named, just not clickable.
*
* The one residual case is a name containing a PAIR of percent signs around a real
* environment variable ("%TEMP% notes.pdf"), which cmd would expand. The consequence is a
* click that fails to open rather than one that opens the wrong thing, so it is left alone
* rather than paid for with a guard that would also reject "50% / 75% sample".
*
* RETURNS
*   r(action)  the command a click should run, or "" when it must not be linked
*   r(kind)    describe | view | open | none
*   r(ext)     lowercased extension of the BASENAME, no dot ("" when there is none)
*
* LISTING MODE: _dl_fileaction "<dir>", section(<label>) names(<names>)
*                 [sidecars(<names>) maxshow(#)]
*   prints the listing of <names>, which are files in <dir>, and returns r(n), r(shown)
*   and r(linked). sidecars() names the <file>.provenance.json files of <dir>; a listed
*   file that has one gets a [provenance] link after it. See _dl_filelist below.
*******************************************************

capture program drop _dl_fileaction
program define _dl_fileaction, rclass

    version 15

    gettoken fp 0 : 0
    syntax [, FOLDer SECtion(string) NAMes(string asis) SIDEcars(string asis) ///
        MAXshow(integer 50)]

    * LISTING MODE. A section listing is not a file action, but it lives here
    * because net install takes at most 100 files and datalib.pkg is at that
    * ceiling: a helper of its own would need a slot there is not. Reached
    * through this program, -_dl_filelist- autoloads with the file.
    if (`"`section'"'!="") {
        _dl_filelist `"`fp'"', section(`"`section'"') names(`names') ///
            sidecars(`sidecars') maxshow(`maxshow')
        return add
        exit
    }

    * A FOLDER IS NOT A FILE WITHOUT AN EXTENSION. Everything below decides
    * what to do with a file by looking at its extension, and treats an
    * extensionless one as text to view -- correct for this archive, where the
    * 17 such files are fixed-width extracts, and wrong for a directory, which
    * -view- cannot show at all.
    *
    * The caller knows which it has; the extension cannot tell it. So folder
    * says so, and takes the OS-opener branch directly, with the same quoting
    * rules the file path uses -- which is the reason to ask here rather than
    * write a second platform branch somewhere else.
    if ("`folder'"!="") {
        if ("`c(os)'"=="Windows") {
            if (strpos(`"`fp'"', char(34)) > 0) {
                return local kind "none"
                return local action ""
                exit
            }
            return local kind "open"
            return local action `"shell start "" "`fp'""'
            exit
        }
        if (strpos(`"`fp'"', char(39)) > 0) {
            return local kind "none"
            return local action ""
            exit
        }
        local opener = cond("`c(os)'"=="MacOSX", "open", "xdg-open")
        return local kind "open"
        return local action `"shell `opener' '`fp''"'
        exit
    }

    * Extension of the BASENAME, not of the whole path: a folder with a dot in its name
    * -- "2016 v1.2 release/NACIA75" -- would otherwise yield an extension of "2 release/
    * NACIA75" and be misclassified.
    local base `"`fp'"'
    local sl = strrpos(`"`base'"', "/")
    if (`sl' > 0) local base = substr(`"`base'"', `sl' + 1, .)
    local sl = strrpos(`"`base'"', "\")
    if (`sl' > 0) local base = substr(`"`base'"', `sl' + 1, .)

    local e ""
    if (strpos(`"`base'"', ".") > 0) {
        local e = lower(substr(`"`base'"', strrpos(`"`base'"', ".") + 1, .))
    }
    * Returned HERE, before any branch, because two of the branches below end
    * in -exit- and a return written after them would never be reached.
    return local ext "`e'"

    * Text formats Stata's viewer can show usefully. The unobvious ones are the DHS and
    * SPSS metadata companions that make up a fifth of the archive: dct frq frw map as var
    * ivd sts inf are all plain text, and being able to read them next to the .dta they
    * describe is most of the point of linking at all.
    * dat is NOT here: see the header -- a large .dat froze Stata in -view-.
    local viewext "txt csv tsv dct frq frw map as var ivd sts inf sps sas do ado mata log md json yml yaml xml html htm asc raw sthlp lst nfo"

    * No extension goes to the viewer DELIBERATELY, and is tested for first. It already
    * reached -view- before this branch existed, but only via a Stata quirk --
    * `:list "" in x' is TRUE for any x -- so the behaviour was right by accident and would
    * have changed silently the day someone reordered the conditions. In this archive the
    * 17 extensionless files are text data (Spain's NACIA75 is a 34 MB fixed-width
    * extract), so the viewer is the correct guess, if a slow one for the larger ones.
    if ("`e'"=="") {
        return local kind "view"
        return local action `"view `"`fp'"'"'
    }
    else if ("`e'"=="dta") {
        return local kind "describe"
        return local action `"describe using `"`fp'"'"'
    }
    else if (`:list e in viewext') {
        return local kind "view"
        return local action `"view `"`fp'"'"'
    }
    else {
        * Anything Stata cannot read: ask the OS. Guarded, per the header --
        * but the guard is PER PLATFORM, because the header's evidence is not.
        *
        * The header probed cmd, where a quoted path makes & | > ^ % inert. That
        * is true, and it is only true of cmd. POSIX sh expands $ and backticks
        * INSIDE double quotes, so `shell open "$(id).csv"` runs id. A double
        * quote is the only dangerous character on Windows; on POSIX it is one
        * of several.
        *
        * So POSIX gets single quotes, which suppress every expansion, and the
        * only character that can break out of them is a single quote itself.
        * Windows keeps double quotes, since cmd has no single-quote semantics.
        *
        * EACH REFUSAL ENDS IN -exit-. Until 1.16.2 neither did: the refusal set
        * kind "none" and an empty action, and control ran on into the lines
        * below, which overwrote both with the opener. So on POSIX a name
        * holding a single quote still came back as `shell xdg-open '...'' --
        * the one string the guard exists to refuse, and a shell injection on
        * click. The guard was right and was never the last word.
        if ("`c(os)'"=="Windows") {
            if (strpos(`"`fp'"', char(34)) > 0) {
                return local kind "none"
                return local action ""
                exit
            }
            * start needs an empty title argument first, or it treats a quoted path as the
            * window title and opens a console instead of the file.
            return local kind "open"
            return local action `"shell start "" "`fp'""'
        }
        else {
            if (strpos(`"`fp'"', char(39)) > 0) {
                return local kind "none"
                return local action ""
                exit
            }
            local opener = cond("`c(os)'"=="MacOSX", "open", "xdg-open")
            return local kind "open"
            return local action `"shell `opener' '`fp''"'
        }
    }
end


*===============================================================================
* _dl_filelist: the one listing of a section's files
*
* WHY ONE LISTING. Three views list a vintage's files -- -datalib files-, the
* section listing behind `datalib, ... doc|programs', and the DATA / DOC /
* PROGRAMS clicks of _foldernav -- and -datalib study- links its counts to the
* first. They had grown three styles: a bare count ("6 files in data", the
* report from Z: that started this); links that re-entered -datalib- with
* filename() and then tried to -save- an empty dataset (rc 111); a DATA link
* that ran -use, clear- over whatever was in memory. Every file a reader can
* see should now be one click away, and the click should do the same thing
* wherever the name is printed. So the loop is written once, here, and the
* click is whatever _dl_fileaction says for the file: describe using for .dta,
* the Viewer for text, the OS for the rest.
*
* THE 780-CHARACTER LINE. -display- stops interpreting SMCL once one line of
* source passes 825 characters and prints the rest literally (VIEW-60). A link
* repeats the full path twice, once in the action and once in the name, so a
* deep path on a share can pass it. Such a name is printed WITHOUT a link
* rather than as raw markup -- the same 780 margin datalib_list keeps.
*
* FIFTY NAMES, THEN A COUNT. A folder of 400 questionnaires is not read, it is
* scrolled past. All names stay in the callers' r(); only the screen stops.
*
* [provenance] AFTER A FILE THAT HAS A SIDECAR (1.16.3). The library keeps a
* <file>.provenance.json beside each file (00_documentation/provenance.md).
* Since 1.14.2 the listings drop them, so that every count is a count of
* files, which left the owner no way to reach them. They stay out of the
* names and the counts; a file whose sidecar is in sidecars() gets a second
* link, to the sidecar, opened as _dl_fileaction opens any .json: the Viewer,
* no shell, so no quoting guard is needed and none is skipped.
*  - The caller passes the sidecars from the folder listing it already holds
*    (it read them to drop them). Probing `<file>.provenance.json' per name
*    would cost one round trip to the share for every name shown.
*  - Matched exactly first, then without regard to case: the listings drop
*    sidecars case-insensitively, and on Windows README.TXT.PROVENANCE.JSON
*    is ReadMe.txt's. The link names the sidecar as stored.
*  - An orphan sidecar -- its file is not among the names -- gets no row: it
*    is not a file of the section, and a row would change the count.
*  - The link is dropped, never the file link, when it would break a row:
*    its command past 253 characters (a {stata} link prints as raw text at
*    254, measured; see datalib_vintages), the row past the 780 above, or the
*    visible row past c(linesize).
*
* The caller prints the "no folder" and "no files" messages, which differ by
* view; this is called only with names to show.
*===============================================================================
capture program drop _dl_filelist
program define _dl_filelist, rclass
    version 15
    gettoken dir 0 : 0
    syntax , SECtion(string) NAMes(string asis) [ SIDEcars(string asis) ///
        MAXshow(integer 50) ]

    local n : word count `names'
    return local n = `n'
    if (`n' == 0) exit

    * min(92, linesize - 2): 92 is the width -datalib study- and -nada study-
    * draw their rules at, and a narrower console must not wrap the rule.
    local W = min(92, c(linesize) - 2)
    local _s = cond(`n'==1, "file", "files")
    di as text "  " as result "`n'" as text " `_s' in " as result `"`section'"'
    di as text "  {hline `W'}"

    * The sidecars lowercased once, for the case-blind match below.
    local lsc ""
    foreach s of local sidecars {
        local _l = strlower(`"`s'"')
        local lsc `"`lsc' "`_l'""'
    }

    local i 0
    local nlinked 0
    foreach f of local names {
        local ++i
        if (`i' > `maxshow') continue, break
        _dl_fileaction `"`dir'/`f'"'
        local act `"`r(action)'"'
        local line `"  {stata `"`act'"':`f'}"'
        if (`"`act'"'=="") | (strlen(`"`line'"') > 780) {
            local line `"  `f'"'
        }
        else local ++nlinked
        if (`"`lsc'"'!="") {
            local p : list posof `"`f'.provenance.json"' in sidecars
            if (`p'==0) {
                local _k = strlower(`"`f'"') + ".provenance.json"
                local p : list posof `"`_k'"' in lsc
            }
            if (`p' > 0) {
                local sc : word `p' of `sidecars'
                _dl_fileaction `"`dir'/`sc'"'
                local pact `"`r(action)'"'
                local pline `"`line'  {stata `"`pact'"':[provenance]}"'
                * 2 + name + 2 + "[provenance]": what the reader sees.
                local vis = ustrlen(`"`f'"') + 16
                if (`"`pact'"'!="") & (strlen(`"`pact'"') <= 253) ///
                    & (strlen(`"`pline'"') <= 780) & (`vis' < c(linesize)) {
                    local line `"`pline'"'
                }
            }
        }
        di as text `"`line'"'
    }
    local shown = min(`n', `maxshow')
    if (`n' > `shown') di as text "  ... " as result "`=`n'-`shown''" as text " more"
    di as text "  {hline `W'}"

    return local shown = `shown'
    return local linked = `nlinked'
end
