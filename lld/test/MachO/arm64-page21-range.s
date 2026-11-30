# REQUIRES: aarch64
# RUN: split-file %s %t
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-macosx11.0 %t/ref.s -o %t/ref.o
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-macosx11.0 %t/valid.s -o %t/valid.o
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-macosx11.0 %t/positive.s -o %t/positive.o
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-macosx11.0 %t/negative.s -o %t/negative.o
# RUN: %no-lsystem-lld -arch arm64 -dylib -no_fixup_chains %t/ref.o %t/valid.o -o %t/valid.dylib
# RUN: not %no-lsystem-lld -arch arm64 -dylib -no_fixup_chains %t/ref.o %t/positive.o -o %t/positive.dylib 2>&1 | FileCheck %s --check-prefix=POSITIVE
# RUN: not %no-lsystem-lld -arch arm64 -dylib -no_fixup_chains %t/ref.o %t/negative.o -o %t/negative.dylib 2>&1 | FileCheck %s --check-prefix=NEGATIVE

## This tiny dylib has its instructions in the first 4 KiB page.
## Absolute symbols exercise the ADRP displacement boundaries without
## allocating multi-gigabyte sections.
# POSITIVE: relocation PAGE21 is out of range:
# POSITIVE-SAME: 4294967296 is not in [-4294967296, 4294967295]
# NEGATIVE: relocation PAGE21 is out of range:
# NEGATIVE-SAME: -4294971392 is not in [-4294967296, 4294967295]

#--- ref.s
.text
.globl _ref
.p2align 2
_ref:
  adrp x0, _pos@PAGE
  adrp x1, _neg@PAGE
  ret

#--- valid.s
.globl _pos, _neg
_pos = 0xfffff000
_neg = 0xffffffff00000000

#--- positive.s
.globl _pos, _neg
_pos = 0x100000000
_neg = 0xffffffff00000000

#--- negative.s
.globl _pos, _neg
_pos = 0xfffff000
_neg = 0xfffffffefffff000
