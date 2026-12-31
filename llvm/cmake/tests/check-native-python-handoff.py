#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Verify LLVM's native-tool CMake configure uses the selected Python 3."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

MODULES = Path(__file__).resolve().parents[1] / "modules"
CMAKE = os.environ.get("CMAKE", "cmake")
NINJA = shutil.which("ninja")


def run(*args):
    result = subprocess.run(args, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True)
    assert result.returncode == 0, result.stdout
    return result.stdout


with tempfile.TemporaryDirectory(prefix="llvm native python ") as tmp:
    root = Path(tmp)
    source = root / "source tree"
    source.mkdir()
    python = root / "selected python"
    python.symlink_to(Path(sys.executable).resolve())
    replacement = root / "new selected python"
    replacement.symlink_to(Path(sys.executable).resolve())
    (source / "CMakeLists.txt").write_text(f'''
cmake_minimum_required(VERSION 3.20)
project(NativeTool C CXX)
list(PREPEND CMAKE_MODULE_PATH "{MODULES}")
if(LLVM_TARGET_IS_CROSSCOMPILE_HOST)
  find_package(Python3 REQUIRED COMPONENTS Interpreter)
  if(NOT Python3_EXECUTABLE STREQUAL EXPECTED_PYTHON)
    message(FATAL_ERROR "Native tool selected wrong Python: ${{Python3_EXECUTABLE}}")
  endif()
  if(NOT LLVM_TARGETS_TO_BUILD STREQUAL "X86;AArch64")
    message(FATAL_ERROR "Native LLVM target list was split: ${{LLVM_TARGETS_TO_BUILD}}")
  endif()
  file(WRITE "${{CMAKE_BINARY_DIR}}/python-selected" "${{Python3_EXECUTABLE}}")
  return()
endif()
if(NOT DEFINED SELECTED_PYTHON)
  set(SELECTED_PYTHON [=[{python}]=])
endif()
set(Python3_EXECUTABLE "${{SELECTED_PYTHON}}")
# Conflicting legacy value must not shadow explicitly selected Python 3.
set(PYTHON_EXECUTABLE "/not/a/python")
set(LLVM_TARGETS_TO_BUILD "X86;AArch64")
set(LLVM_MAIN_SRC_DIR "${{CMAKE_CURRENT_SOURCE_DIR}}")
include(CrossCompile)
llvm_create_cross_target(LLVM NATIVE "" Release "-DEXPECTED_PYTHON=${{SELECTED_PYTHON}}")
''')
    generators = [("Unix Makefiles", [])]
    if NINJA:
        generators.append(("Ninja", ["-DCMAKE_MAKE_PROGRAM=" + NINJA]))
    for generator, options in generators:
        build = root / generator
        run(CMAKE, "-S", str(source), "-B", str(build), "-G", generator,
            *options)
        run(CMAKE, "--build", str(build), "--target", "CONFIGURE_LLVM_NATIVE")
        assert (build / "NATIVE/python-selected").read_text() == str(python)
        run(CMAKE, "-S", str(source), "-B", str(build),
            "-DSELECTED_PYTHON=" + str(replacement))
        run(CMAKE, "--build", str(build), "--target", "CONFIGURE_LLVM_NATIVE")
        assert (build / "NATIVE/python-selected").read_text() == str(replacement)
        print(f"{generator}: native Python path, relocation and target-list handoff passed")
