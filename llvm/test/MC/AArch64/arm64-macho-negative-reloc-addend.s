; RUN: llvm-mc -triple=arm64-apple-macos -filetype=obj -o %t.o %s
; RUN: llvm-objdump --macho -r %t.o | FileCheck %s

;; ARM64_RELOC_ADDEND stores a signed 24-bit addend. The sign bits of a
;; negative addend must not spill into the pcrel, length, extern, and type
;; fields above it, which turned the entry into an undefined relocation type.

  adrp x0, _base@PAGE-16
  add x0, x0, _base@PAGEOFF-16
  bl _func-4
  adrp x0, _base@PAGE+16

; CHECK:      0000000c False long   False  ADDEND  False     addend = 0x000010
; CHECK-NEXT: 0000000c True  long   True   PAGE21  False     _base
; CHECK-NEXT: 00000008 False long   False  ADDEND  False     addend = 0xfffffc
; CHECK-NEXT: 00000008 True  long   True   BR26    False     _func
; CHECK-NEXT: 00000004 False long   False  ADDEND  False     addend = 0xfffff0
; CHECK-NEXT: 00000004 False long   True   PAGOF12 False     _base
; CHECK-NEXT: 00000000 False long   False  ADDEND  False     addend = 0xfffff0
; CHECK-NEXT: 00000000 True  long   True   PAGE21  False     _base
