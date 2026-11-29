//===- EarlyOptionsTest.cpp - Early driver option tests -------------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "../../tools/driver/EarlyOptions.h"
#include "gtest/gtest.h"
#include <iterator>

namespace {
TEST(EarlyOptionsTest, DefaultsAndExactMatches) {
  const char *Args[] = {nullptr, "", "-fintegrated-cc1=1",
                        "-fno-integrated-cc1-extra"};
  for (int Default : {0, 1}) {
    EXPECT_EQ(Default, clang_driver_last_flag(0, nullptr, "-fno-integrated-cc1",
                                              "-fintegrated-cc1", Default));
    EXPECT_EQ(Default, clang_driver_last_flag(std::size(Args), Args,
                                              "-fno-integrated-cc1",
                                              "-fintegrated-cc1", Default));
  }
}

TEST(EarlyOptionsTest, LastOptionWinsAcrossNullMarkers) {
  const char *Args[] = {"-fintegrated-cc1", nullptr, "-fno-integrated-cc1",
                        nullptr, "-fintegrated-cc1", nullptr};
  EXPECT_EQ(0, clang_driver_last_flag(std::size(Args), Args,
                                      "-fno-integrated-cc1", "-fintegrated-cc1",
                                      1));
  EXPECT_EQ(1, clang_driver_last_flag(4, Args, "-fno-integrated-cc1",
                                      "-fintegrated-cc1", 0));
}

TEST(EarlyOptionsTest, PrefixOptions) {
  const char *Args[] = {"-no-canonical-prefixes", "-canonical-prefixes",
                        nullptr, "-no-canonical-prefixes"};
  EXPECT_EQ(0, clang_driver_last_flag(std::size(Args) - 1, Args + 1,
                                      "-canonical-prefixes",
                                      "-no-canonical-prefixes", 1));
  EXPECT_EQ(1, clang_driver_last_flag(2, Args + 1, "-canonical-prefixes",
                                      "-no-canonical-prefixes", 0));
}
} // namespace
