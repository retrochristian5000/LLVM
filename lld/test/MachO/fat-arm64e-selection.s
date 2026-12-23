# REQUIRES: aarch64
#
## Universal input is a container, not a permission to mix object ABIs.
## Prefer an exact arm64e slice even if an arm64 dylib appears first. Fallback
## between arm64 and arm64e is valid for dylib imports (and arm64 bundle-loader
## images in the arm64e link direction). Runtime loading is a separate policy.
## Read both FAT_MAGIC and FAT_MAGIC_64 without weakening object ABI checks.
#
# RUN: rm -rf %t; split-file %s %t
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-macos -o %t/lib-arm64.o %t/lib-arm64.s
# RUN: llvm-mc -filetype=obj -triple=arm64e-apple-macos -o %t/lib-arm64e.o %t/lib-arm64e.s
# RUN: llvm-mc -filetype=obj -triple=arm64e-apple-macos -o %t/client-e.o %t/client-e.s
# RUN: llvm-mc -filetype=obj -triple=arm64e-apple-macos -o %t/client-a.o %t/client-a.s
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-macos -o %t/client-plain.o %t/client-plain.s
# RUN: %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 \
# RUN:   -dylib -install_name @rpath/libfat.dylib %t/lib-arm64.o -o %t/lib-arm64.dylib
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains -install_name @rpath/libfat.dylib \
# RUN:   %t/lib-arm64e.o -o %t/lib-arm64e.dylib
#
## A universal dylib's exact arm64e slice wins even when the arm64 slice is
## available and carries the same install name.
# RUN: llvm-lipo -create %t/lib-arm64.dylib %t/lib-arm64e.dylib -o %t/fat32-both.dylib
# RUN: llvm-lipo -create -fat64 %t/lib-arm64.dylib %t/lib-arm64e.dylib -o %t/fat64-both.dylib
# RUN: llvm-lipo -archs %t/fat64-both.dylib | FileCheck %s --check-prefix=ARCHS
# ARCHS: arm64 arm64e
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/client-e.o %t/fat32-both.dylib -o %t/exact32.dylib
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/client-e.o %t/fat64-both.dylib -o %t/exact64.dylib
# RUN: llvm-objdump --macho --chained-fixups %t/exact64.dylib | FileCheck %s --check-prefix=EXACT
# EXACT: pointer_format = 12 (DYLD_CHAINED_PTR_ARM64E_USERLAND24)
# EXACT: _only_e
#
## There is no exact slice: selecting the arm64 DYLIB is still compatible.
# RUN: llvm-lipo -create %t/lib-arm64.dylib -o %t/fat32-arm64.dylib
# RUN: llvm-lipo -create -fat64 %t/lib-arm64.dylib -o %t/fat64-arm64.dylib
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/client-a.o %t/fat32-arm64.dylib -o %t/fallback32.dylib
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/client-a.o %t/fat64-arm64.dylib -o %t/fallback64.dylib
# RUN: llvm-objdump --macho --chained-fixups %t/fallback64.dylib | FileCheck %s --check-prefix=FALLBACK
# FALLBACK: pointer_format = 12 (DYLD_CHAINED_PTR_ARM64E_USERLAND24)
# FALLBACK: _only_a
#
## Strict subtype matching applies to the binary dylib as well as to
## universal slice selection. It must not affect exact arm64e matches.
# RUN: env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/client-e.o %t/lib-arm64e.dylib -o %t/strict-thin-exact.dylib
# RUN: env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/client-e.o %t/fat64-both.dylib -o %t/strict-fat-exact.dylib
# RUN: not env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/client-a.o %t/lib-arm64.dylib -o %t/strict-thin-mismatch.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=STRICT-THIN
# STRICT-THIN: lib-arm64.dylib: dylib CPU subtype does not match target architecture arm64e (LD_DYLIB_CPU_SUBTYPES_MUST_MATCH is set)
# RUN: not env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 \
# RUN:   -dylib -u _only_e %t/lib-arm64e.dylib -o %t/strict-thin-reverse.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=STRICT-THIN-REVERSE
# STRICT-THIN-REVERSE: lib-arm64e.dylib: dylib CPU subtype does not match target architecture arm64 (LD_DYLIB_CPU_SUBTYPES_MUST_MATCH is set)
# RUN: not env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/client-a.o %t/fat32-arm64.dylib -o %t/strict-fat32-mismatch.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=STRICT-FAT
# RUN: not env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/client-a.o %t/fat64-arm64.dylib -o %t/strict-fat64-mismatch.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=STRICT-FAT
# STRICT-FAT: ignoring file because it is universal (arm64) but does not contain the arm64e architecture
#
## Ordinary arm64 remains the default target; never promote it merely because
## a FAT32/FAT64 input carries an arm64e slice. Exact arm64 wins, but an
## arm64e-only dylib may satisfy imports as ld64 permits.
# RUN: %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 \
# RUN:   -dylib -u _only_a %t/fat32-both.dylib -o %t/default32.dylib
# RUN: %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 \
# RUN:   -dylib -u _only_a %t/fat64-both.dylib -o %t/default64.dylib
# RUN: llvm-readobj --file-headers %t/default32.dylib | FileCheck %s --check-prefix=DEFAULT-ABI
# RUN: llvm-readobj --file-headers %t/default64.dylib | FileCheck %s --check-prefix=DEFAULT-ABI
# DEFAULT-ABI: CpuSubType: CPU_SUBTYPE_ARM64_ALL (0x0)
# RUN: llvm-lipo -create %t/lib-arm64e.dylib -o %t/only-e32.dylib
# RUN: llvm-lipo -create -fat64 %t/lib-arm64e.dylib -o %t/only-e64.dylib
# RUN: %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fatal_warnings %t/client-plain.o %t/only-e32.dylib -o %t/reverse32.dylib
# RUN: %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fatal_warnings %t/client-plain.o %t/only-e64.dylib -o %t/reverse64.dylib
# RUN: llvm-readobj --file-headers %t/reverse32.dylib | FileCheck %s --check-prefix=DEFAULT-ABI
# RUN: llvm-readobj --file-headers %t/reverse64.dylib | FileCheck %s --check-prefix=DEFAULT-ABI
# RUN: llvm-nm -m %t/reverse32.dylib | FileCheck %s --check-prefix=REVERSE-IMPORT
# RUN: llvm-nm -m %t/reverse64.dylib | FileCheck %s --check-prefix=REVERSE-IMPORT
# REVERSE-IMPORT: (undefined) external _only_e (from libfat)
# RUN: not env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 \
# RUN:   -dylib %t/client-plain.o %t/only-e32.dylib -o %t/strict-reverse32.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=NO-REVERSE-FALLBACK
# RUN: not env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 \
# RUN:   -dylib %t/client-plain.o %t/only-e64.dylib -o %t/strict-reverse64.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=NO-REVERSE-FALLBACK
# NO-REVERSE-FALLBACK: ignoring file because it is universal (arm64e) but does not contain the arm64 architecture
#
## An arm64e object is still not a suitable arm64 link input.
# RUN: llvm-lipo -create %t/lib-arm64e.o -o %t/only-e32.o
# RUN: llvm-lipo -create -fat64 %t/lib-arm64e.o -o %t/only-e64.o
# RUN: not %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 \
# RUN:   -dylib %t/client-plain.o %t/only-e32.o -o %t/reject-reverse32.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=NO-REVERSE-FALLBACK
# RUN: not %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 \
# RUN:   -dylib %t/client-plain.o %t/only-e64.o -o %t/reject-reverse64.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=NO-REVERSE-FALLBACK
#
## Thin or fat arm64 objects remain forbidden from satisfying arm64e symbols.
# RUN: llvm-lipo -create %t/lib-arm64.o -o %t/fat32-arm64.o
# RUN: llvm-lipo -create -fat64 %t/lib-arm64.o -o %t/fat64-arm64.o
# RUN: not %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib %t/client-a.o %t/fat32-arm64.o -o %t/reject32.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=NO-OBJECT-FALLBACK
# RUN: not %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib %t/client-a.o %t/fat64-arm64.o -o %t/reject64.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=NO-OBJECT-FALLBACK
# NO-OBJECT-FALLBACK: ignoring file because it is universal (arm64) but does not contain the arm64e architecture
#
## A universal arm64e object still links when its actual ABI is version 0.
# RUN: llvm-lipo -create %t/client-e.o -o %t/fat32-arm64e.o
# RUN: llvm-lipo -create -fat64 %t/client-e.o -o %t/fat64-arm64e.o
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/fat32-arm64e.o %t/lib-arm64e.dylib -o %t/object32.dylib
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/fat64-arm64e.o %t/lib-arm64e.dylib -o %t/object64.dylib
#
## A malformed FAT64 descriptor must fail before using its slice bytes.
# RUN: %python -c "import pathlib,sys; p=pathlib.Path(sys.argv[1]); p.write_bytes(pathlib.Path(sys.argv[2]).read_bytes()[:12])" %t/truncated.dylib %t/fat64-both.dylib
# RUN: not %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib %t/client-e.o %t/truncated.dylib -o %t/bad.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=BAD-FAT64
# BAD-FAT64: truncated or malformed fat file (fat_arch_64 structs would extend past the end of the file
#
#--- lib-arm64.s
.text
.globl _only_a
_only_a:
  ret
#
#--- lib-arm64e.s
.text
.globl _only_e
_only_e:
  ret
#
#--- client-a.s
.data
.p2align 3
.quad _only_a@AUTH(ia,24,addr)
#
#--- client-e.s
.data
.p2align 3
.quad _only_e@AUTH(ib,42)
#
#--- client-plain.s
.text
.globl _caller
_caller:
  bl _only_e
  ret
