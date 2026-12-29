#!/usr/bin/env python3
"""Exercise actual LLVM CMake targets and depfile quoting with Ninja."""
from pathlib import Path
import os
import shlex
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[3]
MODULES = ROOT / "llvm/cmake/modules"


def run(*args, cwd=None):
    proc = subprocess.run(args, cwd=cwd, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True)
    assert proc.returncode == 0, proc.stdout
    return proc.stdout


def configure(src, build, generator="Ninja"):
    run("cmake", "-S", str(src), "-B", str(build), "-G", generator,
        f"-DLLVM_MODULES={MODULES}")


def check_tablegen(root):
    src = root / "source & apostrophe's"
    build = root / "build & apostrophe's"
    src.mkdir()
    input_td = src / "input file.td"
    include_td = src / "included file.td"
    input_td.write_text('include "included file.td"\n')
    include_td.write_text("def Included;\n")
    tool = src / "fake tblgen.py"
    tool.write_text(f"#!{sys.executable}\n" + r'''
import pathlib, sys
args = sys.argv[1:]
o = pathlib.Path(args[args.index("-o") + 1])
d = pathlib.Path(args[args.index("-d") + 1])
src = pathlib.Path(next(x for x in args if x.endswith("input file.td")))
assert "-I" + str(src.parent) in args
include = src.parent / "included file.td"
content = include.read_bytes()
if not o.exists() or o.read_bytes() != content:
    o.write_bytes(content)
esc = lambda x: str(x).replace(" ", "\\ ")
d.write_text(esc(o) + ": " + esc(src) + " " + esc(include) + "\n")
with open("tblgen-runs", "a") as log:
    log.write("run\n")
''')
    tool.chmod(0o755)
    (src / "CMakeLists.txt").write_text('''
cmake_minimum_required(VERSION 3.23)
project(TablegenHandoff NONE)
list(PREPEND CMAKE_MODULE_PATH "${LLVM_MODULES}")
include(TableGen)
set(LLVM_TABLEGEN_EXE "${CMAKE_CURRENT_SOURCE_DIR}/fake tblgen.py")
set(LLVM_TARGET_DEFINITIONS "input file.td")
set(LLVM_ENABLE_WARNINGS ON)
tablegen(LLVM "output file.inc" -print-records)
add_custom_target(generate ALL DEPENDS ${TABLEGEN_OUTPUT})
''')
    configure(src, build)
    run("cmake", "--build", str(build))
    output = build / "output file.inc"
    log = build / "tblgen-runs"
    assert output.read_bytes() == include_td.read_bytes()
    assert len(log.read_text().splitlines()) == 1
    first_mtime = output.stat().st_mtime_ns
    run("cmake", "--build", str(build))
    assert len(log.read_text().splitlines()) == 1
    time.sleep(0.1)
    input_td.write_text(input_td.read_text() + "// unchanged output\n")
    run("cmake", "--build", str(build))
    assert len(log.read_text().splitlines()) == 2
    assert output.stat().st_mtime_ns == first_mtime
    time.sleep(0.1)
    include_td.write_text("def Changed;\n")
    run("cmake", "--build", str(build))
    assert len(log.read_text().splitlines()) == 3
    assert output.read_bytes() == include_td.read_bytes()
    run("cmake", "--build", str(build))
    assert len(log.read_text().splitlines()) == 3
    print("TableGen commands, depfile invalidation and restat verified")


def check_archives(root):
    src = root / "archive-source"
    src.mkdir()
    (src / "fixture.cpp").write_text("int f() { return 1; }\n")
    (src / "CMakeLists.txt").write_text('''
cmake_minimum_required(VERSION 3.23)
project(ArchiveHandoff C CXX)
list(PREPEND CMAKE_MODULE_PATH "${LLVM_MODULES}")
set(LLVM_LIBRARY_DIR "${CMAKE_BINARY_DIR}/legacy")
file(MAKE_DIRECTORY "${LLVM_LIBRARY_DIR}")
set(LLVM_TOUCH_STATIC_LIBRARIES ON)
set(LLVM_ENABLE_RTTI ON)
set(LLVM_ENABLE_EH ON)
set(LLVM_ENABLE_PIC ON)
include(AddLLVM)
llvm_add_library(fixture STATIC OUTPUT_NAME actual fixture.cpp)
set_target_properties(fixture PROPERTIES
  ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/real archive"
  DEBUG_POSTFIX "_debug")
''')
    for generator in ("Ninja", "Ninja Multi-Config"):
        build = root / generator.replace(" ", "-")
        configure(src, build, generator)
        run("cmake", "--build", str(build), "--config", "Debug")
        archive_dir = build / "real archive"
        archives = list(archive_dir.rglob("libactual*.a"))
        assert len(archives) == 1, archives
        archive = archives[0]
        assert archive.read_bytes().startswith(b"!<arch>\n")
        assert not list((build / "legacy").iterdir())
        mtime = archive.stat().st_mtime_ns
        run("cmake", "--build", str(build), "--config", "Debug")
        assert archive.stat().st_mtime_ns == mtime
    print("Renamed and multi-config archives: no phantom archive or rebuild")


def check_depfile_escaping(root):
    # Compile the real TableGen quoting function in a tiny harness, then
    # exercise Ninja's actual GCC-style depfile parser.
    source = (ROOT / "llvm/lib/TableGen/Main.cpp").read_text()
    start = source.index("static void printDepfilePath(")
    end = source.index("\n}", start) + 2
    harness = root / "quote.cpp"
    harness.write_text(
        "#include <iostream>\n#include <string_view>\n"
        "using raw_ostream = std::ostream; using StringRef = std::string_view;\n"
        + source[start:end]
        + "\nint main(int argc, char **argv) { "
          "for (int i=1; i<argc; ++i) { if(i>1) std::cout << ' '; "
          "printDepfilePath(std::cout, argv[i]); } }\n"
    )
    quote = root / "quote"
    run(os.environ.get("CXX", "c++"), "-std=c++17", str(harness), "-o", str(quote))
    src = root / "direct-ninja"
    src.mkdir()
    dependency = src / "input #$ file"
    dependency.write_text("original")
    escaped = run(str(quote), dependency.name)
    assert escaped == r"input\ \#$$\ file", escaped
    (src / "gen.py").write_text(
        "from pathlib import Path\n"
        "Path('out').write_text(Path('input #$ file').read_text())\n"
        f"Path('out.d').write_text({('out: ' + escaped + chr(10))!r})\n"
    )
    (src / "build.ninja").write_text(
        f"rule generate\n  command = {shlex.quote(sys.executable)} gen.py\n"
        "  depfile = out.d\n  deps = gcc\nbuild out: generate\n"
    )
    run("ninja", cwd=src)
    assert "no work to do" in run("ninja", cwd=src)
    time.sleep(0.1)
    dependency.write_text("changed")
    run("ninja", cwd=src)
    assert (src / "out").read_text() == "changed"
    print("Make-style #/$ quoting and Ninja dependency tracking verified")


def check_ast_source_inventory(root):
    src = root / "ast-inventory"
    src.mkdir()
    # The real checker (not a stub) must allow the focused target without
    # suppressing detection of other unlisted sources in its directory.
    (src / "CMakeLists.txt").write_text('''
cmake_minimum_required(VERSION 3.23)
project(ASTInventory NONE)
list(PREPEND CMAKE_MODULE_PATH "${LLVM_MODULES}")
include(LLVMProcessSources)
function(add_clang_unittest name)
endfunction()
function(add_distinct_clang_unittest name)
  cmake_parse_arguments(ARG "" "" "CLANG_LIBS;LINK_LIBS;LLVM_COMPONENTS" ${ARGN})
  llvm_process_sources(files ${ARG_UNPARSED_ARGUMENTS})
  add_custom_target(${name} SOURCES ${files})
endfunction()
add_subdirectory("${LLVM_MODULES}/../../../clang/unittests/AST" AST)
if(NOT TARGET StoredDeclsListTests)
  message(FATAL_ERROR "Focused AST test target unavailable")
endif()
''')
    configure(src, root / "ast-build")
    print("Focused AST target passes actual LLVM source inventory")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="llvm-ninja-handoffs-") as tmp:
        root = Path(tmp)
        check_tablegen(root)
        check_archives(root)
        check_depfile_escaping(root)
        check_ast_source_inventory(root)
