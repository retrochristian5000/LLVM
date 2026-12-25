; A pure tuning change must not block cross-module inlining on ARM64e.
; The selected CPU/ISA still governs actual instruction compatibility.
; REQUIRES: aarch64-registered-target
; RUN: split-file %s %t
; RUN: opt -module-hash -module-summary %t/callers.ll -o %t/callers.bc
; RUN: opt -module-hash -module-summary %t/helpers.ll -o %t/helpers.bc
; RUN: llvm-lto2 run %t/callers.bc %t/helpers.bc -save-temps -o %t/out \
; RUN:   -r=%t/callers.bc,_caller_a12,plx \
; RUN:   -r=%t/callers.bc,_caller_a18_pro,plx \
; RUN:   -r=%t/callers.bc,_caller_restricted,plx \
; RUN:   -r=%t/callers.bc,_helper_a18_pro,l \
; RUN:   -r=%t/callers.bc,_helper_a12,l \
; RUN:   -r=%t/callers.bc,_helper_bf16,l \
; RUN:   -r=%t/helpers.bc,_helper_a18_pro,plx \
; RUN:   -r=%t/helpers.bc,_helper_a12,plx \
; RUN:   -r=%t/helpers.bc,_helper_bf16,plx
; RUN: llvm-dis %t/out.1.4.opt.bc -o - | FileCheck %s
;
; CHECK-LABEL: define{{.*}} i32 @caller_a12(
; CHECK: add i32 {{%[^,]+}}, 17
; CHECK-NOT: call i32 @helper_a18_pro
; CHECK: ret i32
; CHECK-LABEL: define{{.*}} i32 @caller_a18_pro(
; CHECK: add i32 {{%[^,]+}}, 23
; CHECK-NOT: call i32 @helper_a12
; CHECK: ret i32
; CHECK-LABEL: define{{.*}} i32 @caller_restricted(
; CHECK: call{{.*}} i32 @helper_bf16
; CHECK: ret i32

;--- callers.ll
target datalayout = "e-m:o-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "arm64e-apple-macosx15.0.0"

declare i32 @helper_a18_pro(i32)
declare i32 @helper_a12(i32)
declare i32 @helper_bf16(i32)

define i32 @caller_a12(i32 %x) #0 {
  %v = call i32 @helper_a18_pro(i32 %x)
  ret i32 %v
}

define i32 @caller_a18_pro(i32 %x) #1 {
  %v = call i32 @helper_a12(i32 %x)
  ret i32 %v
}

define i32 @caller_restricted(i32 %x) #1 {
  %v = call i32 @helper_bf16(i32 %x)
  ret i32 %v
}

attributes #0 = { "target-cpu"="apple-a12" "tune-cpu"="apple-a12" "target-features"="+pauth,-bf16" "ptrauth-calls" "ptrauth-returns" }
attributes #1 = { "target-cpu"="apple-a12" "tune-cpu"="apple-a18-pro" "target-features"="+pauth,-bf16" "ptrauth-calls" "ptrauth-returns" }
!llvm.module.flags = !{!0}
!0 = !{i32 6, !"ptrauth.abi-version", !1}
!1 = !{!2}
!2 = !{i32 0, i1 false}

;--- helpers.ll
target datalayout = "e-m:o-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "arm64e-apple-macosx15.0.0"

define i32 @helper_a18_pro(i32 %x) #0 {
  %v = add i32 %x, 17
  ret i32 %v
}

define i32 @helper_a12(i32 %x) #1 {
  %v = add i32 %x, 23
  ret i32 %v
}

define i32 @helper_bf16(i32 %x) #2 {
  %v = add i32 %x, 31
  ret i32 %v
}

attributes #0 = { "target-cpu"="apple-a12" "tune-cpu"="apple-a18-pro" "target-features"="+pauth,-bf16" "ptrauth-calls" "ptrauth-returns" }
attributes #1 = { "target-cpu"="apple-a12" "tune-cpu"="apple-a12" "target-features"="+pauth,-bf16" "ptrauth-calls" "ptrauth-returns" }
attributes #2 = { "target-cpu"="apple-a12" "tune-cpu"="apple-a18-pro" "target-features"="+pauth,+bf16" "ptrauth-calls" "ptrauth-returns" }
!llvm.module.flags = !{!0}
!0 = !{i32 6, !"ptrauth.abi-version", !1}
!1 = !{!2}
!2 = !{i32 0, i1 false}
