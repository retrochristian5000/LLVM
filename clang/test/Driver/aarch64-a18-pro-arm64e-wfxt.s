// REQUIRES: aarch64-registered-target
// RUN: %clang --target=arm64e-apple-macosx13.0 -mcpu=apple-a18-pro -c %s -o %t
// RUN: not %clang --target=arm64e-apple-macosx13.0 -mcpu=apple-a18-pro+nowfxt -c %s -o %t 2>&1 | FileCheck %s
// RUN: %clang --target=arm64e-apple-macosx13.0 -mcpu=apple-a18-pro+nowfxt+wfxt -c %s -o %t

// The integrated assembler must honor the same restricted ISA as cc1.
// CHECK: error: instruction requires: wfxt
wfet x17
