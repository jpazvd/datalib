*===============================================================================
* qa/make_vendor_checksums.do  --  record the vendored yaml tree's checksums
*-------------------------------------------------------------------------------
* Writes qa/vendor_yaml.checksums: one line per file of stata/src/y (except
* VENDOR_NOTES.md, which is datalib's own note about the copy), giving its
* name, length in bytes and Stata -checksum-. INT-04 (qa/test_integration.do)
* compares the tree against it.
*
* Run it ONLY when re-vendoring yaml, right after copying the new upstream
* files in. Run at any other time, it would bless a local edit -- the thing
* INT-04 exists to catch.
*
* Run: stata -b do qa/make_vendor_checksums.do [<repo-root>]
*===============================================================================

version 16
local repo `"`1'"'
if (`"`repo'"' == "") local repo `"`c(pwd)'"'
local repo = subinstr(`"`repo'"', "\", "/", .)
local ydir "`repo'/stata/src/y"

* The pinned version, from the vendored command's own stamp, for the header.
tempname fh
file open `fh' using "`ydir'/yaml.ado", read text
local stamp ""
forvalues j = 1/10 {
    file read `fh' line
    if r(eof) continue, break
    if (substr(strtrim(`"`macval(line)'"'), 1, 2) == "*!") {
        local stamp = strtrim(`"`macval(line)'"')
        continue, break
    }
}
file close `fh'

* -respectcase-: the names as stored, on Windows too (#159).
local files : dir "`ydir'" files "*", respectcase
local files : list sort files

tempname out
file open `out' using "`repo'/qa/vendor_yaml.checksums", write text replace
file write `out' "# Vendored yaml (stata/src/y), checked by INT-04 in qa/test_integration.do." _n
file write `out' `"# yaml.ado stamp: `stamp'"' _n
file write `out' "# Regenerate with qa/make_vendor_checksums.do ONLY when re-vendoring yaml." _n
file write `out' "# file  bytes  stata-checksum" _n
local n 0
foreach f of local files {
    if ("`f'" == "VENDOR_NOTES.md") continue
    quietly checksum "`ydir'/`f'"
    file write `out' "`f' `r(filelen)' `r(checksum)'" _n
    local ++n
}
file close `out'
display as result "wrote qa/vendor_yaml.checksums: `n' files"
