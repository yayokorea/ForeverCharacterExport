"""Validate release inputs and build the two artifacts used by the tag workflow."""
import argparse
from pathlib import Path
import re
from zipfile import ZIP_DEFLATED, ZipFile


ADDON_NAME = "ForeverCharacterExport"
ROOT = Path(__file__).resolve().parent.parent
VERSION_TAG = re.compile(r"v[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?")
SECTION_HEADING = re.compile(r" {0,3}#{1,2}(?:[ \t]|$)")
FENCE = re.compile(r" {0,3}(`{3,}|~{3,})(.*)")


def toc_value(toc, key):
    prefix = f"## {key}:"
    values = [line[len(prefix):].strip() for line in toc.splitlines() if line.startswith(prefix)]
    if len(values) != 1 or not values[0]:
        raise ValueError(f"TOC must have exactly one nonblank {key} field")
    return values[0]


def changelog_body(changelog, version):
    heading = f"## {version}"
    lines = changelog.splitlines()
    boundaries = []
    matches = []
    open_fence = None

    for index, line in enumerate(lines):
        fence = FENCE.fullmatch(line)
        if open_fence:
            if (
                fence and fence[1][0] == open_fence[0]
                and len(fence[1]) >= len(open_fence) and not fence[2].strip()
            ):
                open_fence = None
            continue
        if fence and (fence[1][0] == "~" or "`" not in fence[2]):
            open_fence = fence[1]
            continue
        if SECTION_HEADING.match(line):
            boundaries.append(index)
        if line.rstrip(" \t") == heading:
            matches.append(index)

    if len(matches) != 1:
        raise ValueError(f"CHANGELOG.md must contain exactly one '{heading}' heading (found {len(matches)})")

    start = matches[0]
    end = next((index for index in boundaries if index > start), len(lines))
    body = lines[start + 1:end]
    # Remove surrounding blank lines while preserving Markdown indentation and hard breaks.
    first = next((index for index, line in enumerate(body) if line.strip()), None)
    if first is None:
        raise ValueError(f"CHANGELOG.md section '{heading}' has a blank body")
    last = max(index for index, line in enumerate(body) if line.strip())
    return "\n".join(body[first:last + 1]) + "\n"


def prepare_release(root, tag, curse_project_id, output_dir):
    if not VERSION_TAG.fullmatch(tag):
        raise ValueError(f"Invalid release tag {tag!r}, expected vMAJOR.MINOR.PATCH with an optional prerelease suffix")
    version = tag[1:]
    addon_dir = root / "addon" / ADDON_NAME
    toc = (addon_dir / f"{ADDON_NAME}.toc").read_text(encoding="utf-8-sig")
    toc_version = toc_value(toc, "Version")
    if version != toc_version:
        raise ValueError(f"Tag {tag} does not match TOC Version {toc_version}")
    project = toc_value(toc, "X-Curse-Project-ID")
    if not re.fullmatch(r"[1-9][0-9]*", curse_project_id) or project != curse_project_id:
        raise ValueError(f"Workflow CurseForge project ID {curse_project_id!r} does not match a valid TOC ID ({project!r})")

    notes = changelog_body((root / "CHANGELOG.md").read_text(encoding="utf-8-sig"), version)
    output_dir.mkdir(parents=True, exist_ok=True)
    zip_name = f"{ADDON_NAME}-{version}.zip"
    with ZipFile(output_dir / zip_name, "w", compression=ZIP_DEFLATED) as archive:
        archive.write(addon_dir, ADDON_NAME)
        for path in sorted(addon_dir.rglob("*")):
            if not path.name.endswith(".DS_Store"):
                archive.write(path, path.relative_to(addon_dir.parent).as_posix())
    (output_dir / "release-notes.md").write_text(notes, encoding="utf-8", newline="\n")
    return zip_name


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--curse-project-id", required=True)
    parser.add_argument("--output-dir", type=Path, default=Path.cwd())
    args = parser.parse_args()
    try:
        print(prepare_release(ROOT, args.tag, args.curse_project_id, args.output_dir))
    except (OSError, ValueError) as error:
        parser.exit(1, f"Release preparation failed: {error}\n")


if __name__ == "__main__":
    main()
