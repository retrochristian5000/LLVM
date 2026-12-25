#!/usr/bin/env python3
"""VCS metadata should be optional and stable across incremental builds."""
from pathlib import Path
import os
import subprocess
import tempfile

MODULES = Path(__file__).resolve().parents[1] / "modules"
CMAKE = os.environ.get("CMAKE", "cmake")


def run(*args):
    subprocess.run([CMAKE, *args], check=True)


with tempfile.TemporaryDirectory(prefix="llvm-vcs-cache-") as tmp:
    work = Path(tmp)
    script = work / "probe.cmake"
    # Any Git discovery on these paths is a regression. The function lives
    # in the standalone module used by AddLLVM, not a copy of its logic.
    script.write_text(f'''
include("{MODULES / 'VersionFromVCS.cmake'}")
function(find_package)
  message(FATAL_ERROR "unexpected Git discovery: ${{ARGV}}")
endfunction()
set(LLVM_APPEND_VC_REV OFF)
set(stamp "stale")
find_first_existing_vc_file("{work}" stamp)
if(stamp)
  message(FATAL_ERROR "stale VCS dependency: ${{stamp}}")
endif()
set(LLVM_APPEND_VC_REV ON)
set(LLVM_FORCE_VC_REVISION "pinned")
find_first_existing_vc_file("{work}" stamp)
unset(LLVM_FORCE_VC_REVISION)
set(LLVM_FORCE_VC_REPOSITORY "https://example.invalid/llvm")
find_first_existing_vc_file("{work}" stamp)
if(stamp)
  message(FATAL_ERROR "forced metadata retained a VCS dependency")
endif()
''')
    run("-P", str(script))

    header = work / "version.inc"
    # Simulate an interrupted write and a component with missing VCS data.
    Path(str(header) + ".tmp").write_text("interrupted stale header\n")
    command = [f"-DHEADER_FILE={header}", "-DNAMES=LLVM;CLANG",
               "-DLLVM_VC_REVISION=known", "-DLLVM_VC_REPOSITORY=repo",
               "-DCLANG_SOURCE_DIR=", "-P",
               str(MODULES / "GenerateVersionFromVCS.cmake")]
    run(*command)
    content = header.read_text()
    assert 'interrupted' not in content, content
    assert '#define LLVM_REVISION R"(known)"' in content, content
    assert '#undef CLANG_REVISION' in content, content
    assert '#undef CLANG_REPOSITORY' in content, content
    before = header.stat().st_mtime_ns
    run(*command)
    assert header.stat().st_mtime_ns == before
    assert header.read_text() == content
    assert not Path(str(header) + ".tmp").exists()
    # Changing explicit metadata must change the header, without Git.
    run(f"-DHEADER_FILE={header}", "-DNAMES=LLVM;CLANG",
        "-DLLVM_FORCE_VC_REVISION=new", "-DLLVM_FORCE_VC_REPOSITORY=repo",
        "-P", str(MODULES / "GenerateVersionFromVCS.cmake"))
    assert '#define CLANG_REVISION R"(new)"' in header.read_text()

print("Optional Git discovery, interrupted metadata recovery and cache stability passed")
