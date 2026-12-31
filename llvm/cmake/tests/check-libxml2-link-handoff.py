#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Exercise real static libxml2 links with pkg-config private dependencies."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

CMAKE = os.environ.get("CMAKE", "cmake")
ROOT = Path(__file__).resolve().parents[1]
MODULES = ROOT / "modules"


def run(*args, env=None, expected=True):
    p = subprocess.run(args, env=env, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT, text=True)
    assert (p.returncode == 0) == expected, p.stdout
    return p.stdout


with tempfile.TemporaryDirectory(prefix="llvm xml provider ") as tmp:
    root = Path(tmp)
    include = root / "include/libxml"
    include.mkdir(parents=True)
    lib = root / "lib"
    private = root / "private libs"
    pc = root / "pkgconfig"
    source = root / "source"
    for p in (lib, private, pc, source):
        p.mkdir()
    for header in ("xpath.h", "xmlreader.h", "tree.h"):
        (include / header).write_text("int xmlReadMemory(void);\n")
    (include / "xmlversion.h").write_text('#define LIBXML_DOTTED_VERSION\t"2.14.0"\n')

    def archive(path, code):
        c = root / (path.stem + ".c")
        obj = root / (path.stem + ".o")
        c.write_text(code)
        run("cc", "-c", str(c), "-o", str(obj))
        run("ar", "rcs", str(path), str(obj))

    archive(private / "libwhpxmlprivate.a",
            "int whp_xml_private(void) { return 42; }")
    archive(lib / "libxml2.a",
            "int whp_xml_private(void); int xmlReadMemory(void) { return whp_xml_private(); }")
    archive(lib / "libbadxml.a", "int unrelated(void) { return 2; }")
    paired_flags = ("-framework Foundation -framework CoreFoundation"
                    if sys.platform == "darwin"
                    else "-Xlinker --no-undefined -Xlinker --as-needed")
    (pc / "libxml-2.0.pc").write_text(f"""
prefix={root}
libdir=${{prefix}}/lib
includedir=${{prefix}}/include
Name: libxml2
Description: LLVM dependency regression fixture
Version: 2.7.0
Libs: -L"${{libdir}}" -lxml2
Libs.private: -L"${{prefix}}/private libs" -lwhpxmlprivate -pthread {paired_flags}
Cflags: -I"${{includedir}}"
""")
    env = dict(os.environ, PKG_CONFIG_PATH="", PKG_CONFIG_LIBDIR=str(pc))
    block = (ROOT / "config-ix.cmake").read_text()
    block = block[block.index("if(LLVM_ENABLE_LIBXML2)"):
                  block.index("if(LLVM_ENABLE_CURL)")]
    (source / "CMakeLists.txt").write_text(f"""
cmake_minimum_required(VERSION 3.20)
project(XMLConsumer C)
list(PREPEND CMAKE_MODULE_PATH [=[{MODULES}]=])
include(CheckSymbolExists)
include(CMakePushCheckState)
include(LLVMDependencyProbeCache)
set(LLVM_ENABLE_LIBXML2 FORCE_ON)
{block}
if(NOT LIBXML2_VERSION STREQUAL "2.14.0")
  message(FATAL_ERROR "Wrong selected header version: ${{LIBXML2_VERSION}}")
endif()
if(NOT LLVM_ENABLE_LIBXML2)
  message(FATAL_ERROR "Usable XML variant was disabled")
endif()
add_executable(xml-user main.c)
if(LLVM_USE_STATIC_LIBXML2)
  get_target_property(flags LibXml2::LibXml2Static INTERFACE_LINK_OPTIONS)
  if(NOT "-pthread" IN_LIST flags)
    message(FATAL_ERROR "Static pkg-config link flags lost: ${{flags}}")
  endif()
  target_link_libraries(xml-user PRIVATE LibXml2::LibXml2Static)
else()
  target_link_libraries(xml-user PRIVATE LibXml2::LibXml2)
endif()
""")
    (source / "main.c").write_text(
        "#include <libxml/xmlreader.h>\nint main(void) { return xmlReadMemory() != 42; }\n")
    for name, primary, static, success in (
        ("explicit-static", "libbadxml.a", "ON", True),
        ("only-static", "libxml2.a", "OFF", True),
        ("invalid-default", "libbadxml.a", "OFF", False),
    ):
        build = root / name
        out = run(CMAKE, "-S", str(source), "-B", str(build),
                  "-DLIBXML2_LIBRARY=" + str(lib / primary),
                  "-DLIBXML2_STATIC_LIBRARY=" + str(lib / "libxml2.a"),
                  "-DLIBXML2_INCLUDE_DIR=" + str(include.parent),
                  "-DLLVM_USE_STATIC_LIBXML2=" + static,
                  env=env, expected=success)
        if success:
            run(CMAKE, "--build", str(build), env=env)
            run(str(build / "xml-user"), env=env)
            print(name, "passed")
        else:
            assert "Failed to configure libxml2" in out, out
    print("Selected static, fallback static, and invalid default link checks passed")
