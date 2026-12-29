#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Exercise Darwin linker, codesign and header probes with real CMake."""

from pathlib import Path
import os
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[3]
CMAKE = shutil.which("cmake")
if not CMAKE:
    raise SystemExit("cmake is required")

LINKER_MODULE = ROOT / "cmake/Modules/GetDarwinLinkerVersion.cmake"
CODESIGN_MODULE = ROOT / "compiler-rt/cmake/Modules/AddCompilerRT.cmake"
source = CODESIGN_MODULE.read_text(encoding="utf-8")
# Isolate the function from configure-time compiler-rt dependencies.
codesign_function = re.search(
    r"(?ms)^function\(compiler_rt_codesign_supports_linker_signed .*?^endfunction\(\)",
    source,
).group()


def run(root, body):
    script = root / "check.cmake"
    script.write_text("cmake_minimum_required(VERSION 3.20)\n" + body,
                      encoding="utf-8")
    return subprocess.run([CMAKE, "-P", str(script)], cwd=root,
                          capture_output=True, text=True, timeout=20)


def executable(path, body):
    path.write_text("#!/bin/sh\n" + body, encoding="utf-8")
    path.chmod(0o755)


with tempfile.TemporaryDirectory(prefix="llvm-darwin-tools-") as temp:
    root = Path(temp)
    tool_dir = root / "tool chain;literal"
    tool_dir.mkdir()
    linker = tool_dir / "ld"
    cases = (
        ("classic", "printf '%s\\n' '@(#)PROGRAM:ld PROJECT:ld64-951.9' >&2\nexit 0\n", "951.9"),
        ("modern", "printf '%s\\n' '@(#)PROGRAM:ld PROJECT:ld-1234.5'\nexit 0\n", "1234.5"),
        ("lld", "printf '%s\\n' 'LLD 24.0.1' >&2\nexit 0\n", "24.0.1"),
        ("no-input", "printf '%s\\n' '@(#)PROGRAM:ld PROJECT:ld64-951.9' 'ld: no object files specified' >&2\nexit 1\n", "951.9"),
        ("legacy", "printf '%s\\n' 'Darwin linker version 200.2'\nexit 0\n", "200.2"),
        ("failed", "printf '%s\\n' 'error 42: linker unavailable' >&2\nexit 42\n", None),
        ("banner-failed", "printf '%s\\n' '@(#)PROGRAM:ld PROJECT:ld64-951.9' 'fatal internal error' >&2\nexit 1\n", None),
        ("numeric-error", "printf '%s\\n' 'error 42: linker unavailable' >&2\nexit 0\n", None),
        ("no-version", "printf '%s\\n' 'not a version'\nexit 0\n", None),
        ("missing", None, None),
    )
    for name, body, expected in cases:
        if body is None:
            linker.unlink()
        else:
            executable(linker, body)
        result = run(root,
                     f"set(CMAKE_LINKER [==[{linker}]==])\n"
                     f"include([==[{LINKER_MODULE}]==])\n"
                     'get_darwin_linker_version(version)\n'
                     'message(STATUS "VERSION=${version}")\n')
        output = result.stdout + result.stderr
        if expected is not None:
            assert result.returncode == 0 and f"VERSION={expected}\n" in output, (name, output)
        else:
            assert result.returncode != 0 and "VERSION=" not in output, (name, output)

    codesign = tool_dir / "codesign"
    probe_cases = (
        ("supported", "test \"$#\" = 6 && test \"$5\" = linker-signed || exit 99\nprintf '%s: No such file or directory\\n' \"$6\" >&2\nexit 1\n", True),
        ("unsupported", "printf '%s\\n' 'invalid argument \"linker-signed\"' >&2\nexit 1\n", False),
        ("other-failure", "printf '%s\\n' 'internal signing error' >&2\nexit 1\n", False),
        ("unexpected-success", "exit 0\n", False),
        ("missing", None, False),
    )
    for name, body, expected in probe_cases:
        if body is None:
            codesign.unlink()
        else:
            executable(codesign, body)
        result = run(root, codesign_function + "\n"
                     f"compiler_rt_codesign_supports_linker_signed([==[{codesign}]==] supported)\n"
                     'message(STATUS "SUPPORTED=${supported}")\n')
        output = result.stdout + result.stderr
        assert result.returncode == 0 and (
            f"SUPPORTED={'TRUE' if expected else 'FALSE'}\n" in output
        ), (name, output)

    # Run the build-time C++ header check through the actual CMake generator.
    # A fake driver records the exact argv and deliberately fails the second
    # invocation; the target must report that failure, not a pipeline status.
    compiler = tool_dir / "clang"
    executable(compiler, """test "$#" = 7 || exit 90
test "$1" = "$EXPECTED_SYSROOT" || exit 91
test "$2" = -E && test "$3" = -x && test "$4" = c++ || exit 92
grep -Fxq '#include <iostream>' "$5" || exit 93
test "$6" = -o && test "$7" = /dev/null || exit 94
if test "${FAIL_HEADER:-0}" = 1; then
  echo 'fixture: C++ header missing' >&2
  exit 17
fi
""")
    module = ROOT / "compiler-rt/cmake/Modules/CompilerRTCompile.cmake"
    sdk = f"-isysroot{root / 'Mac OS;Test.sdk'}"
    project = root / "cmake project"
    project.mkdir()
    (project / "CMakeLists.txt").write_text(
        "cmake_minimum_required(VERSION 3.20)\nproject(HeaderProbe NONE)\n"
        "set(APPLE TRUE)\nset(COMPILER_RT_STANDALONE_BUILD TRUE)\n"
        f"set(COMPILER_RT_TEST_COMPILER [==[{compiler}]==])\n"
        f"set(OSX_SYSROOT_FLAG [==[{sdk}]==])\n"
        f"include([==[{module}]==])\nclang_compiler_add_cxx_check()\n",
        encoding="utf-8",
    )
    for generator in ("Ninja", "Unix Makefiles"):
        build = root / f"build {generator}"
        configured = subprocess.run(
            [CMAKE, "-S", str(project), "-B", str(build), "-G", generator],
            capture_output=True, text=True, timeout=30,
        )
        assert configured.returncode == 0, configured.stdout + configured.stderr
        for fail in ("0", "1"):
            result = subprocess.run(
                [CMAKE, "--build", str(build), "--target", "CompilerRTUnitTestCheckCxx"],
                env=dict(os.environ, EXPECTED_SYSROOT=sdk, FAIL_HEADER=fail),
                capture_output=True, text=True, timeout=30,
            )
            output = result.stdout + result.stderr
            assert (result.returncode == 0) == (fail == "0"), output
            if fail == "1":
                assert "fixture: C++ header missing" in output, output

print("Darwin tool invocation: 19 real CMake probe and build cases passed")
