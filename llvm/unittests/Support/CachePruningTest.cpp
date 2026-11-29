//===- CachePruningTest.cpp -----------------------------------------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "llvm/Support/CachePruning.h"
#include "llvm/ADT/SmallString.h"
#include "llvm/Support/Error.h"
#include "llvm/Support/FileSystem.h"
#include "llvm/Support/Path.h"
#include "llvm/Support/raw_ostream.h"
#include "gtest/gtest.h"

using namespace llvm;

TEST(CachePruningPolicyParser, Empty) {
  auto P = parseCachePruningPolicy("");
  ASSERT_TRUE(bool(P));
  EXPECT_EQ(std::chrono::seconds(1200), P->Interval);
  EXPECT_EQ(std::chrono::hours(7 * 24), P->Expiration);
  EXPECT_EQ(75u, P->MaxSizePercentageOfAvailableSpace);
}

TEST(CachePruningPolicyParser, Interval) {
  auto P = parseCachePruningPolicy("prune_interval=1s");
  ASSERT_TRUE(bool(P));
  EXPECT_EQ(std::chrono::seconds(1), P->Interval);
  P = parseCachePruningPolicy("prune_interval=2m");
  ASSERT_TRUE(bool(P));
  EXPECT_EQ(std::chrono::minutes(2), *P->Interval);
  P = parseCachePruningPolicy("prune_interval=3h");
  ASSERT_TRUE(bool(P));
  EXPECT_EQ(std::chrono::hours(3), *P->Interval);
}

TEST(CachePruningPolicyParser, Expiration) {
  auto P = parseCachePruningPolicy("prune_after=1s");
  ASSERT_TRUE(bool(P));
  EXPECT_EQ(std::chrono::seconds(1), P->Expiration);
}

TEST(CachePruningPolicyParser, MaxSizePercentageOfAvailableSpace) {
  auto P = parseCachePruningPolicy("cache_size=100%");
  ASSERT_TRUE(bool(P));
  EXPECT_EQ(100u, P->MaxSizePercentageOfAvailableSpace);
  EXPECT_EQ(0u, P->MaxSizeBytes);
}

TEST(CachePruningPolicyParser, MaxSizeBytes) {
  auto P = parseCachePruningPolicy("cache_size_bytes=1");
  ASSERT_TRUE(bool(P));
  EXPECT_EQ(75u, P->MaxSizePercentageOfAvailableSpace);
  EXPECT_EQ(1u, P->MaxSizeBytes);
  P = parseCachePruningPolicy("cache_size_bytes=2k");
  ASSERT_TRUE(bool(P));
  EXPECT_EQ(75u, P->MaxSizePercentageOfAvailableSpace);
  EXPECT_EQ(2u * 1024u, P->MaxSizeBytes);
  P = parseCachePruningPolicy("cache_size_bytes=3m");
  ASSERT_TRUE(bool(P));
  EXPECT_EQ(75u, P->MaxSizePercentageOfAvailableSpace);
  EXPECT_EQ(3u * 1024u * 1024u, P->MaxSizeBytes);
  P = parseCachePruningPolicy("cache_size_bytes=4G");
  ASSERT_TRUE(bool(P));
  EXPECT_EQ(75u, P->MaxSizePercentageOfAvailableSpace);
  EXPECT_EQ(4ull * 1024ull * 1024ull * 1024ull, P->MaxSizeBytes);
}

TEST(CachePruningPolicyParser, Multiple) {
  auto P = parseCachePruningPolicy("prune_after=1s:cache_size=50%");
  ASSERT_TRUE(bool(P));
  EXPECT_EQ(std::chrono::seconds(1200), P->Interval);
  EXPECT_EQ(std::chrono::seconds(1), P->Expiration);
  EXPECT_EQ(50u, P->MaxSizePercentageOfAvailableSpace);
}

TEST(CachePruningPolicyParser, Errors) {
  EXPECT_EQ("Duration must not be empty",
            toString(parseCachePruningPolicy("prune_interval=").takeError()));
  EXPECT_EQ("'foo' not an integer",
            toString(parseCachePruningPolicy("prune_interval=foos").takeError()));
  EXPECT_EQ("'24x' must end with one of 's', 'm' or 'h'",
            toString(parseCachePruningPolicy("prune_interval=24x").takeError()));
  EXPECT_EQ("'foo' must be a percentage",
            toString(parseCachePruningPolicy("cache_size=foo").takeError()));
  EXPECT_EQ("'foo' not an integer",
            toString(parseCachePruningPolicy("cache_size=foo%").takeError()));
  EXPECT_EQ("'101' must be between 0 and 100",
            toString(parseCachePruningPolicy("cache_size=101%").takeError()));
  EXPECT_EQ(
      "'foo' not an integer",
      toString(parseCachePruningPolicy("cache_size_bytes=foo").takeError()));
  EXPECT_EQ(
      "'foo' not an integer",
      toString(parseCachePruningPolicy("cache_size_bytes=foom").takeError()));
  EXPECT_EQ("Unknown key: 'foo'",
            toString(parseCachePruningPolicy("foo=bar").takeError()));
}

namespace {
class CachePruningTest : public testing::Test {
protected:
  SmallString<128> CacheDir;

  void SetUp() override {
    ASSERT_FALSE(sys::fs::createUniqueDirectory("cache-pruning", CacheDir));
  }

  void TearDown() override {
    if (!CacheDir.empty())
      sys::fs::remove_directories(CacheDir);
  }

  SmallString<128> path(StringRef Name) {
    SmallString<128> Path(CacheDir);
    sys::path::append(Path, Name);
    return Path;
  }

  void createFile(StringRef Path) {
    std::error_code EC;
    raw_fd_ostream OS(Path, EC);
    ASSERT_FALSE(EC);
    OS << "cache entry";
  }
};
} // namespace

TEST_F(CachePruningTest, DisabledWithoutTimestamp) {
  auto Entry = path("llvmcache-old");
  createFile(Entry);
  ASSERT_FALSE(sys::fs::setLastAccessAndModificationTime(
      Entry, std::chrono::system_clock::now() - std::chrono::hours(48)));

  CachePruningPolicy Policy;
  Policy.Interval = std::nullopt;
  Policy.Expiration = std::chrono::hours(24);
  auto Pruned = pruneCache(CacheDir, Policy);
  ASSERT_TRUE(bool(Pruned));
  EXPECT_FALSE(*Pruned);
  EXPECT_TRUE(sys::fs::exists(Entry));
  EXPECT_FALSE(sys::fs::exists(path("llvmcache.timestamp")));
}

TEST_F(CachePruningTest, FutureTimestampDoesNotSuppressPruning) {
  using namespace std::chrono;
  auto Old = path("llvmcache-old");
  auto Future = path("llvmcache-future");
  auto Marker = path("llvmcache.timestamp");
  createFile(Old);
  createFile(Future);
  createFile(Marker);
  const auto Now = system_clock::now();
  ASSERT_FALSE(sys::fs::setLastAccessAndModificationTime(Old, Now - hours(48)));
  ASSERT_FALSE(sys::fs::setLastAccessAndModificationTime(Future, Now + hours(24)));
  ASSERT_FALSE(sys::fs::setLastAccessAndModificationTime(Marker, Now + hours(24)));

  CachePruningPolicy Policy;
  Policy.Interval = hours(1);
  Policy.Expiration = hours(24);
  Policy.MaxSizePercentageOfAvailableSpace = 0;
  Policy.MaxSizeFiles = 0;
  auto Pruned = pruneCache(CacheDir, Policy);
  ASSERT_TRUE(bool(Pruned));
  EXPECT_TRUE(*Pruned);
  EXPECT_FALSE(sys::fs::exists(Old));
  EXPECT_TRUE(sys::fs::exists(Future));

  // The repaired marker should throttle the very next scan.
  Pruned = pruneCache(CacheDir, Policy);
  ASSERT_TRUE(bool(Pruned));
  EXPECT_FALSE(*Pruned);
}
