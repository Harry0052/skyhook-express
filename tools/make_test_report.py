#!/usr/bin/env python3
"""Builds docs/TEST_REPORT.md from the raw evidence in docs/evidence/.

    python3 tools/make_test_report.py            (run from the project folder)

Every number and every PASS in the report is read from a log written by
tools/collect_evidence.sh; nothing is typed in by hand. docs/test_map.json says
which automated test (or play-through check) covers each blueprint test and each
case of the regression matrix. A row whose evidence is missing is reported as
NOT RUN or FAIL, never as PASS. Exit status is non-zero if anything failed.
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
EV = os.path.join(ROOT, "docs", "evidence")


def read(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def load_tests():
    """{test name: (status, checks)} and the RESULT line, from test_log.txt."""
    tests = {}
    result = ""
    for line in read(os.path.join(EV, "test_log.txt")).splitlines():
        m = re.match(r"^(PASS|FAIL)\s+(\S+)\s+\((\d+) checks", line)
        if m:
            tests[m.group(2)] = (m.group(1), int(m.group(3)))
        if line.startswith("RESULT:"):
            result = line[len("RESULT:"):].strip()
    return tests, result


# play-throughs that repeat a screen size with the "Larger text" setting on
TEXT_RUNS = ("large_text", "notch_large_text")


def load_bots():
    """[(label, report dict)] for every play-through, in a stable order."""
    out = []
    for path in sorted(glob.glob(os.path.join(EV, "bot_smoke_*.json"))):
        label = os.path.basename(path)[len("bot_smoke_"):-len(".json")]
        try:
            out.append((label, json.loads(read(path))))
        except ValueError:
            out.append((label, {"passed": False, "failures": ["report could not be read"], "steps": []}))
    out.sort(key=lambda item: (item[0] in TEXT_RUNS, item[0]))
    return out


def notch_size(env_lines):
    """The screen size that was run with simulated safe-area insets.

    collect_evidence.sh applies them to the first size it runs; newer versions
    say which in environment.txt, older ones are read from the script's default.
    """
    for line in env_lines:
        m = re.search(r"notch insets.*?(\d+x\d+)", line)
        if m:
            return m.group(1)
    m = re.search(r'SIZES="\$\{SIZES:-(\d+x\d+)', read(os.path.join(ROOT, "tools", "collect_evidence.sh")))
    return m.group(1) if m else ""


def ok_steps(report):
    return [s[4:] for s in report.get("steps", []) if s.startswith("ok: ")]


def evidence_status(row, tests, bots):
    """('PASS' | 'FAIL' | 'NOT RUN', detail text) for one mapping row."""
    if row.get("manual"):
        return "NOT RUN", "needs a physical device"
    names = row.get("tests", [])
    checks = row.get("bot", [])
    if not names and not checks and not any(row.get(k) for k in ("soak", "sizes", "bot_label", "large_text")):
        return "NOT RUN", "no automated check"
    problems = []
    plain = [(label, rep) for label, rep in bots if label not in TEXT_RUNS]
    if row.get("soak"):
        soak_text = read(os.path.join(EV, "soak.json"))
        if not soak_text or not json.loads(soak_text).get("passed"):
            problems.append("the soak run did not pass")
    if row.get("sizes") and sum(1 for _, rep in plain if rep.get("passed")) < int(row["sizes"]):
        problems.append("fewer than %d screen sizes passed" % int(row["sizes"]))
    if row.get("bot_label") and not any(label == row["bot_label"] and rep.get("passed") for label, rep in bots):
        problems.append("the %s play-through did not pass" % row["bot_label"])
    if row.get("large_text"):
        text_runs = [rep for label, rep in bots if label in TEXT_RUNS]
        if not text_runs or not all(rep.get("passed") for rep in text_runs):
            problems.append("a larger-text play-through did not pass")
    for name in names:
        if name not in tests:
            problems.append("test `%s` was not found in the log" % name)
        elif tests[name][0] != "PASS":
            problems.append("test `%s` FAILED" % name)
    for text in checks:
        seen = [label for label, rep in bots if rep.get("passed") and any(text in s for s in ok_steps(rep))]
        if len(seen) < len(bots) or not bots:
            problems.append("play-through check \"%s\" passed in %d of %d runs" % (text, len(seen), len(bots)))
    if problems:
        return "FAIL", "; ".join(problems)
    return "PASS", ""


def covered_by(row):
    parts = ["`%s`" % n.split("::")[-1] for n in row.get("tests", [])]
    parts += ["play-through: \"%s\"" % t for t in row.get("bot", [])]
    if row.get("soak"):
        parts.append("soak run")
    if row.get("sizes"):
        parts.append("play-through at %d screen sizes" % int(row["sizes"]))
    if row.get("bot_label"):
        parts.append("play-through at %s" % row["bot_label"].replace("x", " x "))
    if row.get("large_text"):
        parts.append("play-through with larger text")
    if row.get("how"):
        parts.insert(0, row["how"])
    return "<br>".join(parts) if parts else "-"


def main():
    spec = json.loads(read(os.path.join(ROOT, "docs", "test_map.json")) or "{}")
    title = spec.get("title", os.path.basename(ROOT))
    tests, result = load_tests()
    bots = load_bots()
    env = read(os.path.join(EV, "environment.txt")).strip().splitlines()
    failed = False
    out = []
    w = out.append

    w("# Test report - %s" % title)
    w("")
    w("This file is generated by `tools/make_test_report.py` from the raw logs in")
    w("[`docs/evidence/`](evidence/). Nothing in it is typed in by hand: a row says PASS")
    w("only if the log of an automated check that actually ran says so.")
    w("")
    for line in env:
        if not line.startswith("=="):
            w("- %s" % line)
    w("")

    # ---- summary -------------------------------------------------------------
    w("## Summary")
    w("")
    w("| Check | Result |")
    w("|---|---|")
    m = re.match(r"(\d+) passed, (\d+) failed, (\d+) checks", result)
    if m:
        bad = int(m.group(2))
        failed |= bad > 0 or int(m.group(1)) == 0
        w("| Headless tests | **%s** - %s tests passed, %s failed, %s individual checks |" % ("PASS" if bad == 0 else "FAIL", m.group(1), m.group(2), "{:,}".format(int(m.group(3)))))
    else:
        failed = True
        w("| Headless tests | **NOT RUN** - no result line in `evidence/test_log.txt` |")
    notch = notch_size(env)
    for label, rep in bots:
        passed = bool(rep.get("passed"))
        failed |= not passed
        steps = len(rep.get("steps", []))
        checks = len(ok_steps(rep))
        if label == "large_text":
            name = "Play-through, larger text (smallest screen)"
        elif label == "notch_large_text":
            name = "Play-through, larger text on a notched phone (first screen size, simulated insets)"
        else:
            name = "Play-through %s" % label.replace("x", " x ")
        if label == notch:
            name += " (with simulated notch insets)"
        detail = "%d checks passed, %d steps" % (checks, steps) if passed else "; ".join(rep.get("failures", [])[:3])
        w("| %s | **%s** - %s |" % (name, "PASS" if passed else "FAIL", detail))
    if not bots:
        failed = True
        w("| Play-through | **NOT RUN** |")
    soak_text = read(os.path.join(EV, "soak.json"))
    if soak_text:
        soak = json.loads(soak_text)
        passed = bool(soak.get("passed"))
        failed |= not passed
        facts = [s for s in soak.get("steps", []) if not s.startswith("ok: ")]
        w("| Soak (random input) | **%s** - %s |" % ("PASS" if passed else "FAIL", "; ".join(facts) if passed else "; ".join(soak.get("failures", [])[:3])))
    else:
        failed = True
        w("| Soak (random input) | **NOT RUN** |")
    for sweep in spec.get("sweeps", []):
        text = read(os.path.join(ROOT, sweep["file"]))
        lines = [l for l in text.splitlines() if l.startswith(tuple(sweep.get("prefixes", [])))]
        if lines:
            good = all(re.search(sweep.get("ok_pattern", r"\b0 (failed|deaths|problems)"), l) for l in lines[:1])
            failed |= not good
            w("| %s | **%s** - %s (`%s`) |" % (sweep["label"], "PASS" if good else "FAIL", " ".join(lines), sweep["file"]))
        else:
            failed = True
            w("| %s | **NOT RUN** - `%s` is missing |" % (sweep["label"], sweep["file"]))
    android = read(os.path.join(EV, "export_android.txt"))
    if "Verifies" in android:
        size = re.search(r": (\d+) bytes", android)
        schemes = re.findall(r"Verified using (v\d) scheme[^:]*: true", android)
        leaked = re.search(r"must be 0\): (\d+)", android)
        data = re.search(r"data files packaged: (\d+)", android)
        good = leaked is not None and leaked.group(1) == "0"
        failed |= not good
        w("| Android debug APK | **%s** - built (%.1f MB, arm64), signature verified (%s), %s data files packaged, %s test/tool files packaged |" % (
            "PASS" if good else "FAIL", int(size.group(1)) / 1e6 if size else 0.0, " + ".join(schemes), data.group(1) if data else "?", leaked.group(1) if leaked else "?"))
    else:
        failed = True
        w("| Android debug APK | **FAIL / NOT RUN** - see `evidence/export_android.txt` |")
    web = read(os.path.join(EV, "export_web.txt"))
    if "index.wasm" in web and "EXPORT FAILED" not in web:
        note = spec.get("web_note", "exported; not opened in a browser for this report")
        w("| Web export | **BUILT** - %s |" % note)
    else:
        w("| Web export | **NOT RUN** |")
    w("| iOS export | **NOT RUN** - needs macOS with Xcode; steps are in [EXPORT.md](EXPORT.md) |")
    w("| Physical phone or tablet | **NOT RUN** - see [MANUAL_TEST.md](MANUAL_TEST.md) |")
    w("")

    # ---- blueprint tests -----------------------------------------------------------
    if spec.get("blueprint"):
        w("## Game-specific tests from the blueprint")
        w("")
        w("| Test | Requirement | Covered by | Result |")
        w("|---|---|---|---|")
        for row in spec["blueprint"]:
            status, detail = evidence_status(row, tests, bots)
            failed |= status == "FAIL"
            w("| %s | %s | %s | **%s**%s |" % (row["id"], row["text"], covered_by(row), status, (" - " + detail) if detail else ""))
        w("")

    # ---- regression matrix ---------------------------------------------------------
    if spec.get("matrix"):
        w("## Universal regression matrix")
        w("")
        w("| Case | How it was checked | Result |")
        w("|---|---|---|")
        for row in spec["matrix"]:
            status, detail = evidence_status(row, tests, bots)
            failed |= status == "FAIL"
            w("| %s | %s | **%s**%s |" % (row["case"], covered_by(row), status, (" - " + detail) if detail else ""))
        w("")

    # ---- everything that ran -----------------------------------------------------------
    w("## All headless tests")
    w("")
    if tests:
        by_file = {}
        for name, (status, checks) in tests.items():
            by_file.setdefault(name.split("::")[0], []).append((name.split("::")[-1], status, checks))
        for file_name in sorted(by_file):
            rows = by_file[file_name]
            w("**%s** - %d tests, %s checks" % (file_name, len(rows), "{:,}".format(sum(r[2] for r in rows))))
            w("")
            for test, status, checks in rows:
                w("- %s `%s` (%d checks)" % (status, test, checks))
            w("")
    else:
        w("No tests were found in the log.")
        w("")
    main_bot = next((rep for label, rep in bots if label not in TEXT_RUNS), None)
    if main_bot:
        w("## What the play-through does")
        w("")
        w("The play-test bot starts the real game and drives it with real touch events.")
        w("Screenshots from the first run are in [`evidence/screens/`](evidence/screens/).")
        w("")
        for step in main_bot.get("steps", []):
            if step.startswith("ok: "):
                w("  - %s" % step[4:])
            elif step.startswith("shot: "):
                w("  - *screenshot %s*" % step[6:])
            else:
                w("- **%s**" % step)
        w("")
    if spec.get("not_tested"):
        w("## Not tested")
        w("")
        for line in spec["not_tested"]:
            w("- %s" % line)
        w("")
    w("## Reproduce")
    w("")
    w("```bash")
    w("tools/collect_evidence.sh")
    w("```")
    w("")
    w("```bash")
    w("python3 tools/make_test_report.py")
    w("```")
    w("")
    with open(os.path.join(ROOT, "docs", "TEST_REPORT.md"), "w", encoding="utf-8") as f:
        f.write("\n".join(out))
    print("docs/TEST_REPORT.md written (%s)" % ("some checks FAILED" if failed else "all recorded checks passed"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
