# REQUIRES: aarch64
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-macosx11.0 %s -o %t.o
# RUN: %no-lsystem-lld -arch arm64 -dylib -no_fixup_chains %t.o -o %t.dylib
# RUN: llvm-objdump -d --no-print-imm-hex %t.dylib | FileCheck %s

## A negative addend crosses a 4 KiB architectural page boundary even
## when the segment alignment is 16 KiB. The load/store immediate is
## scaled by the access width, not by the pointer size.
# CHECK-LABEL: <_ref>:
# CHECK:       adrp x0,
# CHECK-NEXT:  add x2, x0, #4080
# CHECK-NEXT:  ldrb w1, [x0, #4080]
# CHECK-NEXT:  ldrh w1, [x0, #4080]
# CHECK-NEXT:  ldr w1, [x0, #4080]
# CHECK-NEXT:  ldr x1, [x0, #4080]
# CHECK-NEXT:  ldr q1, [x0, #4080]
# CHECK-NEXT:  adrp x0,
# CHECK-NEXT:  add x2, x0, #16
# CHECK-NEXT:  ldr q1, [x0, #16]
# CHECK-NEXT:  ret

.text
.globl _ref
.p2align 2
_ref:
  adrp x0, _base@PAGE-16
  add x2, x0, _base@PAGEOFF-16
  ldrb w1, [x0, _base@PAGEOFF-16]
  ldrh w1, [x0, _base@PAGEOFF-16]
  ldr w1, [x0, _base@PAGEOFF-16]
  ldr x1, [x0, _base@PAGEOFF-16]
  ldr q1, [x0, _base@PAGEOFF-16]
  adrp x0, _base@PAGE+16
  add x2, x0, _base@PAGEOFF+16
  ldr q1, [x0, _base@PAGEOFF+16]
  ret

.data
.p2align 12
.space 4096
.globl _base
_base:
  .space 32
