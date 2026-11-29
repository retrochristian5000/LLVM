//===-- EarlyOptions.h - Early driver option scanning ------------*- C -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#ifndef LLVM_CLANG_TOOLS_DRIVER_EARLYOPTIONS_H
#define LLVM_CLANG_TOOLS_DRIVER_EARLYOPTIONS_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Return 1 for Enable, 0 for Disable, or DefaultValue if neither appears.
 * Args contains ArgCount borrowed, NUL-terminated strings or null markers.
 * The last exact match wins. No allocation or mutation is performed. */
int clang_driver_last_flag(size_t ArgCount, const char *const *Args,
                           const char *Enable, const char *Disable,
                           int DefaultValue);

#ifdef __cplusplus
}
#endif

#endif
