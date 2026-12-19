//===- ObjectFileTest.cpp - Tests for ObjectFile.cpp ----------------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "llvm/Object/MachO.h"
#include "llvm/Object/MachOUniversalWriter.h"
#include "llvm/Object/ObjectFile.h"
#include "llvm/Support/Endian.h"
#include "llvm/Support/Memory.h"
#include "llvm/Support/ScopedPrinter.h"
#include "llvm/Support/raw_ostream.h"
#include "gtest/gtest.h"
#include <cstring>

using namespace llvm;
using namespace llvm::object;

TEST(SectionedAddress, StreamingOperator) {
  EXPECT_EQ("SectionedAddress{0x00000047}", to_string(SectionedAddress{0x47}));
  EXPECT_EQ("SectionedAddress{0x00000047, 42}",
            to_string(SectionedAddress{0x47, 42}));
}

#if defined(__APPLE__) || defined(__linux__)
TEST(MachOUniversalWriter, SliceSizeLimit) {
  if (sizeof(size_t) < sizeof(uint64_t))
    GTEST_SKIP() << "Requires a 64-bit address space";

  constexpr uint64_t FourGiB = 1ULL << 32;
  std::error_code EC;
  sys::OwningMemoryBlock Buffer(sys::Memory::allocateMappedMemory(
      static_cast<size_t>(FourGiB), nullptr,
      sys::Memory::MF_READ | sys::Memory::MF_WRITE, EC));
  if (EC)
    GTEST_SKIP() << EC.message();
  ASSERT_NE(nullptr, Buffer.base());

  // Only the header is touched. The rest of the mapping is never read or
  // written, and the output stream discards the slice without copying it.
  MachO::mach_header_64 Header{};
  Header.magic = MachO::MH_MAGIC_64;
  Header.cputype = MachO::CPU_TYPE_X86_64;
  Header.cpusubtype = MachO::CPU_SUBTYPE_X86_64_ALL;
  Header.filetype = MachO::MH_OBJECT;
  if (!sys::IsLittleEndianHost)
    MachO::swapStruct(Header);
  std::memcpy(Buffer.base(), &Header, sizeof(Header));

  const char *Data = static_cast<const char *>(Buffer.base());
  auto Write = [&](size_t Size, FatHeaderType Type) -> std::string {
    auto Obj = MachOObjectFile::create(
        MemoryBufferRef(StringRef(Data, Size), "slice.o"),
        /*IsLittleEndian=*/true, /*Is64Bits=*/true);
    if (!Obj)
      return toString(Obj.takeError());
    const Slice S(**Obj, /*Align=*/3);
    raw_null_ostream Out;
    return toString(writeUniversalBinaryToStream(S, Out, Type));
  };

  EXPECT_EQ("", Write(static_cast<size_t>(FourGiB - 1), FatHeaderType::FatHeader));
  EXPECT_NE(std::string::npos,
            Write(static_cast<size_t>(FourGiB), FatHeaderType::FatHeader)
                .find("size field"));
  EXPECT_EQ("", Write(static_cast<size_t>(FourGiB), FatHeaderType::Fat64Header));
}
#endif
