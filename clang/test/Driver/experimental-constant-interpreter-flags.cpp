// RUN: %clang -### -fsyntax-only -fexperimental-new-constant-interpreter -fno-experimental-new-constant-interpreter %s 2>&1 | FileCheck %s --check-prefix=DISABLED
// RUN: %clang -### -fsyntax-only -fno-experimental-new-constant-interpreter -fexperimental-new-constant-interpreter %s 2>&1 | FileCheck %s --check-prefix=ENABLED
// DISABLED-NOT: "-fexperimental-new-constant-interpreter"
// DISABLED: "-fno-experimental-new-constant-interpreter"
// DISABLED-NOT: "-fexperimental-new-constant-interpreter"
// ENABLED-NOT: "-fno-experimental-new-constant-interpreter"
// ENABLED: "-fexperimental-new-constant-interpreter"
// ENABLED-NOT: "-fno-experimental-new-constant-interpreter"
constexpr int value = 42;
