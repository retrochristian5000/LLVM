#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Exercise native Mach-O host inference and runtime triple forwarding."""

from pathlib import Path
import shutil
import subprocess
import tempfile

LLVM = Path(__file__).resolve().parents[2]
cmake = shutil.which("cmake")
assert cmake
modules = LLVM / "cmake/modules"
runtime = (LLVM.parent / "runtimes/CMakeLists.txt").read_text(encoding="utf-8")
start = runtime.index("include(GetHostTriple)")
end = runtime.index("# TODO: We shouldn't", start)
forward = runtime[start:end]

cases = (
    ("arm64e", False, "Darwin", "", "arm64e-apple-darwin25.0.0"),
    ("arm64", False, "Darwin", "", "aarch64-apple-darwin25.0.0"),
    ("x86_64", False, "Darwin", "", "x86_64-apple-darwin25.0.0"),
    ("arm64;arm64e", False, "Darwin", "", "aarch64-apple-darwin25.0.0"),
    ("arm64e", True, "Darwin", "", "aarch64-apple-darwin25.0.0"),
    ("arm64e", False, "iOS", "", "aarch64-apple-darwin25.0.0"),
    ("arm64e", False, "Darwin", "arm64e-apple-macosx26.0",
     "arm64e-apple-macosx26.0"),
    # A runtime cross-build must preserve the supplied compiler host even if
    # the runtime itself has an explicitly different architecture.
    ("arm64e", True, "Darwin", "arm64-apple-macosx26.0",
     "arm64-apple-macosx26.0"),
)

with tempfile.TemporaryDirectory(prefix="whp-native-host-") as tmp:
    root = Path(tmp)
    (root / "cmake").mkdir()
    (root / "cmake/config.guess").write_text(
        "#!/bin/sh\nprintf 'aarch64-apple-darwin25.0.0\\n'\n", encoding="utf-8"
    )
    script = root / "test.cmake"
    for arch, cross, system, forwarded, expected in cases:
        script.write_text(
            "cmake_minimum_required(VERSION 3.20)\n"
            f'set(LLVM_MAIN_SRC_DIR "{root}")\n'
            f'list(PREPEND CMAKE_MODULE_PATH "{modules}")\n'
            "set(CMAKE_HOST_APPLE TRUE)\n"
            f'set(CMAKE_SYSTEM_NAME "{system}")\n'
            f'set(CMAKE_OSX_ARCHITECTURES "{arch}")\n'
            f"set(CMAKE_CROSSCOMPILING {'TRUE' if cross else 'FALSE'})\n"
            f'set(LLVM_HOST_TRIPLE "{forwarded}")\n'
            + forward
            + '\nmessage(STATUS "result=${LLVM_HOST_TRIPLE}")\n',
            encoding="utf-8",
        )
        result = subprocess.run([cmake, "-P", str(script)], capture_output=True,
                                text=True, check=True)
        assert f"result={expected}\n" in result.stdout, (arch, cross, forwarded, result)

print(f"Native Mach-O host inference and runtime forwarding: {len(cases)} cases passed")
