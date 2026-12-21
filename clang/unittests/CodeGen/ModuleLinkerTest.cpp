//===- ModuleLinkerTest.cpp - Tests for shared bitcode link helpers --------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "clang/CodeGen/ModuleLinker.h"
#include "gtest/gtest.h"
#include <memory>

TEST(ModuleLinkerTest, LinkModuleOwnsModule) {
  llvm::LLVMContext Context;
  llvm::SmallVector<clang::LinkModule, 1> Modules;
  Modules.push_back(
      {std::make_unique<llvm::Module>("test", Context), true, false, 0});

  ASSERT_EQ(1u, Modules.size());
  ASSERT_NE(nullptr, Modules.front().Module);
  EXPECT_EQ("test", Modules.front().Module->getModuleIdentifier());
}
