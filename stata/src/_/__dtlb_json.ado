*******************************************************************************
* __dtlb_json
*! v1.13.5  17Aug2026              by Joao Pedro Azevedo (UNICEF)
*!                                  and Minh Cong Nguyen (World Bank)
* Minimal JSON field extraction for the NADA response shapes.
*
* This is NOT a general JSON parser (Stata has none in pure ado, and full
* DDI/dictionary parsing is an explicit non-goal of the v1 plan — see N7).
* It handles exactly what the api:// read story needs:
*
*   __dtlb_json scalar, file(<body>) key(<name>) [number]
*       First occurrence of "key": "value" (or bare number with -number-).
*       Returns r(found) 0/1 and r(value).
*
*   __dtlb_json list, file(<body>) key(<name>)
*       "key": ["a", "b", ...] of strings -> r(values) space-separated,
*       r(n). Returns r(found)=0 when the key is absent.
*
*   __dtlb_json split, file(<body>) array(<name>) saving(<out>)
*       Cuts the "array": [ {..}, {..} ] segment and writes ONE OBJECT PER
*       LINE to <out> (so callers stream it with -file read- and extract
*       per-row fields without macro-length pressure on any single object).
*       Returns r(n) = number of objects (0 for an empty array).
*
* Assumptions (the fixture tree pins them; DIVERGENCES-style caveats in the
* sthlp of the callers): objects inside the target array are flat (no
* nested objects/arrays), and string values do not contain escaped quotes.
* Whole-body parsing reads the response into one macro: bodies beyond the
* macro limit (~600KB, roughly 10 NADA pages) raise a clear error telling
* the user to narrow the query.
*
* Internal helper (double-underscore tier): may be refactored without notice.
*******************************************************************************

program define __dtlb_json, rclass
    version 15

    gettoken subcmd 0 : 0, parse(" ,")
    if !inlist("`subcmd'", "scalar", "list", "split") {
        display as error "__dtlb_json: subcommand must be scalar, list, or split"
        exit 198
    }

    if "`subcmd'" == "scalar" {
        syntax , file(string) key(string) [Number]
        __dtlb_json_body, file(`"`file'"')
        local body `"`s(body)'"'
        sreturn clear
        if "`number'" != "" {
            if ustrregexm(`"`body'"', `""`key'"[ ]*:[ ]*(-?[0-9.]+)"') {
                return scalar found = 1
                return local  value = ustrregexs(1)
                exit
            }
        }
        else {
            // ESCAPE-AWARE. Note [^"\] with the backslash ESCAPED: written
            // [^"\] the lone backslash escapes the closing bracket, the class
            // never closes, and the whole match fails -- which surfaced as
            // r(132) on every study rather than as a regex complaint.
            //
            // The difference this makes is data loss. ([^"]*) stops at
            // the quote inside a \" pair, so every free-text field was
            // truncated at its first embedded quote -- silently, since the
            // prefix is a plausible value. BRA_2025_WBES's universe ended at
            // "...can be found in Table 1 of" and read as if the catalogue
            // had simply written a short entry.
            if ustrregexm(`"`body'"', `""`key'"[ ]*:[ ]*"((?:[^"\\]|\\.)*)""') {
                return scalar found = 1
                // SANITISE INSIDE THE EXPRESSION. Capturing the full value was
                // only half the fix: a value containing \" detonates the moment
                // it round-trips through a macro, so the escape-aware pattern
                // above turned silent truncation into r(132) "too few quotes".
                // Doing the substitution in ONE expression means the raw string
                // is never expanded as a macro at all.
                //
                // The pair becomes an apostrophe rather than a quote: a bare
                // quote would survive to the display layer and close a
                // compound-quoted -display- there instead. Lossy and deliberate.
                //
                // char(92)+char(34) rather than a literal: a bare " ENDS a
                // double-quoted string in Stata, so "\"" does not denote a
                // backslash-quote pair -- it parses as a broken string and the
                // substitution silently matches nothing.
                return local  value = subinstr(ustrregexs(1), char(92)+char(34), "'", .)
                exit
            }
            // fall back to bare token (numbers, true/false, null)
            if ustrregexm(`"`body'"', `""`key'"[ ]*:[ ]*([A-Za-z0-9._-]+)"') {
                return scalar found = 1
                return local  value = ustrregexs(1)
                exit
            }
        }
        return scalar found = 0
        return local  value ""
        exit
    }

    if "`subcmd'" == "list" {
        syntax , file(string) key(string)
        __dtlb_json_body, file(`"`file'"')
        local body `"`s(body)'"'
        sreturn clear
        if !ustrregexm(`"`body'"', `""`key'"[ ]*:[ ]*\[([^]]*)\]"') {
            return scalar found = 0
            return scalar n     = 0
            return local  values ""
            exit
        }
        local inner = ustrregexs(1)
        local values ""
        local n = 0
        // pull the quoted strings out one by one
        while ustrregexm(`"`inner'"', `""([^"]*)""') {
            local item = ustrregexs(1)
            local values `"`values' `item'"'
            local ++n
            // chop through the closing quote of the item just captured
            local qpos = strpos(`"`inner'"', `""`item'""')
            local inner = substr(`"`inner'"', `qpos' + length(`"`item'"') + 2, .)
        }
        return scalar found  = 1
        return scalar n      = `n'
        return local  values = strtrim(`"`values'"')
        exit
    }

    if "`subcmd'" == "split" {
        syntax , file(string) array(string) saving(string)
        __dtlb_json_body, file(`"`file'"')
        local body `"`s(body)'"'
        sreturn clear

        // locate the array (tolerate a space after the colon)
        local apos = strpos(`"`body'"', `""`array'":["')
        local skip = length(`""`array'":["')
        if `apos' == 0 {
            local apos = strpos(`"`body'"', `""`array'": ["')
            local skip = length(`""`array'": ["')
        }
        // OBJECT-MAP FALLBACK. NADA's data_files endpoint does NOT return an
        // array: live it is {"datafiles":{"F1":{...},"F2":{...}}} -- a map keyed
        // by file id. The array probes above find nothing in that, so -split-
        // returned n=0 and -_dtlb_catalog, files- reported "0 file(s)" against
        // every real catalogue while passing on a hand-authored fixture that had
        // invented the array form. Measured against catalog.ihsn.org and
        // microdata.worldbank.org, 2026-08-16.
        //
        // Handled here rather than in the caller so both shapes have one
        // implementation: /catalog/search really does return an array (rows),
        // so neither form can simply replace the other.
        //
        // Safe for FLAT member objects only -- which is what NADA sends here --
        // because the close is found by scanning for "}}" rather than by
        // matching braces. A nested member would need a real parser, and if one
        // ever appears this must fail loudly rather than silently mis-split.
        local ismap = 0
        if `apos' == 0 {
            foreach opener in `""`array'":{"' `""`array'": {"' {
                if `apos' == 0 {
                    local apos = strpos(`"`body'"', `"`opener'"')
                    local skip = length(`"`opener'"')
                }
            }
            if `apos' > 0 local ismap = 1
        }
        if `apos' == 0 {
            return scalar n = 0
            exit
        }
        local seg = substr(`"`body'"', `apos' + `skip', .)

        if `ismap' {
            // empty map?
            if substr(strtrim(`"`seg'"'), 1, 1) == "}" {
                return scalar n = 0
                exit
            }
            // the map closes at the first "}}" (inner close + map close)
            local mpos = strpos(`"`seg'"', "}}")
            if `mpos' > 0 local seg = substr(`"`seg'"', 1, `mpos')
            // "F2":{ boundaries become line breaks; the leading "F1": is dropped,
            // so what lands on each line is the bare member object the caller's
            // field regexes already understand.
            local seg = ustrregexra(`"`seg'"', `"\},\s*"[^"]*"\s*:\s*\{"', "}@@NL@@{")
            local seg = ustrregexra(`"`seg'"', `"^\s*"[^"]*"\s*:\s*\{"', "{")
            local seg = subinstr(`"`seg'"', "@@NL@@", `"`=char(10)'"', .)

            tempname fhm
            file open `fhm' using `"`saving'"', write text replace
            file write `fhm' `"`seg'"' _n
            file close `fhm'

            local nnlm = length(`"`seg'"') - length(subinstr(`"`seg'"', char(10), "", .))
            return scalar n = `nnlm' + 1
            exit
        }

        // ARRAY FORM IS SPLIT IN MATA, not here.
        //
        // The macro path above tops out near 645,200 characters, and a real
        // variables response exceeds it: 3,310 variables is 413 KB, and once
        // body, seg and the subinstr result coexist Stata aborts with r(920).
        // Nothing can be narrowed to avoid that -- the variables endpoint
        // ignores ps, page, limit, offset, per_page and fid alike -- so the
        // parser has to grow, not the caller's patience.
        //
        // Mata strings carry no such limit, which is the same reason
        // qa/_scanlog.do reads logs in Mata rather than with -file read-.
        mata: st_numscalar("__dtlb_n", dtlb_json_split_mata(st_local("file"), st_local("array"), st_local("saving")))
        local n = __dtlb_n
        scalar drop __dtlb_n
        if (`n' < 0) {
            display as error "__dtlb_json: could not read or write while splitting `array'"
            exit 603
        }
        return scalar n = `n'
        exit
    }
end


*===============================================================================
* __dtlb_json_body : read a response body into s(body), newlines flattened
*===============================================================================
program define __dtlb_json_body, sclass
    version 15
    syntax , file(string)

    capture confirm file `"`file'"'
    if _rc {
        display as error `"__dtlb_json: body file not found: `file'"'
        exit 601
    }
    capture local body = fileread(`"`file'"')
    if _rc {
        display as error "__dtlb_json: response too large to parse in pure Stata"
        display as error "  narrow the query (country()/year()/survey() filters, smaller page size)"
        exit 198
    }
    // NEUTRALISE BACKTICKS FIRST, AND USE macval EVERYWHERE BELOW.
    //
    // A backtick opens a macro reference, so it does not detonate when
    // -fileread()- puts it in the macro -- it detonates on the NEXT EXPANSION,
    // which is the very next line. Live example, found by bisecting the IHSN
    // catalogue page by page:
    //
    //   GNB_2006_MICS_v01_M  authoring_entity:
    //     "Secretariat d`Etat du Plan et a l`Integration Regionale"
    //
    // backticks standing in for apostrophes. That single record, on page 32 of
    // 131, aborted -nada list, catalog(ihsn) all- with "too few quotes"
    // (r 132) for the entire catalogue, while any search that never reached
    // page 32 -- Brazil, say -- worked perfectly. The field carrying it is one
    // this package does not even parse; it merely rides along in the response.
    //
    // Done here because this is where a response first becomes a macro, so one
    // guard covers every subcommand and every caller.
    local body = subinstr(`"`macval(body)'"', char(96), "'", .)
    // flatten newlines so key:value regexes work on pretty-printed JSON
    local body = subinstr(`"`macval(body)'"', char(13), " ", .)
    local body = subinstr(`"`macval(body)'"', char(10), " ", .)
    sreturn local body `"`macval(body)'"'
end

*===============================================================================
* dtlb_json_split_mata : split a JSON array into one object per line, in MATA
*
* WHY MATA. The Stata implementation reads the response into a MACRO, and a
* macro tops out around 645,200 characters. That is not a theoretical limit:
* ALB_2015_HBS_v01_M's variables endpoint returns 3,310 variables in 413 KB,
* and once the body, the extracted segment and the subinstr result coexist the
* line length exceeds the ceiling and Stata aborts with r(920). Measured
* 2026-08-17.
*
* Nothing can be narrowed to avoid it, which is what makes this the right fix
* rather than a cap: the variables endpoint ignores ps, page, limit, offset,
* per_page AND fid, so 3,310 rows is the only answer it will give.
*
* Mata strings are not subject to the macro limit, so the whole response is
* handled as data. Same reason qa/_scanlog.do parses logs in Mata.
*
* Writes one object per line to `outfile' and returns the count.
*===============================================================================
mata:
real scalar dtlb_json_split_mata(string scalar infile,
                                 string scalar arrayname,
                                 string scalar outfile)
{
    real scalar    fh, len, apos, cpos, n, i
    string scalar  body, seg, opener

    fh = _fopen(infile, "r")
    if (fh < 0) return(-1)
    fseek(fh, 0, 1)
    len = ftell(fh)
    fseek(fh, 0, -1)
    body = fread(fh, len)
    fclose(fh)

    // newlines out, so a pretty-printed response splits the same way
    body = subinstr(body, char(13), " ")
    body = subinstr(body, char(10), " ")
    // a backtick would detonate on the Stata side when the caller expands a
    // line; neutralise it here, as __dtlb_json_body does for the macro path
    body = subinstr(body, char(96), "'")

    opener = char(34) + arrayname + char(34) + ":["
    apos = strpos(body, opener)
    if (apos == 0) {
        opener = char(34) + arrayname + char(34) + ": ["
        apos = strpos(body, opener)
    }
    if (apos == 0) return(0)

    seg = substr(body, apos + strlen(opener), .)
    if (substr(strtrim(seg), 1, 1) == "]") return(0)

    // flat objects: the array ends at the first "}]"
    cpos = strpos(seg, "}]")
    if (cpos > 0) seg = substr(seg, 1, cpos)

    seg = subinstr(seg, "},{", "}" + char(10) + "{")
    seg = subinstr(seg, "}, {", "}" + char(10) + "{")

    fh = _fopen(outfile, "w")
    if (fh < 0) return(-1)
    fput(fh, seg)
    fclose(fh)

    n = 1
    for (i = 1; i <= strlen(seg); i++) {
        if (substr(seg, i, 1) == char(10)) n++
    }
    return(n)
}
end
