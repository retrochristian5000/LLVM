#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Check that failed xcrun probes do not lock in a bad static archiver."""
from pathlib import Path
import os
import shlex
import subprocess
import sys
import tempfile

MODULE = Path(__file__).resolve().parents[1] / "modules/UseLibtool.cmake"
CMAKE = os.environ.get("CMAKE", "cmake")

with tempfile.TemporaryDirectory(prefix="llvm libtool ") as tmp:
    root = Path(tmp)
    tools = root / "tools"
    tools.mkdir()
    launcher = root / "xcrun"
    bad = root / "missing libtool"
    launcher.write_text("#!/bin/sh\nprintf '%s\\n' " + shlex.quote(str(bad)) + "\nexit 1\n")
    launcher.chmod(0o755)
    libtool = tools / "libtool"
    libtool.write_text("#!/bin/sh\necho 'Apple Inc. version cctools-1100.1' >&2\n")
    libtool.chmod(0o755)
    script = root / "check.cmake"
    script.write_text(f'''
cmake_minimum_required(VERSION 3.20)
set(CMAKE_XCRUN [=[{launcher}]=])
set(CMAKE_FIND_USE_CMAKE_SYSTEM_PATH FALSE)
include([=[{MODULE}]=])
if(NOT CMAKE_LIBTOOL STREQUAL [=[{libtool}]=])
  message(FATAL_ERROR "wrong libtool: ${{CMAKE_LIBTOOL}}")
endif()
if(NOT LIBTOOL_NO_WARNING_FLAG STREQUAL "-no_warning_for_no_symbols")
  message(FATAL_ERROR "did not recognize version written to stderr")
endif()
''')
    wrong = root / "GNU tools"
    wrong.mkdir()
    gnu = wrong / "libtool"
    gnu.write_text("#!/bin/sh\necho 'GNU libtool 2.5'\nexit 0\n")
    gnu.chmod(0o755)
    env = dict(os.environ, PATH=os.pathsep.join(
        (str(wrong), str(tools))))
    result = subprocess.run([CMAKE, "-P", str(script)], env=env,
                            text=True, capture_output=True)
    assert result.returncode == 0, result.stdout + result.stderr
    print("Failed xcrun and stderr-only Darwin libtool version checks passed")

    # Explicit LLVM's Darwin tool must not be displaced by PATH or xcrun.
    llvm = tools / "llvm-libtool-darwin"
    llvm.write_text("#!/bin/sh\necho 'LLVM version 24.0.0git'\n")
    llvm.chmod(0o755)
    original = script.read_text()
    script.write_text(original.replace(str(libtool), str(llvm)))
    result = subprocess.run([CMAKE, "-DCMAKE_LIBTOOL=" + str(llvm), "-P",
                             str(script)], env=env, text=True, capture_output=True)
    assert result.returncode == 0, result.stdout + result.stderr

    result = subprocess.run([CMAKE, "-DCMAKE_LIBTOOL=" + str(gnu), "-P",
                             str(script)], env=env, text=True, capture_output=True)
    assert result.returncode != 0 and "does not identify" in result.stderr
    print("Explicit LLVM provider accepted; explicit GNU Libtool rejected")

    if sys.platform == "darwin":
        # Native SDK, real compiler and static archive, no synthetic providers.
        project = root / "native"
        project.mkdir()
        (project / "a.c").write_text("int native_archive(void) { return 42; }\n")
        (project / "CMakeLists.txt").write_text(f"""
cmake_minimum_required(VERSION 3.20)
project(DarwinArchive C)
include([=[{MODULE}]=])
add_library(native_archive STATIC a.c)
""")
        build = root / "native build"
        subprocess.run([CMAKE, "-S", str(project), "-B", str(build)], check=True)
        subprocess.run([CMAKE, "--build", str(build)], check=True)
        members = subprocess.check_output(
            ["ar", "-t", str(build / "libnative_archive.a")], text=True)
        assert "a.c.o" in members, members
        print("Native Darwin static archive produced")
