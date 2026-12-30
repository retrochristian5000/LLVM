#!/usr/bin/env python3
"""Verify that a parent reconfigure refreshes only inherited dependency paths."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

modules = Path(__file__).resolve().parents[1] / "modules"
cmake = shutil.which("cmake")
assert cmake and shutil.which("ninja")

with tempfile.TemporaryDirectory(prefix="llvm-external-defaults-") as name:
    root = Path(name)
    source = root / "source"
    child = source / "child"
    child.mkdir(parents=True)
    build = root / "build"
    old, new, custom = (root / name for name in ("old SDK", "new SDK", "custom SDK"))
    for path in (old, new, custom):
        path.mkdir()
    (child / "CMakeLists.txt").write_text(
        'cmake_minimum_required(VERSION 3.20)\nproject(child NONE)\n'
        'file(WRITE "${CMAKE_BINARY_DIR}/paths.txt" '
        '"${ZLIB_INCLUDE_DIR}\\n${Python3_INCLUDE_DIRS}\\n")\n'
        'add_custom_target(child-all ALL)\n')
    (source / "CMakeLists.txt").write_text(
        'cmake_minimum_required(VERSION 3.20)\nproject(parent NONE)\n'
        f'list(PREPEND CMAKE_MODULE_PATH "{modules}")\n'
        'function(canonicalize_tool_name name output)\n'
        '  string(TOUPPER "${name}" upper)\n'
        '  set(${output} "${upper}" PARENT_SCOPE)\nendfunction()\n'
        'add_executable(llvm-config IMPORTED GLOBAL)\n'
        'set_property(TARGET llvm-config PROPERTY IMPORTED_LOCATION "${CMAKE_COMMAND}")\n'
        'include(LLVMExternalProjectUtils)\n'
        'llvm_ExternalProject_Add(runtime "${CMAKE_CURRENT_SOURCE_DIR}/child" NO_INSTALL)\n')
    configured = build / "runtime-bins"
    result = configured / "paths.txt"

    def configure(*args):
        subprocess.run([cmake, "-S", str(source), "-B", str(build), "-G", "Ninja",
                        *args], check=True, stdout=subprocess.DEVNULL)
        subprocess.run([cmake, "--build", str(build), "--target", "runtime"],
                       check=True, stdout=subprocess.DEVNULL)
        return result.read_text().splitlines()

    def parent(path):
        return [f"-DZLIB_INCLUDE_DIR={path}",
                f"-DPython3_INCLUDE_DIRS={path};{custom}"]

    assert configure(*parent(old)) == [str(old), f"{old};{custom}"]
    # Both directories are live, so existence checks alone cannot detect
    # that the old location is no longer the parent's intended default.
    assert configure(*parent(new)) == [str(new), f"{new};{custom}"]
    assert configure(*parent(old), f"-DRUNTIME_CMAKE_ARGS=-DZLIB_INCLUDE_DIR={custom}") == [
        str(custom), f"{old};{custom}"]
    # Explicit child override remains intact, even while parent values move.
    assert configure(*parent(new), "-DRUNTIME_CMAKE_ARGS=") == [str(custom), f"{new};{custom}"]
    assert configure("-UZLIB_INCLUDE_DIR", "-UPython3_INCLUDE_DIRS") == [str(custom), ""]

    # Simulate the legacy non-FORCE STRING cache, before provenance existed.
    subprocess.run([cmake, "-S", str(child), "-B", str(configured),
                    "-ULLVM_WHP_INHERITED_DEFAULT_ZLIB_INCLUDE_DIR",
                    f"-DZLIB_INCLUDE_DIR:STRING={old}"], check=True,
                   stdout=subprocess.DEVNULL)
    old.rmdir()
    assert configure(*parent(new), "-DRUNTIME_CMAKE_ARGS=") == [
        str(new), f"{new};{custom}"]
    cache = (configured / "CMakeCache.txt").read_text()
    assert f"ZLIB_INCLUDE_DIR:STRING={new}" in cache

    # An explicit typed missing child path is not a pre-provenance STRING
    # default. Do not silently repair away its intentional diagnostic.
    explicit = root / "explicit missing SDK"
    subprocess.run([cmake, "-S", str(child), "-B", str(configured),
                    "-ULLVM_WHP_INHERITED_DEFAULT_ZLIB_INCLUDE_DIR",
                    f"-DZLIB_INCLUDE_DIR:PATH={explicit}"], check=True,
                   stdout=subprocess.DEVNULL)
    assert configure(*parent(new)) == [str(explicit), f"{new};{custom}"]

    # Unchanged defaults must not rewrite the preload file or reconfigure.
    preload = build / "runtime-dependency-defaults.cmake"
    mtime = preload.stat().st_mtime_ns
    configured_mtime = result.stat().st_mtime_ns
    assert configure(*parent(new)) == [str(explicit), f"{new};{custom}"]
    assert preload.stat().st_mtime_ns == mtime
    assert result.stat().st_mtime_ns == configured_mtime
print("External project inherited paths relocated; explicit overrides preserved")
