// Check that Darwin Clang sends linker concurrency options to Mach-O LLD,
// not to LLVM's internal -mllvm command-line parser.
//
// RUN: %clang -target arm64-apple-macos13.0 -fuse-ld=lld -flto=thin -flto-jobs=2 -### %s -o %t 2>&1 | FileCheck %s --check-prefix=LLD-LTO
// LLD-LTO: "--threads=2"
// LLD-LTO-NOT: "-threads=2"
//
// RUN: %clang -target arm64-apple-macos13.0 -fuse-ld= -flto=thin -flto-jobs=2 -### %s -o %t 2>&1 | FileCheck %s --check-prefix=APPLE-LTO
// APPLE-LTO: "-mllvm" "-threads=2"
//
// RUN: %clang -target arm64-apple-macos13.0 -fuse-ld=lld -threads -### %s -o %t 2>&1 | FileCheck %s --check-prefix=BARE
// RUN: %clang -target arm64-apple-macos13.0 -fuse-ld=lld --threads -### %s -o %t 2>&1 | FileCheck %s --check-prefix=BARE
// BARE: "--threads"
//
// RUN: %clang -target arm64-apple-macos13.0 -fuse-ld=lld -threads=3 -### %s -o %t 2>&1 | FileCheck %s --check-prefix=VALUE
// RUN: %clang -target arm64-apple-macos13.0 -fuse-ld=lld --threads=3 -### %s -o %t 2>&1 | FileCheck %s --check-prefix=VALUE
// VALUE: "--threads=3"
//
// RUN: %clang -target arm64-apple-macos13.0 -fuse-ld=lld -flto=thin -flto-jobs=2 -threads=3 -### %s -o %t 2>&1 | FileCheck %s --check-prefix=OVERRIDE
// OVERRIDE: "--threads=2"
// OVERRIDE: "--threads=3"
//
// RUN: not %clang -target arm64-apple-macos13.0 -fuse-ld= -threads=2 -### %s -o %t 2>&1 | FileCheck %s --check-prefix=APPLE-DISALLOW
// APPLE-DISALLOW: unsupported option '-threads=2'
//
// RUN: %clang -target arm64-apple-macos13.0 -fuse-ld=lld -c %s -o %t.o
// A selected canonical linker path must also identify its flavor; otherwise
// Clang forwards ld64-only options and rejects LLD-only driver options.
// RUN: %clang -target arm64e-apple-macos13.0 --ld-path=%S/Inputs/lld/ld64.lld -flto=thin -flto-jobs=2 -threads=3 -### %s -o %t 2>&1 | FileCheck %s --check-prefix=PATH-LLD
// RUN: %clang -target arm64e-apple-macos13.0 -B%S/Inputs/lld --ld-path=ld64.lld -flto=thin -flto-jobs=2 -threads=3 -### %s -o %t 2>&1 | FileCheck %s --check-prefix=PATH-LLD
// RUN: %clang -target arm64e-apple-macos13.0 -fuse-ld=%S/Inputs/lld/ld64.lld -flto=thin -flto-jobs=2 -threads=3 -### %s -o %t 2>&1 | FileCheck %s --check-prefix=PATH-LLD
// PATH-LLD: "{{.*}}ld64.lld"
// PATH-LLD-NOT: "-threads=2"
// PATH-LLD-SAME: "--threads=2"
// PATH-LLD-SAME: "--threads=3"
// PATH-LLD-NOT: "-threads=2"
//
// An arbitrary wrapper needs an explicit flavor, while an explicit system
// linker path must not receive the Mach-O LLD spelling.
// RUN: %clang -target arm64e-apple-macos13.0 --ld-path=%S/Inputs/fake_ld/ld -flto=thin -flto-jobs=2 -### %s -o %t 2>&1 | FileCheck %s --check-prefix=PATH-SYSTEM
// PATH-SYSTEM: "{{.*}}fake_ld{{[/\\\\]}}ld"
// PATH-SYSTEM-SAME: "-mllvm" "-threads=2"
// PATH-SYSTEM-NOT: "--threads=2"
// RUN: %clang -target arm64e-apple-macos13.0 --ld-path=%S/Inputs/fake_ld/ld -fuse-ld=lld -flto=thin -flto-jobs=2 -threads=3 -### %s -o %t 2>&1 | FileCheck %s --check-prefix=OVERRIDE
int threads_driver_probe(void) { return 0; }
