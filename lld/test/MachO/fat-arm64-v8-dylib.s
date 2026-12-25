# REQUIRES: aarch64
# UNSUPPORTED: system-windows
#
## Thin ARM64_V8 dylibs are already compatible with arm64 and arm64e.
## The FAT32/FAT64 wrapper must not reject them. Mimic a versioned
## Homebrew-style dylib with an unversioned library-search symlink.
# RUN: rm -rf %t; split-file %s %t
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-macos -o %t/generic.o %t/generic.s
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-macos -o %t/v8.o %t/v8.s
# RUN: llvm-mc -filetype=obj -triple=arm64e-apple-macos -o %t/auth.o %t/auth.s
# RUN: llvm-mc -filetype=obj -triple=arm64e-apple-macos -o %t/client.o %t/client.s
# RUN: %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 -dylib -install_name @rpath/libiconv.2.dylib %t/generic.o -o %t/generic.dylib
# RUN: %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 -dylib -install_name @rpath/libiconv.2.dylib %t/v8.o -o %t/v8.dylib
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib -fixup_chains -install_name @rpath/libiconv.2.dylib %t/auth.o -o %t/auth.dylib
# RUN: %python %t/make-fat.py %t
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib -fixup_chains %t/client.o %t/v8.dylib -o %t/thin.dylib
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib -fixup_chains %t/client.o -L %t/brew32/lib -liconv -o %t/fat32.dylib
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib -fixup_chains %t/client.o -L %t/brew64/lib -liconv -o %t/fat64.dylib
# RUN: llvm-objdump --macho --chained-fixups %t/fat32.dylib | FileCheck %s --check-prefix=AUTH
# RUN: llvm-objdump --macho --chained-fixups %t/fat64.dylib | FileCheck %s --check-prefix=AUTH
# AUTH: pointer_format = 12 (DYLD_CHAINED_PTR_ARM64E_USERLAND24)
# AUTH: _whp_iconv_v8
# RUN: %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 -dylib -u _whp_iconv_v8 -L %t/brew32/lib -liconv -o %t/plain.dylib
# RUN: llvm-readobj --file-headers %t/plain.dylib | FileCheck %s --check-prefix=PLAIN
# PLAIN: CpuSubType: CPU_SUBTYPE_ARM64_ALL (0x0)
#
## Stable preference regardless of slice order: generic ARM64 for an
## ARM64e consumer if no exact slice exists, V8 for a plain ARM64 consumer
## if there is no exact slice, and exact ARM64e when it exists.
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib -fixup_chains -u _generic %t/generic-first.dylib -o %t/generic-first-out.dylib
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib -fixup_chains -u _generic %t/generic-last.dylib -o %t/generic-last-out.dylib
# RUN: %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 -dylib -u _whp_iconv_v8 %t/v8-first.dylib -o %t/v8-first-out.dylib
# RUN: %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 -dylib -u _whp_iconv_v8 %t/v8-last.dylib -o %t/v8-last-out.dylib
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib -fixup_chains -u _auth %t/v8-first.dylib -o %t/exact.dylib
#
## No static object or forged subtype fallback, and explicit strict mode
## still rejects even a compatible V8-only shared library.
# RUN: not %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib %t/client.o %t/v8-fat.o -o %t/bad-object.dylib 2>&1 | FileCheck %s --check-prefix=REJECT
# RUN: not %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib %t/client.o %t/forged.dylib -o %t/bad-spoof.dylib 2>&1 | FileCheck %s --check-prefix=REJECT
# RUN: not env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 -dylib %t/client.o -L %t/brew64/lib -liconv -o %t/strict.dylib 2>&1 | FileCheck %s --check-prefix=REJECT
# REJECT: does not contain the arm64e architecture

#--- generic.s
.text
.globl _generic
_generic:
  ret
#--- v8.s
.text
.globl _whp_iconv_v8
_whp_iconv_v8:
  ret
#--- auth.s
.text
.globl _auth
_auth:
  ret
#--- client.s
.text
.globl _client
_client:
  bl _whp_iconv_v8
  ret
.data
.p2align 3
.quad _whp_iconv_v8@AUTH(ia,42,addr)

#--- make-fat.py
import pathlib
import struct
import sys

root = pathlib.Path(sys.argv[1])
# The assembler emits ARM64_ALL. V8 has the same ABI for this basic code.
# Change only the subtype in the Mach-O headers; no instructions are altered.
for name in ("v8.dylib", "v8.o"):
    path = root / name
    image = bytearray(path.read_bytes())
    assert struct.unpack_from("<III", image) == (0xfeedfacf, 0x0100000c, 0)
    struct.pack_into("<I", image, 8, 1)  # CPU_SUBTYPE_ARM64_V8
    path.write_bytes(image)


def fat(output, names, wide=False, forged=False):
    image = bytearray(struct.pack(">II", 0xcafebabf if wide else 0xcafebabe, len(names)))
    offset = 0x4000
    payloads = []
    for name in names:
        data = (root / name).read_bytes()
        cpu, subtype = struct.unpack_from("<II", data, 4)
        if forged:
            subtype = 1
        fields = (cpu, subtype, offset, len(data), 14)
        image += (struct.pack(">IIQQII", *fields, 0) if wide
                  else struct.pack(">IIIII", *fields))
        payloads.append((offset, data))
        offset = (offset + len(data) + 0x3fff) & ~0x3fff
    for offset, data in payloads:
        image += bytes(offset - len(image))
        image += data
    output.write_bytes(image)


for wide in (False, True):
    lib = root / ("brew64" if wide else "brew32") / "lib"
    lib.mkdir(parents=True)
    fat(lib / "libiconv.2.dylib", ["v8.dylib"], wide)
    (lib / "libiconv.dylib").symlink_to("libiconv.2.dylib")
fat(root / "generic-first.dylib", ["generic.dylib", "v8.dylib"])
fat(root / "generic-last.dylib", ["v8.dylib", "generic.dylib"], True)
fat(root / "v8-first.dylib", ["v8.dylib", "auth.dylib"])
fat(root / "v8-last.dylib", ["auth.dylib", "v8.dylib"], True)
fat(root / "v8-fat.o", ["v8.o"])
fat(root / "forged.dylib", ["auth.dylib"], forged=True)
