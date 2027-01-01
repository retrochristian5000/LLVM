// A spelled-out ELF object format must not call host GCC, regardless of its
// architecture. Use an explicit test linker so no system linker is needed.
// RUN: %clang -### --target=i386-unknown-none-unknown-elf -nostdlib -Wl,-r %s 2>&1 | FileCheck %s --check-prefix=I386
// RUN: %clang -### --target=x86_64-unknown-none-none-elf -nostdlib -Wl,-r %s 2>&1 | FileCheck %s --check-prefix=X64
// RUN: %clang -### --target=i386-unknown-none-unknown-elf -m16 -nostdlib -Wl,-r %s 2>&1 | FileCheck %s --check-prefix=I386
// I386: "-Bstatic" "-m" "elf_i386"
// I386-SAME: "-r"
// X64: "-Bstatic" "-m" "elf_x86_64"
// X64-SAME: "-r"
void entry(void) {}
