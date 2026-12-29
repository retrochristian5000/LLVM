#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Inspect real CMake-generated external runtime configuration arguments."""

from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[3]
CMAKE = shutil.which("cmake")
assert CMAKE, "cmake is required"
MODULE = ROOT / "llvm/cmake/modules/LLVMExternalProjectUtils.cmake"
COMMON = ROOT / "cmake/Modules"

# The fake tools are never run. CMake generates the actual ExternalProject
# configure command, including the selected compiler, linker and SDK arguments.
with tempfile.TemporaryDirectory(prefix="llvm-bsd-darwin-") as temp:
    top = Path(temp)
    (top / "child").mkdir()
    (top / "child/CMakeLists.txt").write_text(
        "cmake_minimum_required(VERSION 3.20)\nproject(Child NONE)\n"
    )
    cases = (
        ("freebsd-to-darwin", "FreeBSD", "arm64e-apple-darwin24", "",
         "Darwin", None),
        ("darwin-to-freebsd", "Darwin", "aarch64-unknown-freebsd14", "",
         "FreeBSD", None),
        ("native-darwin", "Darwin", "arm64e-apple-darwin24", "",
         None, "/parent-sdk"),
        ("native-freebsd", "FreeBSD", "aarch64-unknown-freebsd14", "",
         None, "/parent-sdk"),
        ("explicit-target-sdk", "FreeBSD", "arm64e-apple-darwin24",
         'CMAKE_ARGS "-DCMAKE_SYSTEM_NAME:STRING=Darwin" "-DCMAKE_SYSROOT=/child-sdk"',
         "Darwin", "/child-sdk"),
        ("explicit-native-override", "Darwin", "aarch64-unknown-freebsd14",
         'CMAKE_ARGS "-DCMAKE_SYSTEM_NAME:STRING=Darwin"',
         "Darwin", "/parent-sdk"),
        ("os-like-vendor", "FreeBSD", "arm64e-freebsd-macosx15.0", "",
         "Darwin", None),
    )

    for label, host, triple, custom, system, sdk in cases:
        (top / "CMakeLists.txt").write_text(
            "cmake_minimum_required(VERSION 3.20)\nproject(Fixture NONE)\n"
            f'list(APPEND CMAKE_MODULE_PATH "{COMMON}")\n'
            f'include("{MODULE}")\n'
            "function(canonicalize_tool_name name output)\n"
            'string(TOUPPER "${name}" canon)\n'
            'set(${output} "${canon}" PARENT_SCOPE)\nendfunction()\n'
            f'set(Python3_EXECUTABLE "{sys.executable}")\n'
            f"set(CMAKE_SYSTEM_NAME {host})\n"
            f"set(CMAKE_HOST_SYSTEM_NAME {host})\n"
            "set(CMAKE_CROSSCOMPILING FALSE)\n"
            "set(CMAKE_SYSROOT /parent-sdk)\n"
            "set(LLVM_RUNTIME_OUTPUT_INTDIR /fake/tools)\n"
            "set(LLVM_TOOLS_BINARY_DIR /fake/tools)\n"
            "set(LLVM_LIBRARY_DIR /fake/lib)\n"
            "foreach(tool clang llvm-config lld llvm-ar llvm-ranlib llvm-nm "
            "llvm-objdump llvm-libtool-darwin llvm-lipo llvm-objcopy llvm-strip llvm-readelf)\n"
            "  add_executable(${tool} IMPORTED)\n"
            '  set_target_properties(${tool} PROPERTIES IMPORTED_LOCATION "/fake/tools/${tool}")\n'
            "endforeach()\n"
            'llvm_ExternalProject_Add(runtime "${CMAKE_CURRENT_SOURCE_DIR}/child" '
            f"NO_INSTALL USE_TOOLCHAIN TARGET_TRIPLE {triple} {custom})\n"
        )
        build = top / label
        result = subprocess.run(
            [CMAKE, "-S", str(top), "-B", str(build), "-G", "Ninja"],
            capture_output=True, text=True, timeout=45,
        )
        assert result.returncode == 0, result.stdout + result.stderr
        cmd = next(build.rglob("*cfgcmd.txt")).read_text()
        args = cmd.strip().removeprefix("cmd='").removesuffix("'").split(";")
        systems = [a.split("=", 1)[1] for a in args
                   if a.startswith("-DCMAKE_SYSTEM_NAME")]
        roots = [a.split("=", 1)[1] for a in args
                 if a.startswith("-DCMAKE_SYSROOT=")]
        assert systems == ([system] if system else []), (label, systems)
        assert roots == ([sdk] if sdk else []), (label, roots)
        assert f"-DCMAKE_C_COMPILER_TARGET={triple}" in args, (label, args)
        darwin = (system or host) == "Darwin"
        assert ("-DCMAKE_LIPO=/fake/tools/llvm-lipo" in args) == darwin, label
        assert ("-DCMAKE_LIBTOOL=/fake/tools/llvm-libtool-darwin" in args) == darwin, label
        assert ("-DCMAKE_LINKER=/fake/tools/ld.lld" in args) != darwin, label
        assert ("-DCMAKE_READELF=/fake/tools/llvm-readelf" in args) != darwin, label

print(f"Darwin/FreeBSD runtime linker and sysroot isolation: {len(cases)} cases passed")
