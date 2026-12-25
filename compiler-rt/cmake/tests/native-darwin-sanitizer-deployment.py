#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Exercise the actual sanitizer deployment and architecture-probe policy."""
from pathlib import Path
import shutil
import subprocess
import tempfile

source = (Path(__file__).resolve().parents[1] / "config-ix.cmake").read_text()
start = source.index("  set(DEFAULT_SANITIZER_MIN_OSX_VERSION 10.13)")
end = source.index("  # Explicitly disable unsupported Sanitizer configurations.", start)
policy = source[start:end]
cmake = shutil.which("cmake")
assert cmake, "CMake is required"

setup = """
cmake_minimum_required(VERSION 3.20)
function(llvm_check_compiler_linker_flag language flag output)
  set(${output} FALSE PARENT_SCOPE)
endfunction()
function(darwin_get_toolchain_supported_archs output)
  set(${output} arm64 arm64e PARENT_SCOPE)
endfunction()
function(darwin_test_archs os output)
  set_property(GLOBAL APPEND PROPERTY PROBES "${os}")
  set(${output} "${CMAKE_OSX_ARCHITECTURES}" PARENT_SCOPE)
endfunction()
set(CMAKE_HOST_APPLE TRUE)
set(CMAKE_SYSTEM_NAME Darwin)
set(DARWIN_osx_SYSROOT "/mock/MacOSX.sdk")
set(CMAKE_OSX_ARCHITECTURES arm64e)
"""
checks = """
get_property(probes GLOBAL PROPERTY PROBES)
message(STATUS "WHP_MIN=${SANITIZER_MIN_OSX_VERSION}")
message(STATUS "WHP_PROBES=${probes}")
message(STATUS "WHP_CFLAGS=${DARWIN_osx_CFLAGS}")
message(STATUS "WHP_LINK_FLAGS=${DARWIN_osx_LINK_FLAGS}")
"""

with tempfile.TemporaryDirectory(prefix="whp-sanitizer-deployment-") as td:
    script = Path(td) / "policy.cmake"
    # Native parent deployment wins over stale cache; compatible explicit
    # flags must not suppress the real arm64e architecture admission.
    for arch in ("arm64", "arm64e"):
        for version, cached, cxx, succeeds in (
            ("27.2", "", "", True),
            ("27.2", "15.0", "", True),
            ("15.0", "27.2", "", True),
            ("27.2", "15.0", "-mmacosx-version-min=27.2.0", True),
            ("27.2", "", "-mmacosx-version-min=15.0", False),
            ("27.2", "", "-mmacosx-version-min=27.2garbage", False),
            ("27.2", "", "-mmacosx-version-min=27.2 -mmacosx-version-min=15.0", False),
            ("", "15.0", "", False),
        ):
            script.write_text(setup + f"""
set(COMPILER_RT_DARWIN_NATIVE_ARCH_ONLY ON)
set(CMAKE_OSX_ARCHITECTURES {arch})
set(CMAKE_OSX_DEPLOYMENT_TARGET "{version}")
set(SANITIZER_MIN_OSX_VERSION "{cached}" CACHE STRING "" FORCE)
set(SANITIZER_MIN_OSX_VERSION "{cached}")
set(CMAKE_CXX_FLAGS "{cxx}")
""" + policy + checks)
            result = subprocess.run([cmake, "-P", str(script)],
                                    text=True, capture_output=True)
            output = result.stdout + result.stderr
            assert (result.returncode == 0) == succeeds, (arch, version, cxx, output)
            if succeeds:
                assert f"WHP_MIN={version}" in output, output
                assert "WHP_PROBES=osx" in output, output
                assert f"-mmacosx-version-min={version};" in output, output
            else:
                assert "native macOS sanitizer deployment" in output, output

    # Non-native configurations retain their user-selected sanitizer version.
    for native, cross in (("OFF", "FALSE"), ("ON", "TRUE")):
        script.write_text(setup + f"""
set(COMPILER_RT_DARWIN_NATIVE_ARCH_ONLY {native})
set(CMAKE_CROSSCOMPILING {cross})
set(CMAKE_OSX_DEPLOYMENT_TARGET "27.2")
set(SANITIZER_MIN_OSX_VERSION "15.0" CACHE STRING "" FORCE)
""" + policy + checks)
        result = subprocess.run([cmake, "-P", str(script)],
                                text=True, capture_output=True, check=True)
        assert "WHP_MIN=15.0" in result.stdout, result.stdout

    # Native arm64e lit tests must use the runtime's selected deployment,
    # not the SDK version. Cross/device tests retain SDK-based targeting.
    test_flags = source[source.index("function(get_test_cflags_for_apple_platform"):
                        source.index("function(get_capitalized_apple_platform")]
    for native, expected in (("TRUE", "27.2"), ("FALSE", "28.0")):
        script.write_text(setup + f"""
set(native_macos_sanitizers {native})
set(DARWIN_osx_MIN_VER_FLAG -mmacosx-version-min)
set(DARWIN_osx_CFLAGS -mmacosx-version-min=27.2)
function(is_valid_apple_platform platform output)
  set(${{output}} TRUE PARENT_SCOPE)
endfunction()
function(get_target_flags_for_arch arch output)
  set(${{output}} -arch ${{arch}} PARENT_SCOPE)
endfunction()
function(get_xcrun_platform_from_apple_platform platform output)
  set(${{output}} macosx PARENT_SCOPE)
endfunction()
function(find_darwin_sdk_version output platform)
  set(${{output}} 28.0 PARENT_SCOPE)
endfunction()
""" + test_flags + """
get_test_cflags_for_apple_platform(osx arm64e actual_flags)
message(STATUS "WHP_TEST_FLAGS=${actual_flags}")
""")
        result = subprocess.run([cmake, "-P", str(script)], text=True,
                                capture_output=True, check=True)
        assert f"WHP_TEST_FLAGS=-arch arm64e -mmacosx-version-min={expected}" in result.stdout, result.stdout

print("Native macOS sanitizer deployment policy: 20 cases passed")
