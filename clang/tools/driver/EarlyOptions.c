//===-- EarlyOptions.c - Early driver option scanning ---------------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "EarlyOptions.h"
#include <string.h>

int clang_driver_last_flag(size_t ArgCount, const char *const *Args,
                           const char *Enable, const char *Disable,
                           int DefaultValue) {
  while (ArgCount != 0) {
    const char *Arg = Args[--ArgCount];
    if (Arg == NULL)
      continue;
    if (strcmp(Arg, Enable) == 0)
      return 1;
    if (strcmp(Arg, Disable) == 0)
      return 0;
  }
  return DefaultValue;
}
