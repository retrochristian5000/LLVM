# RUN: llvm-mc -triple=i386-none-elf -show-encoding %s | FileCheck %s

# Return-frame operand size is separate from the fixed unsigned imm16.
.intel_syntax noprefix
.code16
retf 0
# CHECK: encoding: [0xca,0x00,0x00]
retf 0x8000
# CHECK: encoding: [0xca,0x00,0x80]
retf 0xffff
# CHECK: encoding: [0xca,0xff,0xff]
data32 retf 8
# CHECK: encoding: [0x66,0xca,0x08,0x00]
.code16gcc
retf 8
# CHECK: encoding: [0x66,0xca,0x08,0x00]
.code32
retf 8
# CHECK: encoding: [0xca,0x08,0x00]
.code16
retf 8
# CHECK: encoding: [0xca,0x08,0x00]
.att_syntax prefix
lretw $8
# CHECK: encoding: [0xca,0x08,0x00]
lretl $8
# CHECK: encoding: [0x66,0xca,0x08,0x00]
