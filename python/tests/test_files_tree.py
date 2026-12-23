"""Doc and Programs are listed with their sub-folders (#242).

The folder convention files documents in Doc/Questionnaires, Doc/Reports and
Doc/Technical, which the default folder plan creates, and allows sub-folders
in Programs. ``files()`` read the top level only, so a vintage laid out the
standard way listed no documents at all. Stata's ``_dl_lstree`` and R's
``dl_list_tree()`` walk the same way; ``tests/cases_files.csv`` f06-f09 pin the
shared cases, and these pin what a tiny fixture cannot: the order, the
dot-folder, a link to a folder, the depth limit, and the data sections
staying flat.
"""

from __future__ import annotations

import os
from pathlib import Path

import pytest

import datalib as dl

STEM = "XAA_2015_XHS_v01_M"


def _touch(p: Path) -> None:
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(b"x\n")


def _vintage(tmp_path: Path) -> tuple[Path, Path]:
    root = tmp_path / "lib"
    v = root / "XAA" / "XAA_2015_XHS" / STEM
    for d in ("Data/Stata", "Doc", "Programs"):
        (v / d).mkdir(parents=True, exist_ok=True)
    return root, v


def _rel(got: list[Path], base: Path) -> list[str]:
    return [p.relative_to(base).as_posix() for p in got]


def test_doc_lists_its_sub_folders_in_tree_order(tmp_path: Path) -> None:
    root, v = _vintage(tmp_path)
    for f in ("Doc/top.pdf",
              "Doc/Reports/b.pdf",
              "Doc/Reports/a.txt",
              "Doc/Reports/a.txt.provenance.json",
              "Doc/Reports/old/x.csv",
              "Doc/Technical/codes.xlsx",
              "Doc/.hidden/secret.txt"):
        _touch(v / f)
    got = dl.files("XAA", 2015, "XHS", section="doc", kind="master", root=root)
    # the folder's own files first, then each sub-folder in turn; the sidecar
    # and the dot-folder are not listed
    assert _rel(got, v / "Doc") == [
        "top.pdf",
        "Reports/a.txt",
        "Reports/b.pdf",
        "Reports/old/x.csv",
        "Technical/codes.xlsx",
    ]
    assert all(p.is_file() for p in got)


def test_pattern_is_matched_on_the_file_name(tmp_path: Path) -> None:
    root, v = _vintage(tmp_path)
    for f in ("Doc/top.pdf", "Doc/Reports/b.PDF", "Doc/Reports/a.txt"):
        _touch(v / f)
    pdf = dl.files("XAA", 2015, "XHS", section="doc", kind="master",
                   pattern="*.pdf", root=root)
    assert _rel(pdf, v / "Doc") == ["top.pdf", "Reports/b.PDF"]
    # a folder's name is not the file's: nothing matches
    assert dl.files("XAA", 2015, "XHS", section="doc", kind="master",
                    pattern="Reports*", root=root) == []


def test_programs_lists_its_sub_folders(tmp_path: Path) -> None:
    root, v = _vintage(tmp_path)
    _touch(v / "Programs" / "clean" / "make.do")
    got = dl.files("XAA", 2015, "XHS", section="programs", kind="master", root=root)
    assert _rel(got, v / "Programs") == ["clean/make.do"]


def test_data_sections_stay_flat(tmp_path: Path) -> None:
    root, v = _vintage(tmp_path)
    _touch(v / "Data" / "Stata" / f"{STEM}_hh.dta")
    _touch(v / "Data" / "Stata" / "old" / f"{STEM}_hh.dta")
    got = dl.files("XAA", 2015, "XHS", section="data", kind="master", root=root)
    assert _rel(got, v / "Data" / "Stata") == [f"{STEM}_hh.dta"]


def test_the_walk_stops_twenty_levels_down(tmp_path: Path) -> None:
    root, v = _vintage(tmp_path)
    d = v / "Doc"
    for level in range(23):          # a file at levels 0..22
        _touch(d / f"f{level:02d}.txt")
        d = d / f"l{level + 1:02d}"
    got = dl.files("XAA", 2015, "XHS", section="doc", kind="master", root=root)
    # levels 0..20 are walked; 21 and 22 are below the limit
    assert sorted(p.name for p in got) == [f"f{k:02d}.txt" for k in range(21)]


def _link_dir(link: Path, target: Path) -> bool:
    """A link to a folder: a junction on Windows, which needs no privilege,
    a symbolic link elsewhere. False when this machine cannot make one."""
    try:
        if os.name == "nt":
            import _winapi

            _winapi.CreateJunction(str(target), str(link))
        else:
            os.symlink(target, link, target_is_directory=True)
    except (OSError, ImportError, AttributeError):
        return False
    return True


def test_a_link_to_a_folder_is_walked_like_the_folder(tmp_path: Path) -> None:
    # Stata's `: dir ... dirs` lists a link as a folder and cannot tell the
    # two apart, so all three languages follow it (measured on a junction).
    root, v = _vintage(tmp_path)
    shared = tmp_path / "shared"
    _touch(shared / "sub" / "a.txt")
    _touch(v / "Doc" / "t.txt")
    if not _link_dir(v / "Doc" / "jn", shared):
        pytest.skip("this machine cannot make a link to a folder")
    got = dl.files("XAA", 2015, "XHS", section="doc", kind="master", root=root)
    assert _rel(got, v / "Doc") == ["t.txt", "jn/sub/a.txt"]


def test_a_missing_or_empty_doc_is_an_empty_list(tmp_path: Path) -> None:
    root, v = _vintage(tmp_path)
    (v / "Doc" / "Reports").mkdir()
    assert dl.files("XAA", 2015, "XHS", section="doc", kind="master", root=root) == []
    (v / "Programs").rmdir()
    assert dl.files("XAA", 2015, "XHS", section="programs", kind="master", root=root) == []
