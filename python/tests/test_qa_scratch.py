"""Every Stata suite keeps its scratch out of the operator's home (#229).

qa/_qa_scratch.do points the per-user catalogue copies -- and the folder
datalib 2.1 used, and the configuration file -- at the run's scratch folder.
run_tests.do includes it once, so the gate never wrote into ~/.datalib. A
suite run on its own did, unless it included the file itself, and 13 of the 16
did not: test_config_seam.do, run alone, left copies of the test fixture in
the real ~/.datalib/catalog_cache, which `datalib config, list` then showed as
a library.

So each suite that run_tests.do runs must

  - include qa/_qa_scratch.do before its first datalib command, and
  - include qa/_qa_scratch_end.do after it, which undoes the settings when the
    suite made the folder itself and does nothing under run_tests.do.

verify_install.do is exempt from the second: it has its own cleanup, which
also removes the folder only when the run passed.

This reads the do-files as text. A command is a non-comment line that starts
with one of datalib's commands, optionally after quietly/capture/noisily.
"""

import re
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
QA = ROOT / "qa"

START = re.compile(r'^\s*include\s+"[^"]*qa/_qa_scratch\.do"', re.M)
END = re.compile(r'^\s*include\s+"[^"]*qa/_qa_scratch_end\.do"', re.M)
PREFIX = r"(?:(?:quietly|qui|noisily|noi|capture|cap)\s+)*"
COMMAND = re.compile(
    r"^\s*" + PREFIX + r"(?:datalib(?:_\w+)?|_dtlb_\w+|__dtlb_\w+|_dl_\w+|getuserconfig|nada)\b"
)
OWN_CLEANUP = {"verify_install"}


def suites():
    text = (QA / "run_tests.do").read_text(encoding="utf-8")
    line = next(l for l in text.splitlines() if l.startswith("local S_file"))
    names = re.findall(r'"([A-Za-z_]+)"', line)
    assert len(names) >= 16, f"run_tests.do lists {len(names)} suites; has the list moved?"
    return names


def first_command(lines):
    for i, line in enumerate(lines):
        s = line.lstrip()
        if s.startswith("*") or s.startswith("//"):
            continue
        if COMMAND.match(line):
            return i
    return None


@pytest.mark.parametrize("name", suites())
def test_suite_includes_the_scratch_file_before_any_datalib_command(name):
    text = (QA / f"{name}.do").read_text(encoding="utf-8")
    m = START.search(text)
    assert m, (f"qa/{name}.do does not include qa/_qa_scratch.do. Run on its own, it "
               f"would write into the operator's ~/.datalib (#229).")
    lines = text.splitlines()
    at = text[: m.start()].count("\n")
    cmd = first_command(lines)
    assert cmd is None or at < cmd, (
        f"qa/{name}.do runs a datalib command at line {cmd + 1}, before it includes "
        f"qa/_qa_scratch.do at line {at + 1}.")


@pytest.mark.parametrize("name", [n for n in suites() if n not in OWN_CLEANUP])
def test_suite_undoes_the_scratch_settings_at_its_end(name):
    text = (QA / f"{name}.do").read_text(encoding="utf-8")
    s, e = START.search(text), END.search(text)
    assert e, (f"qa/{name}.do does not include qa/_qa_scratch_end.do, so a run on its "
               f"own leaves its session pointed at the scratch folder (#229).")
    assert s and s.start() < e.start(), f"qa/{name}.do includes the end file before the start file."
    before = text[: e.start()].splitlines()[-3:]
    assert any("local qa_failed" in l for l in before), (
        f"qa/{name}.do should set `local qa_failed` just before including "
        f"qa/_qa_scratch_end.do, so a failed run keeps its folder.")


def test_the_scratch_file_records_who_made_the_folder():
    text = (QA / "_qa_scratch.do").read_text(encoding="utf-8")
    assert re.search(r"^local _qa_owned\b", text, re.M), (
        "qa/_qa_scratch.do no longer sets _qa_owned; qa/_qa_scratch_end.do reads it.")
    end = (QA / "_qa_scratch_end.do").read_text(encoding="utf-8")
    assert "_qa_owned" in end and "DTLB_QA_CCPREV" in end


def test_a_run_neither_reads_nor_writes_the_operators_offline_record():
    """2.4.0: on 28 Dec 2026 CONFIG put F:, the disk holding the checkout, into
    the operator's ~/.datalib/offline_volumes.txt, and every later suite and
    session skipped F:. Each run keeps its own record in its scratch folder,
    marked loaded so the operator's is never read, and both settings go back."""
    text = (QA / "_qa_scratch.do").read_text(encoding="utf-8")
    assert re.search(r'^global dtlb_deadmemo_file `"\$\{DTLB_QA_TMP\}/', text, re.M), (
        "qa/_qa_scratch.do no longer points the offline-drive record at the scratch folder.")
    assert re.search(r"^global dtlb_deadmemo_loaded 1\b", text, re.M), (
        "qa/_qa_scratch.do no longer marks the record loaded, so the operator's is read.")
    for name in ("_qa_scratch_end.do", "run_tests.do"):
        undo = (QA / name).read_text(encoding="utf-8")
        for g in ("dtlb_deadmemo_file", "dtlb_deadmemo_loaded"):
            assert re.search(rf"^\s*global {g}\s*$", undo, re.M), (
                f"qa/{name} does not put {g} back after the run.")
