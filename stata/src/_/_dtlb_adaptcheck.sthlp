{smcl}
{hline}
{help datalib}{right:Version 2.3.0}
{cmd:help _dtlb_adaptcheck}{right:Author: Joao Pedro Azevedo}
{right:Date: 2026-12-15}
{hline}

{title:Title}
{p2colset 9 24 22 2}{...}
{p2col :_dtlb_adaptcheck}{hline 2}Datalib Adaptation Check Utility.{p_end}
{p2colreset}{...}

{title:Syntax}
{p 6 16 2}{cmd:_dtlb_adaptcheck}, {cmd:path(string)}{p_end}

{title:Description}
{pstd}{cmd:_dtlb_adaptcheck} lists the adaptation folders under a survey folder: every subfolder whose name contains {cmd:_a_}, by the collection named after it. It reads folder names only and changes nothing.{p_end}
{pstd}A collection is listed once per folder, so one with two adaptation vintages appears twice. For vintage numbers, see {helpb _dtlb_vcheck}.{p_end}

{title:Filename Patterns}
{p 6 16 2}
- {cmd:<country>_<year>_<survey>_<mastervintage>_m_<adaptationvintage>_a_<adaptationname>}
{p_end}

{title:Folder Structure Patterns}
{p 6 16 2}
- {cmd:datalib/<country>/<country>_<year>_<survey>/<country>_<year>_<survey>_<mastervintage>_m_<adaptationvintage>_a_<adaptationname>/}
{p_end}

{title:Examples}
{p 6 16 2}Checks the availability of adaptation files for the 2012 PNADC survey in Brazil.{p_end}
{p 8 12}{stata "_dtlb_adaptcheck , path(D:\datalib\BRA\BRA_2012_PNADC)" : _dtlb_adaptcheck , path(D:\datalib\BRA\BRA_2012_PNADC)"}{p_end}

{p 6 16 2}Checks the availability of adaptation files for the 2019 MICS survey in Bangladesh.{p_end}
{p 8 12}{stata "_dtlb_adaptcheck , path(D:\datalib\BGD\BGD_2019_MICS)" : _dtlb_adaptcheck , path(D:\datalib\BGD\BGD_2019_MICS)"}{p_end}

{p 6 16 2}Checks the availability of adaptation files for the 2001 PNAD survey in Brazil.{p_end}
{p 8 12}{stata "_dtlb_adaptcheck , path(D:\datalib\BRA\BRA_2001_PNAD)" : _dtlb_adaptcheck , path(D:\datalib\BRA\BRA_2001_PNAD)"}{p_end}

{title:Saved Results}
{pstd}{cmd:_dtlb_adaptcheck} saves the following in {cmd:r()}:{p_end}
{synoptset 20 tabbed}
{synopthdr:Results}
{synoptline}
{synopt:{cmd:r(adaptations)}}the collection of each adaptation folder found, upper case, one word per folder; {cmd:0} when there is none{p_end}
{synopt:{cmd:r(adaptcount)}}the number of adaptation folders found{p_end}
{synoptline}

{title:Authors}
{p 4 4 2}Joao Pedro Azevedo, UNICEF (jpazevedo@unicef.org){p_end}
{p 4 4 2}Minh Cong Nguyen, World Bank{p_end}

{title:Version}
{p 4 4 2}1.0.2{p_end}

{title:Date}
{p 4 4 2}2024-08-18{p_end}

{title:Version History}
{pstd}{bf:v1.0.0} (2024-08-18): Initial release with functionality for checking the availability and consistency of adaptation files within the datalib repository.{p_end}

{title:Also see}

{psee}
Supplementary functions: {helpb datalib} {helpb _dtlb_load} {helpb _dtlb_mkdir} {helpb _dtlb_ctrycheck} {helpb _dtlb_svycheck} {helpb _dtlb_vcheck} {helpb _dtlb_adaptcheck}
{p_end}
