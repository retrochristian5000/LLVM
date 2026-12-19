// REQUIRES: powerpc-registered-target
// RUN: %clang_cc1 -triple powerpc-unknown-linux-gnu -emit-obj %s -o %t.legacy.o
// RUN: rm -f %t.dwo
// RUN: not %clang_cc1 -triple powerpc-unknown-linux-gnu -emit-obj \
// RUN:   -fenable-new-pm-codegen -split-dwarf-output %t.dwo %s -o %t.o 2>&1 \
// RUN:   | FileCheck %s
// RUN: %python -c "import pathlib, sys; assert not pathlib.Path(sys.argv[1]).exists()" %t.dwo

// CHECK: error: unable to build code generation pipeline: buildCodeGenPipeline is not overridden
// CHECK-NOT: Program aborted due to an unhandled Error

int f(void) { return 42; }
