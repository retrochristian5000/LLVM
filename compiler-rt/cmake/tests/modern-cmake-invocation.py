#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Test modern CMake host discovery, assembler probes and argument lists."""

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[3]
CMAKE = shutil.which("cmake")
assert CMAKE, "cmake is required"


def execute(args, directory, expected=True, env=None):
    result = subprocess.run(
        [CMAKE, *args], cwd=directory, env=env, capture_output=True,
        text=True, timeout=45,
    )
    output = result.stdout + result.stderr
    assert (result.returncode == 0) == expected, output
    return output


def extract(path, name):
    source = (ROOT / path).read_text(encoding="utf-8")
    return re.search(
        rf"(?ms)^function\({name} .*?^endfunction\(\)", source
    ).group()


with tempfile.TemporaryDirectory(prefix="llvm-modern-cmake-") as temp:
    root = Path(temp)
    uname = root / "uname fixture"
    cache = ROOT / "clang/cmake/caches/3-stage-base.cmake"
    for label, body, machine, apple, expected in (
        ("s390", "printf 's390x\\n'\n", "", False, "OFF;OFF"),
        ("aarch64", "printf 'aarch64\\n'\n", "", False, "ON;ON"),
        ("failed-known", "exit 5\n", "s390x", False, "OFF;OFF"),
        ("failed-unknown", "exit 5\n", "", False, None),
        ("apple-host", "exit 5\n", "", True, "OFF;ON"),
    ):
        uname.write_text("#!/bin/sh\n" + body, encoding="utf-8")
        uname.chmod(0o755)
        script = root / f"{label}.cmake"
        script.write_text(
            "cmake_minimum_required(VERSION 3.20)\n"
            "if(POLICY CMP0153)\ncmake_policy(SET CMP0153 NEW)\nendif()\n"
            "set(CMAKE_HOST_UNIX TRUE)\nset(APPLE FALSE)\n"
            f"set(CMAKE_HOST_APPLE {'TRUE' if apple else 'FALSE'})\n"
            f"set(CMAKE_HOST_SYSTEM_PROCESSOR [==[{machine}]==])\n"
            f"set(CMAKE_UNAME [==[{uname}]==])\n"
            f"include([==[{cache}]==])\n"
            'message(STATUS "BOOT=${BOOTSTRAP_LLVM_ENABLE_LLD};${BOOTSTRAP_LLVM_ENABLE_LTO}")\n',
            encoding="utf-8",
        )
        output = execute(["-P", str(script)], root, expected is not None)
        if expected is not None:
            assert f"BOOT={expected}" in output, (label, output)
        else:
            assert "Cannot identify bootstrap host" in output

    # The assembler probe must not link an executable or reuse a flag result
    # under a different cache variable.
    asm = root / "assembler project"
    asm.mkdir()
    module = ROOT / "compiler-rt/cmake/Modules/CheckAssemblerFlag.cmake"
    (asm / "CMakeLists.txt").write_text(
        "cmake_minimum_required(VERSION 3.20)\nproject(ASMProbe C ASM)\n"
        f"include([==[{module}]==])\n"
        "check_assembler_flag(ACCEPTED -g)\n"
        "check_assembler_flag(REJECTED -WHP-invalid-assembler-flag)\n"
        "if(NOT ACCEPTED OR REJECTED)\nmessage(FATAL_ERROR \"incorrect flag probe\")\nendif()\n",
        encoding="utf-8",
    )
    execute(["-S", str(asm), "-B", str(root / "asm build"), "-G", "Ninja"], root)

    # Test actual generated argument vectors instead of checking just their
    # CMake string representation. The fake tools take no shell shortcuts.
    project = root / "argument project"
    project.mkdir()
    tools = root / "tool directory"
    tools.mkdir()
    driver = tools / "fake driver"
    driver.write_text(
        f"#!{sys.executable}\n"
        "import json, os, sys\nfrom pathlib import Path\n"
        "Path(os.environ['LINK_ARGV']).write_text(json.dumps(sys.argv[1:]))\n"
        "Path(sys.argv[sys.argv.index('-o') + 1]).touch()\n",
        encoding="utf-8",
    )
    driver.chmod(0o755)
    lit = tools / "fake lit.py"
    lit.write_text(
        "import json, os, sys\nfrom pathlib import Path\n"
        "Path(os.environ['LIT_ARGV']).write_text(json.dumps(sys.argv[1:]))\n",
        encoding="utf-8",
    )
    functions = (
        extract("llvm/cmake/modules/AddLLVM.cmake", "add_lit_target")
        + "\n"
        + extract("compiler-rt/cmake/Modules/AddCompilerRT.cmake",
                  "add_compiler_rt_test")
    )
    (project / "fixture.cmake").write_text(functions, encoding="utf-8")
    (project / "CMakeLists.txt").write_text(
        "cmake_minimum_required(VERSION 3.20)\nproject(ArgProbe NONE)\n"
        f"set(Python3_EXECUTABLE [==[{sys.executable}]==])\n"
        f"set(FIXTURE_TOOL_DIR [==[{tools}]==])\n"
        f"set(COMPILER_RT_TEST_CXX_COMPILER [==[{driver}]==])\n"
        "set(COMPILER_RT_STANDALONE_BUILD TRUE)\n"
        'set(LLVM_LIT_ARGS [==[--filter="a b" --show-all]==])\n'
        'set(CMAKE_EXE_LINKER_FLAGS [==[-L"library path" -Wl,global]==])\n'
        "function(get_llvm_lit_path base file)\n"
        'set(${base} "${FIXTURE_TOOL_DIR}" PARENT_SCOPE)\n'
        'set(${file} "fake lit.py" PARENT_SCOPE)\nendfunction()\n'
        "function(get_subproject_title out)\nset(${out} Test PARENT_SCOPE)\nendfunction()\n"
        "function(get_target_flags_for_arch arch out)\n"
        'set(${out} "--target=${arch}" PARENT_SCOPE)\nendfunction()\n'
        'include("${CMAKE_CURRENT_SOURCE_DIR}/fixture.cmake")\n'
        'add_lit_target(check-fixture "Fixture" "suite path" '
        'ARGS "--param=extra=two words" PARAMS "mode=with space")\n'
        'file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/input object.o" "")\n'
        'add_custom_target(runtime-tests)\n'
        'add_compiler_rt_test(runtime-tests fixture arch '
        'OBJECTS "${CMAKE_CURRENT_BINARY_DIR}/input object.o" '
        'LINK_FLAGS "--sysroot=SDK path" "-Wl,test")\n',
        encoding="utf-8",
    )

    for generator in ("Ninja", "Unix Makefiles", "Ninja Multi-Config"):
        build = root / f"build {generator}"
        execute(["-S", str(project), "-B", str(build), "-G", generator], root)
        log = build / "argv.json"
        env = dict(os.environ, LIT_ARGV=str(log), LINK_ARGV=str(log))
        multi = generator == "Ninja Multi-Config"
        config = ["--config", "Debug"] if multi else []
        execute(["--build", str(build), *config, "--target", "check-fixture"], root, env=env)
        expected = ["--param=extra=two words", "--filter=a b", "--show-all"]
        if multi:
            expected += ["--param", "build_mode=Debug"]
        expected += ["--param", "mode=with space", "suite path"]
        assert json.loads(log.read_text()) == expected, (generator, log.read_text())
        if multi:
            # Only the lit command changes its multi-config placeholder here.
            continue
        execute(["--build", str(build), "--target", "runtime-tests"], root, env=env)
        argv = json.loads(log.read_text())
        assert argv[0] == str(build / "input object.o"), argv
        assert argv[1] == "-o" and argv[2].endswith("/fixture"), argv
        assert argv[3:] == [
            "-Llibrary path", "-Wl,global", "--sysroot=SDK path",
            "-Wl,test", "--target=arch",
        ], (generator, argv)

print("Modern CMake: five host probes, two assembler checks, "
      "three lit and two runtime link argument tests passed")
