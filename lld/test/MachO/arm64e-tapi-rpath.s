# REQUIRES: aarch64
# UNSUPPORTED: system-windows
#
## An arm64-only stub can satisfy arm64e imports, including symbols found
## through its run paths. The output must still be pointer-authenticated.
# RUN: rm -rf %t; split-file %s %t
# RUN: llvm-mc -filetype=obj -triple=arm64e-apple-macos -o %t/client.o %t/client.s
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/client.o %t/umbrella.tbd -o %t/compatible.dylib
# RUN: llvm-objdump --macho --chained-fixups %t/compatible.dylib | FileCheck %s --check-prefix=IMPORT
# IMPORT: pointer_format = 12 (DYLD_CHAINED_PTR_ARM64E_USERLAND24)
# IMPORT: _whp_reexported_iconv
#
## An exact slice must continue to use its own run paths, even if a
## compatible arm64 sibling appears first.
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains %t/client.o %t/mixed-umbrella.tbd -o %t/exact.dylib
# RUN: llvm-objdump --macho --chained-fixups %t/exact.dylib | FileCheck %s --check-prefix=IMPORT
#
## Exact matching is opt-in, not the default. In strict mode a mixed stub
## must not import a symbol exported only by its arm64 slice.
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -fixup_chains -u _arm_only %t/mixed-symbols.tbd -o %t/relaxed.dylib
# RUN: env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64e \
# RUN:   -platform_version macos 13.0 13.0 -dylib -fixup_chains \
# RUN:   -u _auth_only %t/mixed-symbols.tbd -o %t/strict-exact.dylib
# RUN: not env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64e \
# RUN:   -platform_version macos 13.0 13.0 -dylib -fixup_chains \
# RUN:   -u _arm_only %t/mixed-symbols.tbd -o %t/strict-mismatch.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=STRICT
# STRICT: undefined symbol: _arm_only
#
## Library-level compatibility must not authorize symbols from another
## platform. Keep compatible ARM64 exports on the same platform and
## reject an iOS-only symbol even if it has the exact ARM64e architecture.
# RUN: %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -u _mac_arm64 -u _mac_arm64e %t/platform-symbols.tbd -o %t/mac.dylib
# RUN: not %no-arg-lld -arch arm64e -platform_version macos 13.0 13.0 \
# RUN:   -dylib -u _ios_arm64 -u _ios_arm64e %t/platform-symbols.tbd -o %t/bad-mac.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=IOS-ONLY
# RUN: not env LD_DYLIB_CPU_SUBTYPES_MUST_MATCH=1 %no-arg-lld -arch arm64e \
# RUN:   -platform_version macos 13.0 13.0 -dylib -u _ios_arm64e \
# RUN:   %t/platform-symbols.tbd -o %t/strict-ios.dylib 2>&1 | FileCheck %s --check-prefix=IOS-EXACT
# RUN: %no-arg-lld -arch arm64e -platform_version ios 15.0 15.0 \
# RUN:   -dylib -u _ios_arm64 -u _ios_arm64e %t/platform-symbols.tbd -o %t/ios.dylib
# RUN: not %no-arg-lld -arch arm64e -platform_version ios 15.0 15.0 \
# RUN:   -dylib -u _mac_arm64 -u _mac_arm64e %t/platform-symbols.tbd -o %t/bad-ios.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=MAC-ONLY
# RUN: not %no-arg-lld -arch arm64 -platform_version macos 13.0 13.0 \
# RUN:   -dylib -u _ios_arm64 %t/platform-symbols.tbd -o %t/bad-arm64.dylib 2>&1 \
# RUN:   | FileCheck %s --check-prefix=IOS-PLAIN
# IOS-ONLY-DAG: undefined symbol: _ios_arm64
# IOS-ONLY-DAG: undefined symbol: _ios_arm64e
# IOS-EXACT: undefined symbol: _ios_arm64e
# MAC-ONLY-DAG: undefined symbol: _mac_arm64
# MAC-ONLY-DAG: undefined symbol: _mac_arm64e
# IOS-PLAIN: undefined symbol: _ios_arm64
#
#--- client.s
.text
.globl _caller
_caller:
  bl _whp_reexported_iconv
  ret
.data
.p2align 3
.quad _whp_reexported_iconv@AUTH(ia,42,addr)

#--- umbrella.tbd
{
  "tapi_tbd_version": 5,
  "main_library": {
    "target_info": [{"target": "arm64-macos"}, {"target": "arm64-ios"}],
    "install_names": [{"name": "@rpath/libwhp_umbrella.dylib"}],
    "rpaths": [
      {"targets": ["arm64-ios"], "paths": ["@loader_path/wrong"]},
      {"targets": ["arm64-macos"], "paths": ["@loader_path/private"]}
    ],
    "reexported_libraries": [{"names": ["@rpath/libwhp_private.dylib"]}]
  }
}
#--- private/libwhp_private.tbd
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: '@rpath/libwhp_private.dylib'
exports:
  - targets: [ arm64-macos ]
    symbols: [ _whp_reexported_iconv ]
...
#--- wrong/libwhp_private.tbd
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos ]
install-name: '@rpath/libwhp_private.dylib'
exports:
  - targets: [ arm64-macos ]
    symbols: [ _wrong ]
...
#--- mixed-umbrella.tbd
{
  "tapi_tbd_version": 5,
  "main_library": {
    "target_info": [{"target": "arm64-macos"}, {"target": "arm64e-macos"}],
    "install_names": [{"name": "@rpath/libwhp_mixed.dylib"}],
    "rpaths": [
      {"targets": ["arm64-macos"], "paths": ["@loader_path/wrong"]},
      {"targets": ["arm64e-macos"], "paths": ["@loader_path/exact"]}
    ],
    "reexported_libraries": [{"names": ["@rpath/libwhp_private.dylib"]}]
  }
}
#--- exact/libwhp_private.tbd
--- !tapi-tbd
tbd-version: 4
targets: [ arm64e-macos ]
install-name: '@rpath/libwhp_private.dylib'
exports:
  - targets: [ arm64e-macos ]
    symbols: [ _whp_reexported_iconv ]
...
#--- mixed-symbols.tbd
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos, arm64e-macos ]
install-name: '@rpath/libwhp_mixed_symbols.dylib'
exports:
  - targets: [ arm64-macos ]
    symbols: [ _arm_only ]
  - targets: [ arm64e-macos ]
    symbols: [ _auth_only ]
...

#--- platform-symbols.tbd
--- !tapi-tbd
tbd-version: 4
targets: [ arm64-macos, arm64e-macos, arm64-ios, arm64e-ios ]
install-name: '@rpath/libplatform_symbols.dylib'
exports:
  - targets: [ arm64-macos ]
    symbols: [ _mac_arm64 ]
  - targets: [ arm64e-macos ]
    symbols: [ _mac_arm64e ]
  - targets: [ arm64-ios ]
    symbols: [ _ios_arm64 ]
  - targets: [ arm64e-ios ]
    symbols: [ _ios_arm64e ]
...
