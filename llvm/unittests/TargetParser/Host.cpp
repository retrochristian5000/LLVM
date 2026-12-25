//========- unittests/Support/Host.cpp - Host.cpp tests --------------========//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "llvm/TargetParser/Host.h"
#include "llvm/ADT/STLExtras.h"
#include "llvm/ADT/SmallVector.h"
#include "llvm/Config/config.h"
#include "llvm/Support/FileSystem.h"
#include "llvm/Support/Path.h"
#include "llvm/Support/Program.h"
#include "llvm/Support/Threading.h"
#include "llvm/TargetParser/AArch64TargetParser.h"
#include "llvm/TargetParser/Triple.h"

#include "gtest/gtest.h"

#if defined(__APPLE__) && defined(__aarch64__)
#include <cerrno>
#include <sys/sysctl.h>
#endif

#define ASSERT_NO_ERROR(x)                                                     \
  if (std::error_code ASSERT_NO_ERROR_ec = x) {                                \
    SmallString<128> MessageStorage;                                           \
    raw_svector_ostream Message(MessageStorage);                               \
    Message << #x ": did not return errc::success.\n"                          \
            << "error number: " << ASSERT_NO_ERROR_ec.value() << "\n"          \
            << "error message: " << ASSERT_NO_ERROR_ec.message() << "\n";      \
    GTEST_FATAL_FAILURE_(MessageStorage.c_str());                              \
  } else {                                                                     \
  }

using namespace llvm;

TEST(getLinuxHostCPUName, ARM) {
  StringRef CortexA9ProcCpuinfo = R"(
processor       : 0
model name      : ARMv7 Processor rev 10 (v7l)
BogoMIPS        : 1393.66
Features        : half thumb fastmult vfp edsp thumbee neon vfpv3 tls vfpd32
CPU implementer : 0x41
CPU architecture: 7
CPU variant     : 0x2
CPU part        : 0xc09
CPU revision    : 10

processor       : 1
model name      : ARMv7 Processor rev 10 (v7l)
BogoMIPS        : 1393.66
Features        : half thumb fastmult vfp edsp thumbee neon vfpv3 tls vfpd32
CPU implementer : 0x41
CPU architecture: 7
CPU variant     : 0x2
CPU part        : 0xc09
CPU revision    : 10

Hardware        : Generic OMAP4 (Flattened Device Tree)
Revision        : 0000
Serial          : 0000000000000000
)";

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(CortexA9ProcCpuinfo),
            "cortex-a9");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(
                0x4100c090, ArrayRef<uint64_t>{0x4100c090, 0x4100c090}),
            "cortex-a9");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xc0f"),
            "cortex-a15");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(0x4100c0f0,
                                              ArrayRef<uint64_t>{0x4100c0f0}),
            "cortex-a15");
  // Verify that both CPU implementer and CPU part are checked:
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x40\n"
                                              "CPU part        : 0xc0f"),
            "generic");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(0x4000c0f0,
                                              ArrayRef<uint64_t>{0x4000c0f0}),
            "generic");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x51\n"
                                              "CPU part        : 0x06f"),
            "krait");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(0x510006f0,
                                              ArrayRef<uint64_t>{0x510006f0}),
            "krait");
}

TEST(getLinuxHostCPUName, AArch64) {
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd8f"),
            "cortex-a320");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd03"),
            "cortex-a53");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd05"),
            "cortex-a55");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd40"),
            "neoverse-v1");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd4f"),
            "neoverse-v2");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd84"),
            "neoverse-v3");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd0c"),
            "neoverse-n1");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd49"),
            "neoverse-n2");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd8e"),
            "neoverse-n3");
  // Verify that both CPU implementer and CPU part are checked:
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x40\n"
                                              "CPU part        : 0xd03"),
            "generic");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x51\n"
                                              "CPU part        : 0x201"),
            "kryo");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x51\n"
                                              "CPU part        : 0x800"),
            "cortex-a73");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x51\n"
                                              "CPU part        : 0x801"),
            "cortex-a73");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd46"),
            "cortex-a510");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd47"),
            "cortex-a710");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd48"),
            "cortex-x2");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd85\n"
                                              "CPU part        : 0xd87"),
            "cortex-x925");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(
                0x4100d850, ArrayRef<uint64_t>{0x4100d850, 0x4100d870}),
            "cortex-x925");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd87\n"
                                              "CPU part        : 0xd85"),
            "cortex-x925");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(
                0x4100d870, ArrayRef<uint64_t>{0x4100d870, 0x4100d850}),
            "cortex-x925");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd8a"),
            "c1-nano");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd90"),
            "c1-premium");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd8b"),
            "c1-pro");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x41\n"
                                              "CPU part        : 0xd8c"),
            "c1-ultra");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x51\n"
                                              "CPU part        : 0xc00"),
            "falkor");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x51\n"
                                              "CPU part        : 0xc01"),
            "saphira");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x6d\n"
                                              "CPU part        : 0xd49"),
            "neoverse-n2");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0xc0\n"
                                              "CPU part        : 0xac3"),
            "ampere1");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0xc0\n"
                                              "CPU part        : 0xac4"),
            "ampere1a");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0xc0\n"
                                              "CPU part        : 0xac5"),
            "ampere1b");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0xc0\n"
                                              "CPU part        : 0xac7"),
            "ampere1c");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x51\n"
                                              "CPU part        : 0x001"),
            "oryon-1");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x46\n"
                                              "CPU part        : 0x003"),
            "fujitsu-monaka");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x61\n"
                                              "CPU part        : 0x039"),
            "apple-m2");

  // MSM8992/4 weirdness
  StringRef MSM8992ProcCpuInfo = R"(
Processor       : AArch64 Processor rev 3 (aarch64)
processor       : 0
processor       : 1
processor       : 2
processor       : 3
processor       : 4
processor       : 5
Features        : fp asimd evtstrm aes pmull sha1 sha2 crc32
CPU implementer : 0x41
CPU architecture: 8
CPU variant     : 0x0
CPU part        : 0xd03
CPU revision    : 3

Hardware        : Qualcomm Technologies, Inc MSM8992
)";

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(MSM8992ProcCpuInfo),
            "cortex-a53");

  // Exynos big.LITTLE weirdness
  const std::string ExynosProcCpuInfo = R"(
processor       : 0
Features        : fp asimd evtstrm aes pmull sha1 sha2 crc32
CPU implementer : 0x41
CPU architecture: 8
CPU variant     : 0x0
CPU part        : 0xd05

processor       : 1
Features        : fp asimd evtstrm aes pmull sha1 sha2 crc32
CPU implementer : 0x53
CPU architecture: 8
)";

  // Verify default for Exynos.
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ExynosProcCpuInfo +
                                              "CPU variant     : 0xc\n"
                                              "CPU part        : 0xafe"),
            "exynos-m3");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(
                0x53c0afe0, ArrayRef<uint64_t>{0x53c0afe0, 0x5300d050}),
            "exynos-m3");
  // Verify Exynos M3.
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ExynosProcCpuInfo +
                                              "CPU variant     : 0x1\n"
                                              "CPU part        : 0x002"),
            "exynos-m3");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(
                0x53100020, ArrayRef<uint64_t>{0x53100020, 0x5300d050}),
            "exynos-m3");
  // Verify Exynos M4.
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ExynosProcCpuInfo +
                                              "CPU variant     : 0x1\n"
                                              "CPU part        : 0x003"),
            "exynos-m4");
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(
                0x53100030, ArrayRef<uint64_t>{0x53100030, 0x5300d050}),
            "exynos-m4");

  const std::string ThunderX2T99ProcCpuInfo = R"(
processor	: 0
BogoMIPS	: 400.00
Features	: fp asimd evtstrm aes pmull sha1 sha2 crc32 atomics
CPU implementer	: 0x43
CPU architecture: 8
CPU variant	: 0x1
CPU part	: 0x0af
)";

  // Verify different versions of ThunderX2T99.
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ThunderX2T99ProcCpuInfo +
                                              "CPU implementer	: 0x42\n"
                                              "CPU part	: 0x516"),
            "thunderx2t99");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ThunderX2T99ProcCpuInfo +
                                              "CPU implementer	: 0x42\n"
                                              "CPU part	: 0x0516"),
            "thunderx2t99");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ThunderX2T99ProcCpuInfo +
                                              "CPU implementer	: 0x43\n"
                                              "CPU part	: 0x516"),
            "thunderx2t99");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ThunderX2T99ProcCpuInfo +
                                              "CPU implementer	: 0x43\n"
                                              "CPU part	: 0x0516"),
            "thunderx2t99");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ThunderX2T99ProcCpuInfo +
                                              "CPU implementer	: 0x42\n"
                                              "CPU part	: 0xaf"),
            "thunderx2t99");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ThunderX2T99ProcCpuInfo +
                                              "CPU implementer	: 0x42\n"
                                              "CPU part	: 0x0af"),
            "thunderx2t99");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ThunderX2T99ProcCpuInfo +
                                              "CPU implementer	: 0x43\n"
                                              "CPU part	: 0xaf"),
            "thunderx2t99");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ThunderX2T99ProcCpuInfo +
                                              "CPU implementer	: 0x43\n"
                                              "CPU part	: 0x0af"),
            "thunderx2t99");

  // Verify ThunderXT88.
  const std::string ThunderXT88ProcCpuInfo = R"(
processor	: 0
BogoMIPS	: 200.00
Features	: fp asimd evtstrm aes pmull sha1 sha2 crc32
CPU implementer	: 0x43
CPU architecture: 8
CPU variant	: 0x1
CPU part	: 0x0a1
)";

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ThunderXT88ProcCpuInfo +
                                              "CPU implementer	: 0x43\n"
                                              "CPU part	: 0x0a1"),
            "thunderxt88");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(ThunderXT88ProcCpuInfo +
                                              "CPU implementer	: 0x43\n"
                                              "CPU part	: 0xa1"),
            "thunderxt88");

  // Verify HiSilicon processors.
  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x48\n"
                                              "CPU part        : 0xd01"),
            "tsv110");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x48\n"
                                              "CPU part        : 0xd06"),
            "hip12");

  // Verify A64FX.
  const std::string A64FXProcCpuInfo = R"(
processor       : 0
BogoMIPS        : 200.00
Features        : fp asimd evtstrm sha1 sha2 crc32 atomics fphp asimdhp cpuid asimdrdm fcma dcpop sve
CPU implementer : 0x46
CPU architecture: 8
CPU variant     : 0x1
CPU part        : 0x001
)";

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(A64FXProcCpuInfo), "a64fx");

  // Verify Nvidia Carmel.
  const std::string CarmelProcCpuInfo = R"(
processor       : 0
model name      : ARMv8 Processor rev 0 (v8l)
BogoMIPS        : 62.50
Features        : fp asimd evtstrm aes pmull sha1 sha2 crc32 atomics fphp asimdhp cpuid asimdrdm dcpop
CPU implementer : 0x4e
CPU architecture: 8
CPU variant     : 0x0
CPU part        : 0x004
CPU revision    : 0
)";

  EXPECT_EQ(sys::detail::getHostCPUNameForARM(CarmelProcCpuInfo), "carmel");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x4e\n"
                                              "CPU part        : 0x10"),
            "olympus");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x4e\n"
                                              "CPU part        : 0x010"),
            "olympus");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x4e\n"
                                              "CPU part        : 0x11"),
            "rigel");

  EXPECT_EQ(sys::detail::getHostCPUNameForARM("CPU implementer : 0x4e\n"
                                              "CPU part        : 0x011"),
            "rigel");

  // Snapdragon mixed implementer quirk
  const std::string Snapdragon865ProcCPUInfo = R"(
processor       : 0
BogoMIPS        : 38.40
Features        : fp asimd evtstrm aes pmull sha1 sha2 crc32 atomics fphp asimdhp cpuid asimdrdm lrcpc dcpop asimddp
CPU implementer : 0x51
CPU architecture: 8
CPU variant     : 0xd
CPU part        : 0x805
CPU revision    : 14
processor       : 1
processor       : 2
processor       : 3
processor       : 4
processor       : 5
processor       : 6
BogoMIPS        : 38.40
Features        : fp asimd evtstrm aes pmull sha1 sha2 crc32 atomics fphp asimdhp cpuid asimdrdm lrcpc dcpop asimddp
CPU implementer : 0x41
CPU architecture: 8
CPU variant     : 0x1
CPU part        : 0xd0d
CPU revision    : 0
)";
  EXPECT_EQ(sys::detail::getHostCPUNameForARM(Snapdragon865ProcCPUInfo), "cortex-a77");
}

TEST(getLinuxHostCPUName, s390x) {
  SmallVector<std::string> ModelIDs(
      {"9175", "3931", "8561", "3906", "2964", "2827", "2817", "2097", "2064"});
  SmallVector<std::string> VectorSupport({"", "vx"});
  SmallVector<StringRef> ExpectedCPUs;

  // Model Id: 9175
  ExpectedCPUs.push_back("zEC12");
  ExpectedCPUs.push_back("z17");

  // Model Id: 3931
  ExpectedCPUs.push_back("zEC12");
  ExpectedCPUs.push_back("z16");

  // Model Id: 8561
  ExpectedCPUs.push_back("zEC12");
  ExpectedCPUs.push_back("z15");

  // Model Id: 3906
  ExpectedCPUs.push_back("zEC12");
  ExpectedCPUs.push_back("z14");

  // Model Id: 2964
  ExpectedCPUs.push_back("zEC12");
  ExpectedCPUs.push_back("z13");

  // Model Id: 2827
  ExpectedCPUs.push_back("zEC12");
  ExpectedCPUs.push_back("zEC12");

  // Model Id: 2817
  ExpectedCPUs.push_back("z196");
  ExpectedCPUs.push_back("z196");

  // Model Id: 2097
  ExpectedCPUs.push_back("z10");
  ExpectedCPUs.push_back("z10");

  // Model Id: 2064
  ExpectedCPUs.push_back("generic");
  ExpectedCPUs.push_back("generic");

  const std::string DummyBaseVectorInfo =
      "features : esan3 zarch stfle msa ldisp eimm dfp edat etf3eh highgprs "
      "te ";
  const std::string DummyBaseMachineInfo =
      "processor 0: version = FF,  identification = 059C88,  machine = ";

  int CheckIndex = 0;
  for (size_t I = 0; I < ModelIDs.size(); I++) {
    for (size_t J = 0; J < VectorSupport.size(); J++) {
      const std::string DummyCPUInfo = DummyBaseVectorInfo + VectorSupport[J] +
                                       "\n" + DummyBaseMachineInfo +
                                       ModelIDs[I];
      EXPECT_EQ(sys::detail::getHostCPUNameForS390x(DummyCPUInfo),
                ExpectedCPUs[CheckIndex++]);
    }
  }
}

TEST(getLinuxHostCPUName, RISCV) {
  const StringRef SifiveU74MCProcCPUInfo = R"(
processor       : 0
hart            : 2
isa             : rv64imafdc
mmu             : sv39
uarch           : sifive,u74-mc
)";
  EXPECT_EQ(sys::detail::getHostCPUNameForRISCV(SifiveU74MCProcCPUInfo),
            "sifive-u74");
  EXPECT_EQ(
      sys::detail::getHostCPUNameForRISCV("uarch           : sifive,bullet0\n"),
      "sifive-u74");

  const StringRef SifiveP550MCProcCPUInfo = R"(
processor       : 0
hart            : 2
isa             : rv64imafdch_zicsr_zifencei_zba_zbb_sscofpmf
mmu             : sv48
uarch           : eswin,eic770x
)";
  EXPECT_EQ(sys::detail::getHostCPUNameForRISCV(SifiveP550MCProcCPUInfo),
            "sifive-p550");
  EXPECT_EQ(
      sys::detail::getHostCPUNameForRISCV("uarch           : eswin,eic770x\n"),
      "sifive-p550");
}

static bool runAndGetCommandOutput(
    const char *ExePath, ArrayRef<llvm::StringRef> argv,
    std::unique_ptr<char[]> &Buffer, off_t &Size) {
  bool Success = false;
  [ExePath, argv, &Buffer, &Size, &Success] {
    using namespace llvm::sys;
    SmallString<128> TestDirectory;
    ASSERT_NO_ERROR(fs::createUniqueDirectory("host_test", TestDirectory));

    SmallString<128> OutputFile(TestDirectory);
    path::append(OutputFile, "out");
    StringRef OutputPath = OutputFile.str();

    const std::optional<StringRef> Redirects[] = {
        /*STDIN=*/std::nullopt, /*STDOUT=*/OutputPath, /*STDERR=*/std::nullopt};
    int RetCode =
        ExecuteAndWait(ExePath, argv, /*env=*/std::nullopt, Redirects);
    ASSERT_EQ(0, RetCode);

    int FD = 0;
    ASSERT_NO_ERROR(fs::openFileForRead(OutputPath, FD));
    Size = ::lseek(FD, 0, SEEK_END);
    ASSERT_NE(-1, Size);
    ::lseek(FD, 0, SEEK_SET);
    Buffer = std::make_unique<char[]>(Size);
    ASSERT_EQ(::read(FD, Buffer.get(), Size), Size);
    ::close(FD);

    ASSERT_NO_ERROR(fs::remove(OutputPath));
    ASSERT_NO_ERROR(fs::remove(TestDirectory.str()));
    Success = true;
  }();
  return Success;
}

TEST(HostTest, DummyRunAndGetCommandOutputUse) {
  // Suppress defined-but-not-used warnings when the tests using the helper are
  // disabled.
  (void)&runAndGetCommandOutput;
}

TEST(HostTest, getMacOSHostVersion) {
  llvm::Triple HostTriple(llvm::sys::getProcessTriple());
  if (!HostTriple.isMacOSX())
    GTEST_SKIP();

  const char *SwVersPath = "/usr/bin/sw_vers";
  StringRef argv[] = {SwVersPath, "-productVersion"};
  std::unique_ptr<char[]> Buffer;
  off_t Size;
  ASSERT_EQ(runAndGetCommandOutput(SwVersPath, argv, Buffer, Size), true);
  StringRef SystemVersionStr = StringRef(Buffer.get(), Size).rtrim();

  // Ensure that the two versions match.
  VersionTuple SystemVersion;
  ASSERT_EQ(llvm::Triple((Twine("x86_64-apple-macos") + SystemVersionStr))
                .getMacOSXVersion(SystemVersion),
            true);
  VersionTuple HostVersion;
  ASSERT_EQ(HostTriple.getMacOSXVersion(HostVersion), true);

  if (SystemVersion.getMajor() > 10) {
    // Don't compare the 'Minor' and 'Micro' versions, as they're always '0' for
    // the 'Darwin' triples on 11.x.
    ASSERT_EQ(SystemVersion.getMajor(), HostVersion.getMajor());
  } else {
    // Don't compare the 'Micro' version, as it's always '0' for the 'Darwin'
    // triples.
    ASSERT_EQ(SystemVersion.getMajor(), HostVersion.getMajor());
    ASSERT_EQ(SystemVersion.getMinor(), HostVersion.getMinor());
  }
}

TEST(HostTest, PreserveConfiguredMacOSDeploymentTriple) {
  const Triple ConfiguredTarget(LLVM_DEFAULT_TARGET_TRIPLE);
  if (ConfiguredTarget.getVendor() != Triple::Apple ||
      ConfiguredTarget.getOS() != Triple::MacOSX ||
      !ConfiguredTarget.getOSMajorVersion())
    GTEST_SKIP();

#ifdef LLVM_TARGET_TRIPLE_ENV
  if (std::getenv(LLVM_TARGET_TRIPLE_ENV))
    GTEST_SKIP();
#endif

  const Triple DefaultTarget(sys::getDefaultTargetTriple());
  EXPECT_EQ(ConfiguredTarget.str(), DefaultTarget.str());
  EXPECT_EQ(ConfiguredTarget.getSubArch(), DefaultTarget.getSubArch());
  EXPECT_EQ(ConfiguredTarget.getOSVersion(), DefaultTarget.getOSVersion());
}

// Helper to return AIX system version. Must return void to use ASSERT_*.
static void getAIXSystemVersion(VersionTuple &SystemVersion) {
  const char *ExePath = "/usr/bin/oslevel";
  StringRef argv[] = {ExePath};
  std::unique_ptr<char[]> Buffer;
  off_t Size;
  ASSERT_EQ(runAndGetCommandOutput(ExePath, argv, Buffer, Size), true);
  StringRef SystemVersionStr = StringRef(Buffer.get(), Size).rtrim();

  SystemVersion =
      llvm::Triple((Twine("powerpc-ibm-aix") + SystemVersionStr))
          .getOSVersion();
}

TEST(HostTest, AIXHostVersionDetect) {
  llvm::Triple HostTriple(llvm::sys::getProcessTriple());
  if (HostTriple.getOS() != Triple::AIX)
    GTEST_SKIP();

  llvm::Triple ConfiguredHostTriple(LLVM_HOST_TRIPLE);
  ASSERT_EQ(ConfiguredHostTriple.getOS(), Triple::AIX);

  VersionTuple SystemVersion;
  getAIXSystemVersion(SystemVersion);

  // Ensure that the host triple version (major) and release (minor) numbers,
  // unless explicitly configured, match with those of the current system.
  auto SysMajor = SystemVersion.getMajor();
  auto SysMinor = SystemVersion.getMinor();
  VersionTuple HostVersion = HostTriple.getOSVersion();
  if (ConfiguredHostTriple.getOSMajorVersion()) {
    // Explicitly configured, force a match. We do it this way so the
    // asserts are always executed.
    SysMajor = HostVersion.getMajor();
    SysMinor = HostVersion.getMinor();
  }
  ASSERT_EQ(SysMajor, HostVersion.getMajor());
  ASSERT_EQ(SysMinor, HostVersion.getMinor());
}

TEST(HostTest, AIXTargetVersionDetect) {
  llvm::Triple TargetTriple(llvm::sys::getDefaultTargetTriple());
  if (TargetTriple.getOS() != Triple::AIX)
    GTEST_SKIP();

  // Ensure that the target triple version (major) and release (minor) numbers
  // match with those of the current system.
  llvm::Triple ConfiguredTargetTriple(LLVM_DEFAULT_TARGET_TRIPLE);
  if (ConfiguredTargetTriple.getOSMajorVersion())
    GTEST_SKIP(); // The version was configured explicitly; skip.

#ifdef LLVM_TARGET_TRIPLE_ENV
  if (std::getenv(LLVM_TARGET_TRIPLE_ENV))
    GTEST_SKIP(); // The target was configured by env; skip.
#endif

  VersionTuple SystemVersion;
  getAIXSystemVersion(SystemVersion);
  VersionTuple TargetVersion = TargetTriple.getOSVersion();
  ASSERT_EQ(SystemVersion.getMajor(), TargetVersion.getMajor());
  ASSERT_EQ(SystemVersion.getMinor(), TargetVersion.getMinor());
}

TEST(HostTest, AIXHostCPUDetect) {
  llvm::Triple HostTriple(llvm::sys::getProcessTriple());
  if (HostTriple.getOS() != Triple::AIX)
    GTEST_SKIP();

  // Return a value based on the current processor implementation mode.
  const char *ExePath = "/usr/sbin/getsystype";
  StringRef argv[] = {ExePath, "-i"};
  std::unique_ptr<char[]> Buffer;
  off_t Size;
  ASSERT_EQ(runAndGetCommandOutput(ExePath, argv, Buffer, Size), true);
  StringRef CPU(Buffer.get(), Size);
  StringRef MCPU = StringSwitch<const char *>(CPU)
                       .Case("POWER 4\n", "pwr4")
                       .Case("POWER 5\n", "pwr5")
                       .Case("POWER 6\n", "pwr6")
                       .Case("POWER 7\n", "pwr7")
                       .Case("POWER 8\n", "pwr8")
                       .Case("POWER 9\n", "pwr9")
                       .Case("POWER 10\n", "pwr10")
                       .Case("POWER 11\n", "pwr11")
                       .Default("unknown");

  StringRef HostCPU = sys::getHostCPUName();

  // Just do the comparison on the base implementation mode.
  if (HostCPU == "970")
    HostCPU = StringRef("pwr4");
  else
    HostCPU = HostCPU.rtrim('x');

  EXPECT_EQ(HostCPU, MCPU);
}

TEST(getDarwinHostCPUName, AppleA18ProfileResolves) {
  // Darwin distinguishes TUPAI from TAHITI. CPU models retain distinct
  // names while conservatively sharing verified instruction extensions.
  const auto M4 = AArch64::parseCpu("apple-m4");
  const auto A18 = AArch64::parseCpu("apple-a18");
  const auto A18Pro = AArch64::parseCpu("apple-a18-pro");
  ASSERT_TRUE(M4);
  ASSERT_TRUE(A18);
  ASSERT_TRUE(A18Pro);
  EXPECT_EQ(AArch64::resolveCPUAlias("apple-a18"), "apple-a18");
  EXPECT_EQ(AArch64::resolveCPUAlias("apple-a18-pro"), "apple-a18-pro");
  EXPECT_NE(A18->Name, M4->Name);
  EXPECT_NE(A18Pro->Name, M4->Name);
  EXPECT_NE(A18Pro->Name, A18->Name);
  EXPECT_EQ(A18Pro->ArchIdx, A18->ArchIdx);
  EXPECT_EQ(A18Pro->DefaultExtensions, A18->DefaultExtensions);
  EXPECT_EQ(sys::detail::getHostCPUNameForAppleARM(0x75d4acb9),
            "apple-a18-pro");
  EXPECT_EQ(sys::detail::getHostCPUNameForAppleARM(0x204526d0), "apple-a18");
}

TEST(getDarwinHostCPUFeatures, A18ProUnavailablePrerequisiteWins) {
  const auto CPU = AArch64::parseCpu("apple-a18-pro");
  const auto SME = AArch64::targetFeatureToExtension("+sme");
  const auto SME2 = AArch64::targetFeatureToExtension("+sme2");
  const auto BF16 = AArch64::targetFeatureToExtension("+bf16");
  ASSERT_TRUE(CPU);
  ASSERT_TRUE(SME);
  ASSERT_TRUE(SME2);
  ASSERT_TRUE(BF16);

  // Exercise both insertion orders, without relying on a Darwin host.
  for (bool Reverse : {false, true}) {
    AArch64::ExtensionSet Extensions;
    Extensions.addCPUDefaults(*CPU);
    ASSERT_TRUE(Extensions.Enabled.test(SME->ID));
    ASSERT_TRUE(Extensions.Enabled.test(SME2->ID));

    StringMap<bool> Features;
    Features[Reverse ? "sme2" : "sme"] = Reverse;
    Features[Reverse ? "sme" : "sme2"] = !Reverse;
    Features["bf16"] = true;
    ASSERT_TRUE(Extensions.applyHostFeatures(Features));
    EXPECT_FALSE(Extensions.Enabled.test(SME->ID));
    EXPECT_FALSE(Extensions.Enabled.test(SME2->ID));
    EXPECT_TRUE(Extensions.Enabled.test(BF16->ID));

    // Explicit user modifiers are processed after host reports.
    ASSERT_TRUE(Extensions.parseModifier("sme2"));
    EXPECT_TRUE(Extensions.Enabled.test(SME->ID));
    EXPECT_TRUE(Extensions.Enabled.test(SME2->ID));
  }
}

TEST(getDarwinHostCPUFeatures, A18ProEmitsAbsentArchitectureImpliedFeature) {
  const auto CPU = AArch64::parseCpu("apple-a18-pro");
  const auto LSE2 = AArch64::targetFeatureToExtension("+lse2");
  ASSERT_TRUE(CPU);
  ASSERT_TRUE(LSE2);

  AArch64::ExtensionSet Extensions;
  Extensions.addCPUDefaults(*CPU);
  // A18 Pro advertises v9.2-A, which can imply LSE2 in the backend, but
  // LSE2 isn't in the CPU's explicit extension list.
  ASSERT_FALSE(Extensions.Enabled.test(LSE2->ID));
  std::vector<StringRef> Flags;
  Extensions.toLLVMFeatureList(Flags);
  EXPECT_TRUE(llvm::is_contained(Flags, "+v9.2a"));
  EXPECT_FALSE(llvm::is_contained(Flags, "-lse2"));

  StringMap<bool> Features;
  Features["lse2"] = false;
  ASSERT_TRUE(Extensions.applyHostFeatures(Features));
  Flags.clear();
  Extensions.toLLVMFeatureList(Flags);
  EXPECT_TRUE(llvm::is_contained(Flags, "+v9.2a"));
  EXPECT_TRUE(llvm::is_contained(Flags, "-lse2"));

  // Later explicit enabling still takes precedence over the OS report.
  Extensions.enable(LSE2->ID);
  Flags.clear();
  Extensions.toLLVMFeatureList(Flags);
  EXPECT_TRUE(llvm::is_contained(Flags, "+lse2"));
  EXPECT_FALSE(llvm::is_contained(Flags, "-lse2"));
}

TEST(getDarwinHostCPUFeatures, A18ProExplicitNegativeModifierWins) {
  const auto CPU = AArch64::parseCpu("apple-a18-pro");
  ASSERT_TRUE(CPU);

  // Both are implied by the backend architecture but absent from the
  // explicit A18 Pro CPU defaults. A user asking for a restricted ISA must
  // still get a negative target-feature instead of the inherited opcode.
  for (StringRef Name : {"wfxt", "bti"}) {
    const auto Feature =
        AArch64::targetFeatureToExtension(("+" + Name).str());
    ASSERT_TRUE(Feature);
    for (bool Dash : {false, true}) {
      AArch64::ExtensionSet Extensions;
      Extensions.addCPUDefaults(*CPU);
      ASSERT_FALSE(Extensions.Enabled.test(Feature->ID));
      std::string Negated = ((Dash ? "no-" : "no") + Name).str();

      ASSERT_TRUE(Extensions.parseModifier(Negated, Dash));
      std::vector<StringRef> Flags;
      Extensions.toLLVMFeatureList(Flags);
      EXPECT_TRUE(llvm::is_contained(Flags, ("-" + Name).str()));
      EXPECT_TRUE(llvm::is_contained(Flags, "+pauth"));
      EXPECT_TRUE(llvm::is_contained(Flags, "+neon"));
      EXPECT_TRUE(llvm::is_contained(Flags, "+sme2"));

      // Last explicit modifier wins, without changing unrelated ABI features.
      ASSERT_TRUE(Extensions.parseModifier(Name));
      Flags.clear();
      Extensions.toLLVMFeatureList(Flags);
      EXPECT_TRUE(llvm::is_contained(Flags, ("+" + Name).str()));
      EXPECT_FALSE(llvm::is_contained(Flags, ("-" + Name).str()));

      ASSERT_TRUE(Extensions.parseModifier(Negated, Dash));
      Flags.clear();
      Extensions.toLLVMFeatureList(Flags);
      EXPECT_TRUE(llvm::is_contained(Flags, ("-" + Name).str()));
      EXPECT_FALSE(llvm::is_contained(Flags, ("+" + Name).str()));
      EXPECT_TRUE(llvm::is_contained(Flags, "+pauth"));
    }
  }
}

TEST(getDarwinHostCPUFeatures, A18ProOptionalSMEArithmetic) {
  const auto CPU = AArch64::parseCpu("apple-a18-pro");
  const auto SME = AArch64::targetFeatureToExtension("+sme");
  const auto SME2 = AArch64::targetFeatureToExtension("+sme2");
  const auto F64 = AArch64::targetFeatureToExtension("+sme-f64f64");
  const auto I64 = AArch64::targetFeatureToExtension("+sme-i16i64");
  const auto SVE = AArch64::targetFeatureToExtension("+sve");
  const auto SVE2 = AArch64::targetFeatureToExtension("+sve2");
  ASSERT_TRUE(CPU);
  ASSERT_TRUE(SME);
  ASSERT_TRUE(SME2);
  ASSERT_TRUE(F64);
  ASSERT_TRUE(I64);
  ASSERT_TRUE(SVE);
  ASSERT_TRUE(SVE2);

  for (bool HasF64 : {false, true}) {
    for (bool HasI64 : {false, true}) {
      AArch64::ExtensionSet Extensions;
      Extensions.addCPUDefaults(*CPU);
      ASSERT_TRUE(Extensions.Enabled.test(F64->ID));
      ASSERT_TRUE(Extensions.Enabled.test(I64->ID));
      StringMap<bool> Features;
      Features["sme"] = true;
      Features["sme2"] = true;
      Features["sme-f64f64"] = HasF64;
      Features["sme-i16i64"] = HasI64;
      ASSERT_TRUE(Extensions.applyHostFeatures(Features));
      EXPECT_TRUE(Extensions.Enabled.test(SME->ID));
      EXPECT_TRUE(Extensions.Enabled.test(SME2->ID));
      EXPECT_EQ(Extensions.Enabled.test(F64->ID), HasF64);
      EXPECT_EQ(Extensions.Enabled.test(I64->ID), HasI64);
      EXPECT_FALSE(Extensions.Enabled.test(SVE->ID));
      EXPECT_FALSE(Extensions.Enabled.test(SVE2->ID));

      // No SME arithmetic extension can survive loss of the base extension.
      Features["sme"] = false;
      ASSERT_TRUE(Extensions.applyHostFeatures(Features));
      EXPECT_FALSE(Extensions.Enabled.test(SME2->ID));
      EXPECT_FALSE(Extensions.Enabled.test(F64->ID));
      EXPECT_FALSE(Extensions.Enabled.test(I64->ID));
    }
  }
}

TEST(getDarwinHostCPUFeatures, A18ProStreamingVectorsWithoutSVE) {
  const auto CPU = AArch64::parseCpu("apple-a18-pro");
  const auto SVE = AArch64::targetFeatureToExtension("+sve");
  const auto SVE2 = AArch64::targetFeatureToExtension("+sve2");
  const auto SME = AArch64::targetFeatureToExtension("+sme");
  const auto SME2 = AArch64::targetFeatureToExtension("+sme2");
  const auto Neon = AArch64::targetFeatureToExtension("+neon");
  ASSERT_TRUE(CPU);
  ASSERT_TRUE(SVE);
  ASSERT_TRUE(SVE2);
  ASSERT_TRUE(SME);
  ASSERT_TRUE(SME2);
  ASSERT_TRUE(Neon);

  AArch64::ExtensionSet Extensions;
  Extensions.addCPUDefaults(*CPU);
  // Simulate inherited defaults that incorrectly advertise ordinary SVE2.
  Extensions.enable(SVE2->ID);
  ASSERT_TRUE(Extensions.Enabled.test(SVE->ID));
  ASSERT_TRUE(Extensions.Enabled.test(SVE2->ID));

  StringMap<bool> Features;
  Features["sve"] = false;
  Features["sve2"] = false;
  Features["sme"] = true;
  Features["sme2"] = true;
  Features["neon"] = true;
  ASSERT_TRUE(Extensions.applyHostFeatures(Features));
  EXPECT_FALSE(Extensions.Enabled.test(SVE->ID));
  EXPECT_FALSE(Extensions.Enabled.test(SVE2->ID));
  EXPECT_TRUE(Extensions.Enabled.test(SME->ID));
  EXPECT_TRUE(Extensions.Enabled.test(SME2->ID));
  EXPECT_TRUE(Extensions.Enabled.test(Neon->ID));
}

TEST(getDarwinHostCPUFeatures, RejectUnknownReportWithoutMutation) {
  const auto CPU = AArch64::parseCpu("apple-a18-pro");
  ASSERT_TRUE(CPU);
  AArch64::ExtensionSet Extensions;
  Extensions.addCPUDefaults(*CPU);
  const auto Before = Extensions.Enabled;
  StringMap<bool> Features;
  Features["sme"] = false;
  Features["not-an-aarch64-extension"] = true;
  EXPECT_FALSE(Extensions.applyHostFeatures(Features));
  EXPECT_EQ(Extensions.Enabled, Before);
}

TEST(getDarwinHostCPUName, AppleARMFamilyMapping) {
  // A18 Pro and A18 have different Darwin CPU-family identifiers.
  EXPECT_EQ(sys::detail::getHostCPUNameForAppleARM(0x75d4acb9),
            "apple-a18-pro");
  EXPECT_EQ(sys::detail::getHostCPUNameForAppleARM(0x204526d0), "apple-a18");

  // Do not collapse distinct A- and M-series families when Darwin gives us
  // enough information to tell them apart.
  EXPECT_EQ(sys::detail::getHostCPUNameForAppleARM(0x8765edea), "apple-a16");
  EXPECT_EQ(sys::detail::getHostCPUNameForAppleARM(0xfa33415e), "apple-m3");
  EXPECT_EQ(sys::detail::getHostCPUNameForAppleARM(0x6f5129ac), "apple-m4");
  EXPECT_EQ(sys::detail::getHostCPUNameForAppleARM(0x1d5a87e8), "apple-m5");
  EXPECT_EQ(sys::detail::getHostCPUNameForAppleARM(0xab345f09), "apple-a19");

  // Unknown and unavailable family values must be conservative.
  EXPECT_EQ(sys::detail::getHostCPUNameForAppleARM(0), "generic");
  EXPECT_EQ(sys::detail::getHostCPUNameForAppleARM(0xdeadbeef), "generic");
}

TEST(getDarwinHostCPUFeatures, LegacyAliasesRespectModernNegativeReports) {
  StringMap<bool> Reports;
  Reports["hw.optional.armv8_crc32"] = true;
  Reports["hw.optional.armv8_1_atomics"] = true;
  Reports["hw.optional.neon_fp16"] = true;
  Reports["hw.optional.armv8_2_fhm"] = true;
  Reports["hw.optional.armv8_3_compnum"] = true;
  Reports["hw.optional.armv8_2_sha3"] = true;
  Reports["hw.optional.armv8_2_sha512"] = true;
  auto Query = [&](const char *Name) -> std::optional<bool> {
    auto I = Reports.find(Name);
    if (I == Reports.end())
      return std::nullopt;
    return I->second;
  };
  auto Features = sys::detail::getHostCPUFeaturesForAppleARM(Query);
  for (StringRef Feature : {"crc", "lse", "fullfp16", "fp16fml",
                            "complxnum", "sha3"})
    EXPECT_TRUE(Features.lookup(Feature)) << Feature.str();
  Reports["hw.optional.arm.FEAT_CRC32"] = false;
  Reports["hw.optional.arm.FEAT_LSE"] = false;
  Reports["hw.optional.arm.FEAT_FP16"] = false;
  Reports["hw.optional.arm.FEAT_FHM"] = false;
  Reports["hw.optional.arm.FEAT_FCMA"] = false;
  Reports["hw.optional.arm.FEAT_SHA512"] = false;
  Features = sys::detail::getHostCPUFeaturesForAppleARM(Query);
  for (StringRef Feature : {"crc", "lse", "fullfp16", "fp16fml",
                            "complxnum", "sha3"})
    EXPECT_FALSE(Features.lookup(Feature)) << Feature.str();
}

TEST(getDarwinHostCPUFeatures, FPACRequiresReportedPAuth) {
  StringMap<bool> Reports;
  Reports["hw.optional.arm.FEAT_FPAC"] = true;
  auto Query = [&](const char *Name) -> std::optional<bool> {
    auto I = Reports.find(Name);
    if (I == Reports.end())
      return std::nullopt;
    return I->second;
  };
  EXPECT_FALSE(sys::detail::getHostCPUFeaturesForAppleARM(Query).lookup("fpac"));
  Reports["hw.optional.arm.FEAT_PAuth"] = true;
  EXPECT_TRUE(sys::detail::getHostCPUFeaturesForAppleARM(Query).lookup("fpac"));
  Reports["hw.optional.arm.FEAT_FPAC"] = false;
  auto Features = sys::detail::getHostCPUFeaturesForAppleARM(Query);
  EXPECT_TRUE(Features.lookup("pauth"));
  EXPECT_FALSE(Features.lookup("fpac"));
  EXPECT_FALSE(Features.lookup("sve"));
  EXPECT_FALSE(Features.lookup("sve2"));
  EXPECT_FALSE(Features.lookup("sme"));
  for (const auto &Feature : Features)
    EXPECT_TRUE(AArch64::targetFeatureToExtension(
                    ("+" + Feature.getKey()).str()).has_value())
        << Feature.getKey().str();
}

#if defined(__APPLE__) && defined(__aarch64__)
TEST(getDarwinHostCPUFeatures, MatchesReportedInstructions) {
  const StringMap<bool> Features = sys::getHostCPUFeatures();
  auto Has = [](const char *Name, const char *Legacy = nullptr) {
    int Enabled = 0;
    size_t Size = sizeof(Enabled);
    int Result = sysctlbyname(Name, &Enabled, &Size, nullptr, 0);
    if (Result != 0 && errno == ENOENT && Legacy) {
      Size = sizeof(Enabled);
      Result = sysctlbyname(Legacy, &Enabled, &Size, nullptr, 0);
    }
    return Result == 0 && Size == sizeof(Enabled) && Enabled == 1;
  };

  // Baseline AArch64/Apple ABI features are guaranteed regardless of whether
  // the optional sysctl keys exist on this macOS release.
  EXPECT_TRUE(Features.lookup("neon"));
  EXPECT_TRUE(Features.lookup("fp-armv8"));
  EXPECT_EQ(Features.lookup("lse"), Has("hw.optional.arm.FEAT_LSE", "hw.optional.armv8_1_atomics"));
  EXPECT_EQ(Features.lookup("lse2"), Has("hw.optional.arm.FEAT_LSE2"));
  EXPECT_EQ(Features.lookup("bti"), Has("hw.optional.arm.FEAT_BTI"));
  EXPECT_EQ(Features.lookup("cssc"), Has("hw.optional.arm.FEAT_CSSC"));
  EXPECT_EQ(Features.lookup("pauth"), Has("hw.optional.arm.FEAT_PAuth"));
  EXPECT_EQ(Features.lookup("fpac"), Has("hw.optional.arm.FEAT_PAuth") &&
                                        Has("hw.optional.arm.FEAT_FPAC"));
  EXPECT_EQ(Features.lookup("crc"),
            Has("hw.optional.arm.FEAT_CRC32", "hw.optional.armv8_crc32"));
  EXPECT_EQ(Features.lookup("aes"),
            Has("hw.optional.arm.FEAT_AES") &&
                Has("hw.optional.arm.FEAT_PMULL"));
  EXPECT_EQ(Features.lookup("sha2"),
            Has("hw.optional.arm.FEAT_SHA1") &&
                Has("hw.optional.arm.FEAT_SHA256"));
  EXPECT_EQ(Features.lookup("sha3"),
            Has("hw.optional.arm.FEAT_SHA3", "hw.optional.armv8_2_sha3") &&
                Has("hw.optional.arm.FEAT_SHA512", "hw.optional.armv8_2_sha512"));
  EXPECT_EQ(Features.lookup("dotprod"),
            Has("hw.optional.arm.FEAT_DotProd"));
  EXPECT_EQ(Features.lookup("i8mm"), Has("hw.optional.arm.FEAT_I8MM"));
  EXPECT_EQ(Features.lookup("bf16"), Has("hw.optional.arm.FEAT_BF16"));
  EXPECT_EQ(Features.lookup("complxnum"), Has("hw.optional.arm.FEAT_FCMA", "hw.optional.armv8_3_compnum"));
  EXPECT_EQ(Features.lookup("rcpc-immo"), Has("hw.optional.arm.FEAT_LRCPC2"));
  EXPECT_EQ(Features.lookup("altnzcv"), Has("hw.optional.arm.FEAT_FlagM2"));
  const bool HasSVE = Has("hw.optional.arm.FEAT_SVE");
  EXPECT_TRUE(Features.count("sve"));
  EXPECT_TRUE(Features.count("sve2"));
  EXPECT_EQ(Features.lookup("sve"), HasSVE);
  EXPECT_EQ(Features.lookup("sve2"),
            HasSVE && Has("hw.optional.arm.FEAT_SVE2"));
  const bool HasSME = Has("hw.optional.arm.FEAT_SME");
  EXPECT_EQ(Features.lookup("sme"), HasSME);
  EXPECT_EQ(Features.lookup("sme2"),
            HasSME && Has("hw.optional.arm.FEAT_SME2"));
  EXPECT_EQ(Features.lookup("sme-f64f64"),
            HasSME && Has("hw.optional.arm.FEAT_SME_F64F64"));
  EXPECT_EQ(Features.lookup("sme-i16i64"),
            HasSME && Has("hw.optional.arm.FEAT_SME_I16I64"));

  // The driver decodes every entry, including disabled extensions.
  // Darwin sysctl names and -march aliases are not backend feature names.
  for (const auto &Feature : Features) {
    EXPECT_TRUE(AArch64::targetFeatureToExtension(
                    ("+" + Feature.getKey()).str())
                    .has_value())
        << Feature.getKey().str();
  }
}
#endif
