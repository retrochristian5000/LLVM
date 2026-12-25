// Check that we can manually enable specific ptrauth features.

// Darwin's -arch spelling must preserve the arm64e ABI across both OS-triple
// spellings used by the native bootstrap.
// RUN: %clang -target arm64-apple-darwin27.2.0 -arch arm64e -c %s -### 2>&1 | FileCheck %s --check-prefix=ARCH-E
// RUN: %clang -target arm64-apple-macosx27.2 -arch arm64e -c %s -### 2>&1 | FileCheck %s --check-prefix=ARCH-E
// RUN: %clang -target arm64e.x1-apple-macosx27.2 -arch arm64e -c %s -### 2>&1 | FileCheck %s --check-prefix=ARCH-E
// ARCH-E: "-cc1" "-triple" "arm64e-apple-macosx27.2.0"
// ARCH-E: "-fptrauth-calls"
// RUN: %clang -target arm64e-apple-macosx27.2 -arch arm64 -c %s -### 2>&1 | FileCheck %s --check-prefix=ARCH-PLAIN
// ARCH-PLAIN: "-cc1" "-triple" "arm64-apple-macosx27.2.0"
// ARCH-PLAIN-NOT: "-fptrauth-calls"

// arm64e.x1 has a distinct PAuth_LR ABI that the Darwin driver and linker
// cannot emit yet.  A target triple must not be silently downgraded to arm64.
// RUN: not %clang -target arm64e.x1-apple-darwin27.2.0 -c %s -### 2>&1 | FileCheck %s --check-prefix=X1-TARGET
// RUN: not %clang -target arm64e.x1-apple-macosx27.2 -c %s -### 2>&1 | FileCheck %s --check-prefix=X1-TARGET
// X1-TARGET: error: the target architecture 'arm64e.x1' is not supported by the target 'arm64e.x1-apple-
// X1-TARGET-NOT: "-cc1"

// arm64e is an Apple ABI. Elsewhere the driver would mix darwinpcs code with
// the target's AAPCS64 multiarch libraries, so reject it instead.
// RUN: not %clang -target arm64e-unknown-linux-gnu -c %s -### 2>&1 | FileCheck %s --check-prefix=NON-APPLE
// RUN: not %clang -target arm64e-unknown-none-elf -c %s -### 2>&1 | FileCheck %s --check-prefix=NON-APPLE
// RUN: not %clang -target arm64e-pc-windows-msvc -c %s -### 2>&1 | FileCheck %s --check-prefix=NON-APPLE
// RUN: not %clang -target arm64e-unknown-none-macho -c %s -### 2>&1 | FileCheck %s --check-prefix=NON-APPLE
// NON-APPLE: error: the target architecture 'arm64e' is not supported by the target 'arm64e-
// NON-APPLE-NOT: "-cc1"
// RUN: %clang -target arm64e-apple-none-macho -c %s -### 2>&1 | FileCheck %s --check-prefix=APPLE-OK
// APPLE-OK: "-cc1"{{.*}} "-triple" "arm64e-apple-none-macho"
// APPLE-OK-SAME: "-target-cpu" "apple-a12"
// APPLE-OK-SAME: "-target-feature" "+v8.3a"
// APPLE-OK-SAME: "-target-feature" "+pauth"
// APPLE-OK-NOT: error:
// A deliberate newer CPU remains available for bare-metal Mach-O.
// RUN: %clang -target arm64e-apple-none-macho -mcpu=apple-a18-pro -c %s -### 2>&1 | FileCheck %s --check-prefix=APPLE-PRO
// APPLE-PRO: "-cc1"{{.*}} "-triple" "arm64e-apple-none-macho"
// APPLE-PRO-SAME: "-target-cpu" "apple-a18-pro"
// APPLE-PRO-SAME: "-target-feature" "+v9.2a"
// APPLE-PRO-SAME: "-target-feature" "+pauth"
// RUN: not %clang -target arm64e-apple-none-macho -mcpu=apple-a7 -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-CPU

// An explicit unsupported Mach-O -arch name must also remain an error.
// RUN: not %clang -target arm64-apple-macosx27.2 -arch arm64e.x1 -c %s -### 2>&1 | FileCheck %s --check-prefix=X1-ARCH
// X1-ARCH: error: invalid arch name '-arch arm64e.x1'

// RUN: %clang -target arm64-apple-darwin -c %s -### 2>&1 | FileCheck %s --check-prefix NONE
// NONE: "-cc1"

// NONE-NOT: "-fptrauth-calls"
// NONE-NOT: "-fptrauth-returns"
// NONE-NOT: "-fptrauth-intrinsics"
// NONE-NOT: "-fptrauth-indirect-gotos"
// NONE-NOT: "-fptrauth-auth-traps"
// NONE-NOT: "-fptrauth-vtable-pointer-address-discrimination"
// NONE-NOT: "-fptrauth-vtable-pointer-type-discrimination"
// NONE-NOT: "-fptrauth-objc-isa"
// NONE-NOT: "-fptrauth-objc-class-ro"
// NONE-NOT: "-fptrauth-objc-interface-sel"

// Final catch all if any new flags are added
// NONE-NOT: "-fptrauth"

// RUN: %clang -target arm64-apple-darwin -fptrauth-calls -c %s -### 2>&1 | FileCheck %s --check-prefix CALL
// CALL: "-cc1"{{.*}} {{.*}} "-fptrauth-calls"

// RUN: %clang -target arm64-apple-darwin -fptrauth-intrinsics -c %s -### 2>&1 | FileCheck %s --check-prefix INTRIN
// INTRIN: "-cc1"{{.*}} {{.*}} "-fptrauth-intrinsics"

// RUN: %clang -target arm64-apple-darwin -fptrauth-returns -c %s -### 2>&1 | FileCheck %s --check-prefix RETURN
// RETURN: "-cc1"{{.*}} {{.*}} "-fptrauth-returns"

// RUN: %clang -target arm64-apple-darwin -fptrauth-indirect-gotos -c %s -### 2>&1 | FileCheck %s --check-prefix INDGOTO
// INDGOTO: "-cc1"{{.*}} {{.*}} "-fptrauth-indirect-gotos"

// RUN: %clang -target arm64-apple-darwin -fptrauth-auth-traps -c %s -### 2>&1 | FileCheck %s --check-prefix TRAPS
// TRAPS: "-cc1"{{.*}} {{.*}} "-fptrauth-auth-traps"

// Check the arm64e defaults.

// RUN: %clang -target arm64e-apple-ios -c %s -### 2>&1 | FileCheck %s --check-prefix DEFAULT
// RUN: %clang -target arm64e-apple-macos -c %s -### 2>&1 | FileCheck %s --check-prefix DEFAULTMAC
// RUN: %if system-darwin && target={{.*}}-{{darwin|macos}}{{.*}} %{ %clang -target arm64e-apple-macos -c %s -### 2>&1 | FileCheck %s --check-prefix DEFAULTARCH %}
// RUN: %clang -mkernel -target arm64e-apple-ios -c %s -### 2>&1 | FileCheck %s --check-prefix DEFAULT
// RUN: %clang -fapple-kext -target arm64e-apple-ios -c %s -### 2>&1 | FileCheck %s --check-prefix DEFAULT
// DEFAULT: "-fptrauth-calls" "-fptrauth-returns" "-fptrauth-intrinsics" "-fptrauth-indirect-gotos" "-fptrauth-auth-traps" "-fptrauth-vtable-pointer-address-discrimination" "-fptrauth-vtable-pointer-type-discrimination" "-fptrauth-objc-isa" "-fptrauth-objc-class-ro" "-fptrauth-objc-interface-sel" {{.*}}"-target-cpu" "apple-a12"{{.*}}
// DEFAULTMAC: "-fptrauth-calls" "-fptrauth-returns" "-fptrauth-intrinsics" "-fptrauth-indirect-gotos" "-fptrauth-auth-traps" "-fptrauth-vtable-pointer-address-discrimination" "-fptrauth-vtable-pointer-type-discrimination" "-fptrauth-objc-isa" "-fptrauth-objc-class-ro" "-fptrauth-objc-interface-sel" {{.*}}"-target-cpu" "apple-m1"{{.*}}
// DEFAULTARCH: "-fptrauth-calls" "-fptrauth-returns" "-fptrauth-intrinsics" "-fptrauth-indirect-gotos" "-fptrauth-auth-traps" "-fptrauth-vtable-pointer-address-discrimination" "-fptrauth-vtable-pointer-type-discrimination" "-fptrauth-objc-isa" "-fptrauth-objc-class-ro" "-fptrauth-objc-interface-sel"

// RUN: %clang -target arm64e-apple-none-macho -c %s -### 2>&1 | FileCheck %s --check-prefix DEFAULT-MACHO
// DEFAULT-MACHO: "-fptrauth-calls" "-fptrauth-returns" "-fptrauth-intrinsics" "-fptrauth-indirect-gotos" "-fptrauth-auth-traps" "-fptrauth-vtable-pointer-address-discrimination" "-fptrauth-vtable-pointer-type-discrimination" "-fptrauth-objc-isa" "-fptrauth-objc-class-ro" "-fptrauth-objc-interface-sel" {{.*}}"-target-cpu" "apple-a12"{{.*}}


// RUN: %clang -target arm64e-apple-ios -fno-ptrauth-calls -c %s -### 2>&1 | FileCheck %s --check-prefix DEFAULT-NOCALL
// DEFAULT-NOCALL-NOT: "-fptrauth-calls"
// DEFAULT-NOCALL: "-fptrauth-returns" "-fptrauth-intrinsics" "-fptrauth-indirect-gotos" "-fptrauth-auth-traps" "-fptrauth-vtable-pointer-address-discrimination" "-fptrauth-vtable-pointer-type-discrimination" "-fptrauth-objc-isa" "-fptrauth-objc-class-ro" "-fptrauth-objc-interface-sel" {{.*}}"-target-cpu" "apple-a12"


// RUN: %clang -target arm64e-apple-ios -fno-ptrauth-returns -c %s -### 2>&1 | FileCheck %s --check-prefix NORET

// NORET-NOT: "-fptrauth-returns"
// NORET: "-fptrauth-calls" "-fptrauth-intrinsics" "-fptrauth-indirect-gotos" "-fptrauth-auth-traps" "-fptrauth-vtable-pointer-address-discrimination" "-fptrauth-vtable-pointer-type-discrimination" "-fptrauth-objc-isa" "-fptrauth-objc-class-ro" "-fptrauth-objc-interface-sel" {{.*}}"-target-cpu" "apple-a12"

// RUN: %clang -target arm64e-apple-ios -fno-ptrauth-intrinsics -c %s -### 2>&1 | FileCheck %s --check-prefix NOINTRIN

// NOINTRIN-NOT: "-fptrauth-intrinsics"
// NOINTRIN: "-fptrauth-calls" "-fptrauth-returns" "-fptrauth-indirect-gotos" "-fptrauth-auth-traps" "-fptrauth-vtable-pointer-address-discrimination" "-fptrauth-vtable-pointer-type-discrimination" "-fptrauth-objc-isa" "-fptrauth-objc-class-ro" "-fptrauth-objc-interface-sel" {{.*}}"-target-cpu" "apple-a12"


// RUN: %clang -target arm64e-apple-ios -fno-ptrauth-auth-traps -c %s -### 2>&1 | FileCheck %s --check-prefix NOTRAP
// NOTRAP: "-fptrauth-calls" "-fptrauth-returns" "-fptrauth-intrinsics" "-fptrauth-indirect-gotos" "-fptrauth-vtable-pointer-address-discrimination" "-fptrauth-vtable-pointer-type-discrimination" "-fptrauth-objc-isa" "-fptrauth-objc-class-ro" "-fptrauth-objc-interface-sel" {{.*}}"-target-cpu" "apple-a12"


// Check the CPU defaults and overrides.

// RUN: %clang -target arm64e-apple-ios -c %s -### 2>&1 | FileCheck %s --check-prefix APPLE-A12
// RUN: %clang -target arm64e-apple-ios -mcpu=apple-a13 -c %s -### 2>&1 | FileCheck %s --check-prefix APPLE-A13
// APPLE-A12: "-cc1"{{.*}} "-target-cpu" "apple-a12"
// APPLE-A13: "-cc1"{{.*}} "-target-cpu" "apple-a13"

// The arm64e ABI requires Armv8.3-A pointer authentication.  Explicit target
// selectors must not weaken the instruction set below the ABI floor.
//
// RUN: not %clang -target arm64e-apple-ios -mcpu=apple-a7 -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-CPU
// RUN: not %clang -target arm64e-apple-ios -march=armv8-a -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-ARCH
// RUN: not %clang -target arm64e-apple-ios -march=armv8.3-a+nopauth -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-NOPAUTH
// RUN: %clang -target arm64e-apple-ios -march=armv8.3-a -c %s -### 2>&1 | FileCheck %s --check-prefix=GOOD-ARCH
// A newer -mcpu must not silently rescue an incompatible -march ABI floor.
// RUN: not %clang -target arm64e-apple-macos -mcpu=apple-m4 -march=armv8-a -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-ARCH
// An ISA-compatible -march and independent tune choice are valid on arm64e.
// RUN: %clang -target arm64e-apple-macos -march=armv8.3-a -mtune=apple-m4 -c %s -### 2>&1 | FileCheck %s --check-prefix=GOOD-ARCH
// RUN: %clang -target arm64e-apple-ios -mcpu=apple-a18 -c %s -### 2>&1 | FileCheck %s --check-prefix=GOOD-A18
//
// BAD-CPU: error: unsupported argument 'apple-a7' to option '-mcpu='
// BAD-ARCH: error: unsupported argument 'armv8-a' to option '-march='
// BAD-NOPAUTH: error: unsupported argument 'armv8.3-a+nopauth' to option '-march='
// GOOD-ARCH: "-cc1"
// GOOD-ARCH-NOT: error:
// GOOD-A18: "-cc1"{{.*}} "-target-cpu" "apple-a18"
// GOOD-A18-NOT: error:

// arm64e must use the Darwin procedure-call ABI.  Mixing the arm64e ptrauth
// defaults with AAPCS would create incompatible C calling conventions.
//
// RUN: not %clang -target arm64e-apple-ios -mabi=aapcs -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-ABI
// RUN: %clang -target arm64e-apple-ios -mabi=darwinpcs -c %s -### 2>&1 | FileCheck %s --check-prefix=GOOD-ABI
// RUN: %clang -target arm64e-apple-none-macho -c %s -### 2>&1 | FileCheck %s --check-prefix=GOOD-ABI
// RUN: %clang -target arm64e-apple-none-macho -mabi=darwinpcs -c %s -### 2>&1 | FileCheck %s --check-prefix=GOOD-ABI
// RUN: not %clang -target arm64e-apple-none-macho -mabi=aapcs -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-ABI
// RUN: not %clang -target arm64-apple-darwin27.2.0 -mabi=aapcs -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-DARWIN-ABI
// RUN: not %clang -target arm64-apple-macosx27.2 -mabi=aapcs -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-DARWIN-ABI
// RUN: not %clang -target arm64-apple-macosx27.2 -mabi=aapcs-soft -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-DARWIN-ABI
// RUN: not %clang -target arm64-apple-macosx27.2 -arch arm64e -mabi=aapcs -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-ABI
// RUN: not %clang -target arm64e-apple-macosx27.2 -arch arm64 -mabi=aapcs -c %s -### 2>&1 | FileCheck %s --check-prefix=BAD-DARWIN-ABI
// RUN: %clang -target arm64-apple-darwin27.2.0 -mabi=darwinpcs -c %s -### 2>&1 | FileCheck %s --check-prefix=GOOD-ABI
// RUN: %clang -target arm64-apple-none-macho -mabi=aapcs -c %s -### 2>&1 | FileCheck %s --check-prefix=GOOD-AAPCS
// RUN: %clang -target aarch64-unknown-linux-gnu -mabi=aapcs -c %s -### 2>&1 | FileCheck %s --check-prefix=GOOD-AAPCS
//
// BAD-ABI: error: unsupported argument 'aapcs' to option '-mabi=' for target '{{.*arm64e.*}}'
// BAD-DARWIN-ABI: error: unsupported argument '{{aapcs(-soft)?}}' to option '-mabi=' for target '{{.*}}'
// GOOD-ABI: "-cc1"{{.*}} "-target-abi" "darwinpcs"
// GOOD-ABI-NOT: error:
// GOOD-AAPCS: "-cc1"{{.*}} "-target-abi" "aapcs"
// GOOD-AAPCS-NOT: error:
