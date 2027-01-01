"""Runs the Lua tests. Needs the `lupa` package."""
import pathlib
import sys

from lupa.lua54 import LuaRuntime

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRIPTS = (ROOT / "mod" / "Scripts").as_posix()
failures = total = 0

for spec in sorted((ROOT / "tests").glob("*_spec.lua")):
    lua = LuaRuntime()
    lua.execute(f'SCRIPTS = "{SCRIPTS}"; package.path = SCRIPTS .. "/?.lua"; print = function() end')
    cases = lua.execute(spec.read_text(encoding="utf-8"))
    for name, case in sorted(cases.items()):
        total += 1
        try:
            case()
            print(f"ok    {spec.stem}.{name}")
        except Exception as error:
            failures += 1
            print(f"FAIL  {spec.stem}.{name}: {error}")

print(f"{total - failures}/{total} passed")
sys.exit(1 if failures else 0)
