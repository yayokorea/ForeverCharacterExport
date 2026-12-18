"""Validate release inputs and build the two artifacts used by the tag workflow."""
import argparse
from pathlib import Path
import re
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


ADDON_NAME = "ForeverCharacterExport"
ROOT = Path(__file__).resolve().parent.parent
VERSION_TAG = re.compile(r"v[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?")
SECTION_HEADING = re.compile(r" {0,3}#{1,2}(?:[ \t]|$)")
FENCE = re.compile(r" {0,3}(`{3,}|~{3,})(.*)")


LUA_TOKEN = re.compile(rb"""--|["']|\[=*\[""")
LUA_LONG = re.compile(rb"\[(=*)\[")
LUA_NEWLINES = re.compile(rb"[\r\n]+")
LUA_SHORT = {
    b'"': re.compile(rb'"(?:[^"\\]|\\[\s\S])*"'),
    b"'": re.compile(rb"'(?:[^'\\]|\\[\s\S])*'"),
}


def lua_long_end(source, opener):
    closer = b"]" + opener[1] + b"]"
    end = source.find(closer, opener.end())
    if end < 0:
        raise ValueError("Unterminated Lua long bracket")
    return end + len(closer)


def strip_lua_comments(source):
    """Remove Lua 5.1 comments without changing strings, line numbers or token boundaries."""
    chunks = []
    scan = start = 0
    while (token := LUA_TOKEN.search(source, scan)) is not None:
        marker = token[0]
        if marker == b"--":
            opener = LUA_LONG.match(source, token.end())
            if opener:
                scan = lua_long_end(source, opener)
            else:
                newline = LUA_NEWLINES.search(source, token.end())
                scan = newline.start() if newline else len(source)
            chunks.append(source[start:token.start()])
            # A space prevents adjacent tokens from joining; retain every original newline.
            newlines = LUA_NEWLINES.findall(source, token.start(), scan)
            chunks.append(b" " + b" ".join(newlines))
            # A mixed CR/LF pair counts as one Lua newline. Keep the closing delimiter's separation.
            if newlines and newlines[-1][-1:] + source[scan:scan + 1] in (b"\r\n", b"\n\r"):
                chunks.append(b" ")
            start = scan
        elif marker in LUA_SHORT:
            literal = LUA_SHORT[marker].match(source, token.start())
            if not literal:
                raise ValueError("Unterminated Lua quoted string")
            scan = literal.end()
        else:
            scan = lua_long_end(source, LUA_LONG.match(source, token.start()))
    chunks.append(source[start:])
    return b"".join(chunks)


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
            if path.name.endswith(".DS_Store"):
                continue
            name = path.relative_to(addon_dir.parent).as_posix()
            if path.is_file() and path.suffix.lower() == ".lua":
                try:
                    stripped = strip_lua_comments(path.read_bytes())
                except ValueError as error:
                    raise ValueError(f"{name}: {error}") from error
                archive.writestr(ZipInfo.from_file(path, name), stripped, compress_type=ZIP_DEFLATED)
            else:
                archive.write(path, name)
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
