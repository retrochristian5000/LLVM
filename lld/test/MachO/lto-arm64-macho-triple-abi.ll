; REQUIRES: aarch64
; RUN: rm -rf %t; split-file %s %t
; RUN: llvm-as %t/arm64.ll -o %t/arm64.bc
; RUN: llvm-as %t/arm64e.ll -o %t/arm64e.bc
; RUN: llvm-as %t/x1.ll -o %t/x1.bc
; RUN: llvm-as %t/elf.ll -o %t/elf.bc
; RUN: llvm-as %t/foreign.ll -o %t/foreign.bc
; RUN: opt -module-summary %t/x1.ll -o %t/x1.thin.bc
; RUN: llvm-as %t/ios.ll -o %t/ios.bc
; RUN: llvm-as %t/sim.ll -o %t/sim.bc
; RUN: opt -module-summary %t/ios.ll -o %t/ios.thin.bc
; RUN: llvm-as %t/darwin.ll -o %t/darwin.bc
;
;; A single mismatched input is enough to reject the link. Checking just the
;; generated object's header is too late for index-only or IR-only LTO.
; RUN: not %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 -dylib --lto-emit-llvm %t/x1.bc -o %t/wrong.bc 2>&1 | FileCheck %s --check-prefix=X1
; RUN: test ! -e %t/wrong.bc
; RUN: not %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib --lto-emit-llvm %t/x1.bc -o %t/wrong-e.bc 2>&1 | FileCheck %s --check-prefix=X1
; RUN: test ! -e %t/wrong-e.bc
; RUN: not %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 -dylib --thinlto-index-only %t/x1.thin.bc -o %t/wrong-e.dylib 2>&1 | FileCheck %s --check-prefix=X1
; RUN: not %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 -dylib --lto-emit-llvm %t/arm64.bc %t/elf.bc -o %t/wrong-format.bc 2>&1 | FileCheck %s --check-prefix=FORMAT
; RUN: test ! -e %t/wrong-format.bc
; RUN: not %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib --lto-emit-llvm %t/foreign.bc -o %t/wrong-vendor.bc 2>&1 | FileCheck %s --check-prefix=VENDOR
; RUN: test ! -e %t/wrong-vendor.bc
;
;; Explicit platform disagreement must not publish IR or a ThinLTO index.
; RUN: not %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib --lto-emit-llvm %t/ios.bc -o %t/wrong-ios.bc 2>&1 | FileCheck %s --check-prefix=PLATFORM
; RUN: test ! -e %t/wrong-ios.bc
; RUN: not %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib --thinlto-index-only %t/ios.thin.bc -o %t/wrong-ios.dylib 2>&1 | FileCheck %s --check-prefix=PLATFORM
; RUN: test ! -e %t/ios.thin.bc.thinlto.bc
; RUN: not %no-arg-lld -arch arm64 -platform_version ios 15.0 15.0 -dylib --lto-emit-llvm %t/sim.bc -o %t/wrong-sim.bc 2>&1 | FileCheck %s --check-prefix=PLATFORM
; RUN: test ! -e %t/wrong-sim.bc
;; Explicit iOS and legacy generic Darwin triples remain valid.
; RUN: %no-arg-lld -arch arm64e -platform_version ios 15.0 15.0 -dylib --lto-emit-llvm %t/ios.bc -o %t/matched-ios.bc
; RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib --lto-emit-llvm %t/darwin.bc -o %t/matched-darwin.bc
; RUN: test -s %t/matched-ios.bc
; RUN: test -s %t/matched-darwin.bc
;
;; Correctly matched ordinary ARM64 and ARM64e Mach-O retain their IR ABI.
; RUN: %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 -dylib --lto-emit-llvm %t/arm64.bc -o %t/matched-a.bc
; RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib --lto-emit-llvm %t/arm64e.bc -o %t/matched-e.bc
; RUN: test -s %t/matched-a.bc
; RUN: test -s %t/matched-e.bc
;
; X1: arm64e.x1 bitcode requires unsupported PAuth_LR output
; FORMAT: ARM64 Mach-O output requires AArch64 Mach-O bitcode
; VENDOR: arm64e output requires arm64e bitcode
; PLATFORM: bitcode platform {{.*}} is incompatible with target platform
;
;--- arm64.ll
target datalayout = "e-m:o-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "arm64-apple-macosx13.0.0"
define i32 @plain_entry() { ret i32 1 }
;--- arm64e.ll
target datalayout = "e-m:o-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "arm64e-apple-macosx13.0.0"
define i32 @e_entry() #0 { ret i32 2 }
attributes #0 = { "ptrauth-calls" "ptrauth-returns" }
!llvm.module.flags = !{!0}
!0 = !{i32 6, !"ptrauth.abi-version", !1}
!1 = !{!2}
!2 = !{i32 0, i1 false}
;--- x1.ll
target datalayout = "e-m:o-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "arm64e.x1-apple-macosx13.0.0"
define i32 @x1_entry() { ret i32 3 }
;--- elf.ll
target datalayout = "e-m:e-i64:64-i128:128-n32:64-S128"
target triple = "aarch64-unknown-linux-gnu"
define i32 @elf_entry() { ret i32 4 }
;--- foreign.ll
target datalayout = "e-m:o-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "arm64e-unknown-none-macho"
define i32 @foreign_entry() { ret i32 5 }

;--- ios.ll
target datalayout = "e-m:o-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "arm64e-apple-ios15.0.0"
define i32 @ios_entry() #0 { ret i32 6 }
attributes #0 = { "ptrauth-calls" "ptrauth-returns" }
!llvm.module.flags = !{!0}
!0 = !{i32 6, !"ptrauth.abi-version", !1}
!1 = !{!2}
!2 = !{i32 0, i1 false}
;--- sim.ll
target datalayout = "e-m:o-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "arm64-apple-ios15.0.0-simulator"
define i32 @sim_entry() { ret i32 7 }
;--- darwin.ll
target datalayout = "e-m:o-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "arm64e-apple-darwin22.0.0"
define i32 @darwin_entry() #0 { ret i32 8 }
attributes #0 = { "ptrauth-calls" "ptrauth-returns" }
!llvm.module.flags = !{!0}
!0 = !{i32 6, !"ptrauth.abi-version", !1}
!1 = !{!2}
!2 = !{i32 0, i1 false}
