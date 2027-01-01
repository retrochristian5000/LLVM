#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Exercise a real source-built Clang, Clang++ and Mach-O LLD on macOS."""
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile

clang = Path(sys.argv[1]).absolute()
clangxx = clang.with_name("clang++")
env = dict(os.environ)
env.pop("SDKROOT", None)
env.pop("MACOSX_DEPLOYMENT_TARGET", None)
sdk = subprocess.check_output(
    ["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True, env=env
).strip()
assert (Path(sdk) / "usr/lib/libSystem.tbd").is_file()

def command_line(*args, compiler=clang, override=None):
    e = dict(env)
    if override is not None:
        e["SDKROOT"] = override
    p = subprocess.run([str(compiler), "-###", *map(str, args)], env=e,
                       text=True, capture_output=True, check=True)
    return [shlex.split(line) for line in p.stderr.splitlines()
            if line.lstrip().startswith('"')]

def values(jobs, flag):
    return [job[i + 1] for job in jobs for i, arg in enumerate(job[:-1])
            if arg == flag]

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    src = root / "probe.c"
    src.write_text("#include <stdio.h>\nint main(void){return puts(\"native SDK\")<0;}\n")
    cpp = root / "probe.cc"
    cpp.write_text("#include <vector>\nint main(){std::vector<int> v{7};return v[0]-7;}\n")
    for ambient in (None, "", "/", str(root / "missing-sdk")):
        jobs = command_line("-arch", "arm64e", src, override=ambient)
        assert values(jobs, "-syslibroot") == [sdk], jobs
        assert sdk in values(jobs, "-isysroot"), jobs
    # A symbolic SDKROOT is not a path; xcrun must discover macOS instead.
    assert values(command_line(src, override="macosx"), "-syslibroot") == [sdk]
    assert not values(command_line("--no-xcselect", src), "-syslibroot")
    assert not values(command_line("--target=arm64-apple-ios18.0", src), "-syslibroot")
    explicit = root / "Explicit SDK"
    explicit.mkdir()
    assert values(command_line("-isysroot", explicit, src, override=sdk),
                  "-syslibroot") == [str(explicit)]
    assert values(command_line("--sysroot=" + str(explicit), src),
                  "-syslibroot") == [str(explicit)]
    # Verify the selected native SDK reaches both compiler and linker, not
    # just the dry-run command line. The driver must not use host ELF ld.lld.
    for compiler, source in ((clang, src), (clangxx, cpp)):
        for linker in ([], ["-fuse-ld=lld"]):
            exe = root / "probe"
            subprocess.run([str(compiler), "-arch", "arm64e", *linker,
                            str(source), "-o", str(exe)], env=env, check=True)
            assert subprocess.check_output(["lipo", "-archs", str(exe)],
                                           text=True).strip() == "arm64e"
            subprocess.run([str(exe)], check=True, env=env)
print("Native automatic SDK, explicit overrides, iOS isolation and C/C++ Apple ld/LLD links passed")
