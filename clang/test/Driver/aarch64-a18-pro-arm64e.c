// REQUIRES: aarch64-registered-target
// RUN: %clang --target=arm64e-apple-macosx13.0 -mcpu=apple-a18-pro+nowfxt+nobti -### -c %s 2>&1 | FileCheck %s --check-prefix=NEGATIVE
// RUN: %clang --target=arm64e-apple-macosx13.0 -mcpu=apple-a18-pro+nowfxt+wfxt -### -c %s 2>&1 | FileCheck %s --check-prefix=REENABLE --implicit-check-not='"-wfxt"'
// RUN: not %clang --target=arm64e-apple-macosx13.0 -mcpu=apple-a18-pro+nopauth -### -c %s 2>&1 | FileCheck %s --check-prefix=BAD-ABI

// A18 Pro's Armv9.2-A feature implies WFxT and BTI in the backend even
// though the CPU does not explicitly list either extension. Negative
// modifiers must make it to cc1 without removing the arm64e ABI.
// NEGATIVE: "-triple" "arm64e-apple-macosx13.0.0"
// NEGATIVE-SAME: "-target-cpu" "apple-a18-pro"
// NEGATIVE-DAG: "-target-feature" "-wfxt"
// NEGATIVE-DAG: "-target-feature" "-bti"
// NEGATIVE-DAG: "-target-feature" "+pauth"
// NEGATIVE-DAG: "-target-feature" "+neon"
// NEGATIVE-DAG: "-target-feature" "+sme2"

// REENABLE: "-triple" "arm64e-apple-macosx13.0.0"
// REENABLE-SAME: "-target-cpu" "apple-a18-pro"
// REENABLE-DAG: "-target-feature" "+wfxt"
// REENABLE-DAG: "-target-feature" "+pauth"

// BAD-ABI: error: unsupported argument 'apple-a18-pro+nopauth' to option '-mcpu='
