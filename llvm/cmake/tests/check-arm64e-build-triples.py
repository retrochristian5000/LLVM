#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Check ARM64e ABI inference separately from compiler feature detection."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

LLVM = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--guess-only", action="store_true")
args = parser.parse_args()

with tempfile.TemporaryDirectory(prefix="whp-arm64e-triples-") as directory:
    root = Path(directory)
    uname = root / "uname"
    uname.write_text("""#!/bin/sh
case "$1" in
  -m) echo arm64;; -p) echo "$TEST_PROCESSOR";; -r) echo 25.0.0;;
  -s) echo Darwin;; -v) echo test;; *) exit 1;;
esac
""")
    compiler = root / "compiler"
    compiler.write_text("""#!/bin/sh
case "$1" in --target=*) printf '%s\\n' "$TEST_NORMALIZED"; exit 0;; esac
input=$(cat)
case "$input" in
  *__LP64__*) echo IS_64BIT_ARCH;;
  *__PTRAUTH_INTRINSICS__*) [ "$TEST_INTRINSICS" = 1 ] && echo HAS_AUTH;;
  *__arm64e__*) [ "$TEST_ABI" = 1 ] && echo HAS_AUTH;;
esac
exit 0
""")
    uname.chmod(0o755)
    compiler.chmod(0o755)
    env = dict(os.environ, PATH=str(root) + os.pathsep + os.environ["PATH"],
               CC_FOR_BUILD=str(compiler))
    count = 0
    for processor in ("arm", "arm64", "aarch64", "arm64e"):
        for intrinsics in (0, 1):
            for abi in (0, 1):
                result = subprocess.run(["sh", str(LLVM / "cmake/config.guess")],
                    env=dict(env, TEST_PROCESSOR=processor,
                             TEST_INTRINSICS=str(intrinsics), TEST_ABI=str(abi)),
                    text=True, capture_output=True, check=True)
                expected = ("arm64e" if abi else "arm64") + "-apple-darwin25.0.0"
                assert result.stdout.strip() == expected, (processor, intrinsics, abi, result)
                count += 1
    print(f"config.guess: {count} pointer-authentication/ABI cases passed")

    if not args.guess_only:
        cmake = shutil.which("cmake")
        assert cmake, "CMake is required for host/runtime tests"
        script = root / "check.cmake"
        module = LLVM / "cmake/modules/GetHostTriple.cmake"
        def run(code, expect=None, normalized=""):
            script.write_text("cmake_minimum_required(VERSION 3.20)\n" + code)
            result = subprocess.run([cmake, "-P", str(script)],
                env=dict(env, TEST_NORMALIZED=normalized), capture_output=True, text=True)
            if expect is None:
                assert result.returncode, result
            else:
                assert result.returncode == 0 and expect in result.stdout, result

        cases = (
            ("arm64e-apple-macosx26.0", "", "", "arm64e-apple-macosx26.0"),
            ("", "arm64e-apple-macos26", "", "arm64e-apple-macos26"),
            ("arm64-apple-macosx26.0", "", "arm64e", "arm64e-apple-macosx26.0"),
            ("arm64e-apple-macosx26.0", "", "arm64", "aarch64-apple-macosx26.0"),
            ("arm64-apple-macosx26.0", "aarch64-apple-macos26.0", "",
             "aarch64-apple-macosx26.0"),
            ("arm64e-apple-macosx26.0", "arm64-apple-macosx26.0", "", None),
            ("arm64e-apple-ios26.0", "", "", None),
        )
        for c, cxx, arch, expected in cases:
            run(f'include("{module}")\nset(CMAKE_HOST_APPLE TRUE)\n'
                'set(CMAKE_SYSTEM_NAME Darwin)\nset(CMAKE_CROSSCOMPILING FALSE)\n'
                f'set(CMAKE_C_COMPILER_TARGET "{c}")\n'
                f'set(CMAKE_CXX_COMPILER_TARGET "{cxx}")\n'
                f'set(CMAKE_OSX_ARCHITECTURES "{arch}")\n'
                'get_host_triple(result)\nmessage(STATUS "result=${result}")\n',
                expected)

        source = (LLVM / "CMakeLists.txt").read_text()
        start = source.index('if (CMAKE_GENERATOR STREQUAL "Xcode"')
        end = source.index("# Resolve the native Apple SDK", start)
        xcode = source[start:end]
        for target, host, expected in (
            ("arm64e-apple-macosx26.0", "", "arm64e"),
            ("", "arm64e-apple-macosx26.0", "arm64e"),
            ("aarch64-apple-macosx26.0", "", "arm64"),
            ("", "", "arm64"),
        ):
            run('set(CMAKE_GENERATOR Xcode)\nset(CMAKE_HOST_SYSTEM_PROCESSOR arm64)\n'
                f'set(CMAKE_C_COMPILER_TARGET "{target}")\nset(LLVM_HOST_TRIPLE "{host}")\n'
                + xcode + '\nmessage(STATUS "result=${CMAKE_OSX_ARCHITECTURES}")\n',
                "result=" + expected)

        # Extract the actual normalization calls; simulate a seed compiler
        # which preserves the ABI, or erroneously canonicalizes it to arm64.
        runtime_files = (
            (LLVM.parent / "runtimes/CMakeLists.txt", "LLVM_DEFAULT_TARGET_TRIPLE",
             'set(LLVM_TARGET_TRIPLE "${LLVM_DEFAULT_TARGET_TRIPLE}")',
             "# Determine output and install paths"),
            (LLVM.parent / "compiler-rt/cmake/Modules/CompilerRTUtils.cmake",
             "COMPILER_RT_DEFAULT_TARGET_TRIPLE", "macro(construct_compiler_rt_default_triple)",
             'string(REPLACE "-" ";" LLVM_TARGET_TRIPLE_LIST'),
        )
        for path, variable, anchor, end_marker in runtime_files:
            source = path.read_text()
            start = source.index('if(CMAKE_C_COMPILER_ID MATCHES "Clang")', source.index(anchor))
            end = source.index(end_marker, start)
            block = source[start:end]
            # The compiler-rt snippet ends in the indentation of the next
            # statement, but contains the complete normalization conditional.
            setup = (f'set(CMAKE_C_COMPILER "{compiler}")\nset(CMAKE_C_COMPILER_ID Clang)\n'
                     f'set({variable} arm64e-apple-macosx26.0)\n')
            run(setup + block + f'\nmessage(STATUS "result=${{{variable}}}")\n',
                "result=arm64e-apple-macosx26.0", "arm64e-apple-macosx26.0")
            run(setup + block, None, "arm64-apple-macosx26.0")
        print("CMake native target, Xcode selection and runtime ABI loss checks passed")
