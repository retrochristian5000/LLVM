#!/usr/bin/env python3
"""Check real host-shell fallback selection and shell-free OpenMP microtest."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[3]
modules = root / "llvm/cmake/modules"
cmake = shutil.which("cmake")
ninja = shutil.which("ninja")
bash = shutil.which("bash")
zsh = shutil.which("zsh")
assert cmake and ninja and bash and zsh

with tempfile.TemporaryDirectory(prefix="llvm-shell-order-") as name:
    work = Path(name)
    lookup = work / "selected shells"
    lookup.mkdir()
    env = dict(os.environ)
    for key in ("WHP_BUILD_FRONTEND_KIND", "WHP_BUILD_FRONTEND_SHELL",
                "WHP_BUILD_BASH", "CONFIG_SHELL"):
        env.pop(key, None)
    script = work / "order.cmake"
    script.write_text('cmake_minimum_required(VERSION 3.20)\n'
                      f'include("{modules}/GetHostTriple.cmake")\n'
                      'set(CMAKE_HOST_APPLE FALSE)\nset(CMAKE_HOST_UNIX TRUE)\n'
                      'set(MSYS FALSE)\n'
                      'set(CMAKE_FIND_USE_CMAKE_SYSTEM_PATH FALSE)\n'
                      'set(CMAKE_FIND_USE_SYSTEM_ENVIRONMENT_PATH FALSE)\n'
                      f'set(CMAKE_PROGRAM_PATH "{lookup}")\n'
                      '_llvm_select_config_guess_shell(selected)\n'
                      'list(GET selected 0 executable)\n'
                      'message(STATUS "selected=${executable}")\n')

    def disable(shell):
        candidate = lookup / shell
        candidate.unlink(missing_ok=True)
        candidate.write_text("#!/bin/sh\nexit 0\n")
        candidate.chmod(0o755)

    def enable(shell, actual):
        candidate = lookup / shell
        candidate.unlink(missing_ok=True)
        candidate.symlink_to(actual)

    def select(expected):
        result = subprocess.run([cmake, "-P", str(script)], env=env,
                                capture_output=True, text=True, check=True)
        assert f"selected={expected}\n" in result.stdout, result

    for shell in ("bash", "zsh", "dash", "ksh", "sh"):
        disable(shell)
    enable("bash", bash)
    select(lookup / "bash")
    disable("bash")
    enable("zsh", zsh)
    select(lookup / "zsh")
    disable("zsh")
    enable("sh", "/bin/sh")
    select(lookup / "sh")
    disable("sh")
    select("/bin/sh")

    # Check CMake list escaping for semicolon-delimited Windows PATH without
    # pretending this is a native Windows execution test.
    env_script = work / "windows-env.cmake"
    env_script.write_text(
        'string(REPLACE ";" "\\;" path "C:/Program Files/LLVM/bin;C:/old")\n'
        'set(entries "PATH=${path}")\nlist(APPEND entries "KMP_VERSION=1")\n'
        'execute_process(COMMAND "${CMAKE_COMMAND}" -E env ${entries} '
        '"${CMAKE_COMMAND}" -E environment OUTPUT_VARIABLE env RESULT_VARIABLE status)\n'
        'if(NOT status EQUAL 0 OR NOT env MATCHES "PATH=C:/Program Files/LLVM/bin;C:/old")\n'
        '  message(FATAL_ERROR "Windows PATH was split")\nendif()\n'
    )
    subprocess.run([cmake, "-P", str(env_script)], check=True, env=env)

    # Flang's linker banner used to launch a shell despite being entirely
    # unused by its target graph. No duplicate probe remains.
    flang = (root / "flang/CMakeLists.txt").read_text()
    assert "HOST_LINK_VERSION" not in flang
    assert 'COMMAND sh -c' not in flang

    # Run the real test-touch recipe with a library path containing spaces.
    # A PATH sh that exits 89 must never be invoked by the CMake command.
    src = work / "source with spaces"
    build = work / "build with spaces"
    src.mkdir()
    (src / "lib.c").write_text("int answer(void) { return 42; }\n")
    (src / "test-touch.c").write_text(
        '#include <stdlib.h>\nextern int answer(void);\n'
        'int main(void) { return answer() != 42 || !getenv("KMP_VERSION"); }\n')
    micro = (root / "openmp/runtime/cmake/LibompMicroTests.cmake").read_text()
    touch = micro.split("# test-touch\n", 1)[1].split("# test-relo\n", 1)[0]
    (src / "CMakeLists.txt").write_text(
        'cmake_minimum_required(VERSION 3.20)\nproject(micro C)\n'
        f'include("{root}/openmp/cmake/modules/LibompUtils.cmake")\n'
        'add_library(omp SHARED lib.c)\n'
        'set(LIBOMP_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/shared lib")\n'
        'set_target_properties(omp PROPERTIES '
        'LIBRARY_OUTPUT_DIRECTORY "${LIBOMP_OUTPUT_DIRECTORY}")\n'
        'set(LIBOMP_LIB_FILE "${CMAKE_SHARED_LIBRARY_PREFIX}omp${CMAKE_SHARED_LIBRARY_SUFFIX}")\n'
        'set(LIBOMP_SRC_DIR "${CMAKE_CURRENT_SOURCE_DIR}")\n' + touch)
    poison = lookup / "sh"
    poison.write_text("#!/bin/sh\nexit 89\n")
    poison.chmod(0o755)
    env["PATH"] = str(lookup) + os.pathsep + env["PATH"]
    subprocess.run([cmake, "-G", "Ninja", "-S", str(src), "-B", str(build),
                    f"-DCMAKE_MAKE_PROGRAM={ninja}"], env=env, check=True)
    subprocess.run([cmake, "--build", str(build), "--target", "libomp-test-touch"],
                   env=env, check=True)
    assert (build / "test-touch-rt/.success").is_file()
print("Host shell priority, last-resort sh, and shell-free microtest passed")
