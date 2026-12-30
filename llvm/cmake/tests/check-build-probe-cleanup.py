#!/usr/bin/env python3
"""Run actual CMake probes and verify they leave no private build debris."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile

MODULES = Path(__file__).resolve().parents[1] / "modules"
CMAKE = os.environ.get("CMAKE", "cmake")


def run(*argv, **kwargs):
    result = subprocess.run(argv, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, **kwargs)
    if result.returncode:
        raise RuntimeError(result.stdout)
    return result.stdout


def test_archive(root):
    build = root / "archive build"
    build.mkdir()
    sentinel = build / "t.a"
    # A valid existing archive, not just a file whose contents ar rejects.
    run("ar", "rcs", str(sentinel))
    saved = sentinel.read_bytes()
    script = root / "archive-check.cmake"
    script.write_text(f'''
cmake_minimum_required(VERSION 3.20)
include("{MODULES}/LLVMCheckArchiveDeterminism.cmake")
llvm_check_archive_determinism(supported)
if(NOT "${{supported}}" STREQUAL "${{EXPECTED}}")
  message(FATAL_ERROR "wrong archive probe result: ${{supported}}")
endif()
''')
    ar_shim = root / "ar shim"
    ranlib_shim = root / "ranlib shim"
    for ar_status, ranlib_status, expected in (
        (0, 0, "TRUE"), (7, 0, "FALSE"), (0, 7, "FALSE")
    ):
        ar_shim.write_text(f'#!/bin/sh\nprintf "archive" > "$2"\nexit {ar_status}\n')
        ranlib_shim.write_text(f'#!/bin/sh\ntest -f "$2" || exit 8\nexit {ranlib_status}\n')
        ar_shim.chmod(0o755)
        ranlib_shim.chmod(0o755)
        # Simulate interrupted configure leaving an earlier probe behind.
        scratch = build / "CMakeFiles/LLVMArchiveDeterminism.a"
        scratch.parent.mkdir(exist_ok=True)
        scratch.write_text("old probe")
        run(CMAKE, "-DCMAKE_AR=" + str(ar_shim),
            "-DCMAKE_RANLIB=" + str(ranlib_shim), "-DEXPECTED=" + expected,
            "-P", str(script), cwd=build)
        assert sentinel.read_bytes() == saved
        assert not scratch.exists()
    if os.uname().sysname == "Linux":
        run(CMAKE, "-DCMAKE_AR=" + shutil.which("ar"),
            "-DCMAKE_RANLIB=" + shutil.which("ranlib"), "-DEXPECTED=TRUE",
            "-P", str(script), cwd=build)
        assert sentinel.read_bytes() == saved and not scratch.exists()
    print("Archive success/failure and root archive preservation passed")


def test_source_probes(root):
    project = root / "probe source"
    build = root / "probe build"
    provider = root / "z3 provider"
    headers = provider / "include"
    library = provider / "lib"
    for path in (project, headers, library):
        path.mkdir(parents=True)
    (headers / "z3.h").write_text('''
#ifdef __cplusplus
extern "C" {
#endif
void Z3_get_version(unsigned *, unsigned *, unsigned *, unsigned *);
#ifdef __cplusplus
}
#endif
''')
    code = provider / "version.c"
    obj = provider / "version.o"
    lib = library / "libz3.a"

    def build_z3(body):
        code.write_text('#include <stdlib.h>\nvoid Z3_get_version(unsigned *a, '
                        'unsigned *b, unsigned *c, unsigned *d) { ' + body + ' }\n')
        run("cc", "-c", str(code), "-o", str(obj))
        run("ar", "rcs", str(lib), str(obj))

    (project / "CMakeLists.txt").write_text(f'''
cmake_minimum_required(VERSION 3.20)
project(ProbeCleanup C CXX)
list(PREPEND CMAKE_MODULE_PATH "{MODULES}")
include(GetErrcMessages)
get_errc_messages(messages)
list(LENGTH messages count)
if(NOT count EQUAL 4)
  message(FATAL_ERROR "missing errc messages: ${{messages}}")
endif()
find_package(Z3 REQUIRED)
if(NOT Z3_VERSION_STRING STREQUAL EXPECTED)
  message(FATAL_ERROR "wrong Z3 version: ${{Z3_VERSION_STRING}}")
endif()
''')
    args = [CMAKE, "-S", str(project), "-B", str(build),
            "-DLLVM_Z3_INSTALL_DIR=" + str(provider),
            "-DZ3_INCLUDE_DIR=" + str(headers), "-DZ3_LIBRARIES=" + str(lib)]
    for body, expected in (
        ("*a=4; *b=13; *c=2; *d=0;", "4.13.2"),
        ("exit(3);", "0.0.0"),
        ("*a=4; *b=14; *c=1; *d=0;", "4.14.1"),
    ):
        build_z3(body)
        run(*args, "-DEXPECTED=" + expected)
        for name in ("getErrc.cpp", "testz3.cpp"):
            assert not list(build.rglob(name)), name
    # A compile error must clean up the probe as well.
    (headers / "z3.h").write_text("#error invalid fixture\n")
    run(*args, "-DEXPECTED=0.0.0")
    assert not list(build.rglob("testz3.cpp"))
    print("Z3 provider replacement, compile/run failures, and errc probe cleanup passed")


with tempfile.TemporaryDirectory(prefix="llvm probe cleanup ") as name:
    root = Path(name)
    test_archive(root)
    test_source_probes(root)
