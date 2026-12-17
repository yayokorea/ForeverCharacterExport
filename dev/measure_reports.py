"""Compare readable reports with a fixed mock character. Run python dev/measure_reports.py."""

import argparse
from pathlib import Path
import subprocess
import sys

DEV = Path(__file__).resolve().parent
ROOT = DEV.parent
ADDON = "addon/ForeverCharacterExport"
BASELINE = "22fcff0aa8edd802e32f228ed0677b1e38aecf5f"
sys.path.insert(0, str(DEV / ".tools/pylib"))
from lupa.lua51 import LuaRuntime  # noqa: E402


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def render(revision, mode):
    def source(filename):
        path = f"{ADDON}/{filename}"
        data = git("show", f"{revision}:{path}") if revision else (ROOT / path).read_bytes()
        return data.decode("utf-8-sig")

    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute((DEV / "tests/prelude.lua").read_text(encoding="utf-8"))
    fixture = lua.execute((DEV / "measure_reports.lua").read_text(encoding="utf-8"))
    addon = lua.table()
    toc = source("ForeverCharacterExport.toc").splitlines()
    if "## Interface: 16001" not in toc:
        raise ValueError(f"{revision or 'working tree'} must target Interface 16001")
    version, = [line.removeprefix("## Version: ") for line in toc if line.startswith("## Version: ")]
    lua.execute('''
        local version = ...
        C_AddOns = { GetAddOnMetadata = function(addon, field)
            if addon == "ForeverCharacterExport" and field == "Version" then return version end
        end }
    ''', version)
    for line in toc:
        filename = line.strip()
        if filename.endswith(".lua"):
            lua.execute(source(filename), "ForeverCharacterExport", addon, name="@" + filename)
    report = fixture.run(addon, mode)
    if not report.startswith(f"# ForeverCharacterExport {version} |"):
        raise ValueError(f"{revision or 'working tree'} report version differs from TOC version {version}")
    return report, fixture.parameters


def counts(report):
    # Logical LF-delimited lines; no extra line for a trailing LF. Count every
    # Unicode code point, including LF and other whitespace, in the original text.
    lines = report.count("\n") + int(bool(report) and not report.endswith("\n"))
    return lines, len(report)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--baseline", default=BASELINE, help="Git revision of the comparison add-on")
    args = parser.parse_args()
    revision = git("rev-parse", "--verify", "--end-of-options", f"{args.baseline}^{{commit}}").decode("ascii").strip()
    baseline, parameters = render(revision, "summary")
    print(parameters)
    print(f"Baseline {revision}")
    print(f"Current working tree at {git('rev-parse', 'HEAD').decode('ascii').strip()}")
    if revision == BASELINE:
        print("Baseline retains native fixed output for equipment, bags, bank, quests and skills.")
    print("Reduction = (baseline - current) / baseline. Code points include line breaks.\n")
    print(f"{'Mode':<9} {'Metric':<13} {'Baseline':>9} {'Current':>9} {'Reduction':>10}")
    for mode in ("summary", "full"):
        if mode == "full":
            baseline, _ = render(revision, mode)
        current, _ = render(None, mode)
        for metric, before, after in zip(("Lines", "Code points"), counts(baseline), counts(current)):
            reduction = (before - after) / before
            print(f"{mode.title():<9} {metric:<13} {before:>9,} {after:>9,} {reduction:>10.2%}")


if __name__ == "__main__":
    main()
