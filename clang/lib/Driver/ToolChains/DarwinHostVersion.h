//===-- DarwinHostVersion.h - Native macOS product version ------*- C -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#ifndef LLVM_CLANG_LIB_DRIVER_TOOLCHAINS_DARWINHOSTVERSION_H
#define LLVM_CLANG_LIB_DRIVER_TOOLCHAINS_DARWINHOSTVERSION_H

#ifdef __cplusplus
extern "C" {
#endif

/* Return 1 on success, 0 on failure. Outputs must be distinct and writable;
 * no output is changed on failure. No Objective-C objects cross this ABI. */
int clang_darwin_host_version(unsigned *Major, unsigned *Minor,
                              unsigned *Patch);

#ifdef __cplusplus
}
#endif

#endif
