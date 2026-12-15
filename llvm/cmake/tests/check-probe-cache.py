#!/usr/bin/env python3
"""Check atomic probe cache transitions and Python package re-discovery."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

CMAKE = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument("--atomic", type=Path, default=CMAKE / "modules/CheckAtomic.cmake")
parser.add_argument("--config", type=Path, default=CMAKE / "config-ix.cmake")
args = parser.parse_args()


def run(*command, env=None):
    result = subprocess.run(command, env=env, text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if result.returncode:
        raise RuntimeError(result.stdout)
    return result.stdout


with tempfile.TemporaryDirectory(prefix="llvm-probe-cache-") as td:
    root = Path(td)
    source = root / "src"
    source.mkdir()
    modules = source / "modules"
    modules.mkdir()
    # Model the CMake check modules' cache behavior, not a specific host ABI.
    (modules / "CheckCXXSourceCompiles.cmake").write_text("""
function(check_cxx_source_compiles code result)
  if(NOT DEFINED ${result})
    file(APPEND "${CMAKE_BINARY_DIR}/probes" "${result}\\n")
    if((result STREQUAL "HAVE_CXX_ATOMICS_WITHOUT_LIB" AND CMAKE_CXX_FLAGS STREQUAL "need32") OR
       (result STREQUAL "HAVE_CXX_ATOMICS64_WITHOUT_LIB" AND CMAKE_CXX_FLAGS STREQUAL "need64"))
      set(${result} "" CACHE INTERNAL "")
    else()
      set(${result} 1 CACHE INTERNAL "")
    endif()
  endif()
endfunction()
""", encoding="utf-8")
    (modules / "CheckLibraryExists.cmake").write_text("""
function(check_library_exists library symbol location result)
  if(NOT DEFINED ${result})
    file(APPEND "${CMAKE_BINARY_DIR}/probes" "${result}\\n")
    set(${result} 1 CACHE INTERNAL "")
  endif()
endfunction()
""", encoding="utf-8")
    (source / "CMakeLists.txt").write_text("""
cmake_minimum_required(VERSION 3.20)
project(ProbeCache NONE)
list(PREPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/modules")
set(LLVM_COMPILER_IS_GCC_COMPATIBLE ON)
set(CMAKE_CROSSCOMPILING "${FIXTURE_CROSS}")
set(UNRELATED_CACHE "keep" CACHE STRING "")
include("${ATOMIC_MODULE}")
if(NOT "${LLVM_ATOMIC_LIB}" STREQUAL "${EXPECT_LIB}")
  message(FATAL_ERROR "Unexpected atomic library: '${LLVM_ATOMIC_LIB}'")
endif()
if(NOT UNRELATED_CACHE STREQUAL "keep")
  message(FATAL_ERROR "Unrelated cache was overwritten")
endif()
""", encoding="utf-8")

    def configure(flags, expected, build="build", extra=(), env=None):
        directory = root / build
        run("cmake", "-S", str(source), "-B", str(directory),
            f"-DATOMIC_MODULE={args.atomic.resolve()}",
            f"-DCMAKE_CXX_FLAGS={flags}", f"-DEXPECT_LIB={expected}", *extra, env=env)
        log = directory / "probes"
        return log.read_text(encoding="utf-8").splitlines() if log.exists() else []

    first = configure("need32", "-latomic")
    assert "HAVE_CXX_ATOMICS_WITH_LIB" in first
    assert configure("need32", "-latomic") == first, "unchanged inputs reran probes"
    second = configure("native", "")
    assert len(second) > len(first), "changed flags did not refresh probes"
    assert configure("native", "") == second
    third = configure("need64", "-latomic")
    assert "HAVE_CXX_ATOMICS64_WITH_LIB" in third[len(second):]
    fourth = configure("native", "")
    assert len(fourth) > len(third)
    sdk_env = dict(os.environ, MACOS_SDK_BUILD_VERSION="whp-cache-fixture")
    assert len(configure("native", "", env=sdk_env)) > len(fourth)
    cross = configure("native", "", "cross", (
        "-DFIXTURE_CROSS=ON",
        "-DHAVE_CXX_ATOMICS_WITHOUT_LIB:INTERNAL=1",
        "-DHAVE_CXX_ATOMICS64_WITHOUT_LIB:INTERNAL=1",
        "-DHAVE_CXX_ATOMICS_WITH_LIB:INTERNAL=1",
        "-DHAVE_CXX_ATOMICS64_WITH_LIB:INTERNAL=1",
        "-DLLVM_HAS_ATOMICS:INTERNAL=1",
    ))
    assert not cross, "cross-toolchain preseeded results were discarded"

    # Extract the actual helper from config-ix without configuring all LLVM.
    config = args.config.read_text(encoding="utf-8")
    helper = re.search(r"^function\(find_python_module module\).*?^endfunction\(\)",
                       config, re.M | re.S)
    assert helper, "Python probe helper missing"
    py_source = root / "python-src"
    py_source.mkdir()
    (py_source / "CMakeLists.txt").write_text("""
cmake_minimum_required(VERSION 3.20)
project(PythonProbe NONE)
""" + helper.group() + """
find_python_module(whp_fixture_probe_module)
if(NOT "${PY_WHP_FIXTURE_PROBE_MODULE_FOUND}" STREQUAL "${EXPECT_MODULE}")
  message(FATAL_ERROR "Stale Python import result")
endif()
""", encoding="utf-8")
    package = root / "whp_fixture_probe_module.py"
    env = dict(os.environ, PYTHONPATH=str(root), PYTHONDONTWRITEBYTECODE="1")

    def python_probe(expected):
        run("cmake", "-S", str(py_source), "-B", str(root / "python-build"),
            f"-DPython3_EXECUTABLE={sys.executable}",
            f"-DEXPECT_MODULE={expected}", env=env)

    python_probe("OFF")
    package.write_text("value = 1\n", encoding="utf-8")
    python_probe("ON")
    package.unlink()
    python_probe("OFF")

print("LLVM atomic and Python cache transitions passed")
