*******************************************************
** __dtlb_regname
* Joao Pedro Azevedo
*! Version: 1.13.1      Date: <2026-09-02>
*******************************************************
* Resolve a code to its name from the shipped registries. Country codes,
* harmonization (collection) codes, and survey codes conditioned by country.
*
* DOUBLE UNDERSCORE, deliberately, and for the reason __dtlb_showrows carries
* one. The single-underscore layer is documented as "stable utilities user code
* may call"; this is an enrichment detail whose shape will move as the
* registries gain a third file and more fields. Promising stability here would
* be a promise made to be broken.
*
* ENRICH, NEVER GATE. An unknown code is not an error and never will be: it
* returns an empty name and the caller prints the code. The registries make a
* display friendlier; they do not decide what exists. That job belongs to the
* folder grammar and to _dtlb_ctrycheck / _dtlb_adaptcheck, which read the tree.
* A registry that could refuse a code would make adding a country an edit to
* this package rather than a folder on disk, which is the opposite of the point.
*
* HAND-PARSED, NOT yaml_read. The registries are YAML, and yaml became an
* OPTIONAL dependency when the package hit Stata's 100-file net install ceiling
* (see config/surface.yml, not_shipped_dirs). A resolver that needed it would
* work on some installs and not others, silently. _dtlb_modspec already sets
* this precedent: it hand-parses datalib.yaml's module_schema for the same
* reason, and says so.
*
* The parse is deliberately narrow rather than general. These files have one
* shape --
*
*     ARG:
*       name: Argentina
*       iso2: AR
*
* -- a key at column 1 ending in a colon, then indented `field: value' lines.
* Only `name:' is read. A general YAML parser is the wrong tool here: it would
* be more code, more failure modes, and would still only be asked this one
* question.
*
* CACHED PER SESSION, AND INVALIDATED BY SIZE. A lookup happens once per
* displayed row, and re-reading a file per row would make a 200-row search do
* 200 file opens. The table is built on first use and kept in a global.
*
* A PURE SESSION CACHE WAS A TRAP, and it caught the author on 2026-08-20:
* `net install datalib, replace' updated countries.yaml from 24 entries to 222,
* the file on disk was the new one, and `datalib countries' went on printing
* names for exactly the old 24 because the table had been built earlier in the
* same session. Nothing was wrong except that the answer was stale, which is
* the hardest kind of wrong to notice.
*
* So the resolved PATH and the file's SIZE are cached beside the table, and a
* size that no longer matches rebuilds it. That is one stat per call rather
* than per row -- findfile, the expensive part, still runs only on a rebuild.
* Size rather than a hash because this is a staleness hint, not a security
* boundary: an edit that changes no bytes at all is not one this needs to
* catch, and -__dtlb_regname, reset- remains for anything that does.
*
* SYNTAX
*   __dtlb_regname, kind(country|harmonization|survey) code(string) ///
*                  [ country(string) reset ]
*
* RETURNS
*   r(name)   the name, or "" when the code is not registered
*   r(found)  1 or 0, so a caller can tell "no name" from "empty name"
*
*   For kind(country), three more fields the registry already carried and
*   nothing exposed -- `datalib list' filters on them:
*   r(region)         World Bank region (EAP, ECA, LAC, MNA, NAR, SAR, SSA, WLD)
*   r(income_level)   WB classification (LIC, LMC, UMC, HIC, NCL)
*   r(unicef_region)  UNICEF region (LACRO, ECARO, MENARO, EAPRO, ESARO, ...)
*
*   All empty when the code is unregistered or the field is absent, which is
*   the same "enrich, never gate" contract r(name) has always had.
*
*   NOT lending category (IDA/IBRD/Blend). countries.yaml does not carry it,
*   and inventing it from income_level would be wrong -- the two classify
*   different things and disagree for a good number of countries.
*******************************************************

capture program drop __dtlb_regname
program define __dtlb_regname, rclass

    version 15

    syntax , [ KINd(string) CODe(string) country(string) reset ]

    * -reset- is for tests: the cache is per session, and a test that writes a
    * registry then reads it back would otherwise see the table built before it
    * wrote.
    if ("`reset'"!="") {
        foreach k in country harmonization survey {
            global dtlb_reg_`k' ""
            global dtlb_reg_`k'_built ""
            global dtlb_reg_`k'_path ""
            global dtlb_reg_`k'_size ""
        }
        if ("`kind'"=="") exit
    }

    if ("`kind'"=="") {
        di as err "{p}__dtlb_regname: kind() is required.{p_end}"
        exit 198
    }
    local kind = lower(trim("`kind'"))
    if !inlist("`kind'","country","harmonization","survey") {
        di as err "{p}kind() must be country, harmonization or survey.{p_end}"
        exit 198
    }

    return local name  ""
    return local region ""
    return local income_level ""
    return local unicef_region ""
    return scalar found = 0
    if (`"`code'"'=="") exit

    * ---- has the file changed under us? --------------------------------------
    * Cheap: the path was resolved on the last build, so this is a stat and not
    * another findfile. A file that has grown or shrunk is a different registry.
    if ("${dtlb_reg_`kind'_built}"=="1") & (`"${dtlb_reg_`kind'_path}"'!="") {
        mata: st_local("_cursize", strofreal(_dtlb_regsize(st_global("dtlb_reg_`kind'_path"))))
        if ("`_cursize'"!="${dtlb_reg_`kind'_size}") {
            global dtlb_reg_`kind'_built ""
        }
    }

    * ---- build the table once ------------------------------------------------
    if ("${dtlb_reg_`kind'_built}"!="1") {
        local file = cond("`kind'"=="country", "countries.yaml", ///
                     cond("`kind'"=="harmonization", "harmonizations.yaml", "surveys.yaml"))

        * findfile searches the adopath, so this works from an install and from
        * a source tree without either being named here.
        * TWO PLACES, because the file sits differently in the two worlds.
        * Installed, net install flattens it onto the adopath and -findfile-
        * finds it. In a SOURCE checkout it lives at stata/src/registry/, which
        * nothing puts on the adopath -- qa/run_tests.do does not, measured --
        * so findfile alone would fail and enrichment would silently no-op for
        * every developer while working perfectly for every user. Silently, and
        * only in the environment where anyone would notice it. (Copilot, #112.)
        *
        * The fallback locates the registry RELATIVE TO THIS FILE rather than
        * guessing a repo root: this .ado is at stata/src/_/, so the registry is
        * its sibling. That holds wherever the checkout lives and needs nothing
        * configured.
        capture findfile `file'
        if (_rc) {
            capture findfile __dtlb_regname.ado
            if (_rc==0) {
                local here `"`r(fn)'"'
                local here = subinstr(`"`here'"', "\", "/", .)
                local cut = strrpos(`"`here'"', "/stata/src/_/")
                if (`cut' > 0) {
                    local root = substr(`"`here'"', 1, `cut' - 1)
                    capture confirm file `"`root'/stata/src/registry/`file'"'
                    if (_rc==0) local fpath `"`root'/stata/src/registry/`file'"'
                }
            }
        }
        if (`"`fpath'"'=="") & (_rc) {
            * A registry that is not installed is not a failure. The package
            * ships them, but an older install or a partial adopath simply
            * yields no names, and every caller already handles that.
            global dtlb_reg_`kind'_built "1"
            global dtlb_reg_`kind' ""
            exit
        }
        if (`"`fpath'"'=="") local fpath `"`r(fn)'"'

        * PARSED IN MATA, NOT IN MACROS. A registry header carries prose with
        * backticks in it -- "used by `_dtlb_ctrycheck`" -- and pulling such a
        * line through a Stata local makes the parser try to expand it: the
        * first draft died "too few quotes" on countries.yaml's own comment
        * block. Mata strings are not macro-expanded, so the whole class of
        * problem is absent rather than escaped around.
        mata: _dtlb_regbuild("`fpath'")
        mata: st_local("_bsize", strofreal(_dtlb_regsize("`fpath'")))
        global dtlb_reg_`kind' `"`tbl'"'
        global dtlb_reg_`kind'_path `"`fpath'"'
        global dtlb_reg_`kind'_size "`_bsize'"
        global dtlb_reg_`kind'_built "1"
    }

    * ---- look it up ----------------------------------------------------------
    * Survey names are conditioned by country, because the same code names a
    * different survey in each country that runs one -- LFS is not one survey.
    * The key is CCC_SSSS, and a bare SSSS entry is NOT consulted as a fallback:
    * a wrong name is worse than no name, and silently borrowing another
    * country's survey title is exactly how a wrong one would arrive.
    local want = upper(trim(`"`code'"'))
    if ("`kind'"=="survey") {
        if (`"`country'"'=="") exit
        local want = upper(trim(`"`country'"')) + "_" + "`want'"
    }

    local tbl `"${dtlb_reg_`kind'}"'
    if (`"`tbl'"'=="") exit

    local p = strpos(`"`tbl'"', `"|`want'="')
    if (`p'==0) exit
    local rest = substr(`"`tbl'"', `p' + length(`"|`want'="'), .)
    local q = strpos(`"`rest'"', "|")
    if (`q'>0) local rest = substr(`"`rest'"', 1, `q'-1)

    * The row is name, region, income, unicef_region joined by char(31), the
    * ASCII unit separator -- a character no registry field can contain, so no
    * escaping is needed and a name with a comma or a dash survives intact.
    local _us = char(31)
    local _i = strpos(`"`rest'"', "`_us'")
    if (`_i'==0) {
        return local name `"`rest'"'
    }
    else {
        * NOT `=substr(...)'. Inline evaluation is terminated by the first
        * closing quote it meets, and a NAME CAN CONTAIN ONE: Cote d'Ivoire,
        * Lao People's Democratic Republic, Democratic People's Republic of
        * Korea are all in the shipped registry. Measured 2026-09-02 --
        * `=substr(`"Cote d'Ivoire|..."', 1, 13)' returns the LEFTOVER
        * EXPRESSION TEXT ", 1, 14-1)'" and sets rc 0, so the caller cannot
        * tell. datalib list then died with r(132) at the first such country,
        * having already printed the rows above it.
        *
        * A plain assignment expands the same macro and does not re-scan the
        * result, so the apostrophe survives. Verified against all three.
        local _val = substr(`"`rest'"', 1, `_i'-1)
        return local name `"`_val'"'
        local rest = substr(`"`rest'"', `_i'+1, .)
        foreach f in region income_level unicef_region {
            local _i = strpos(`"`rest'"', "`_us'")
            if (`_i'==0) {
                return local `f' `"`rest'"'
                local rest ""
            }
            else {
                local _val = substr(`"`rest'"', 1, `_i'-1)
                return local `f' `"`_val'"'
                local rest = substr(`"`rest'"', `_i'+1, .)
            }
        }
    }
    return scalar found = 1

end

version 15
mata:
mata set matastrict off

/* Build "|KEY=name<US>region<US>income<US>unicef|..." from a registry file and
   hand it back as the Stata local `tbl'. Reads only what it is asked for: a
   key at column 1 ending in a colon, then indented `field: value' lines
   beneath it. Everything else -- comments, other fields, blank lines -- is
   skipped without being understood, which is the point of a narrow parser.

   char(31), the ASCII unit separator, joins the fields. No registry value can
   contain it, so nothing needs escaping and a name holding a comma, a dash or
   a parenthesis survives intact.

   A row is flushed when the NEXT key arrives or at end of file, not when
   `name:' is seen -- the fields may appear in any order beneath their key, and
   the earlier version emitted on `name:' and so could never have collected a
   field that follows it. */
void _dtlb_regbuild(string scalar fpath)
{
    real scalar   fh
    string scalar line, key, tbl, us
    string scalar nm, rg, inc, ur

    tbl = ""
    key = ""
    nm = rg = inc = ur = ""
    us = char(31)
    /* Nonfatal open. The default aborts, which would break the one promise
       this resolver makes -- enrich, never gate -- for a permissions problem
       or a path edge case. An unreadable registry yields no names, exactly as
       a missing one does. (Copilot, #112.) */
    fh = fopen(fpath, "r", 1)
    if (fh < 0) {
        st_local("tbl", "")
        return
    }
    while ((line = fget(fh)) != J(0,0,"")) {
        if (regexm(line, "^([A-Za-z0-9_]+):[ 	]*$")) {
            if (key != "" & nm != "")
                tbl = tbl + "|" + key + "=" + nm + us + rg + us + inc + us + ur
            key = regexs(1)
            nm = rg = inc = ur = ""
        }
        else if (key != "") {
            if      (regexm(line, "^[ 	]+name:[ 	]*(.+)$"))          nm  = _dtlb_regclean(regexs(1))
            else if (regexm(line, "^[ 	]+region:[ 	]*(.+)$"))        rg  = _dtlb_regclean(regexs(1))
            else if (regexm(line, "^[ 	]+income_level:[ 	]*(.+)$"))  inc = _dtlb_regclean(regexs(1))
            else if (regexm(line, "^[ 	]+unicef_region:[ 	]*(.+)$")) ur  = _dtlb_regclean(regexs(1))
        }
    }
    /* The last entry in the file has no following key to flush it. */
    if (key != "" & nm != "")
        tbl = tbl + "|" + key + "=" + nm + us + rg + us + inc + us + ur
    fclose(fh)
    st_local("tbl", tbl)
}

/* Size in bytes, or -1 when the file cannot be opened. Used to notice that a
   registry has been replaced under a running session -- see the header. A
   missing file returns -1, which differs from any real size and so forces a
   rebuild, which is the right answer: the cached table describes a file that
   is no longer there. */
real scalar _dtlb_regsize(string scalar fpath)
{
    real scalar fh, n
    fh = fopen(fpath, "r", 1)
    if (fh < 0) return(-1)
    fseek(fh, 0, 1)
    n = ftell(fh)
    fclose(fh)
    return(n)
}

/* Trim, and tolerate the quoting the two shipped files do not use. */
string scalar _dtlb_regclean(string scalar s)
{
    string scalar v
    v = strtrim(s)
    if (substr(v,1,1) == char(34))  v = substr(v, 2, .)
    if (substr(v,-1,1) == char(34)) v = substr(v, 1, strlen(v)-1)
    return(v)
}
end
