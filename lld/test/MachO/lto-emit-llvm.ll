; REQUIRES: x86
;
; RUN: rm -rf %t && split-file %s %t
; RUN: llvm-as %t/one.ll -o %t/one.full.o
; RUN: llvm-as %t/two.ll -o %t/two.full.o
; RUN: opt -module-summary %t/one.ll -o %t/one.thin.o
; RUN: opt -module-summary %t/two.ll -o %t/two.thin.o
;
; RUN: %lld -dylib --lto-emit-llvm %t/one.full.o %t/two.full.o -o %t/full.bc
; RUN: llvm-dis %t/full.bc -o - | FileCheck %s --check-prefixes=ONE,TWO
;
; A populated native-object cache must not bypass bitcode output.
; RUN: mkdir %t/cache
; RUN: %lld -dylib -cache_path_lto %t/cache %t/one.thin.o -o %t/native.dylib
; RUN: %lld -dylib -cache_path_lto %t/cache --lto-emit-llvm -object_path_lto %t/native-objects %t/one.thin.o -o %t/single.bc
; RUN: llvm-dis %t/single.bc -o - | FileCheck %s --check-prefix=ONE
;
; Multiple ThinLTO modules must not overwrite an existing output, even when
; the workers run serially. A mixed FullLTO/ThinLTO link has the same problem.
; RUN: echo preserve-this-file > %t/existing.bc
; RUN: not %lld -dylib --lto-emit-llvm --thinlto-jobs=1 %t/one.thin.o %t/two.thin.o -o %t/existing.bc 2>&1 | FileCheck %s --check-prefix=MULTIPLE
; RUN: FileCheck %s --check-prefix=PRESERVED < %t/existing.bc
; RUN: not %lld -dylib --lto-emit-llvm --thinlto-jobs=2 %t/one.thin.o %t/two.thin.o -o %t/multiple.bc 2>&1 | FileCheck %s --check-prefix=MULTIPLE
; RUN: not %lld -dylib --lto-emit-llvm %t/one.full.o %t/two.thin.o -o %t/mixed.bc 2>&1 | FileCheck %s --check-prefix=MULTIPLE
; RUN: not %lld -dylib --thinlto-index-only --lto-emit-llvm %t/one.thin.o -o %t/conflict.bc 2>&1 | FileCheck %s --check-prefix=CONFLICT
;
; ONE: define{{.*}} @one()
; TWO: define{{.*}} @two()
; MULTIPLE: error: --lto-emit-llvm cannot write multiple modules to one file
; PRESERVED: preserve-this-file
; CONFLICT: error: --lto-emit-llvm cannot be used with --thinlto-index-only
;
;--- one.ll
target triple = "x86_64-apple-macosx10.15.0"
define i32 @one() {
  ret i32 1
}
;--- two.ll
target triple = "x86_64-apple-macosx10.15.0"
define i32 @two() {
  ret i32 2
}
