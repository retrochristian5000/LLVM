"""Exercise the actual TableGen CMake command boundary without building LLVM."""

import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def combiner_calls(root):
    pattern = re.compile(
        r"tablegen\(LLVM\s+(\w+\.inc)\s+-gen-global-isel-combiner\b[^)]*\)",
        re.MULTILINE,
    )
    for path in sorted((root / "llvm/lib/Target").glob("*/CMakeLists.txt")):
        for match in pattern.finditer(path.read_text()):
            call = match.group(0)
            # Accept either spelling for the test input, then require the
            # executable to see the exact record name without literal quotes.
            name = re.search(r'-combiners="?([A-Za-z0-9_]+)"?', call)
            if name is None:
                raise AssertionError(call)
            yield path.parent.name, match.group(1), name.group(1), call


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cmake", default="cmake")
    parser.add_argument("--ninja", default="ninja")
    parser.add_argument("--list-targets", action="store_true")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[3]
    calls = list(combiner_calls(root))
    if not calls:
        raise AssertionError("No production combiner calls found")
    if args.list_targets:
        print("\n".join(f"lib/Target/{arch}/{output}" for arch, output, _, _ in calls))
        return

    with tempfile.TemporaryDirectory(prefix="tablegen argv ") as temp:
        source = Path(temp) / "source"
        build = Path(temp) / "build"
        source.mkdir()
        (source / "input.td").touch()
        (source / "capture.py").write_text(
            "import json, pathlib, sys\n"
            "args = sys.argv[1:]\n"
            "output = pathlib.Path(args[args.index('-o') + 1])\n"
            "output.write_text(json.dumps(args))\n"
            "if '-d' in args:\n"
            "    pathlib.Path(args[args.index('-d') + 1]).write_text("
            "str(output) + ': input.td\\n')\n"
        )
        (source / "CMakeLists.txt").write_text(
            "cmake_minimum_required(VERSION 3.23)\n"
            "project(CombinerArgv NONE)\n"
            f'list(APPEND CMAKE_MODULE_PATH "{root / "llvm/cmake/modules"}")\n'
            "include(TableGen)\n"
            f'set(LLVM_TABLEGEN_EXE "{sys.executable}" "${{CMAKE_CURRENT_SOURCE_DIR}}/capture.py")\n'
            "set(LLVM_TARGET_DEFINITIONS input.td)\n"
            + "\n".join(call for _, _, _, call in calls)
            + "\nadd_custom_target(check ALL DEPENDS ${TABLEGEN_OUTPUT})\n"
        )
        subprocess.run(
            [args.cmake, "-G", "Ninja", "-S", str(source), "-B", str(build),
             f"-DCMAKE_MAKE_PROGRAM={args.ninja}"],
            check=True,
        )
        subprocess.run([args.cmake, "--build", str(build)], check=True)
        for arch, output, name, _ in calls:
            argv = json.loads((build / output).read_text())
            actual = [arg for arg in argv if arg.startswith("-combiners=")]
            if actual != [f"-combiners={name}"]:
                raise AssertionError(f"{arch}/{output}: incorrect argv {actual!r}")
        print(f"Verified exact argv for {len(calls)} production TableGen calls")


if __name__ == "__main__":
    main()
