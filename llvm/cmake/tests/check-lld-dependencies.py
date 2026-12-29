#!/usr/bin/env python3
"""Exercise LLD dependency handoffs without compiling the full toolchain."""

import itertools
import pathlib
import subprocess
import sys
import tempfile
from types import SimpleNamespace
from unittest.mock import Mock

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "llvm/utils/lit"))
from lit.llvm.config import LLVMConfig


def configure(source, build, expected=True):
    run = subprocess.run(
        ["cmake", "-S", str(source), "-B", str(build)],
        text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    assert (run.returncode == 0) == expected, run.stdout
    return run.stdout


def check_packages(work):
    # Generate the actual LLVM package template.  Fake imported targets
    # represent available library variants without requiring Homebrew.
    source = work / "package"
    source.mkdir()
    (source / "LLVM-Config.cmake").touch()
    template = ROOT / "llvm/cmake/modules/LLVMConfig.cmake.in"
    producer = (ROOT / "llvm/cmake/config-ix.cmake").read_text()
    selection = producer[producer.index('set(LLVM_ZSTD_TARGET "")'):]
    selection = selection.split("\nif(LLVM_ENABLE_LIBXML2)", 1)[0]
    results = 0
    for static, shared, prefer_static in itertools.product((False, True), repeat=3):
        if not (static or shared) or (prefer_static and not static):
            continue
        chosen = "static" if prefer_static or not shared else "shared"
        for consumer_static, consumer_shared in itertools.product((False, True), repeat=2):
            case = source / f"case-{results}"
            case.mkdir()
            (case / "Findzstd.cmake").write_text(
                "set(zstd_FOUND TRUE)\n" +
                ("add_library(zstd::libzstd_static INTERFACE IMPORTED)\n" if consumer_static else "") +
                ("add_library(zstd::libzstd_shared INTERFACE IMPORTED)\n" if consumer_shared else "")
            )
            (case / "FindZLIB.cmake").write_text(
                'if(NOT ZLIB_ROOT STREQUAL "consumer prefix")\n'
                '  message(FATAL_ERROR "producer overwrote ZLIB_ROOT")\nendif()\n'
                "set(ZLIB_FOUND TRUE)\nadd_library(ZLIB::ZLIB INTERFACE IMPORTED)\n"
            )
            # Producer target names are local to a child directory, so the
            # consuming package independently discovers its own targets.
            prod = case / "producer"
            prod.mkdir()
            (prod / "CMakeLists.txt").write_text(
                "set(LLVM_ENABLE_ZSTD ON)\nset(LLVM_ENABLE_ZLIB ON)\n"
                f"set(LLVM_USE_STATIC_ZSTD {int(prefer_static)})\n" +
                ("add_library(zstd::libzstd_static INTERFACE IMPORTED)\n" if static else "") +
                ("add_library(zstd::libzstd_shared INTERFACE IMPORTED)\n" if shared else "") +
                selection +
                f'\nset(LLVM_CONFIG_CMAKE_DIR "{source.as_posix()}")\n'
                'set(ZLIB_ROOT "producer prefix")\n'
                f'configure_file("{template.as_posix()}" "${{CMAKE_CURRENT_BINARY_DIR}}/../LLVMConfig.cmake" @ONLY)\n'
            )
            (case / "CMakeLists.txt").write_text(
                "cmake_minimum_required(VERSION 3.20)\nproject(deps NONE)\n"
                'add_subdirectory(producer)\n'
                'set(ZLIB_ROOT "consumer prefix")\n'
                'list(PREPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}")\n'
                'find_package(LLVM REQUIRED CONFIG PATHS "${CMAKE_CURRENT_BINARY_DIR}" NO_DEFAULT_PATH)\n'
                f'if(NOT LLVM_ZSTD_TARGET STREQUAL "zstd::libzstd_{chosen}")\n'
                '  message(FATAL_ERROR "incorrect handoff: ${LLVM_ZSTD_TARGET}")\nendif()\n'
            )
            ok = consumer_static if chosen == "static" else consumer_shared
            output = configure(case, work / f"build-{results}", ok)
            if not ok:
                assert "that zstd library variant was not found" in " ".join(output.split()), output
            results += 1
    return results


def check_driver_discovery():
    results = 0
    all_tools = ("ld.lld", "lld-link", "ld64.lld", "wasm-ld")
    for size in range(1, len(all_tools) + 1):
        for tools in itertools.combinations(all_tools, size):
            config = object.__new__(LLVMConfig)
            config.config = SimpleNamespace(name="lld", available_features=set())
            config.with_environment = Mock()
            config.add_tool_substitutions = Mock()
            config.use_llvm_tool = Mock(side_effect=lambda name, **kw: "/bin/" + name)
            assert config.use_lld(tools=tools)
            assert tuple(c.args[0] for c in config.use_llvm_tool.call_args_list) == tools
            assert config.config.available_features == set(tools)
            results += 1
    return results


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="lld-deps-") as temp:
        print(f"{check_packages(pathlib.Path(temp))} compression handoff cases passed")
    print(f"{check_driver_discovery()} driver-discovery cases passed")
