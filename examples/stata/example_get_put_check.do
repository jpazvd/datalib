*==============================================================================*
*! datalib example (Stata): put / check / read back
*! Self-contained - each run deposits into a NEW folder under c(tmpdir), so it
*! is safe to run as-is, and again. The folder is kept so you can look at the
*! tree datalib built; delete it when you are done.
*! Requires the datalib package on the adopath (net install datalib).
*==============================================================================*
version 15
clear all
set more off

* ---- 0. Demo archive root (a scratch folder; swap for your real library) ----
* A fresh folder per run: a master is immutable, so a second run into the same
* folder would be refused at step 1. The name carries the date and time.
local stamp = subinstr(subinstr("`c(current_date)'_`c(current_time)'", " ", "", .), ":", "", .)
local tmp = subinstr("`c(tmpdir)'", "\", "/", .)
if (substr("`tmp'", -1, 1) == "/") local tmp = substr("`tmp'", 1, strlen("`tmp'") - 1)
local demo_root "`tmp'/datalib_demo_`stamp'"
capture mkdir "`demo_root'"
if (_rc) {
    di as err "could not create the demo folder `demo_root' (rc " _rc ")"
    exit _rc
}
di as txt "demo archive root: " as res "`demo_root'"

* ---- 1. PUT a MASTER: original data as provided (immutable once archived) ----
sysuse auto, clear
datalib put, country(BRA) year(2023) survey(DEMO) root("`demo_root'")
di as res "  deposited: " r(target)

* ---- 2. PUT a HARMONIZED adaptation: its own _A_ folder, never mixed in ----
sysuse auto, clear
keep make price mpg foreign
label var price "Harmonized price (USD)"
datalib put, country(BRA) year(2023) survey(DEMO) collection(GMD) module(adult) ///
    root("`demo_root'")
di as res "  deposited: " r(target)

* ---- 3. CHECK: validate the archive against the IHSN template ----
datalib check, path("`demo_root'")
di as res "  violations: " r(violations) "  (0 = conformant)"

* ---- 4. Read a deposited file back ----
use "`demo_root'/BRA/BRA_2023_DEMO/BRA_2023_DEMO_v01_M/Data/Stata/BRA_2023_DEMO_v01_M.dta", clear
di as res "  read back MASTER: " _N " obs, " c(k) " vars"

* ---- 5. MASTER immutability: a second put without -overwrite- is refused ----
sysuse auto, clear
capture datalib put, country(BRA) year(2023) survey(DEMO) root("`demo_root'")
if (_rc == 602) {
    di as res "  re-deposit refused (MASTER is immutable) - as designed"
}
else {
    di as err "  expected the re-deposit to be refused with rc 602; got rc " _rc
    exit 9
}

di as txt _n "The demo library is kept for you to look at: " as res "`demo_root'"

* ---- To use a real library instead of the demo root: ----
* global datalib "/path/to/your/datalib"
* datalib put, country(CCC) year(YYYY) survey(SSSS) ...      // root() defaults to ${datalib}
