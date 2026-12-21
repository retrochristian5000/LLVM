; REQUIRES: x86

; RUN: opt %s -o %t1.o
; RUN: rm -rf %t.dir

; Test to ensure that --plugin-opt=dwo_dir=$DIR creates .dwo files under $DIR
; RUN: ld.lld --plugin-opt=dwo_dir=%t.dir -shared %t1.o -o /dev/null
; RUN: llvm-readobj -h %t.dir/0.dwo | FileCheck %s

; CHECK: Format: elf64-x86-64

; A regular file cannot be used as a split DWARF output directory. This is
; a link error rather than a fatal error from an LTO worker.
; RUN: touch %t.blocked
; RUN: not ld.lld --plugin-opt=dwo_dir=%t.blocked -shared %t1.o -o %t.full 2>&1 | FileCheck %s --check-prefix=BLOCKED
; RUN: not ld.lld --plugin-opt=dwo_dir=%t.blocked --lto-partitions=2 -shared %t1.o -o %t.split 2>&1 | FileCheck %s --check-prefix=BLOCKED
; RUN: opt -module-summary %s -o %t.thin.o
; RUN: not ld.lld --plugin-opt=dwo_dir=%t.blocked -shared %t.thin.o -o %t.thin 2>&1 | FileCheck %s --check-prefix=BLOCKED
; BLOCKED: ld.lld: error: {{.*}}.blocked
; BLOCKED-NOT: PLEASE submit a bug report

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @g(...)

define void @f() {
entry:
  call void (...) @g()
  ret void
}
