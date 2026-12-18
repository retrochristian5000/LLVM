#!/usr/bin/env python3
# Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
# See https://llvm.org/LICENSE.txt for license information.
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception

"""Check Apple LLVM linker options without an SDK or a linker."""

import argparse
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def extract_function(source, name):
    pattern = rf"(?ms)^function\({name} [^\n]*\n.*?^endfunction\([^\n]*\)"
    return re.search(pattern, source).group()


PROJECT = r"""
cmake_minimum_required(VERSION 3.28)
project(LLVMLinkFlags NONE)
list(PREPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}")
file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/api.txt" "fixture_symbol\n")
set(LLVM_VERSION_MAJOR 24)
set(LLVM_VERSION_MINOR 0)
set(Python3_EXECUTABLE "${PYTHON}")
set(LLVM_LINKER_IS_SOLARISLD FALSE)
set(LLVM_LINKER_SUPPORTS_B_SYMBOLIC_FUNCTIONS FALSE)
set(LLVM_HAVE_LINK_VERSION_SCRIPT FALSE)
if(NOT EXPECT_APPLE)
  set(LLVM_HAVE_LINK_VERSION_SCRIPT TRUE)
endif()
string(TOUPPER "${CMAKE_BUILD_TYPE}" uppercase_CMAKE_BUILD_TYPE)

function(get_subproject_title out)
  set(${out} "Fixture" PARENT_SCOPE)
endfunction()
function(get_llvm_distribution name out distribution)
  set(${out} TRUE PARENT_SCOPE)
endfunction()

include("${CMAKE_CURRENT_SOURCE_DIR}/link-policy.cmake")
add_custom_target(probe)
add_llvm_symbol_exports(probe "${CMAKE_CURRENT_BINARY_DIR}/api.txt")
add_link_opts(probe)
get_property(flags TARGET probe PROPERTY LINK_FLAGS)

if(EXPECT_APPLE)
  if(NOT APPLE OR NOT flags MATCHES "-exported_symbols_list")
    message(SEND_ERROR "${CMAKE_SYSTEM_NAME}: missing Mach-O export list: ${flags}")
  endif()
  if(flags MATCHES "--gc-sections|--version-script" OR
     CMAKE_SHARED_LINKER_FLAGS MATCHES "-z,defs")
    message(SEND_ERROR "${CMAKE_SYSTEM_NAME}: leaked ELF linker flags: ${flags};${CMAKE_SHARED_LINKER_FLAGS}")
  endif()
  if(CMAKE_BUILD_TYPE STREQUAL "Release" AND NOT flags MATCHES "-dead_strip")
    message(SEND_ERROR "${CMAKE_SYSTEM_NAME}: release build missing -dead_strip")
  elseif(CMAKE_BUILD_TYPE STREQUAL "Debug" AND flags MATCHES "-dead_strip")
    message(SEND_ERROR "${CMAKE_SYSTEM_NAME}: debug build unexpectedly dead strips")
  endif()
else()
  if(APPLE OR NOT flags MATCHES "--version-script" OR
     NOT flags MATCHES "--gc-sections" OR
     NOT CMAKE_SHARED_LINKER_FLAGS MATCHES "-z,defs")
    message(SEND_ERROR "Linux: ELF linker flags changed: ${flags};${CMAKE_SHARED_LINKER_FLAGS}")
  endif()
endif()
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cmake", default="cmake")
    parser.add_argument(
        "--module-dir", type=Path,
        default=Path(__file__).resolve().parents[1] / "modules",
    )
    args = parser.parse_args()
    add_llvm = (args.module_dir / "AddLLVM.cmake").read_text(encoding="utf-8")
    options = (args.module_dir / "HandleLLVMOptions.cmake").read_text(
        encoding="utf-8"
    )
    defs = re.search(r"(?ms)^# Pass -Wl,-z,defs\..*?^endif\(\)", options).group()
    platforms = (
        ("Darwin", "MacOSX"),
        ("iOS", "iPhoneOS"),
        ("iOS", "iPhoneSimulator"),
        ("tvOS", "AppleTVOS"),
        ("watchOS", "WatchOS"),
        ("visionOS", "XROS"),
        ("Linux", None),
    )
    with tempfile.TemporaryDirectory(prefix="llvm-link-platform-") as tmp:
        root = Path(tmp)
        (root / "CMakeLists.txt").write_text(PROJECT, encoding="utf-8")
        # This fixture configures platform rules; it does not invoke a linker.
        (root / "CheckLinkerFlag.cmake").write_text(
            'function(check_linker_flag language flag out)\n'
            '  if(NOT flag STREQUAL "-Wl,-Bsymbolic-functions")\n'
            '    message(FATAL_ERROR "Unexpected linker probe: ${flag}")\n'
            '  endif()\n'
            '  set(${out} FALSE PARENT_SCOPE)\n'
            'endfunction()\n',
            encoding="utf-8",
        )
        (root / "link-policy.cmake").write_text(
            "\n\n".join((
                extract_function(add_llvm, "add_llvm_symbol_exports"),
                extract_function(add_llvm, "add_link_opts"),
                defs,
            )) + "\n",
            encoding="utf-8",
        )
        errors = []
        for system, sdk in platforms:
            for build_type in (("Release", "Debug") if sdk else ("Release",)):
                dest = root / f"build-{sdk or system}-{build_type}"
                command = [
                    args.cmake, "-S", str(root), "-B", str(dest),
                    f"-DCMAKE_SYSTEM_NAME={system}", "-DCMAKE_SYSTEM_VERSION=1",
                    f"-DCMAKE_BUILD_TYPE={build_type}",
                    f"-DEXPECT_APPLE={'ON' if sdk else 'OFF'}",
                    f"-DPYTHON={sys.executable}",
                ]
                if sdk:
                    sdk_path = root / f"{sdk}.sdk"
                    sdk_path.mkdir(exist_ok=True)
                    command += [
                        f"-DCMAKE_OSX_SYSROOT={sdk_path}",
                        "-DCMAKE_OSX_ARCHITECTURES=arm64",
                    ]
                result = subprocess.run(command, text=True, capture_output=True,
                                        timeout=30, check=False)
                name = f"{system}/{sdk or 'ELF'}/{build_type}"
                if result.returncode:
                    errors.append(f"{name}:\n{result.stdout}{result.stderr}")
                elif sdk:
                    subprocess.run(
                        [args.cmake, "--build", str(dest), "--target",
                         "probe_exports"], check=True, timeout=30,
                        capture_output=True, text=True,
                    )
                    exported = (dest / "probe.exports").read_text(encoding="utf-8")
                    if exported != "_fixture_symbol\n":
                        errors.append(f"{name}: unexpected exports {exported!r}")
        if errors:
            raise SystemExit("\n".join(errors))
        print("LLVM Apple and ELF linker policy verified")


if __name__ == "__main__":
    main()
