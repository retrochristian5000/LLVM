//===-- DarwinHostVersion.m - Native macOS product version ----------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "DarwinHostVersion.h"
#import <Foundation/Foundation.h>
#import <TargetConditionals.h>

#if !TARGET_OS_OSX
#error This bridge is only for native macOS binaries.
#endif

int clang_darwin_host_version(unsigned *Major, unsigned *Minor,
                              unsigned *Patch) {
  if (!Major || !Minor || !Patch)
    return 0;

  unsigned HostMajor, HostMinor, HostPatch;
  @try {
    @autoreleasepool {
      if (@available(macOS 10.10, *)) {
        NSProcessInfo *Info = [NSProcessInfo processInfo];
        if (!Info)
          return 0;
        NSOperatingSystemVersion V = Info.operatingSystemVersion;
        // Reject compatibility-mode 10.16 and values outside the driver's
        // deployment-version range. The caller will use its existing fallback.
        if (V.majorVersion < 10 || V.majorVersion >= 1000 ||
            V.minorVersion < 0 || V.minorVersion >= 100 ||
            V.patchVersion < 0 || V.patchVersion >= 100 ||
            (V.majorVersion == 10 && V.minorVersion == 16))
          return 0;
        HostMajor = (unsigned)V.majorVersion;
        HostMinor = (unsigned)V.minorVersion;
        HostPatch = (unsigned)V.patchVersion;
      } else {
        return 0;
      }
    }
  } @catch (NSException *Exception) {
    (void)Exception;
    return 0;
  }

  *Major = HostMajor;
  *Minor = HostMinor;
  *Patch = HostPatch;
  return 1;
}
