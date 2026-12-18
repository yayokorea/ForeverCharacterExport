"""Offline tests for changelog extraction, release validation, and ZIP packaging."""
from pathlib import Path
import struct
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

from dev.prepare_release import ADDON_NAME, ROOT, changelog_body, prepare_release, strip_lua_comments, toc_value


PROJECT_ID = "1787685"
ADDON_PATH = Path("addon") / ADDON_NAME
TOC_NAME = f"{ADDON_NAME}.toc"


class ChangelogTests(unittest.TestCase):
    def test_exact_section_preserves_markdown(self):
        changelog = (
            "# Changelog\r\n\r\n## 1.2.30\r\nOther release\r\n"
            "## 1.2.3-beta.1\r\nPrerelease\r\n## 1.2.3\r\n\r\n"
            "- First change  \r\n\r\n### Notes\r\n\r\n    indented example\r\n"
            " \t\r\n## 1.2.2\r\nPrevious release\r\n"
        )
        self.assertEqual(
            changelog_body(changelog, "1.2.3"),
            "- First change  \n\n### Notes\n\n    indented example\n",
        )
        self.assertEqual(changelog_body(changelog, "1.2.3-beta.1"), "Prerelease\n")

    def test_exact_heading_at_end_and_top_level_boundary(self):
        self.assertEqual(changelog_body("## 1.2.3\nFinal release", "1.2.3"), "Final release\n")
        self.assertEqual(changelog_body("## 1.2.3\nNotes\n# Footer\nHidden", "1.2.3"), "Notes\n")

    def test_heading_like_lines_inside_fences_are_body_text(self):
        body = "~~~~markdown\n## 1.2.3\n~~~\n## Example\n~~~~\n"
        self.assertEqual(changelog_body(f"## 1.2.3\n{body}## 1.2.2\nOld", "1.2.3"), body)
        body = "```markdown\n## 1.2.3\n```\n"
        self.assertEqual(changelog_body(f"## 1.2.3\n{body}## 1.2.2\nOld", "1.2.3"), body)

    def test_missing_duplicate_and_blank_sections_raise(self):
        cases = [
            ("## v1.2.3\nRelease\n## 1.2.3 Added\nNotes", "found 0"),
            ("## 1.2.3\nFirst\n## 1.2.3\nSecond", "found 2"),
            ("## 1.2.3\n \t\n## 1.2.2\nAnother release", "blank body"),
        ]
        for changelog, message in cases:
            with self.subTest(message=message), self.assertRaisesRegex(ValueError, message):
                changelog_body(changelog, "1.2.3")


class LuaCommentTests(unittest.TestCase):
    def test_strings_escapes_and_long_bracket_levels(self):
        literals = (
            b'local a = "-- quoted \\" text" .. \'-- quoted \\\' text\'\r\n'
            b'local b = [==[-- literal; ]] and ]=] do not close this]==]\n'
        )
        self.assertEqual(
            strip_lua_comments(literals + b"--[=[hidden ]] text\r\nstill hidden]=]\nreturn a, b -- EOF"),
            literals + b" \r\n\nreturn a, b  ",
        )

    def test_comment_preserves_token_boundaries_and_line_endings(self):
        self.assertEqual(
            strip_lua_comments(b"return 1--[[ adjacent ]]and true\r\n-- line\r\n"),
            b"return 1 and true\r\n \r\n",
        )
        # Keep LF followed by CR from collapsing into a single logical Lua newline.
        self.assertEqual(strip_lua_comments(b"--[[a\nx\rb]]"), b" \n \r")

    def test_long_comment_newline_does_not_merge_with_following_newline(self):
        for inside, outside in ((b"\r", b"\n"), (b"\n", b"\r")):
            with self.subTest(inside=inside, outside=outside):
                source = b"local x = 1 --[[hidden" + inside + b"]]" + outside + b"return x"
                self.assertEqual(
                    strip_lua_comments(source), b"local x = 1  " + inside + b" " + outside + b"return x"
                )

    def test_invalid_long_bracket_fails_instead_of_swallowing_code(self):
        with self.assertRaisesRegex(ValueError, "Unterminated Lua long bracket"):
            strip_lua_comments(b"return 1 --[=[unterminated")


class PackageTests(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.output = self.root / "dist"
        self.addon = self.root / ADDON_PATH
        (self.addon / "Locales").mkdir(parents=True)
        (self.addon / "Locales" / "koKR.lua").write_text("-- locale", encoding="utf-8")
        (self.addon / "Locales" / ".DS_Store").touch()
        (self.root / "README.md").write_text("Outside the addon", encoding="utf-8")
        self.toc = self.addon / TOC_NAME
        self.changelog = self.root / "CHANGELOG.md"

    def write_release_inputs(self, version="1.2.3", project=PROJECT_ID):
        self.toc.write_text(f"## Version: {version}\n## X-Curse-Project-ID: {project}\n", encoding="utf-8")
        self.changelog.write_text(f"# Changelog\n\n## {version}\n\n- Notes\n", encoding="utf-8")

    def test_rejects_invalid_inputs_before_creating_artifacts(self):
        cases = [
            ("1.2.3", PROJECT_ID, "Invalid release tag"),
            ("v1.2.4", PROJECT_ID, "does not match TOC Version"),
            ("v1.2.3", "999", "Workflow CurseForge project ID"),
            ("v1.2.3", "", "Workflow CurseForge project ID"),
        ]
        self.write_release_inputs()
        for tag, project, message in cases:
            with self.subTest(tag=tag, project=project), self.assertRaisesRegex(ValueError, message):
                prepare_release(self.root, tag, project, self.output)
            self.assertFalse(self.output.exists())
        self.changelog.write_text("## 1.2.3\n \n", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "blank body"):
            prepare_release(self.root, "v1.2.3", PROJECT_ID, self.output)
        self.assertFalse(self.output.exists())

    def test_rejects_ambiguous_or_absent_toc_metadata(self):
        for toc in ("", "## X-Curse-Project-ID: ", "## X-Curse-Project-ID: 1\n## X-Curse-Project-ID: 2"):
            with self.subTest(toc=toc), self.assertRaisesRegex(ValueError, "exactly one nonblank"):
                toc_value(toc, "X-Curse-Project-ID")

    def test_prerelease_zip_has_one_addon_root_and_excludes_finder_metadata(self):
        version = "1.2.3-beta.1"
        self.write_release_inputs(version)
        name = prepare_release(self.root, f"v{version}", PROJECT_ID, self.output)
        self.assertEqual(name, f"{ADDON_NAME}-{version}.zip")
        self.assertEqual((self.output / "release-notes.md").read_bytes(), b"- Notes\n")
        self.assertEqual((self.addon / "Locales" / "koKR.lua").read_bytes(), b"-- locale")
        with ZipFile(self.output / name) as archive:
            self.assertEqual(archive.read(f"{ADDON_NAME}/Locales/koKR.lua"), b" ")
            self.assertEqual(set(archive.namelist()), {
                f"{ADDON_NAME}/", f"{ADDON_NAME}/{TOC_NAME}",
                f"{ADDON_NAME}/Locales/", f"{ADDON_NAME}/Locales/koKR.lua",
            })

    def test_repository_zip_contains_toc_icon_and_every_load_entry(self):
        addon = ROOT / ADDON_PATH
        toc = (addon / TOC_NAME).read_text(encoding="utf-8-sig")
        self.assertEqual(toc_value(toc, "Interface"), "16001")
        self.assertEqual(toc_value(toc, "IconTexture"), rf"Interface\AddOns\{ADDON_NAME}\icon")
        load_entries = [line.strip() for line in toc.splitlines() if line.strip().endswith(".lua")]
        name = prepare_release(ROOT, "v" + toc_value(toc, "Version"), PROJECT_ID, self.output)
        with ZipFile(self.output / name) as archive:
            self.assertIsNone(archive.testzip())
            for path in [TOC_NAME, "Bindings.xml", "icon.tga", "LICENSE"]:
                self.assertEqual(archive.read(f"{ADDON_NAME}/{path}"), (addon / path).read_bytes())
            for path in load_entries:
                self.assertEqual(archive.read(f"{ADDON_NAME}/{path}"), strip_lua_comments((addon / path).read_bytes()))
            first_lua = load_entries[0]
            self.assertNotEqual(archive.read(f"{ADDON_NAME}/{first_lua}"), (addon / first_lua).read_bytes())
            icon = archive.read(f"{ADDON_NAME}/icon.tga")
            self.assertEqual(icon[:3], bytes((0, 0, 2)))  # No ID or color map, uncompressed true color.
            self.assertEqual(struct.unpack_from("<HHBB", icon, 12), (128, 128, 32, 8))
            alpha = icon[21:18 + 128 * 128 * 4:4]
            self.assertEqual(len(alpha), 128 * 128)
            self.assertIn(255, alpha)
            self.assertTrue(any(0 < value < 255 for value in alpha))
            for row in range(128):
                row_alpha = alpha[row * 128:(row + 1) * 128]
                padding = row_alpha if row < 8 or row >= 120 else row_alpha[:8] + row_alpha[-8:]
                self.assertEqual(padding, bytes(len(padding)))

    def test_toc_category_covers_supported_locales_and_group_is_empty(self):
        toc = (ROOT / ADDON_PATH / TOC_NAME).read_text(encoding="utf-8-sig")
        self.assertEqual(toc_value(toc, "Category"), "Utility")
        for locale in ("enGB", "koKR", "zhCN", "zhTW", "deDE", "frFR", "esES", "esMX", "ptBR", "ruRU", "itIT"):
            with self.subTest(locale=locale):
                self.assertTrue(toc_value(toc, f"Category-{locale}"))
        group_lines = [line.strip() for line in toc.splitlines() if line.startswith("## Group:")]
        self.assertEqual(group_lines, ["## Group:"])


if __name__ == "__main__":
    unittest.main()
