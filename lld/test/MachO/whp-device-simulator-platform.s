# REQUIRES: aarch64
## ARM64 device and simulator objects use the same CPU family, but an
## explicit LC_BUILD_VERSION names a different execution platform.
# RUN: rm -rf %t; mkdir %t
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-ios15.0 %s -o %t/device.o
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-ios15.0-simulator %s -o %t/simulator.o
# RUN: llvm-mc -filetype=obj -triple=arm64-apple-ios10.0 %s -o %t/legacy-arm.o
# RUN: %no-arg-lld -arch arm64 -platform_version ios 15.0 15.0 -dylib %t/device.o -o %t/device.dylib
# RUN: %no-arg-lld -arch arm64 -platform_version ios-simulator 15.0 15.0 -dylib %t/simulator.o -o %t/simulator.dylib
# RUN: not %no-arg-lld -arch arm64 -platform_version ios-simulator 15.0 15.0 -dylib %t/device.o -o %t/bad.dylib 2>&1 | FileCheck %s --check-prefix=DEVICE
# RUN: not %no-arg-lld -arch arm64 -platform_version ios 15.0 15.0 -dylib %t/simulator.o -o %t/bad.dylib 2>&1 | FileCheck %s --check-prefix=SIMULATOR
# RUN: not %no-arg-lld -arch arm64 -platform_version ios-simulator 15.0 15.0 -dylib %t/device.dylib -o %t/bad.dylib 2>&1 | FileCheck %s --check-prefix=DEVICE-DYLIB
# RUN: not %no-arg-lld -arch arm64 -platform_version ios 15.0 15.0 -dylib %t/simulator.dylib -o %t/bad.dylib 2>&1 | FileCheck %s --check-prefix=SIM-DYLIB
# RUN: %no-arg-lld -arch arm64 -platform_version ios 15.0 15.0 -dylib %t/legacy-arm.o -o %t/legacy-device.dylib
# RUN: not %no-arg-lld -arch arm64 -platform_version ios-simulator 15.0 15.0 -dylib %t/legacy-arm.o -o %t/bad.dylib 2>&1 | FileCheck %s --check-prefix=LEGACY-ARM
# LEGACY-ARM: legacy-arm.o has platform iOS, which is different from target platform iOS Simulator
# DEVICE: device.o has platform iOS, which is different from target platform iOS Simulator
# SIMULATOR: simulator.o has platform iOS Simulator, which is different from target platform iOS
# DEVICE-DYLIB: device.dylib has platform iOS, which is different from target platform iOS Simulator
# SIM-DYLIB: simulator.dylib has platform iOS Simulator, which is different from target platform iOS

.globl _entry
_entry:
  ret
