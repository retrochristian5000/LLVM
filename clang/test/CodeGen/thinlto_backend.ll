; REQUIRES: x86-registered-target

; RUN: opt -module-summary -o %t1.o %s
; RUN: opt -module-summary -o %t2.o %S/Inputs/thinlto_backend.ll
; RUN: llvm-lto -thinlto -o %t %t1.o %t2.o

; Ensure clang -cc1 give expected error for incorrect input type
; RUN: not %clang_cc1 -O2 -o %t1.o -x c %s -c -fthinlto-index=%t.thinlto.bc 2>&1 | FileCheck %s -check-prefix=CHECK-WARNING
; CHECK-WARNING: error: invalid argument '-fthinlto-index={{.*}}' only allowed with '-x ir'

; An omitted path is not the intentional empty-index-file fallback.
; RUN: not %clang -### -x ir %t1.o -c -fthinlto-index= 2>&1 | FileCheck %s --check-prefix=EMPTY-INDEX-PATH
; RUN: not %clang_cc1 -triple x86_64-unknown-linux-gnu -emit-obj -o %t.no-index.o -x ir %t1.o -fthinlto-index= 2>&1 | FileCheck %s --check-prefix=EMPTY-INDEX-PATH
; EMPTY-INDEX-PATH: error: argument to '-fthinlto-index=' is missing

; Missing or invalid indexes must fail the compile, not leave an empty object.
; RUN: rm -f %t.missing.index %t.missing.o %t.invalid.o
; RUN: not %clang -target x86_64-unknown-linux-gnu -O2 -o %t.missing.o -x ir %t1.o -c -fthinlto-index=%t.missing.index 2>&1 | FileCheck %s --check-prefix=MISSING-INDEX
; RUN: not test -e %t.missing.o
; MISSING-INDEX: error: unable to load ThinLTO index file '{{.*}}.missing.index':
; RUN: echo not LLVM bitcode > %t.invalid.index
; RUN: not %clang -target x86_64-unknown-linux-gnu -O2 -o %t.invalid.o -x ir %t1.o -c -fthinlto-index=%t.invalid.index 2>&1 | FileCheck %s --check-prefix=INVALID-INDEX
; RUN: not test -e %t.invalid.o
; INVALID-INDEX: error: unable to load ThinLTO index file '{{.*}}.invalid.index': Invalid bitcode signature

; Ensure we ignore empty index file, and run non-ThinLTO compilation which
; would not import f2
; RUN: touch %t4.thinlto.bc
; RUN: %clang -target x86_64-unknown-linux-gnu -O2 -o %t4.o -x ir %t1.o -c -fthinlto-index=%t4.thinlto.bc
; RUN: llvm-nm %t4.o | FileCheck --check-prefix=CHECK-OBJ-IGNORE-EMPTY %s
; CHECK-OBJ-IGNORE-EMPTY: T f1
; CHECK-OBJ-IGNORE-EMPTY: U f2

; Ensure we don't fail with index and non-ThinLTO object file, and output must
; be empty file.
; RUN: opt -o %t5.o %s
; RUN: %clang -target x86_64-unknown-linux-gnu -O2 -o %t4.o -x ir %t5.o -c -fthinlto-index=%t.thinlto.bc
; RUN: llvm-nm %t4.o 2>&1 | count 0

; Ensure f2 was imported. Check for all 3 flavors of -save-temps[=cwd|obj].
; RUN: %clang -target x86_64-unknown-linux-gnu -O2 -o %t3.o -x ir %t1.o -c -fthinlto-index=%t.thinlto.bc -save-temps=obj
; RUN: llvm-dis %t1.s.3.import.bc -o - | FileCheck --check-prefix=CHECK-IMPORT %s
; RUN: mkdir -p %t.dir/dir1
; RUN: cd %t.dir/dir1
; RUN: %clang -target x86_64-unknown-linux-gnu -O2 -o %t3.o -x ir %t1.o -c -fthinlto-index=%t.thinlto.bc -save-temps=cwd
; RUN: cd ../..
; RUN: llvm-dis %t.dir/dir1/*1.s.3.import.bc -o - | FileCheck --check-prefix=CHECK-IMPORT %s
; RUN: mkdir -p %t.dir/dir2
; RUN: cd %t.dir/dir2
; RUN: %clang -target x86_64-unknown-linux-gnu -O2 -o %t3.o -x ir %t1.o -c -fthinlto-index=%t.thinlto.bc -save-temps
; RUN: cd ../..
; RUN: llvm-dis %t.dir/dir2/*1.s.3.import.bc -o - | FileCheck --check-prefix=CHECK-IMPORT %s
; CHECK-IMPORT: define available_externally void @f2()
; RUN: llvm-nm %t3.o | FileCheck --check-prefix=CHECK-OBJ %s
; CHECK-OBJ: T f1
; CHECK-OBJ-NOT: U f2

; A blocked resolution file must fail compilation before the assembler runs.
; RUN: rm -rf %t1.s.resolution.txt
; RUN: mkdir %t1.s.resolution.txt
; RUN: rm -f %t.save-temps-error.o
; RUN: not %clang -target x86_64-unknown-linux-gnu -O2 -o %t.save-temps-error.o -x ir %t1.o -c -fthinlto-index=%t.thinlto.bc -save-temps=obj 2>&1 | FileCheck %s --check-prefix=SAVE-TEMPS-ERROR
; RUN: not test -e %t.save-temps-error.o
; RUN: rmdir %t1.s.resolution.txt
; SAVE-TEMPS-ERROR: error: unable to run ThinLTO backend for '{{.*}}1.o' using index '{{.*}}.thinlto.bc': unable to set up -save-temps with prefix '{{.*}}1.s': {{[^[:space:]].*}}

; Ensure we get expected error for input files without summaries
; RUN: opt -o %t2.o %s
; RUN: rm -f %t.backend-error.o
; RUN: not %clang -target x86_64-unknown-linux-gnu -O2 -o %t.backend-error.o -x ir %t1.o -c -fthinlto-index=%t.thinlto.bc 2>&1 | FileCheck %s --check-prefix=BACKEND-ERROR
; RUN: not test -e %t.backend-error.o
; BACKEND-ERROR: error: unable to run ThinLTO backend for '{{.*}}1.o' using index '{{.*}}.thinlto.bc': Error loading imported file {{.*}}2.o{{ *}}: Could not find module summary

; The index names an import that has gone missing. Report its path and the OS error.
; RUN: rm %t2.o
; RUN: cp %t.thinlto.bc "%t missing-import.thinlto.bc"
; RUN: rm -f %t.missing-import.o
; RUN: not %clang -target x86_64-unknown-linux-gnu -O2 -o %t.missing-import.o -x ir %t1.o -c -fthinlto-index="%t missing-import.thinlto.bc" 2>&1 | FileCheck %s --check-prefix=MISSING-IMPORT
; RUN: not test -e %t.missing-import.o
; MISSING-IMPORT: error: unable to run ThinLTO backend for '{{.*}}1.o' using index '{{.*}} missing-import.thinlto.bc': '{{.*}}2.o': {{[^[:space:]].*}}

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @f2()
declare ptr @f3()

define void @f1() {
  call void @f2()
  ; Make sure that the backend can handle undefined references.
  ; Do an indirect call so that the undefined ref shows up in the combined index.
  call void @f3()
  ret void
}
