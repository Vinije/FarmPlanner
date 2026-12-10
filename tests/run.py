"""Runs the addon's tests: python tests/run.py [name]

Each tests/test_*.lua file runs in a fresh Lua 5.1 state (the version WoW uses, through the `lupa` package) with
stand-ins for the game API (tests/stubs.lua) and a tiny fake world (tests/fixtures.lua). Needs: pip install lupa
"""
import pathlib
import sys

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    sys.exit("The 'lupa' package is missing for this Python (%s).\nInstall it with:\n    \"%s\" -m pip install lupa" % (
        sys.executable, sys.executable))

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent


def main():
    only = sys.argv[1] if len(sys.argv) > 1 else ""
    files = sorted(p for p in HERE.glob("test_*.lua") if only in p.stem)
    if not files:
        sys.exit("no test file matches '%s'" % only)
    failed = []
    for path in files:
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute("ROOT=[[%s]]" % ROOT.as_posix())
        try:
            lua.execute("dofile([[%s]])" % path.as_posix())
        except Exception as exc:  # a failing test file ends with an error() after printing each result
            failed.append(path.name)
            print("  -> %s: %s" % (path.name, str(exc).splitlines()[0] if str(exc) else exc))
    print()
    if failed:
        print("FAILED: " + ", ".join(failed))
        sys.exit(1)
    print("all %d test files passed" % len(files))


if __name__ == "__main__":
    main()
