// REQUIRES: aarch64-registered-target
// RUN: %clang -target aarch64-none-elf -march=armv8.3-a -dM -E %s | FileCheck %s --check-prefix=BOTH
// RUN: %clang -target aarch64-none-elf -march=armv8-a+fcma+jscvt -dM -E %s | FileCheck %s --check-prefix=BOTH
// RUN: %clang -target aarch64-none-elf -march=armv8.3-a+nofcma+nojscvt -dM -E %s | FileCheck %s --check-prefix=NEITHER --implicit-check-not=__ARM_FEATURE_COMPLEX --implicit-check-not=__ARM_FEATURE_JCVT
// RUN: %clang -target aarch64-none-elf -march=armv8.3-a+nosimd -dM -E %s | FileCheck %s --check-prefix=SCALAR --implicit-check-not=__ARM_FEATURE_COMPLEX
// RUN: %clang -target arm64e-apple-macosx13.0 -mcpu=apple-a18-pro -dM -E %s | FileCheck %s --check-prefix=BOTH
// RUN: %clang -target arm64e-apple-macosx13.0 -mcpu=apple-a18-pro -mgeneral-regs-only -dM -E %s | FileCheck %s --check-prefix=PAC --implicit-check-not=__ARM_FEATURE_COMPLEX --implicit-check-not=__ARM_FEATURE_JCVT

// BOTH-DAG: #define __ARM_FEATURE_COMPLEX 1
// BOTH-DAG: #define __ARM_FEATURE_JCVT 1
// BOTH-DAG: #define __ARM_NEON 1
// NEITHER: #define __ARM_NEON 1
// SCALAR: #define __ARM_FEATURE_JCVT 1
// PAC: #define __arm64e__ 1
