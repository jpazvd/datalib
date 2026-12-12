*******************************************************
** _dtlb_ctrycheck: Datalib Country Check Utility
* Author: Joao Pedro Azevedo
* Co-author: Minh Cong Nguyen (World Bank)
*! Version:v1.12.0      Date: <2026-09-07>       
** Description: 
* This program checks the countries for which data is archived in 
* the datalib repository by extracting unique survey names from 
* a specified path. It returns a list of unique country codes 
* and the number of unique surveys found.
*
** Filename patterns:
* MASTER FILE: - <country>_<year>_<survey>_<vintage>_m_<module>
* ADAPTATION FILE: - <country>_<year>_<survey>_<mastervintage>_m_<adaptationvintage>_a_<adaptationname>_<module>
*
** Folder structure patterns:
* - datalib/<country>/<country>_<year>_<survey>/<country>_<year>_<survey>_<vintage>_m/
* - datalib/<country>/<country>_<year>_<survey>/<country>_<year>_<survey>_<mastervintage>_m_<adaptationvintage>_a_<adaptationname>/
*******************************************************

capture program drop _dtlb_ctrycheck
program define _dtlb_ctrycheck, rclass

    version 15

    * Define the syntax with required and optional parameters
    syntax ,                     ///
        path(string)            /// Required: Path to the data directory
        [                       ///
        Master                  /// Optional: Specify if checking master files
        Adaptation              /// Optional: Specify if checking adaptation files
        ]

    *-----------------------------------------
    * Extract folder names in the specified path
    local list : dir "`path'/" dirs "*"

    * Initialize an empty macro to hold unique country/survey names
    local ctrylist
    local ctrylist_unique

    *-----------------------------------------
    * Generate a list of all surveys available in the specified path
    foreach folder in `list' {
        * Machinery, not a country. datalib keeps its catalogue cache in a
        * dot-directory at the library root, and a leading dot is never an
        * ISO3 code, so it is skipped here rather than reported as data.
        if (substr("`folder'", 1, 1)==".") continue
        local ctrytmp = word(subinstr("`folder'", "_", " ", .), 1)
        local ctrylist "`ctrylist' `ctrytmp'"
    }
    
    *-----------------------------------------
    * Remove duplicate country codes to create a list of unique values
    foreach item in `ctrylist' {
        if strpos("`ctrylist_unique'", "`item'") == 0 {
            local ctrylist_unique "`ctrylist_unique' `item'"
        }
    }

    *-----------------------------------------
    * Display the unique country codes
    di "`ctrylist_unique'"

    *-----------------------------------------
    * Return local macros for use outside the program
    return local ctrylist = upper(trim("`ctrylist_unique'"))
    return local ctrynumb = wordcount("`ctrylist_unique'")

end 

/*******************************************************
 Usage Example:
 
 _dtlb_ctrycheck , path("D:\datalib\")
 return list

 _dtlb_ctrycheck , path("D:\datalib\BRA\")
 return list
 
 _dtlb_ctrycheck , path("D:\datalib\BRA\BRA_2012_PNADC")
 return list
*******************************************************/

