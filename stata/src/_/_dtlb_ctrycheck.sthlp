{smcl}
{hline}
{help datalib}{right:Version 1.0.3}
{cmd:help _ctrycheck}{right:Author: Joao Pedro Azevedo}
{right:Date: 2024-08-15}
{hline}

{title:Title}
{p2colset 9 24 22 2}{...}
{p2col :_ctrycheck}{hline 1} Datalib Country Check Utility.{p_end}
{p2colreset}{...}

{title:Syntax}
Use the current name in the title, syntax and stored-results lines -- {cmd:_dtlb_ctrycheck}, {cmd:path(string)} [{cmd:master} {cmd:adaptation}] -- and add one line under Description: "{cmd:_ctrycheck} is a deprecated alias that forwards here with a one-time per-session notice; it will be removed in v2.0." Apply the same edit to _dtlb_svycheck, _dtlb_vcheck, _dtlb_adaptcheck and _dtlb_mkdir.

{title:Description}
{pstd}{cmd:_ctrycheck} checks the countries for which data is archived in the specified directory ({cmd:path}) by extracting unique country codes from the folder names. This utility is particularly useful for managing and verifying country-specific data stored in a structured repository.{p_end}
{pstd}The program identifies and lists unique country codes by evaluating the directory structure and filename patterns. It supports filtering based on {cmd:master} and {cmd:adaptation} file types.{p_end}

{title:Filename Patterns}
{p 6 16 2}
- {cmd:<country>_<year>_<survey>_<vintage>_m}
{p_end}
{p 6 16 2}
- {cmd:<country>_<year>_<survey>_<mastervintage>_m_<adaptationvintage>_a_<adaptationname>}
{p_end}

{title:Folder Structure Patterns}
{p 6 16 2}
- {cmd:datalib/<country>/<country>_<year>_<survey>/<country>_<year>_<survey>_<vintage>_m/}{p_end}
{p 6 16 2}
- {cmd:datalib/<country>/<country>_<year>_<survey>/<country>_<year>_<survey>_<mastervintage>_m_<adaptationvintage>_a_<adaptationname>/}{p_end}

{title:Options}
{synoptset 27 tabbed}{...}
{synopthdr:Options}
{synoptline}
{synopt:{opt path(string)}}Specifies the directory path to check for ctry codes. This option is required.{p_end}
{synopt:{opt master}}Indicates that the program should check for master files. This option is optional.{p_end}
{synopt:{opt adaptation}}Indicates that the program should check for adaptation files. This option is optional.{p_end}
{synoptline}

{title:Examples}
{p 6 16 2}Lists all unique country codes found in the {cmd:D:\datalib\} directory.{p_end}
{p 8 12}{stata "_dtlb_ctrycheck , path(D:\datalib\)" :. _ctrycheck , path(D:\datalib\)}{p_end}

{p 6 16 2}Lists all unique country codes found in the {cmd:D:\datalib\BRA\} directory.{p_end}
{p 8 12}{stata "_dtlb_ctrycheck , path(D:\datalib\BRA\)" :. _ctrycheck , path(D:\datalib\BRA\)}{p_end}

{p 6 16 2}Lists all unique country codes found in the {cmd:D:\datalib\BRA\BRA_2012_PNADC} directory.{p_end}
{p 8 12}{stata "_dtlb_ctrycheck , path(D:\datalib\BRA\BRA_2012_PNADC)" :. _ctrycheck , path(D:\datalib\BRA\BRA_2012_PNADC")}{p_end}

{title:Saved Results}
{pstd}{cmd:_ctrycheck} saves the following in {cmd:r()}:{p_end}
{synoptset 20 tabbed}
{synopthdr:Results}
{synoptline}
{synopt:{cmd:r(ctrylist)}}List of unique country codes{p_end}
{synopt:{cmd:r(ctrynumb)}}Number of unique country codes found{p_end}
{synoptline}

{title:Authors}
{p 4 4 2}Joao Pedro Azevedo, UNICEF (jpazevedo@unicef.org){p_end}
{p 4 4 2}Minh Cong Nguyen, World Bank{p_end}

{title:Version}
{p 4 4 2}1.0.2{p_end}

{title:Date}
{p 4 4 2}2024-08-15{p_end}

{title:Also see}

{psee}
Supplementary functions: {helpb datalib} {helpb _dtlb_load} {helpb _dtlb_mkdir} {helpb _dtlb_ctrycheck} {helpb _dtlb_svycheck} {helpb _dtlb_vcheck} {helpb _dtlb_adaptcheck}
{p_end}