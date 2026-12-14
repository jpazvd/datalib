"""Build qa/fixtures/portable: a library, and its catalogue and index as
another machine saved them.

The cross-language fixture of internal/index_catalogue_portability_plan.md
(section 9). ``lib/`` is a four-vintage library whose marker carries an id.
``host-a/`` holds the catalogue and the index of that library as a computer
called HOST-A saved them: root ``X:/lib``, network address
``//host-a.invalid/share/lib`` (a reserved name, so a probe of it fails at
once rather than after a network timeout), the library's id, and the name
``portable``. Stata, R and Python read ``host-a/`` and must find this
machine's root for it by the same rules (section 6.2, step 3), give the same
rows and the same ``abspath``, refuse the same damaged copy, and stop the same
way when nothing matches.

Deterministic: fixed stamps and walk ids, LF line endings, and the sidecars'
rows, bytes and SHA-256 computed here from the bytes written. The files are
committed; run this again only after changing the layout below:

    python qa/fixtures/portable/make_portable.py
"""

from __future__ import annotations

import hashlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
LIB = HERE / "lib"
OUT = HERE / "host-a"

LIBRARY_ID = "5e1f7a2c-0b3d-4c6e-9f81-a2b4c6d8e0f1"
LIBRARY_NAME = "portable"
HOST = "HOST-A"
USER = "qa"
ROOT = "X:/lib"
ROOT_UNC = "//host-a.invalid/share/lib"
CAT_WALK = "20261201T090000_HOST-A"
CAT_STAMP = "2026-12-01T09:00:00"
IDX_WALK = "20261201T091500_HOST-A"
IDX_STAMP = "2026-12-01T09:15:00"

# country, year, survey, master version, adaptation version, collection
VINTAGES = [
    ("XAA", 2015, "XHS", 1, None, ""),
    ("XAA", 2015, "XHS", 2, None, ""),
    ("XAA", 2015, "XHS", 2, 1, "EDU"),
    ("XAB", 2018, "XLF", 1, None, ""),
]

MARKER = (
    "# datalib library marker\n"
    "#\n"
    "# The portable fixture (qa/fixtures/portable/make_portable.py). The id is\n"
    "# what lets a catalogue saved on another machine be matched to this folder.\n"
    "demo: true\n"
    f"id: {LIBRARY_ID}\n"
)

README = "Portable fixture vintage: folders only, no data.\n"

CAT_COLS = ["country", "year", "survey", "version", "kind", "adaptation",
            "aversion", "relpath", "has_yaml", "producer", "license",
            "modules", "library", "walk_id"]
IDX_COLS = ["walk_id", "relpath", "parent", "name", "ext", "depth", "is_dir",
            "bytes", "looks_grammar"]


def vintage_relpath(c, y, s, vm, va, col):
    sv = f"{c}_{y}_{s}"
    v = f"{sv}_v{vm:02d}_M"
    if va is not None:
        v = f"{v}_v{va:02d}_A_{col}"
    return f"{c}/{sv}/{v}"


def write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text.encode("utf-8"))


def q(v: str) -> str:
    return '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"'


def sidecar(kind, walk_id, created, walk_lines, name, body: bytes, cols):
    rows = body.decode("utf-8").count("\n") - 1
    lines = [
        "format: 1",
        f"kind: {q(kind)}",
        f"walk_id: {q(walk_id)}",
        f"created: {q(created)}",
        f"host: {q(HOST)}",
        f"user: {q(USER)}",
        f"os: {q('Windows')}",
        f"platform: {q('Stata 17')}",
        f"datalib: {q('2.2.0')}",
        "library:",
        f"  id: {q(LIBRARY_ID)}",
        f"  name: {q(LIBRARY_NAME)}",
        f"  root: {q(ROOT)}",
        f"  root_unc: {q(ROOT_UNC)}",
        "walk:",
        *walk_lines,
        "file:",
        f"  name: {q(name)}",
        f"  rows: {rows}",
        f"  bytes: {len(body)}",
        f"  sha256: {q(hashlib.sha256(body).hexdigest())}",
        "  columns: [" + ", ".join(q(c) for c in cols) + "]",
    ]
    return "\n".join(lines) + "\n"


def build_lib() -> list[str]:
    write(LIB / ".datalib" / "marker", MARKER)
    rels = [vintage_relpath(*v) for v in VINTAGES]
    for r in rels:
        write(LIB / r / "Doc" / "README.md", README)
    return rels


def build_catalogue(rels) -> None:
    out = [",".join(CAT_COLS)]
    for (c, y, s, vm, va, col), r in zip(VINTAGES, rels):
        kind = "master" if va is None else "adaptation"
        av = "" if va is None else f"v{va:02d}"
        out.append(",".join([c, str(y), s, f"v{vm:02d}", kind, col, av, r,
                             "0", "", "", "", "lib", CAT_WALK]))
    body = ("\n".join(out) + "\n").encode("utf-8")
    (OUT).mkdir(parents=True, exist_ok=True)
    (OUT / "catalog.csv").write_bytes(body)
    walk = ["  complete: true", f"  n_vintages: {len(rels)}", "  seconds: 0.4"]
    write(OUT / "catalog.yml",
          sidecar("catalog", CAT_WALK, CAT_STAMP, walk, "catalog.csv", body, CAT_COLS))


def build_index() -> None:
    # Breadth-first from the root, as datalib_index walks: the files of each
    # folder in name order, folders queued in name order. Files only (no dirs).
    rows, ndirs, queue = [], 0, [("", 0)]
    while queue:
        rel, depth = queue.pop(0)
        here = LIB / rel if rel else LIB
        for p in sorted(here.iterdir(), key=lambda p: p.name.lower()):
            prel = f"{rel}/{p.name}" if rel else p.name
            if p.is_dir():
                ndirs += 1
                queue.append((prel, depth + 1))
            else:
                ext = p.suffix[1:].lower() if p.suffix else "none"
                rows.append([IDX_WALK, prel, rel or ".", p.name, ext,
                             str(depth + 1), "0", "", "0"])
    body = ("\n".join([",".join(IDX_COLS)] + [",".join(r) for r in rows]) + "\n").encode("utf-8")
    (OUT / "index.csv").write_bytes(body)
    walk = [f"  path: {q('.')}", "  maxdepth: 0", "  maxnodes: 400",
            f"  pattern: {q('*')}", "  sizes: false", "  dirs: false",
            "  complete: true", f"  stopped_by: {q('')}",
            f"  nodes: {ndirs + 1}", f"  n_files: {len(rows)}",
            f"  n_dirs: {ndirs}", "  bytes: -1", "  seconds: 1.2"]
    write(OUT / "index.yml",
          sidecar("index", IDX_WALK, IDX_STAMP, walk, "index.csv", body, IDX_COLS))


if __name__ == "__main__":
    rels = build_lib()
    build_catalogue(rels)
    build_index()
    print(f"wrote {LIB.relative_to(HERE.parent)} and {OUT.relative_to(HERE.parent)}")
