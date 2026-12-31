#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Check that failed xcrun probes do not lock in a bad static archiver."""
from pathlib import Path
import os
import shlex
import shutil
import subprocess
import sys
import tempfile

MODULE = Path(__file__).resolve().parents[1] / "modules/UseLibtool.cmake"
CMAKE = shutil.which(os.environ.get("CMAKE", "cmake"))
assert CMAKE

with tempfile.TemporaryDirectory(prefix="llvm libtool ") as tmp:
    root = Path(tmp)
    tools = root / "tools"
    tools.mkdir()
    launcher = root / "xcrun"
    bad = root / "missing libtool"
    launcher.write_text("#!/bin/sh\nprintf '%s\\n' " + shlex.quote(str(bad)) + "\nexit 1\n")
    launcher.chmod(0o755)
    libtool = tools / "libtool"
    libtool.write_text("#!/bin/sh\ncase \"$1\" in -help) echo 'Usage: libtool -static -o output';; *) echo 'Apple Inc. version cctools-1100.1' >&2;; esac\n")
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
    llvm.write_text("#!/bin/sh\ncase \"$1\" in -help) echo 'Usage: llvm-libtool-darwin -static -o output';; *) echo 'LLVM version 24.0.0git';; esac\n")
    llvm.chmod(0o755)
    original = script.read_text()
    script.write_text(original.replace(str(libtool), str(llvm)))
    result = subprocess.run([CMAKE, "-DCMAKE_LIBTOOL=" + str(llvm), "-P",
                             str(script)], env=env, text=True, capture_output=True)
    assert result.returncode == 0, result.stdout + result.stderr

    result = subprocess.run([CMAKE, "-DCMAKE_LIBTOOL=" + str(gnu), "-P",
                             str(script)], env=env, text=True, capture_output=True)
    assert result.returncode != 0 and "does not identify" in result.stderr
    llvm_ar = wrong / "llvm-ar"
    llvm_ar.write_text("#!/bin/sh\ncase \"$1\" in -help) echo 'Usage: llvm-ar rcs archive files';; *) echo 'LLVM version 24.0.0git';; esac\n")
    llvm_ar.chmod(0o755)
    result = subprocess.run([CMAKE, "-DCMAKE_LIBTOOL=" + str(llvm_ar), "-P",
                             str(script)], env=env, text=True, capture_output=True)
    assert result.returncode != 0 and "does not identify" in result.stderr
    print("Explicit LLVM Darwin libtool accepted; GNU Libtool and LLVM ar rejected")

    # SDK selection and cache refresh: xcrun must receive the specific
    # target SDK (including an SDK path containing spaces), not its default.
    sdk_tool = tools / "simulator libtool"
    sdk_tool.write_text(libtool.read_text())
    sdk_tool.chmod(0o755)
    sdk_path = root / "SDK with spaces"
    sdk_path.mkdir()
    sdk_launcher = root / "sdk xcrun"
    sdk_launcher.write_text(
        "#!/bin/sh\n"
        '[ "$1" = --sdk ] && [ "$3" = --find ] && [ "$4" = libtool ] || exit 2\n'
        'case "$2" in iphoneos) printf "%s\\n" ' + shlex.quote(str(libtool)) +
        ';; ' + shlex.quote(str(sdk_path)) + ') printf "%s\\n" ' +
        shlex.quote(str(sdk_tool)) + ';; *) exit 3;; esac\n')
    sdk_launcher.chmod(0o755)
    sdk_script = root / "sdk-check.cmake"
    sdk_script.write_text(f"""
cmake_minimum_required(VERSION 3.20)
set(CMAKE_XCRUN [=[{sdk_launcher}]=])
set(CMAKE_OSX_SYSROOT iphoneos)
include([=[{MODULE}]=])
if(NOT CMAKE_LIBTOOL STREQUAL [=[{libtool}]=])
  message(FATAL_ERROR "Wrong selected iPhoneOS archive tool")
endif()
set(CMAKE_OSX_SYSROOT [=[{sdk_path}]=])
include([=[{MODULE}]=])
if(NOT CMAKE_LIBTOOL STREQUAL [=[{sdk_tool}]=])
  message(FATAL_ERROR "Stale SDK archive tool reused")
endif()
set(CMAKE_LIBTOOL [=[{llvm}]=])
include([=[{MODULE}]=])
if(NOT CMAKE_LIBTOOL STREQUAL [=[{llvm}]=])
  message(FATAL_ERROR "Explicit provider was overwritten")
endif()
""")
    result = subprocess.run([CMAKE, "-P", str(sdk_script)], env=env,
                            capture_output=True, text=True)
    assert result.returncode == 0, result.stdout + result.stderr
    print("Target SDK dispatch, SDK change, and explicit provider preservation passed")

    # Version/help output alone is still not proof of archive support.
    # A candidate that exits zero for every operation must fail configure.
    project = root / "archive capability"
    project.mkdir()
    (project / "a.c").write_text("int archive_capability(void) { return 42; }\n")
    (project / "CMakeLists.txt").write_text(f"""
cmake_minimum_required(VERSION 3.20)
project(ArchiveCapability C)
include([=[{MODULE}]=])
add_library(capability STATIC a.c)
""")
    noop = tools / "llvm-noop"
    noop.write_text(llvm.read_text())
    noop.chmod(0o755)
    result = subprocess.run([CMAKE, "-S", str(project), "-B", str(root / "noop"),
                             "-DCMAKE_LIBTOOL=" + str(noop)],
                            text=True, capture_output=True)
    assert result.returncode != 0 and "does not identify" in result.stderr, result.stdout + result.stderr
    print("Exit-zero imitation rejected by actual archive capability probe")

    # Simulate the Darwin CLI with the host ar, but actually produce an archive
    # from the compiler's object rather than returning success from a stub.
    archiver = shutil.which("ar")
    assert archiver
    working = tools / "working Darwin tool"
    working.write_text("#!/bin/sh\ncase \"$1\" in\n"
                       "-V) echo 'LLVM version 24.0.0git';;\n"
                       "-help) echo 'Usage: llvm-libtool-darwin -static -o output';;\n"
                       "-static) shift; [ \"$1\" != -no_warning_for_no_symbols ] || shift; "
                       "[ \"$1\" = -o ] || exit 2; shift; out=$1; shift; "
                       f"exec {shlex.quote(archiver)} rcs \"$out\" \"$@\";;\n"
                       "*) exit 2;; esac\n")
    working.chmod(0o755)
    configured = root / "working"
    subprocess.run([CMAKE, "-S", str(project), "-B", str(configured),
                    "-DCMAKE_LIBTOOL=" + str(working)], check=True)
    subprocess.run([CMAKE, "--build", str(configured)], check=True)
    assert "a.c.o" in subprocess.check_output(
        [archiver, "-t", str(configured / "libcapability.a")], text=True)
    print("Archive-capable implementation accepted; generated archive built")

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

        sdk = subprocess.run(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"],
                             capture_output=True, text=True)
        if sdk.returncode == 0 and Path(sdk.stdout.strip()).is_dir():
            ios_build = root / "simulator build"
            subprocess.run([CMAKE, "-S", str(project), "-B", str(ios_build),
                            "-DCMAKE_SYSTEM_NAME=iOS",
                            "-DCMAKE_OSX_SYSROOT=iphonesimulator",
                            "-DCMAKE_OSX_ARCHITECTURES=arm64",
                            "-DCMAKE_OSX_DEPLOYMENT_TARGET=17.0",
                            "-DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY"],
                           check=True)
            subprocess.run([CMAKE, "--build", str(ios_build)], check=True)
            extracted = root / "simulator member"
            extracted.mkdir()
            subprocess.run(["ar", "-x", str(ios_build / "libnative_archive.a")],
                           cwd=extracted, check=True)
            obj = next(extracted.glob("*.o"))
            platform = subprocess.check_output(
                ["xcrun", "vtool", "-show-build", str(obj)], text=True)
            assert "IOSSIMULATOR" in platform.upper(), platform
            print("Native iOS simulator archive retained its target platform")
        else:
            print("iOS simulator SDK unavailable; simulator archive case skipped")
