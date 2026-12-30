#!/usr/bin/env python3
"""Configure real LLVM target graphs without spending time compiling them."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[3]
tools = ("llvm-exegesis", "llvm-diff", "llvm-cfi-verify", "llubi",
         "llvm-ir2vec", "llvm-reduce", "clang-diff")
libraries = ("LLVMExegesis", "LLVMExegesisAArch64", "LLVMExegesisX86",
             "LLVMDiff", "LLVMCFIVerify", "LLVMUBAwareInterpreter",
             "LLVMIREmbUtils", "LLVMMIREmbUtils")
required = ("clang", "llvm-ar", "llvm-tblgen", "llvm-config", "LLVMCore")


def targets(build, lean, distribution):
    subprocess.run([
        "cmake", "-S", str(root / "llvm"), "-B", str(build), "-G", "Ninja",
        "-DCMAKE_BUILD_TYPE=Release", "-DLLVM_ENABLE_PROJECTS=clang;lld",
        "-DLLVM_TARGETS_TO_BUILD=X86;AArch64", "-DLLVM_INCLUDE_TESTS=OFF",
        "-DCLANG_INCLUDE_TESTS=OFF", "-DLLD_INCLUDE_TESTS=OFF",
        "-DLLVM_INCLUDE_BENCHMARKS=OFF", "-DLLVM_INCLUDE_EXAMPLES=OFF",
        "-DLLVM_INCLUDE_DOCS=OFF", "-DLLVM_ENABLE_BINDINGS=OFF",
        f"-DLLVM_WHP_LEAN_TOOLS={lean}",
        f"-DLLVM_DISTRIBUTION_COMPONENTS={distribution}",
    ], check=True)
    result = subprocess.check_output(
        ["ninja", "-C", str(build), "-t", "targets", "all"], text=True)
    return {line.split(": ", 1)[0] for line in result.splitlines()}


with tempfile.TemporaryDirectory(prefix="whp-llvm-graph-") as directory:
    build = Path(directory) / "build"
    minimal = targets(build, "ON", "clang;lld;llvm-libraries;llvm-ar")
    assert set(required) <= minimal, set(required) - minimal
    assert not (set(tools + libraries) & minimal), set(tools + libraries) & minimal
    # Reconfigure in the same build directory to catch persisted option changes.
    custom = targets(build, "ON", "clang;lld;llvm-exegesis;llvm-diff")
    expected = {"llvm-exegesis", "LLVMExegesis", "LLVMExegesisAArch64",
                "LLVMExegesisX86", "llvm-diff", "LLVMDiff"}
    assert expected <= custom, expected - custom
    assert not ((set(tools + libraries) - expected) & custom)
    full = targets(build, "OFF", "")
    assert set(required + tools + libraries) <= full, set(required + tools + libraries) - full
    print("Verified minimal, custom and full LLVM Ninja graphs")
