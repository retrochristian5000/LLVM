#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Evaluate native SDK selection and post-project identity without Xcode."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

source = (Path(__file__).resolve().parents[2] / "CMakeLists.txt").read_text()
a = source.index("if(LLVM_MACOS_HOST_SDK_RESOLVE)\n")
b = source.index("\nproject(LLVM", a)
pre = source[a:b]
a = source.index("# Confirm that CMake's compiler initialization retained the SDK")
b = source.index("# Make a changed SDK header fingerprint", a)
post = source[a:b]
cmake = shutil.which("cmake")
assert cmake

with tempfile.TemporaryDirectory(prefix="whp-macos-sdk-equivalence-") as td:
    root = Path(td).resolve()
    active = root / "MacOSX26.0.sdk"
    older = root / "MacOSX15.0.sdk"
    ios = root / "iPhoneOS26.0.sdk"
    for sdk in (active, older, ios):
        header = sdk / "usr/include/TargetConditionals.h"
        header.parent.mkdir(parents=True)
        header.write_text("/* synthetic SDK */\n")
    alias = root / "MacOSX.sdk"
    alias.symlink_to(active, target_is_directory=True)
    xcrun = root / "xcrun"
    xcrun.write_text(
        '#!/bin/sh\n'
        'test "$1" = --sdk && test "$3" = --show-sdk-path || exit 21\n'
        'test -z "${SDKROOT:-}" && test "$xcrun_nocache" = 1 || exit 22\n'
        'case "$2" in\n'
        '  macosx|macosx26.0) printf "%s\\n" "$WHP_ACTIVE";;\n'
        '  macosx15.0) printf "%s\\n" "$WHP_OLDER";;\n'
        '  macosx27.0) printf "%s\\n" "$WHP_IOS";;\n'
        '  *) exit 23;;\n'
        'esac\n'
    )
    xcrun.chmod(0o755)
    env = dict(os.environ, PATH=str(root) + os.pathsep + os.environ["PATH"],
               WHP_ACTIVE=str(active), WHP_OLDER=str(older), WHP_IOS=str(ios))
    env.pop("SDKROOT", None)
    script = root / "test.cmake"

    for label, requested, effective, expected in (
        ("ordinary SDK selector", "macosx", None, active),
        ("versioned SDK selector", "macosx15.0", None, older),
        ("normal variable shadows cache", str(alias), None, active),
        ("equivalent post-project alias", str(active), str(alias), active),
        ("post-project physical SDK changed", str(active), str(older), None),
        ("post-project missing SDK", str(active), str(root / "missing.sdk"), None),
        ("symbolic iOS", "iphoneos", None, None),
        ("misresolved symbolic SDK", "macosx27.0", None, None),
        ("missing versioned SDK", "macosx99.0", None, None),
        ("malformed symbolic SDK", "macosx15.0.0.1", None, None),
    ):
        script.write_text(
            "cmake_minimum_required(VERSION 3.21)\n"
            "cmake_policy(SET CMP0126 NEW)\n"
            "set(CMAKE_HOST_APPLE TRUE)\n"
            "set(CMAKE_SYSTEM_NAME Darwin)\n"
            "set(LLVM_MACOS_HOST_SDK_RESOLVE ON)\n"
            f'set(CMAKE_OSX_SYSROOT "{requested}")\n'
            + pre + '\nmessage(STATUS "WHP_PRE=${CMAKE_OSX_SYSROOT}")\n'
            + (f'set(CMAKE_OSX_SYSROOT "{effective}")\n' if effective else "")
            + post + '\nmessage(STATUS "WHP_POST=${CMAKE_OSX_SYSROOT}")\n',
            encoding="utf-8",
        )
        result = subprocess.run([cmake, "-P", str(script)], env=env,
                                capture_output=True, text=True)
        output = result.stdout + result.stderr
        assert (result.returncode == 0) == (expected is not None), (label, output)
        if expected is not None:
            assert f"WHP_PRE={expected}" in output, (label, output)
            assert f"WHP_POST={expected}" in output, (label, output)

print("Native macOS SDK equivalent selectors and real-path identity: 10 cases passed")
