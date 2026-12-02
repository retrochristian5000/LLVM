# RUN: not llvm-mc -triple=i386-none-elf -filetype=obj %s -o /dev/null 2>&1 | FileCheck %s

.code16
ljmpw $8, $0x10000
# CHECK: error: 16-bit far jump offset out of range
ljmpw $8, $-32769
# CHECK: error: 16-bit far jump offset out of range
.code16gcc
ljmp $8, $0x10000
# CHECK: error: 16-bit far jump offset out of range
.code32
ljmpw $8, $0x10000
# CHECK: error: 16-bit far jump offset out of range
