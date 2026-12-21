; RUN: opt -mtriple=arm64e-apple-macosx -mcpu=apple-a18-pro -passes='print<cost-model>' -cost-kind=latency -disable-output %s 2>&1 | FileCheck %s
; RUN: opt -mtriple=aarch64-unknown-linux-gnu -mcpu=carmel -passes='print<cost-model>' -cost-kind=latency -disable-output %s 2>&1 | FileCheck %s

define i64 @memory_latency(ptr %p, i64 %x) {
; CHECK:      Cost Model: Found an estimated cost of 4 for instruction: %value = load i64
; CHECK-NEXT: Cost Model: Found an estimated cost of 1 for instruction: store i64
  %value = load i64, ptr %p, align 8
  store i64 %x, ptr %p, align 8
  ret i64 %value
}
