// UNSUPPORTED: system-windows
// RUN: rm -rf %t && mkdir -p %t/tools %t/sysroot/bin
// RUN: touch %t/tools/arm64-apple-darwin-whp-tool %t/tools/arm64e-apple-darwin-whp-tool
// RUN: touch %t/tools/x86_64-linux-gnu-whp-tool %t/tools/i386-unknown-linux-gnu-whp-tool
// RUN: touch %t/sysroot/bin/whp-tool
// RUN: chmod +x %t/tools/* %t/sysroot/bin/whp-tool
// RUN: env PATH=%t/tools %clang --no-default-config --no-xcselect -target arm64-apple-darwin -arch arm64e -print-prog-name=whp-tool | FileCheck %s --check-prefix=ARM64E
// RUN: env PATH=%t/tools %clang --no-default-config -target x86_64-linux-gnu -print-prog-name=whp-tool | FileCheck %s --check-prefix=RAW
// RUN: env PATH=%t/tools %clang --no-default-config -target x86_64-linux-gnu -m32 -print-prog-name=whp-tool | FileCheck %s --check-prefix=I386
// RUN: %clang --no-default-config -target arm64-unknown-linux-gnu --sysroot=%t/sysroot -B=/bin -print-prog-name=whp-tool | FileCheck %s --check-prefix=SYSROOT
// ARM64E: tools/arm64e-apple-darwin-whp-tool
// RAW: tools/x86_64-linux-gnu-whp-tool
// I386: tools/i386-unknown-linux-gnu-whp-tool
// SYSROOT: sysroot/bin/whp-tool
