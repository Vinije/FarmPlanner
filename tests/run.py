"""Runs the addon's test suite: python tests/run.py [name_filter]

Each tests/test_*.lua file runs in a fresh Lua 5.1 state (matching WoW via `lupa`)
with API stand-ins (tests/stubs.lua) and a tiny fake world (tests/fixtures.lua).
Requires: pip install lupa
"""
import pathlib
import sys

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    sys.exit(
        f"The 'lupa' package is missing for this Python ({sys.executable}).\n"
        f'Install it with:\n    "{sys.executable}" -m pip install lupa'
    )

TESTS_DIR = pathlib.Path(__file__).resolve().parent
REPO_ROOT = TESTS_DIR.parent


def main() -> None:
    name_filter = sys.argv[1] if len(sys.argv) > 1 else ""
    test_files = sorted(path for path in TESTS_DIR.glob("test_*.lua") if name_filter in path.stem)
    if not test_files:
        sys.exit(f"no test file matches '{name_filter}'")

    failed_files = []
    for test_path in test_files:
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute(f"ROOT=[[{REPO_ROOT.as_posix()}]]")
        try:
            lua.execute(f"dofile([[{test_path.as_posix()}]])")
        except Exception as exc:
            failed_files.append(test_path.name)
            first_line = str(exc).splitlines()[0] if str(exc) else str(exc)
            print(f"  -> {test_path.name}: {first_line}")

    print()
    if failed_files:
        print("FAILED: " + ", ".join(failed_files))
        sys.exit(1)
    print(f"all {len(test_files)} test files passed")


if __name__ == "__main__":
    main()
