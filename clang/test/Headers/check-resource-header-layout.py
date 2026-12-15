#!/usr/bin/env python3
"""Exercise the resource-header install rules with a small CMake fixture."""
import argparse
from pathlib import Path
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument("--headers-cmake", type=Path, required=True)
args = parser.parse_args()
text = args.headers_cmake.read_text(encoding="utf-8")
start = text.index("# Install rules for the catch-all clang-resource-headers target")
end = text.index("\ninstall(\n  FILES ${cuda_wrapper_files}", start)
rules = text[start:end]
assert 'add_header_target("llvm-offload-resource-headers" ${llvm_offload_wrapper_files})' in text
assert "add_dependencies(openmp-resource-headers llvm-offload-resource-headers)" in text

with tempfile.TemporaryDirectory(prefix="clang-header-layout-") as tmp:
    root = Path(tmp)
    source, build, prefix = root / "src", root / "build", root / "install"
    (source / "hlsl").mkdir(parents=True)
    (source / "core.h").write_text("#define CORE 1\n")
    (source / "hlsl.h").write_text('#include "hlsl/hlsl_intrinsics.h"\n')
    (source / "hlsl/hlsl_intrinsics.h").write_text(
        '#include "hlsl_inline_intrinsics_gen.inc"\n')
    (source / "CMakeLists.txt").write_text("""
cmake_minimum_required(VERSION 3.20)
project(HeaderLayout LANGUAGES NONE)
set(header_install_dir include)
set(files core.h)
set(hlsl_h hlsl.h)
set(hlsl_subdir_files hlsl/hlsl_intrinsics.h)
file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/hlsl")
file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/root.inc" "#define ROOT 1\\n")
file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/hlsl/hlsl_inline_intrinsics_gen.inc"
     "#define HLSL_FIXTURE 1\\n")
set(hlsl_generated_files "${CMAKE_CURRENT_BINARY_DIR}/hlsl/hlsl_inline_intrinsics_gen.inc")
set(generated_files "${CMAKE_CURRENT_BINARY_DIR}/root.inc" ${hlsl_generated_files})
""" + rules)
    subprocess.run(["cmake", "-S", str(source), "-B", str(build)],
                   check=True)
    subprocess.run(["cmake", "--install", str(build), "--prefix", str(prefix),
                    "--component", "clang-resource-headers"], check=True)
    include = prefix / "include"
    for name in ("core.h", "root.inc", "hlsl.h", "hlsl/hlsl_intrinsics.h",
                 "hlsl/hlsl_inline_intrinsics_gen.inc"):
        assert (include / name).is_file(), name
    assert not (include / "hlsl_inline_intrinsics_gen.inc").exists()
    # Follow the actual nested include chain in the installed fixture.
    subprocess.run(["clang", "-E", "-x", "c", "-nostdinc", "-I", str(include),
                    str(include / "hlsl.h")], check=True, stdout=subprocess.DEVNULL)
print("Clang resource header layout and nested include: passed")
