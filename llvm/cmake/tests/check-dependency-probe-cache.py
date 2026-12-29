#!/usr/bin/env python3
"""Use real CMake link checks to exercise native dependency cache transitions."""

from pathlib import Path
import os
import subprocess
import tempfile

CMAKE = Path(__file__).resolve().parents[1]


def run(*args):
    result = subprocess.run(args, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT)
    assert result.returncode == 0, result.stdout
    return result.stdout


with tempfile.TemporaryDirectory(prefix="llvm-dependency-cache-") as temp:
    root = Path(temp)
    src = root / "src"
    src.mkdir()
    modules = src / "modules"
    modules.mkdir()
    provider = root / "provider"
    include_dir = provider / "include"
    include_dir.mkdir(parents=True)
    library = provider / "libprovider.a"
    # Build static libraries with real symbols instead of simulating successes.
    code = provider / "provider.c"
    obj = provider / "provider.o"

    def make_lib(valid):
        text = (
            "int compress2(void){return 0;} int xmlReadMemory(void){return 0;} "
            "int curl_easy_init(void){return 0;}\n"
            if valid else "int missing(void){return 0;}\n"
        )
        code.write_text(text)
        run(os.environ.get("CC", "cc"), "-c", str(code), "-o", str(obj))
        library.unlink(missing_ok=True)
        run(os.environ.get("AR", "ar"), "rcs", str(library), str(obj))

    make_lib(True)
    for name, header in (
        ("zlib.h", "int compress2(void);\n"),
        ("libxml/xmlreader.h", "int xmlReadMemory(void);\n"),
        ("curl/curl.h", "int curl_easy_init(void);\n"),
        ("httplib.h", "#define CPPHTTPLIB_HTTPLIB_H 1\n"),
    ):
        path = include_dir / name
        path.parent.mkdir(exist_ok=True)
        path.write_text(header)

    # Use real imported-target interfaces with deterministic availability.
    for name, found, target in (
        ("ZLIB", "ZLIB_FOUND", "ZLIB::ZLIB"),
        ("LibXml2", "LibXml2_FOUND", "LibXml2::LibXml2"),
        ("CURL", "CURL_FOUND", "CURL::libcurl"),
        ("httplib", "HTTPLIB_FOUND", "httplib::httplib"),
    ):
        (modules / f"Find{name}.cmake").write_text(
            f"set({found} FALSE)\n"
            'if(NOT MISSING_PROVIDER)\n'
            f"  set({found} TRUE)\n"
            f"  add_library({target} UNKNOWN IMPORTED)\n"
            f"  set_target_properties({target} PROPERTIES\n"
            '    IMPORTED_LOCATION "${PROVIDER}/libprovider.a"\n'
            '    INTERFACE_INCLUDE_DIRECTORIES "${PROVIDER}/include")\n'
            'endif()\n'
            + ('set(HTTPLIB_LIBRARY httplib::httplib)\n'
               'set(HTTPLIB_HEADER_PATH httplib.h)\n'
               if name == "httplib" else "")
        )

    config = (CMAKE / "config-ix.cmake").read_text()
    block = config[config.index("if(LLVM_ENABLE_ZLIB)"):
                   config.index("# Don't look for these libraries if we're using MSan")]
    (src / "CMakeLists.txt").write_text('''
cmake_minimum_required(VERSION 3.20)
project(DependencyCache C CXX)
list(PREPEND CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/modules" "${LLVM_MODULES}")
include(CheckSymbolExists)
include(CheckCXXSymbolExists)
include(CMakePushCheckState)
include(LLVMDependencyProbeCache)
set(UNRELATED_CACHE keep CACHE STRING "")
set(LLVM_ENABLE_ZLIB ON)
set(LLVM_ENABLE_LIBXML2 ON)
set(LLVM_ENABLE_CURL ON)
set(LLVM_ENABLE_HTTPLIB ON)
''' + block + '''
foreach(pkg IN ITEMS ZLIB LIBXML2 CURL HTTPLIB)
  if(LLVM_ENABLE_${pkg})
    set(actual ON)
  else()
    set(actual OFF)
  endif()
  if(NOT actual STREQUAL EXPECT_${pkg})
    message(FATAL_ERROR "${pkg}: expected ${EXPECT_${pkg}}, got ${actual}")
  endif()
endforeach()
if(NOT UNRELATED_CACHE STREQUAL "keep")
  message(FATAL_ERROR "Unrelated cache changed")
endif()
''')

    def configure(expected, *, missing=False, sanitizer="", flags=""):
        return run("cmake", "-S", str(src), "-B", str(root / "build"),
                   f"-DLLVM_MODULES={CMAKE / 'modules'}",
                   f"-DPROVIDER={provider}", f"-DMISSING_PROVIDER={int(missing)}",
                   f"-DLLVM_USE_SANITIZER={sanitizer}", f"-DCMAKE_C_FLAGS={flags}",
                   *(f"-DEXPECT_{pkg}={value}" for pkg, value in
                     zip(("ZLIB", "LIBXML2", "CURL", "HTTPLIB"), expected)))

    yes = ("ON",) * 4
    no = ("OFF",) * 4
    symbols = ("compress2", "xmlReadMemory", "curl_easy_init", "CPPHTTPLIB_HTTPLIB_H")
    first = configure(yes)
    assert all(f"Looking for {symbol}" in first for symbol in symbols), first
    unchanged = configure(yes)
    assert not any(f"Looking for {symbol}" in unchanged for symbol in symbols), unchanged

    # Provider disappearance and MSan's discovery skip must mask a cached
    # successful link probe. Restoring the exact provider can reuse it.
    configure(no, missing=True)
    assert not any(f"Looking for {symbol}" in configure(yes) for symbol in symbols)
    configure(("OFF", "OFF", "ON", "ON"), sanitizer="Memory")
    configure(yes)

    # In-place binary replacement with unchanged path invalidates results.
    make_lib(False)
    failed = configure(("OFF", "OFF", "OFF", "ON"))
    assert "Looking for compress2" in failed
    make_lib(True)
    configure(yes)

    # Replace the header bytes while restoring its timestamp.
    header = include_dir / "zlib.h"
    times = header.stat()
    header.write_text("int invalid00(void);\n")
    os.utime(header, ns=(times.st_atime_ns, times.st_mtime_ns))
    changed = configure(("OFF", "ON", "ON", "ON"))
    assert "Looking for compress2" in changed
    assert "Looking for xmlReadMemory" not in changed
    header.write_text("int compress2(void);\n")
    configure(yes)
    changed_flags = configure(yes, flags="-DWHPCACHE=1")
    assert "Looking for compress2" in changed_flags
    assert "Looking for compress2" not in configure(yes, flags="-DWHPCACHE=1")

print("LLVM optional dependency cache: 12 configure/reconfigure transitions passed")
