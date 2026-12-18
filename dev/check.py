"""Local Lua 5.1 syntax, luacheck, and mocked contract tests. Never a WoW runtime test."""
from pathlib import Path
import sys
from xml.etree import ElementTree

DEV = Path(__file__).resolve().parent
ADDON = DEV.parent / "addon" / "ForeverCharacterExport"
sys.path.insert(0, str(DEV / ".tools/pylib"))
from lupa.lua51 import LuaRuntime  # noqa: E402
from prepare_release import strip_lua_comments  # noqa: E402

lua = LuaRuntime(unpack_returned_tuples=True)
toc = (ADDON / "ForeverCharacterExport.toc").read_text(encoding="utf-8").splitlines()
files = [line.strip() for line in toc if line.strip().endswith(".lua")]
compile_lua = lua.eval("function(src, name) local f, err = loadstring(src, name); assert(f, err); return f end")
same_chunk = lua.eval("function(a, b) return string.dump(a) == string.dump(b) end")
for filename in files:
    source = (ADDON / filename).read_bytes()
    original = compile_lua(source.decode("utf-8-sig"), "@" + filename)
    packaged = compile_lua(strip_lua_comments(source).decode("utf-8-sig"), "@" + filename)
    assert same_chunk(original, packaged), f"Packaged Lua differs: {filename}"
print(f"Lua 5.1 syntax: {len(files)} TOC files passed")

checker_path = (DEV / ".tools/luacheck-1.2.0/src").as_posix()
lua.globals().checker_path = checker_path
lua.execute('package.path = checker_path .. "/?.lua;" .. checker_path .. "/?/init.lua;" .. package.path')
lint = lua.eval('function(src, opts) return require("luacheck").check_strings({src}, opts) end')
options = lua.table()
options.std = "lua51"
options["self"] = False
options.max_line_length = 120
# Direct globals a file needs are declared in that file: `-- luacheck: read globals Foo` or `-- luacheck: globals Foo`.
options.read_globals = lua.table_from(["issecretvalue", "canaccessvalue", "Enum", "CreateFrame", "UIParent"])
options.globals = lua.table_from(["SlashCmdList", "ForeverCharacterExportDB"])
failed = False
for filename in files:
    result = lint((ADDON / filename).read_text(encoding="utf-8-sig"), options)
    for _, issue in result[1].items():
        print(f'{filename}:{issue.line}:{issue.column}: {issue.code} {issue.name or ""}')
    failed |= result.errors + result.warnings + result.fatals > 0
if failed:
    raise SystemExit("luacheck failed")
print("luacheck 1.2.0: no warnings or errors")

# Mocked tests: prelude, then every TOC file once in order, then core and per-collector test files.
addon = lua.table()
lua.globals().AddonUnderTest = addon
lua.execute((DEV / "tests/prelude.lua").read_text(encoding="utf-8"))
for filename in files:
    compile_lua((ADDON / filename).read_text(encoding="utf-8-sig"), "@" + filename)("ForeverCharacterExport", addon)
assert lua.globals().StartupFrameCount == 1, "Only Core's event frame should be allocated at file load"

metadata = dict(line[3:].split(": ", 1) for line in toc if line.startswith("## ") and ": " in line)
compartment = lua.table()
for suffix in ("", "OnEnter", "OnLeave"):
    callback = lua.globals()[metadata["AddonCompartmentFunc" + suffix]]
    assert callback is not None, f"Missing compartment global for {suffix!r}"
    compartment["Click" if not suffix else suffix] = callback
lua.globals().CompartmentCallbacks = compartment

# The client discovers Bindings.xml separately from the TOC file list.
assert "Bindings.xml" not in [line.strip() for line in toc]
bindings_tree = ElementTree.parse(ADDON / "Bindings.xml").getroot()
assert bindings_tree.tag == "Bindings"
bindings = lua.table()
for binding in bindings_tree:
    name = binding.attrib["name"]
    assert binding.tag == "Binding" and len(binding) == 0
    assert binding.attrib == {"name": name, "category": "BINDING_HEADER_FOREVERCHARACTEREXPORT"}
    assert bindings[name] is None, f"Duplicate binding: {name}"
    bindings[name] = compile_lua(binding.text, f"@Bindings.xml:{name}")
assert set(bindings.keys()) == {"FCE_TOGGLE_WINDOW", "FCE_EXPORT_NOW"}
lua.globals().BindingCallbacks = bindings

test_files = [
    DEV / "tests/contracts.lua",
    DEV / "tests/settings.lua",
    DEV / "tests/ui.lua",
    DEV / "tests/locales.lua",
] + sorted((DEV / "tests/collectors").glob("*.lua"))
for test_file in test_files:
    compile_lua(test_file.read_text(encoding="utf-8-sig"), "@" + test_file.name)()
failures, total = lua.eval("RunAllTests")()
if failures:
    raise SystemExit(f"{failures} of {total} mocked tests failed")
print(f"Mock contract tests passed: {total} (not in-game verification)")
