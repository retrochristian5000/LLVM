#!/usr/bin/env python3
"""Prove explicit nested build-tool arguments reach main and extra targets."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

modules = Path(__file__).resolve().parents[1] / "modules"
assert shutil.which("cmake") and shutil.which("ninja")
worker = """
import fcntl, json, pathlib, sys, time
path = pathlib.Path(sys.argv[1])
with path.open("a+") as state:
    def update(delta):
        fcntl.flock(state, fcntl.LOCK_EX)
        state.seek(0)
        data = json.loads(state.read() or '{"active":0,"peak":0}')
        data["active"] += delta
        data["peak"] = max(data["peak"], data["active"])
        state.seek(0)
        state.truncate()
        state.write(json.dumps(data))
        state.flush()
        fcntl.flock(state, fcntl.LOCK_UN)
    update(1)
    time.sleep(0.5)
    update(-1)
"""
with tempfile.TemporaryDirectory(prefix="llvm-external-jobs-") as directory:
    root = Path(directory)
    child = root / "child"
    child.mkdir()
    (child / "work.py").write_text(worker)
    (child / "CMakeLists.txt").write_text(
        'cmake_minimum_required(VERSION 3.20)\nproject(child NONE)\n'
        'set(python "' + sys.executable + '")\n'
        'foreach(index RANGE 1 5)\n'
        '  add_custom_target(job${index} ALL COMMAND "${python}" '
        '"${CMAKE_CURRENT_SOURCE_DIR}/work.py" "${CMAKE_BINARY_DIR}/state.json" VERBATIM)\n'
        'endforeach()\n'
        'add_custom_target(extra DEPENDS job1 job2 job3 job4 job5)\n')
    (root / "CMakeLists.txt").write_text(
        'cmake_minimum_required(VERSION 3.20)\nproject(parent NONE)\n'
        f'list(PREPEND CMAKE_MODULE_PATH "{modules}")\n'
        'function(canonicalize_tool_name name output)\n'
        '  string(TOUPPER "${name}" upper)\n'
        '  set(${output} "${upper}" PARENT_SCOPE)\nendfunction()\n'
        'add_executable(llvm-config IMPORTED GLOBAL)\n'
        'set_property(TARGET llvm-config PROPERTY IMPORTED_LOCATION "${CMAKE_COMMAND}")\n'
        'include(LLVMExternalProjectUtils)\n'
        'llvm_ExternalProject_Add(runtime "${CMAKE_CURRENT_SOURCE_DIR}/child" '
        'NO_INSTALL EXTRA_TARGETS extra)\n')
    env = dict(os.environ, CMAKE_BUILD_PARALLEL_LEVEL="4")
    for jobs, peak_limit in (("-j1", 1), ("-j2", 2), ("", 4)):
        build = root / ("build " + (jobs or "default"))
        subprocess.run(["cmake", "-S", str(root), "-B", str(build), "-G", "Ninja",
                        f"-DLLVM_EXTERNAL_PROJECT_BUILD_TOOL_ARGS={jobs}"],
                       check=True, stdout=subprocess.DEVNULL, env=env)
        state = build / "runtime-bins/state.json"
        for target in ("runtime", "extra"):
            state.unlink(missing_ok=True)
            subprocess.run(["cmake", "--build", str(build), "--parallel", "2",
                            "--target", target],
                           check=True, stdout=subprocess.DEVNULL, env=env)
            data = json.loads(state.read_text())
            assert data["active"] == 0 and 1 <= data["peak"] <= peak_limit, (jobs, target, data)
            if not jobs:
                assert data["peak"] > 1, (target, data)
            else:
                commands = subprocess.check_output(
                    ["ninja", "-C", str(build), "-t", "commands", target],
                    text=True)
                assert f"-- {jobs}" in commands, (jobs, target, commands)
    print("Nested LLVM main and extra-target jobs respected explicit limits")
