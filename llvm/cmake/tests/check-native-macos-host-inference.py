#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
"""Exercise native Mach-O host inference and runtime triple forwarding."""

from pathlib import Path
import os
import shutil
import subprocess
import tempfile

LLVM = Path(__file__).resolve().parents[2]
cmake = shutil.which("cmake")
assert cmake
modules = LLVM / "cmake/modules"
runtime = (LLVM.parent / "runtimes/CMakeLists.txt").read_text(encoding="utf-8")
start = runtime.index("include(GetHostTriple)")
end = runtime.index("# TODO: We shouldn't", start)
forward = runtime[start:end]

cases = (
    ("arm64e", False, "Darwin", "", "arm64e-apple-darwin25.0.0"),
    ("arm64", False, "Darwin", "", "aarch64-apple-darwin25.0.0"),
    ("x86_64", False, "Darwin", "", "x86_64-apple-darwin25.0.0"),
    ("arm64;arm64e", False, "Darwin", "", "aarch64-apple-darwin25.0.0"),
    ("arm64e", True, "Darwin", "", "aarch64-apple-darwin25.0.0"),
    ("arm64e", False, "iOS", "", "aarch64-apple-darwin25.0.0"),
    ("arm64e", False, "Darwin", "arm64e-apple-macosx26.0",
     "arm64e-apple-macosx26.0"),
    # A runtime cross-build must preserve the supplied compiler host even if
    # the runtime itself has an explicitly different architecture.
    ("arm64e", True, "Darwin", "arm64-apple-macosx26.0",
     "arm64-apple-macosx26.0"),
)

zsh = Path("/bin/zsh")
runner = LLVM / "cmake/config.guess.zsh"
if zsh.is_file():
    real = LLVM / "cmake/config.guess"
    for args in ([], ["--time-stamp"], ["--version"]):
        expected = subprocess.run(["/bin/sh", str(real), *args],
                                  capture_output=True, text=True, check=True)
        actual = subprocess.run([str(zsh), "-f", str(runner), str(real), *args],
                                capture_output=True, text=True, check=True)
        assert actual.stdout == expected.stdout, (args, actual.stdout, expected.stdout)

with tempfile.TemporaryDirectory(prefix="whp native host ") as tmp:
    root = Path(tmp)
    (root / "cmake").mkdir()
    guess = root / "cmake/config.guess"
    guess.write_text(
        "#!/bin/sh\n"
        + ('[ -n "${ZSH_VERSION:-}" ] || exit 82\n' if zsh.is_file() else '')
        +
        '[ -z "${ENV:-}${BASH_ENV:-}${ZDOTDIR:-}" ] || exit 81\n'
        "printf 'aarch64-apple-darwin25.0.0\\n'\n", encoding="utf-8"
    )
    # A broken PATH sh must not intercept the platform-selected interpreter.
    poison = root / "sh"
    poison.write_text("#!/bin/sh\nexit 89\n")
    poison.chmod(0o755)
    env = dict(os.environ, PATH=str(root) + os.pathsep + os.environ["PATH"])
    for key in ("WHP_BUILD_FRONTEND_KIND", "WHP_BUILD_FRONTEND_SHELL",
                "WHP_BUILD_BASH", "CONFIG_SHELL"):
        env.pop(key, None)
    hook = root / "startup hook"
    hook.write_text("exit 81\n")
    (root / ".zshenv").write_text("exit 83\n")
    env.update(ENV=str(hook), BASH_ENV=str(hook), ZDOTDIR=str(root))
    script = root / "test.cmake"
    for arch, cross, system, forwarded, expected in cases:
        script.write_text(
            "cmake_minimum_required(VERSION 3.20)\n"
            f'set(LLVM_MAIN_SRC_DIR "{root}")\n'
            f'list(PREPEND CMAKE_MODULE_PATH "{modules}")\n'
            "set(CMAKE_HOST_APPLE TRUE)\n"
            f'set(CMAKE_SYSTEM_NAME "{system}")\n'
            f'set(CMAKE_OSX_ARCHITECTURES "{arch}")\n'
            f"set(CMAKE_CROSSCOMPILING {'TRUE' if cross else 'FALSE'})\n"
            f'set(LLVM_HOST_TRIPLE "{forwarded}")\n'
            + forward
            + '\nmessage(STATUS "result=${LLVM_HOST_TRIPLE}")\n',
            encoding="utf-8",
        )
        result = subprocess.run([cmake, "-P", str(script)], capture_output=True,
                                text=True, env=env)
        assert result.returncode == 0, (arch, result.stderr)
        assert f"result={expected}\n" in result.stdout, (arch, cross, forwarded, result)

    # A selected Homebrew/managed Bash must supersede the fixed /bin/zsh
    # path, preserve POSIX behavior and accept paths containing spaces.
    bash = shutil.which("bash")
    selected = root / "selected bash"
    shutil.copy(bash, selected)
    guess.write_text(
        '#!/bin/sh\n'
        '[ -n "${BASH_VERSION:-}" ] && shopt -oq posix || exit 85\n'
        '[ -z "${ENV:-}${BASH_ENV:-}" ] || exit 86\n'
        'printf "aarch64-apple-darwin25.0.0\\n"\n')
    script.write_text(
        "cmake_minimum_required(VERSION 3.20)\n"
        f'set(LLVM_MAIN_SRC_DIR "{root}")\n'
        f'include("{modules}/GetHostTriple.cmake")\n'
        'set(CMAKE_HOST_APPLE TRUE)\nset(CMAKE_HOST_UNIX TRUE)\n'
        'set(CMAKE_SYSTEM_NAME Darwin)\nset(CMAKE_OSX_ARCHITECTURES arm64e)\n'
        'get_host_triple(result)\nmessage(STATUS "result=${result}")\n')
    for setting, arguments in (
        ({"WHP_BUILD_BASH": str(selected)}, []),
        ({"CONFIG_SHELL": str(selected)}, []),
        ({}, [f"-DLLVM_CONFIG_GUESS_SHELL={selected}"]),
    ):
        result = subprocess.run([cmake, *arguments, "-P", str(script)],
                                env=dict(env, **setting), capture_output=True, text=True)
        assert result.returncode == 0 and "result=arm64e-apple-darwin25.0.0" in result.stdout, result
    invalid = root / "not a shell"
    invalid.write_text("#!/bin/sh\nexit 0\n")
    invalid.chmod(0o755)
    result = subprocess.run([cmake, "-P", str(script)],
                            env=dict(env, WHP_BUILD_BASH=str(invalid)),
                            capture_output=True, text=True)
    assert result.returncode != 0 and "Selected LLVM config.guess shell is not usable" in result.stderr, result
    # Explicitly selected native Zsh is also respected, including a custom path.
    if zsh.is_file():
        selected_zsh = root / "selected zsh"
        shutil.copy(zsh, selected_zsh)
        guess.write_text('#!/bin/sh\n[ -n "${ZSH_VERSION:-}" ] || exit 87\n'
                         'printf "aarch64-apple-darwin25.0.0\\n"\n')
        result = subprocess.run([cmake, "-P", str(script)],
                                env=dict(env, WHP_BUILD_FRONTEND_KIND="zsh",
                                         WHP_BUILD_FRONTEND_SHELL=str(selected_zsh),
                                         WHP_BUILD_BASH=str(selected)),
                                capture_output=True, text=True)
        assert result.returncode == 0 and "result=arm64e-apple-darwin25.0.0" in result.stdout, result

    # Exercise a real explicit POSIX fallback (non-Apple) and reject failed
    # or malformed guesses without silently retrying a different shell.
    script.write_text(
        "cmake_minimum_required(VERSION 3.20)\n"
        f'set(LLVM_MAIN_SRC_DIR "{root}")\n'
        f'include("{modules}/GetHostTriple.cmake")\n'
        "set(CMAKE_HOST_APPLE FALSE)\n"
        "set(CMAKE_HOST_UNIX TRUE)\n"
        "get_host_triple(result)\n"
        'message(STATUS "result=${result}")\n'
    )
    guess.write_text('#!/bin/sh\n[ -z "${ZSH_VERSION:-}" ] || exit 84\n'
                     'printf "x86_64-unknown-linux-gnu\\n"\n')
    result = subprocess.run([cmake, "-P", str(script)], env=env,
                            capture_output=True, text=True)
    assert result.returncode == 0 and "result=x86_64-unknown-linux-gnu" in result.stdout, result
    for body, diagnostic in (
        ("exit 7\n", "Failed to execute"),
        ("printf '\n'\n", "Invalid host triple"),
        ("printf 'bad output\\n'\n", "Invalid host triple"),
        ("printf 'a-b-c;a-b-d\\n'\n", "Invalid host triple"),
    ):
        guess.write_text("#!/bin/sh\n" + body)
        result = subprocess.run([cmake, "-P", str(script)], env=env,
                                capture_output=True, text=True)
        assert result.returncode != 0 and diagnostic in result.stderr, result

print(f"Native Mach-O host inference and runtime forwarding: {len(cases)} cases passed; shell routing and failure checks passed")
