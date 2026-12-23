{smcl}
{hline}
{help datalib}{right:Version 2.3.0}
{cmd:help _dtlb_svycheck}{right:Author: Joao Pedro Azevedo}
{right:Date: 2026-12-15}
{hline}

{title:Title}
{p2colset 9 24 22 2}{...}
{p2col :_dtlb_svycheck}{hline 1} Datalib Survey Check Utility.{p_end}
{p2colreset}{...}

{title:Syntax}
{p 6 16 2}{cmd:_dtlb_svycheck}, {cmd:path(string)} [{cmd:country(string)} {cmd:survey(string)} {cmd:year(string)} {cmd:master} {cmd:adaptation}]{p_end}

{title:Description}
{pstd}{cmd:_dtlb_svycheck} checks the surveys archived in a specified directory (datalib) by extracting unique survey names based on the folder structure and filenames. This utility is particularly useful for managing and verifying survey data stored in a structured repository.{p_end}
{pstd}The program identifies and lists unique survey names by evaluating the directory structure and filename patterns, and it supports filtering based on master and adaptation file types. It also returns flags indicating the presence of multiple vintages, master and adaptation files, and the latest survey year available.{p_end}

{title:Filename Patterns}
{p 6 16 2}
- {cmd:<country>_<year>_<survey>_<vintage>_m}
{p_end}
{p 6 16 2}
- {cmd:<country>_<year>_<survey>_<mastervintage>_m_<adaptationvintage>_a_<adaptationname>}
{p_end}

{title:Folder Structure Patterns}
{p 6 16 2}
- {cmd:datalib/<country>/<country>_<year>_<survey>/<country>_<year>_<survey>_<vintage>_m/}
{p_end}
{p 6 16 2}
- {cmd:datalib/<country>/<country>_<year>_<survey>/<country>_<year>_<survey>_<mastervintage>_m_<adaptationvintage>_a_<adaptationname>/}
{p_end}

{title:Options}
{synoptset 27 tabbed}{...}
{synopthdr:Options}
{synoptline}
{synopt:{opt path(string)}}Specifies the directory path to check for surveys. This option is required.{p_end}
{synopt:{opt country(string)}}Specifies the country code to filter the survey search. This option is optional.{p_end}
{synopt:{opt survey(string)}}Specifies the survey name to filter the search. This option is optional.{p_end}
{synopt:{opt year(string)}}Specifies the year to filter the survey search. This option is optional.{p_end}
{synopt:{opt master}}Indicates that the program should check for master files. This option is optional.{p_end}
{synopt:{opt adaptation}}Indicates that the program should check for adaptation files. This option is optional.{p_end}
{synoptline}

{title:Examples}
{p 6 16 2}Lists all unique surveys found in the {cmd:D:\datalib\} directory. Returns an error if folder does not contain survey names.{p_end}
{p 8 12}{stata "_dtlb_svycheck , path(D:\datalib\)" :. _dtlb_svycheck , path(D:\datalib\)}{p_end}

{p 6 16 2}Lists all unique surveys found in the {cmd:D:\datalib\BRA\} directory.{p_end}
{p 8 12}{stata "_dtlb_svycheck , path(D:\\datalib\\BRA\)" :. _dtlb_svycheck , path(D:\datalib\BRA\)}{p_end}

{p 6 16 2}Lists unique master surveys found in the {cmd:D:\datalib\KEN} directory.{p_end}
{p 8 12}{stata "_dtlb_svycheck , path(D:\datalib\KEN) master" :. _dtlb_svycheck , path(D:\datalib\KEN) master}{p_end}

{p 6 16 2}Lists unique adaptation surveys found in the {cmd:D:\datalib\MDG} directory.{p_end}
{p 8 12}{stata "_dtlb_svycheck , path(D:\datalib\MDG) adaptation" :. _dtlb_svycheck , path(D:\datalib\MDG) adaptation}{p_end}

{p 6 16 2}Lists all unique surveys found in the {cmd:D:\datalib\BRA\BRA_2012_PNADC} directory.{p_end}
{p 8 12}{stata "_dtlb_svycheck , path(D:\datalib\BRA\BRA_2012_PNADC)" :. _dtlb_svycheck , path(D:\datalib\BRA\BRA_2012_PNADC")}{p_end}

{p 6 16 2}Checks the surveys available for a specific survey name in the {cmd:BRA} directory.{p_end}
{p 8 12}{stata "_dtlb_svycheck , path(D:\datalib\BRA\) country(XAA) survey(XHS)" :. _dtlb_svycheck , path(D:\datalib\BRA\) country(XAA) survey(XHS)}{p_end}

{p 6 16 2}Lists all surveys found in the {cmd:D:\datalib\BRA\BRA_1981_PNAD} directory.{p_end}
{p 8 12}{stata "_dtlb_svycheck , path(D:\datalib\BRA\bra_1981_pnad\)" :. _dtlb_svycheck , path(D:\datalib\BRA\bra_1981_pnad\")}{p_end}

{p 6 16 2}Lists all surveys found in the {cmd:D:\datalib\BRA\BRA_2001_PNAD} directory.{p_end}
{p 8 12}{stata "_dtlb_svycheck , path(D:\datalib\BRA\bra_2001_pnad\)" :. _dtlb_svycheck , path(D:\datalib\BRA\bra_2001_pnad\")}{p_end}

{title:Saved Results}
{pstd}{cmd:_dtlb_svycheck} saves the following in {cmd:r()}:{p_end}
{synoptset 20 tabbed}
{synopthdr:Results}
{synoptline}
{synopt:{cmd:r(svylist)}}unique survey names, upper case. With {cmd:survey()} it is that name alone; otherwise it is empty when {cmd:master} or {cmd:adaptation} is given{p_end}
{synopt:{cmd:r(svynumb)}}the number of names in {cmd:r(svylist)}{p_end}
{synopt:{cmd:r(adptlist)}}unique adaptation collections, upper case{p_end}
{synopt:{cmd:r(adptnumb)}}the number of names in {cmd:r(adptlist)}{p_end}
{synopt:{cmd:r(mastervintages)}}master vintages, one per master folder{p_end}
{synopt:{cmd:r(masteradaptvintages)}}the master vintage of each adaptation folder{p_end}
{synopt:{cmd:r(adaptationvintages)}}the adaptation vintage of each adaptation folder{p_end}
{synopt:{cmd:r(mavintage)}}master and adaptation vintage of each adaptation folder, run together{p_end}
{synopt:{cmd:r(masterfiles)}}the master folders; {cmd:r(masterlatestfile)} the last of them{p_end}
{synopt:{cmd:r(masteradaptfiles)}}the adaptation folders; {cmd:r(masteradaptlatestfile)} the last of them{p_end}
{synopt:{cmd:r(mastercheck)}}{cmd:1} if a master folder was found{p_end}
{synopt:{cmd:r(masteradaptcheck)}}{cmd:1} if an adaptation folder was found (from its master part){p_end}
{synopt:{cmd:r(adaptationcheck)}}{cmd:1} if an adaptation folder was found{p_end}
{synopt:{cmd:r(multiplevintages)}}{cmd:1} if more than one master or adaptation vintage was found{p_end}
{synopt:{cmd:r(latestyear)}}the latest year found; {cmd:r(latestsurvey)} that folder's survey{p_end}
{synoptline}

{title:Authors}
{p 4 4 2}Joao Pedro Azevedo, UNICEF (jpazevedo@unicef.org){p_end}
{p 4 4 2}Minh Cong Nguyen, World Bank{p_end}

{title:Version}
{p 4 4 2}1.6.3{p_end}

{title:Date}
{p 4 4 2}2024-08-18{p_end}

{title:Also see}

{psee}
Supplementary functions: {helpb datalib} {helpb _dtlb_load} {helpb _dtlb_mkdir} {helpb _dtlb_ctrycheck} {helpb _dtlb_svycheck} {helpb _dtlb_vcheck} {helpb _dtlb_adaptcheck}
{p_end}