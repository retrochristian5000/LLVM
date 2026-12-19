// RUN: not %clang -target m68k-apple-macos -### %s 2>&1 | FileCheck %s --check-prefix=MACOS
// RUN: not %clang -target m68k-apple-macosx -### %s 2>&1 | FileCheck %s --check-prefix=MACOSX
// RUN: %clang -target m68k-apple-macos -### -c %s 2>&1 | FileCheck %s --check-prefix=OBJECT
// RUN: %clang -target m68k-unknown-elf -### -c %s 2>&1 | FileCheck %s --check-prefix=OBJECT

// MACOS: error: the Darwin Mach-O linker does not support m68k target 'm68k-apple-macos'
// MACOSX: error: the Darwin Mach-O linker does not support m68k target 'm68k-apple-macosx'
// OBJECT: "-emit-obj"

int main(void) { return 0; }
