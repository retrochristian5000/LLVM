#!/usr/bin/env python3
"""Exercise LLVM's actual FindFFI and FindLibEdit with changing headers."""
from pathlib import Path
import os
import subprocess
import tempfile

MODULES = Path(__file__).resolve().parents[1] / "modules"


def run(*args):
    p = subprocess.run(args, text=True, stdout=subprocess.PIPE,
                       stderr=subprocess.STDOUT)
    if p.returncode:
        raise RuntimeError(p.stdout)
    return p.stdout


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


with tempfile.TemporaryDirectory(prefix="llvm-header-discovery-") as work:
    root = Path(work)
    provider = root / "provider"
    write(provider / "CMakeLists.txt", """
cmake_minimum_required(VERSION 3.20)
project(Fixture C)
add_library(fixture STATIC fixture.c)
set_target_properties(fixture PROPERTIES
  ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/lib")
""".replace(r"\$", "$"))
    write(provider / "fixture.c", """
typedef struct { int value; } ffi_cif;
int ffi_type_void;
int ffi_prep_cif(ffi_cif *c, int a, unsigned n, int *r, int **t) {
  return 0;
}
void ffi_call(ffi_cif *c, void (*f)(void), void *r, void **a) {}
""")
    run("cmake", "-S", str(provider), "-B", str(root / "provider-build"),
        "-G", "Ninja")
    run("cmake", "--build", str(root / "provider-build"))
    library = next((root / "provider-build/lib").glob("*fixture*"))
    headers = root / "headers"
    ffi_header = """
typedef struct { int value; } ffi_cif;
#define FFI_DEFAULT_ABI 0
#define FFI_OK 0
extern int ffi_type_void;
int ffi_prep_cif(ffi_cif *, int, unsigned, int *, int **);
void ffi_call(ffi_cif *, void (*)(void), void *, void **);
"""
    write(headers / "ffi.h", ffi_header)
    write(headers / "histedit.h", "#define LIBEDIT_MAJOR 3\n#define LIBEDIT_MINOR 1\n")
    consumer = root / "consumer"
    write(consumer / "CMakeLists.txt", """
cmake_minimum_required(VERSION 3.20)
project(HeaderDiscovery C)
list(PREPEND CMAKE_MODULE_PATH "${LLVM_MODULES}")
set(FFI_REQUIRE_INCLUDE ON)
find_package(FFI QUIET)
find_package(LibEdit QUIET)
if(EXPECT_FFI STREQUAL "flat")
  if(NOT FFI_FOUND OR NOT HAVE_FFI_H OR HAVE_FFI_FFI_H)
    message(FATAL_ERROR "Flat FFI header was not selected")
  endif()
elseif(EXPECT_FFI STREQUAL "nested")
  if(NOT FFI_FOUND OR HAVE_FFI_H OR NOT HAVE_FFI_FFI_H)
    message(FATAL_ERROR "Nested FFI header was not selected")
  endif()
elseif(FFI_FOUND)
  message(FATAL_ERROR "Unusable FFI header was accepted")
endif()
if(EXPECT_EDIT)
  if(NOT LibEdit_FOUND)
    message(FATAL_ERROR "Usable libedit was rejected")
  endif()
elseif(LibEdit_FOUND)
  message(FATAL_ERROR "Unusable or removed libedit header was accepted")
endif()
""".replace(r"\$", "$"))

    def configure(ffi, edit, pkgconfig=True):
        return run("cmake", "-S", str(consumer), "-B", str(root / "build"),
            "-G", "Ninja", f"-DLLVM_MODULES={MODULES}",
            f"-DFFI_INCLUDE_DIRS={headers}", f"-DFFI_LIBRARIES={library}",
            f"-DLibEdit_INCLUDE_DIRS={headers}", f"-DLibEdit_LIBRARIES={library}",
            f"-DEXPECT_FFI={ffi}", f"-DEXPECT_EDIT={'ON' if edit else 'OFF'}",
            f"-DCMAKE_DISABLE_FIND_PACKAGE_PkgConfig={'OFF' if pkgconfig else 'ON'}")

    configure("flat", True)
    unchanged = configure("flat", True)
    assert "Performing Test HAVE_FFI_CALL" not in unchanged, unchanged
    assert "Looking for histedit.h" not in unchanged, unchanged
    (headers / "ffi.h").unlink()
    write(headers / "ffi/ffi.h", ffi_header)
    configure("nested", True)
    write(headers / "ffi/ffi.h", "#error wrong SDK\n")
    write(headers / "histedit.h", "#error wrong SDK\n")
    configure("invalid", False)
    write(headers / "ffi/ffi.h", ffi_header)
    (headers / "histedit.h").unlink()
    configure("nested", False)
    write(headers / "histedit.h", "#define LIBEDIT_MAJOR 3\n#define LIBEDIT_MINOR 1\n")
    configure("nested", True)
    configure("nested", True, pkgconfig=False)
print("LLVM header discovery: seven configure/reconfigure cases passed (including no pkg-config)")
