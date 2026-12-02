# RUN: llvm-mc -triple=i386-none-elf -show-encoding %s | FileCheck %s

# GNU .code16gcc defaults stack operations and near calls to 32 bits,
# while the processor still decodes in 16-bit mode. Explicit word
# operands and subsequent .code16/.code32 directives must remain intact.
.intel_syntax noprefix
.code16gcc
push 1
# CHECK: encoding: [0x66,0x6a,0x01]
push [bx]
# CHECK: encoding: [0x66,0xff,0x37]
pop [bx]
# CHECK: encoding: [0x66,0x8f,0x07]
call [bx]
# CHECK: encoding: [0x66,0xff,0x17]
push word ptr [bx]
# CHECK: encoding: [0xff,0x37]
pop word ptr [bx]
# CHECK: encoding: [0x8f,0x07]
call word ptr [bx]
# CHECK: encoding: [0xff,0x17]
jmp [bx]
# CHECK: encoding: [0xff,0x27]

.code16
push 1
# CHECK: encoding: [0x6a,0x01]
push [bx]
# CHECK: encoding: [0xff,0x37]
pop [bx]
# CHECK: encoding: [0x8f,0x07]
call [bx]
# CHECK: encoding: [0xff,0x17]

.code32
push 1
# CHECK: encoding: [0x6a,0x01]
push [ebx]
# CHECK: encoding: [0xff,0x33]
pop [ebx]
# CHECK: encoding: [0x8f,0x03]
call [ebx]
# CHECK: encoding: [0xff,0x13]

.code16gcc
push 1
# CHECK: encoding: [0x66,0x6a,0x01]
.att_syntax prefix
pushl (%bx)
# CHECK: encoding: [0x66,0xff,0x37]
