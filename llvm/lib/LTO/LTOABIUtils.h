//===- LTOABIUtils.h - LTO input ABI checks ----------------------*- C++ -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#ifndef LLVM_LIB_LTO_LTOABIUTILS_H
#define LLVM_LIB_LTO_LTOABIUTILS_H

#include "llvm/TargetParser/Triple.h"

namespace llvm::lto {

// Ordinary arm64, arm64e and arm64e.x1 have distinct pointer-authentication
// ABIs. This is a Mach-O property, not a Darwin OS property: bare Apple
// Mach-O modules can use the same subtypes without a Darwin OS in the triple.
inline bool hasIncompatibleArm64MachOABI(const Triple &LHS, const Triple &RHS) {
  return LHS.getArch() == Triple::aarch64 &&
         RHS.getArch() == Triple::aarch64 &&
         LHS.isOSBinFormatMachO() && RHS.isOSBinFormatMachO() &&
         LHS.getSubArch() != RHS.getSubArch() &&
         (LHS.isArm64e() || LHS.isArm64e_x1() || RHS.isArm64e() ||
          RHS.isArm64e_x1());
}

} // namespace llvm::lto

#endif
