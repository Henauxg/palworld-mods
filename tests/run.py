"""Runs the Lua tests of every mod and of the shared code, or only of the folders given. Needs the `lupa` package."""
import pathlib
import sys

from lupa.lua54 import LuaRuntime

ROOT = pathlib.Path(__file__).resolve().parent.parent
SHARED = (ROOT / "shared").as_posix()
STUBS = (ROOT / "tests").as_posix()
failures = total = 0

for folder in sys.argv[1:] or sorted(path.parent.name for path in ROOT.glob("*/tests")):
    scripts = ROOT / folder / "mod" / "Scripts"
    scripts = scripts.as_posix() if scripts.exists() else SHARED
    for spec in sorted((ROOT / folder / "tests").glob("*_spec.lua")):
        lua = LuaRuntime()
        lua.execute(f'SCRIPTS, SHARED = "{scripts}", "{SHARED}"; print = function() end')
        lua.execute(f'package.path = "{scripts}/?.lua;{SHARED}/?.lua;{STUBS}/?.lua"')
        if scripts == SHARED:
            lua.execute('package.loaded.mod = "Test"')
        cases = lua.execute(spec.read_text(encoding="utf-8"))
        for name, case in sorted(cases.items()):
            total += 1
            try:
                case()
                print(f"ok    {folder}.{spec.stem}.{name}")
            except Exception as error:
                failures += 1
                print(f"FAIL  {folder}.{spec.stem}.{name}: {error}")

print(f"{total - failures}/{total} passed")
sys.exit(1 if failures else 0)
