#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Exercise real PATH-selected shells without performing release operations."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

llvm = Path(__file__).resolve().parents[2]
bash = shutil.which("bash")
zsh = shutil.which("zsh")
assert bash and zsh

with tempfile.TemporaryDirectory(prefix="llvm-shell-entry-") as directory:
    root = Path(directory)
    trace = root / "trace"
    env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", TRACE=str(trace))
    for key in ("BASH_ENV", "ENV", "ZDOTDIR", "POSIXLY_CORRECT"):
        env.pop(key, None)
    for shell in ("bash", "zsh"):
        wrapper = root / shell
        wrapper.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > "$TRACE"\n'
                           f'exec "$REAL_{shell.upper()}" "$@"\n')
        wrapper.chmod(0o755)
    env.update(REAL_BASH=bash, REAL_ZSH=zsh)
    for relative, args in (
        ("utils/release/build-docs.sh", None),
        ("utils/release/export.sh", ["--help"]),
        ("utils/docker/build_docker_image.sh", ["--help"]),
    ):
        script = llvm / relative
        assert script.read_text().splitlines()[0] == "#!/usr/bin/env bash"
        subprocess.run([bash, "-n", str(script)], check=True)
        if args is None:  # No harmless help path before host-dependent probing.
            continue
        trace.unlink(missing_ok=True)
        result = subprocess.run([str(script), *args], cwd=root, env=env,
                                text=True, capture_output=True, timeout=15)
        assert result.returncode == 0, result
        assert trace.read_text().splitlines() == [str(script), *args]

    # CMake normally invokes this non-executable source with an admitted Zsh.
    # Test its declared shebang too, preserving -f and spaced arguments.
    runner = root / "host guess.zsh"
    shutil.copy(llvm / "cmake/config.guess.zsh", runner)
    runner.chmod(0o755)
    guess = root / "guess script"
    guess.write_text('printf "%s\\n" "$@"\n')
    (root / ".zshenv").write_text("exit 72\n")
    trace.unlink(missing_ok=True)
    args = [str(guess), "two words", "literal;arg"]
    result = subprocess.run([str(runner), *args], cwd=root,
                            env=dict(env, ZDOTDIR=str(root)), capture_output=True,
                            text=True, timeout=15)
    assert result.returncode == 0, result
    assert result.stdout.splitlines() == args[1:], result
    assert trace.read_text().splitlines() == ["-f", str(runner), *args]
print("LLVM PATH shell shebangs: passed")
