*******************************************************************************
* __dtlb_yamlver
*! v1.15.3  08Sep2026               by Joao Pedro Azevedo (UNICEF)
*!                                  and Minh Cong Nguyen (World Bank)
* Is a USABLE yaml on the ado-path? Presence is not the question.
*
*   __dtlb_yamlver [, floor(X.Y.Z)]
*   -> r(usable)   1 if yaml is installed AND at or above the floor
*      r(version)  the version found; "" when yaml is ABSENT, and "unknown"
*                  when it is present but carries no stamp this can read
*      r(found)    1 if yaml_read exists at all, whatever its version
*      r(floor)    the floor applied
*
* THE THREE ANSWERS ARE DISTINGUISHABLE ON PURPOSE. absent, unreadable and
* too-old are different situations with different remedies, and a caller that
* cannot tell them apart writes a message with a hole in it -- which is
* exactly what happened while r(version) came back empty for a yaml that was
* plainly installed. "" and "unknown" are never the same answer.
*
* WHY A FLOOR AND NOT A PRESENCE TEST
*
* The caller used to ask -capture which yaml_read- and treat rc 0 as "yaml
* works". That is a question about whether a FILE exists, and the answer it
* gives is wrong in the one case that matters: an OLD yaml is present, answers
* every call at rc 0, and returns values that are plausible and incorrect.
*
* Measured on a live machine, 2026-09-07. datalib calls the 2.x API
* (-yaml get KEY, frame()- and -yaml list KEY, frame()-). Against yaml 1.9.2
* those calls returned rc 0 and: producer and license EMPTY on every vintage
* that had both on disk, and the modules column holding a concatenation of
* EVERY value in the file --
*
*     "QMA 2014 XLF v01 master datalib_makelib synthetic data - no
*      restrictions household roster 1   household hhid    person hhid pid
*      household hhid"
*
* where the file said, plainly, "modules: household roster". That went into
* the shared catalogue beside the library, which every reader of that archive
* then consumes. A missing catalogue column is a gap someone notices; a
* plausible wrong one is not.
*
* The degradation path already existed and was already right -- say so, and
* parse nothing. It was simply never reached, because the probe could not tell
* 1.9.2 from 2.0.1.
*
* WHY THE FLOOR IS 2.0.0. That is where the frame() API this package calls
* settled. Below it the same commands mean something different, which is the
* whole failure above.
*
* NEVER GATES ON DOUBT. A yaml whose version cannot be parsed returns
* usable=0: an unreadable stamp is not evidence of a usable library, and the
* cost of being wrong in that direction is a note and an unparsed field, while
* the cost of the other direction is a corrupt catalogue.
*******************************************************************************

program define __dtlb_yamlver, rclass
    version 15

    syntax [, FLOOR(string)]

    if (`"`floor'"'=="") local floor "2.0.0"

    return scalar usable  = 0
    return scalar found   = 0
    return local  version ""
    return local  floor `"`floor'"'

    capture which yaml_read
    if (_rc) exit
    return scalar found = 1

    * READ THE FILE, DO NOT CAPTURE A LOG. The first cut ran -which- inside a
    * temporary log and parsed the stamp back out of it. That works from a
    * clean prompt and fails exactly where it matters: called from inside a
    * scan, with the caller's own log already open, -log using- errored, the
    * command exited early, and the version came back EMPTY while found was 1
    * -- so the note said "yaml  is older than 2.0.0" with a hole where the
    * number belongs. Measured, not guessed.
    *
    * findfile searches the same ado-path -which- does and returns the path in
    * r(fn), so the installed copy is still the one inspected, without needing
    * the log at all.
    capture findfile yaml_read.ado
    if (_rc) exit
    local _yf `"`r(fn)'"'

    local ver ""
    tempname fh
    capture file open `fh' using `"`_yf'"', read text
    if (_rc) exit
    file read `fh' line
    local _n = 0
    while (r(eof)==0 & "`ver'"=="" & `_n' < 40) {
        local ++_n
        if (regexm(`"`macval(line)'"', "^\*!.*[ v]([0-9]+\.[0-9]+(\.[0-9]+)?)")) {
            local ver = regexs(1)
        }
        file read `fh' line
    }
    file close `fh'

    * PRESENT BUT UNREADABLE IS ITS OWN ANSWER. Falling out here with version
    * "" would say "absent" for a file the caller can see, and the note built
    * from it would read "yaml  is older than 2.0.0" with a hole where the
    * number belongs. usable stays 0 -- an unreadable stamp is not evidence of
    * a working library -- but the caller can now say WHY. (Copilot, PR #147.)
    if ("`ver'"=="") {
        return local version "unknown"
        exit
    }
    return local version "`ver'"

    * Compare as three integers. string comparison makes 1.9.2 look newer than
    * 2.0.1, which is precisely the pair this exists to separate.
    local ok = 1
    forvalues i = 1/3 {
        local a : word `i' of `=subinstr("`ver'",".", " ",.)'
        local b : word `i' of `=subinstr("`floor'",".", " ",.)'
        if ("`a'"=="") local a 0
        if ("`b'"=="") local b 0
        if (`a' > `b') continue, break
        if (`a' < `b') {
            local ok = 0
            continue, break
        }
    }
    return scalar usable = `ok'
end
