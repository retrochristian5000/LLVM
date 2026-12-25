#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Run the builtins' real ARM optimized-FP selection block with CMake."""

from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
cmake = shutil.which("cmake")
if not cmake:
    raise SystemExit("error: cmake is required")

config = (ROOT / "cmake/builtin-config-ix.cmake").read_text(encoding="utf-8")
arm32 = re.findall(r"set\(ARM32 ([^)]*)\)", config)
assert len(arm32) == 2, "expected non-Darwin and Darwin ARM32 inventories"
utils = (ROOT / "cmake/Modules/CompilerRTUtils.cmake").read_text(encoding="utf-8")
intersection = re.search(r"(?ms)^macro\(list_intersect .*?^endmacro\(\)", utils)
assert intersection
builtins = (ROOT / "lib/builtins/CMakeLists.txt").read_text(encoding="utf-8")
start = builtins.index("set(arm_or_thumb2_optimized_fp_SOURCES)")
end = builtins.index("set(arm_sync_SOURCES", start)
policy = builtins[start:end]

# The actual probe is mocked to distinguish whether it is called, independent
# of the build host's assembler. CMake's real list/condition logic is used.
harness = r"""
cmake_minimum_required(VERSION 3.20)
function(check_assembler_flag outvar flag)
  set_property(GLOBAL APPEND PROPERTY probes "${flag}")
  if("${flag}" STREQUAL "${accepted}")
    set(${outvar} TRUE PARENT_SCOPE)
  else()
    set(${outvar} FALSE PARENT_SCOPE)
  endif()
endfunction()
function(set_source_files_properties)
  cmake_parse_arguments(PROP "" "" "PROPERTIES" ${ARGN})
  foreach(source IN LISTS PROP_UNPARSED_ARGUMENTS)
    if(NOT source MATCHES "^arm/.*[.]S$")
      message(FATAL_ERROR "Thumb flag leaked to ${source}")
    endif()
  endforeach()
  set_property(GLOBAL PROPERTY options "${PROP_PROPERTIES}")
endfunction()
"""

direct = "-mimplicit-it=always"
forwarded = "-Wa,-mimplicit-it=always"
cases = []
for inventory in arm32:
    for arch in ("arm64", "arm64e", "arm64ec", "aarch64", "aarch64_lfi",
                 "x86_64", "i386", "powerpc", "riscv64",
                 "arm64;arm64e", "arm64e;x86_64", "arm64;arm64ec"):
        cases.append((inventory, arch, True, direct, "", False))
    for arch in inventory.split():
        cases.append((inventory, arch, True, direct, direct, False))
    # A list containing a real 32-bit slice must still perform the check,
    # regardless of where the 64-bit slice is positioned.
    arch = inventory.split()[0]
    cases.extend([
        (inventory, f"arm64e;{arch}", True, forwarded, f"{direct};{forwarded}", False),
        (inventory, f"{arch};arm64e", True, "", f"{direct};{forwarded}", True),
        (inventory, arch, False, direct, "", False),
    ])

with tempfile.TemporaryDirectory(prefix="whp-arm-it-") as td:
    script = Path(td) / "probe.cmake"
    for inventory, archs, enabled, accepted, expected_probes, warning in cases:
        flags = f"COMPILE_OPTIONS;{accepted}" if accepted and expected_probes else ""
        script.write_text(
            harness + "\n" + intersection.group() + "\n"
            + f"set(ARM32 {inventory})\n"
            + f'set(BUILTIN_SUPPORTED_ARCH "{archs}")\n'
            + f"set(COMPILER_RT_ARM_OPTIMIZED_FP {'ON' if enabled else 'OFF'})\n"
            + f'set(accepted "{accepted}")\n' + policy
            + 'get_property(probes GLOBAL PROPERTY probes)\n'
            + 'get_property(options GLOBAL PROPERTY options)\n'
            + 'message(STATUS "probes=${probes}|options=${options}")\n'
            + 'if(arm_or_thumb2_optimized_fp_SOURCES)\n'
            + '  message(STATUS "optimized=ON")\n'
            + 'else()\n  message(STATUS "optimized=OFF")\nendif()\n',
            encoding="utf-8",
        )
        result = subprocess.run([cmake, "-P", str(script)], text=True,
                                capture_output=True, check=False)
        output = result.stdout + result.stderr
        assert result.returncode == 0, (archs, output)
        assert f"probes={expected_probes}|options={flags}" in output, (archs, output)
        assert f"optimized={'ON' if flags else 'OFF'}" in output, (archs, output)
        assert ("Don't know how to set" in output) == warning, (archs, output)

print(f"compiler-rt Thumb IT flag isolation: {len(cases)} CMake scenarios passed")
