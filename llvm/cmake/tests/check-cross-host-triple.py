#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Exercise LLVM executable-ABI inference independently of the build machine."""
from pathlib import Path
import shutil
import subprocess
import tempfile

module = Path(__file__).resolve().parents[1] / "modules/GetHostTriple.cmake"
cmake = shutil.which("cmake")
assert cmake

# CMake's MINGW identifies the compiler target, not the computer running CMake.
# Cases include names reported by Clang and GCC toolchain files.
cases = (
    ("x86_64", "aarch64", 8, "", "aarch64-w64-windows-gnu"),
    ("AMD64", "ARM64", 8, "", "aarch64-w64-windows-gnu"),
    ("aarch64", "x86_64", 8, "", "x86_64-w64-windows-gnu"),
    ("arm64", "AMD64", 4, "", "i686-w64-windows-gnu"),
    ("x86_64", "armv7", 4, "", "armv7-w64-windows-gnu"),
    ("x86_64", "ARM", 8, "", "aarch64-w64-windows-gnu"),
    ("AMD64", "AMD64", 8, "aarch64-w64-mingw32", "aarch64-w64-windows-gnu"),
    ("ARM64", "ARM64", 8, "x86_64-w64-mingw32", "x86_64-w64-windows-gnu"),
    ("x86_64", "", 8, "", "x86_64-w64-windows-gnu"),
)
with tempfile.TemporaryDirectory(prefix="whp-cross-host-") as tmp:
    script = Path(tmp) / "probe.cmake"
    for host, target, pointer, compiler_target, expected in cases:
        script.write_text(
            "cmake_minimum_required(VERSION 3.20)\n"
            f'include("{module}")\n'
            "set(MINGW TRUE)\nset(MSYS FALSE)\n"
            "set(CMAKE_SYSTEM_NAME Windows)\n"
            f'set(CMAKE_HOST_SYSTEM_PROCESSOR "{host}")\n'
            f'set(CMAKE_SYSTEM_PROCESSOR "{target}")\n'
            f'set(CMAKE_SIZEOF_VOID_P {pointer})\n'
            f'set(CMAKE_C_COMPILER_TARGET "{compiler_target}")\n'
            "get_host_triple(actual)\n"
            f'if(NOT actual STREQUAL "{expected}")\n'
            '  message(FATAL_ERROR "Wrong inferred triple: ${actual}")\n'
            "endif()\n"
        )
        result = subprocess.run([cmake, "-P", str(script)], capture_output=True, text=True)
        assert result.returncode == 0, (host, target, pointer, compiler_target, result.stderr)
    # With an explicit compiler triple, generic cross builds must keep the
    # compiler's execution ABI instead of invoking native config.guess.
    triples = (
        ("Linux", "Darwin", "arm64e-apple-macosx26.0", ""),
        ("Darwin", "FreeBSD", "aarch64-unknown-freebsd14.0", ""),
        ("FreeBSD", "Linux", "riscv64-unknown-linux-gnu", ""),
        ("Linux", "iOS", "", "arm64-apple-ios17.0"),
        ("Linux", "WASI", "wasm32-wasi", ""),
    )
    for host, system, c_target, cxx_target in triples:
        expected = c_target or cxx_target
        script.write_text(
            "cmake_minimum_required(VERSION 3.20)\n"
            f'include("{module}")\n'
            "set(CMAKE_CROSSCOMPILING TRUE)\n"
            f'set(CMAKE_HOST_SYSTEM_NAME "{host}")\n'
            f'set(CMAKE_SYSTEM_NAME "{system}")\n'
            f'set(CMAKE_C_COMPILER_TARGET "{c_target}")\n'
            f'set(CMAKE_CXX_COMPILER_TARGET "{cxx_target}")\n'
            "get_host_triple(actual)\n"
            f'if(NOT actual STREQUAL "{expected}")\n'
            '  message(FATAL_ERROR "Wrong inferred cross triple: ${actual}")\n'
            "endif()\n"
        )
        result = subprocess.run([cmake, "-P", str(script)], capture_output=True, text=True)
        assert result.returncode == 0, (host, system, expected, result.stderr)
print(f"MinGW and explicit cross target inference: {len(cases) + len(triples)} cases passed")
