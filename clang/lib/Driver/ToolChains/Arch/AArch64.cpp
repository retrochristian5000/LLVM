//===--- AArch64.cpp - AArch64 (not ARM) Helpers for Tools ------*- C++ -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "AArch64.h"
#include "clang/Driver/CommonArgs.h"
#include "clang/Driver/Driver.h"
#include "clang/Options/Options.h"
#include "llvm/Option/ArgList.h"
#include "llvm/TargetParser/AArch64TargetParser.h"
#include "llvm/TargetParser/Host.h"

using namespace clang::driver;
using namespace clang::driver::tools;
using namespace clang;
using namespace llvm::opt;

/// \returns true if the given triple can determine the default CPU type even
/// if -arch is not specified.
static bool isCPUDeterminedByTriple(const llvm::Triple &Triple) {
  // Bare-metal Apple Mach-O has no Darwin OS component, but arm64e
  // still needs the Apple pointer-authentication ISA floor. Use the same
  // CPU default here as getAArch64TargetCPUByTriple(), not generic v8-A.
  return Triple.isOSDarwin() ||
         (Triple.isArm64e() && Triple.isAppleMachO());
}

/// \return the target CPU LLVM name based on the target triple.
static std::string getAArch64TargetCPUByTriple(const llvm::Triple &Triple) {
  if (Triple.isTargetMachineMac() &&
      Triple.getArch() == llvm::Triple::aarch64) {
    // Apple Silicon macs default to M1 CPUs.
    return "apple-m1";
  }

  if (Triple.getOS() == llvm::Triple::IOS) {
    assert(!Triple.isSimulatorEnvironment() && "iossim should be mac-like");
    // iOS 26 only runs on apple-a12 and later CPUs.
    if (!Triple.isOSVersionLT(26))
      return "apple-a12";
    // arm64 (non-e) iOS 18 only runs on apple-a10 and later CPUs.
    if (!Triple.isOSVersionLT(18) && !Triple.isArm64e())
      return "apple-a10";
  }

  if (Triple.isWatchOS()) {
    assert(!Triple.isSimulatorEnvironment() && "watchossim should be mac-like");
    // arm64_32/arm64e watchOS requires S4 before watchOS 26, S6 after.
    if (Triple.getArch() == llvm::Triple::aarch64_32 || Triple.isArm64e())
      return Triple.isOSVersionLT(26) ? "apple-s4" : "apple-s6";
    // arm64 (non-e, non-32) watchOS comes later, and requires S9 anyway.
    return "apple-s9";
  }

  if (Triple.isXROS()) {
    // The xrOS simulator runs on M1 as well, it should have been covered above.
    assert(!Triple.isSimulatorEnvironment() && "xrossim should be mac-like");
    return "apple-a12";
  }
  // arm64e requires v8.3a and only runs on apple-a12 and later CPUs.
  if (Triple.isArm64e())
    return "apple-a12";

  // Make sure we pick the appropriate Apple CPU when targetting a Darwin OS.
  if (Triple.isOSDarwin())
    return Triple.getArch() == llvm::Triple::aarch64_32 ? "apple-s4"
                                                        : "apple-a7";

  return "generic";
}

/// \return the (LLVM) name of the AArch64 CPU we are targeting. Set \p A to the
/// Arg corresponding to the -mcpu argument if it is provided, or to nullptr
/// otherwise.
std::string aarch64::getAArch64TargetCPU(const ArgList &Args,
                                         const llvm::Triple &Triple, Arg *&A) {
  std::string CPU;
  // If we have -mcpu, use that.
  if ((A = Args.getLastArg(options::OPT_mcpu_EQ))) {
    StringRef Mcpu = A->getValue();
    CPU = Mcpu.split("+").first.lower();
  } else if (const Arg *MArch = Args.getLastArg(options::OPT_march_EQ)) {
    // Otherwise, use -march=native if specified.
    StringRef MArchValue = MArch->getValue();
    if (MArchValue.split("+").first.equals_insensitive("native"))
      CPU = "native";
  }

  CPU = llvm::AArch64::resolveCPUAlias(CPU);

  if (CPU == "native")
    return std::string(llvm::sys::getHostCPUName());

  if (CPU.size())
    return CPU;

  return getAArch64TargetCPUByTriple(Triple);
}

/// \return the target tune CPU LLVM name based on the target triple.
static std::optional<std::string>
getAArch64TargetTuneCPUByTriple(const llvm::Triple &Triple) {
  // Apple Silicon macs default to the latest available target for tuning.
  if (Triple.isTargetMachineMac() && Triple.getArch() == llvm::Triple::aarch64)
    return "apple-m5";

  return std::nullopt;
}

/// \return the LLVM name of the AArch64 tune CPU we should target.
/// Returns std::nullopt if no tune CPU should be specified.
///
/// Note: Unlike getAArch64TargetCPU, this function does not resolve CPU
/// aliases, as it is currently not used for target architecture feature
/// collection, but defers it to the backend.
std::optional<std::string>
aarch64::getAArch64TargetTuneCPU(const llvm::opt::ArgList &Args,
                                 const llvm::Triple &Triple) {
  // -mtune has highest priority, then -mcpu
  if (Arg *A = Args.getLastArg(options::OPT_mtune_EQ)) {
    StringRef Mtune = A->getValue();
    // Feature modifiers are validated separately; tuning takes a CPU name.
    std::string TuneCPU = Mtune.split('+').first.lower();

    if (TuneCPU == "native")
      return std::string(llvm::sys::getHostCPUName());

    return TuneCPU;
  }

  // If -mcpu is present, let the backend mirror it for tuning
  if (Args.getLastArg(options::OPT_mcpu_EQ))
    return std::nullopt;

  // -march=native selects the host CPU as the target CPU. Let the backend
  // mirror that CPU for tuning rather than overriding it with the Darwin
  // default (which may be a different Apple microarchitecture).
  if (const Arg *A = Args.getLastArg(options::OPT_march_EQ))
    if (StringRef(A->getValue()).split('+').first.equals_insensitive("native"))
      return std::nullopt;

  // Otherwise infer tuning from the target triple.
  return getAArch64TargetTuneCPUByTriple(Triple);
}

// Decode AArch64 features from string like +[no]featureA+[no]featureB+...
static bool DecodeAArch64Features(const Driver &D, StringRef text,
                                  llvm::AArch64::ExtensionSet &Extensions,
                                  std::optional<std::string> &InvalidArg) {
  SmallVector<StringRef, 8> Split;
  text.split(Split, StringRef("+"), -1, false);

  for (StringRef Feature : Split) {
    if (Feature == "neon" || Feature == "noneon") {
      D.Diag(clang::diag::err_drv_no_neon_modifier);
      continue;
    }
    if (!Extensions.parseModifier(Feature)) {
      InvalidArg.emplace(("+" + Feature).str());
      return false;
    }
  }

  return true;
}

static bool DecodeAArch64HostFeatures(llvm::AArch64::ExtensionSet &Extensions) {
  return Extensions.applyHostFeatures(llvm::sys::getHostCPUFeatures());
}

// Check if the CPU name and feature modifiers in -mcpu are legal. If yes,
// decode CPU and feature.
static bool DecodeAArch64Mcpu(const Driver &D, StringRef Mcpu,
                              llvm::AArch64::ExtensionSet &Extensions,
                              std::optional<std::string> &InvalidArg) {
  auto [CPU, Features] = Mcpu.split("+");
  const bool IsNative = CPU == "native";

  if (IsNative)
    CPU = llvm::sys::getHostCPUName();

  const std::optional<llvm::AArch64::CpuInfo> CpuInfo =
      llvm::AArch64::parseCpu(CPU);
  if (!CpuInfo) {
    InvalidArg.emplace(CPU.str());
    return false;
  }

  Extensions.addCPUDefaults(*CpuInfo);

  if (IsNative && !DecodeAArch64HostFeatures(Extensions))
    return false;

  if (Features.size() &&
      !DecodeAArch64Features(D, Features, Extensions, InvalidArg))
    return false;

  return true;
}

static bool
getAArch64ArchFeaturesFromMarch(const Driver &D, StringRef March,
                                const ArgList &Args,
                                llvm::AArch64::ExtensionSet &Extensions,
                                std::optional<std::string> &InvalidArg) {
  std::string MarchLowerCase = March.lower();
  auto [CPU, Features] = StringRef(MarchLowerCase).split("+");

  if (CPU == "native")
    return DecodeAArch64Mcpu(D, MarchLowerCase, Extensions, InvalidArg);

  const llvm::AArch64::ArchInfo *ArchInfo =
      llvm::AArch64::parseArch(CPU);
  if (!ArchInfo) {
    InvalidArg.emplace(CPU.str());
    return false;
  }

  Extensions.addArchDefaults(*ArchInfo);

  if ((Features.size() &&
       !DecodeAArch64Features(D, Features, Extensions, InvalidArg)))
    return false;

  return true;
}

static bool
getAArch64ArchFeaturesFromMcpu(const Driver &D, StringRef Mcpu,
                               const ArgList &Args,
                               llvm::AArch64::ExtensionSet &Extensions,
                               std::optional<std::string> &InvalidArg) {
  std::string McpuLowerCase = Mcpu.lower();
  return DecodeAArch64Mcpu(D, McpuLowerCase, Extensions, InvalidArg);
}

static bool
getAArch64MicroArchFeaturesFromMtune(const Driver &D, StringRef Mtune,
                                     const ArgList &Args,
                                     std::optional<std::string> &InvalidArg) {
  // Check CPU name is valid, but ignore any extensions on it.
  std::string MtuneLowerCase = Mtune.lower();
  llvm::AArch64::ExtensionSet Extensions;
  return DecodeAArch64Mcpu(D, MtuneLowerCase, Extensions, InvalidArg);
}

static bool
getAArch64MicroArchFeaturesFromMcpu(const Driver &D, StringRef Mcpu,
                                    const ArgList &Args,
                                    std::optional<std::string> &InvalidArg) {
  return getAArch64MicroArchFeaturesFromMtune(D, Mcpu, Args, InvalidArg);
}

void aarch64::getAArch64TargetFeatures(const Driver &D,
                                       const llvm::Triple &Triple,
                                       const ArgList &Args,
                                       std::vector<StringRef> &Features,
                                       bool ForAS, bool ForMultilib) {
  Arg *A = nullptr;
  bool success = true;
  std::optional<std::string> InvalidArg;
  std::optional<StringRef> WaMArch;
  llvm::AArch64::ExtensionSet Extensions;
  if (ForAS)
    for (const auto *A :
         Args.filtered(options::OPT_Wa_COMMA, options::OPT_Xassembler))
      for (StringRef Value : A->getValues())
        if (Value.starts_with("-march="))
          WaMArch = Value.substr(7);
  // Call getAArch64ArchFeaturesFromMarch only if "-Wa,-march=" or
  // "-Xassembler -march" is detected. Otherwise it may return false
  // and causes Clang to error out.
  if (WaMArch)
    success = getAArch64ArchFeaturesFromMarch(D, *WaMArch, Args, Extensions,
                                              InvalidArg);
  else if ((A = Args.getLastArg(options::OPT_march_EQ)))
    success = getAArch64ArchFeaturesFromMarch(D, A->getValue(), Args,
                                              Extensions, InvalidArg);
  else if ((A = Args.getLastArg(options::OPT_mcpu_EQ)))
    success = getAArch64ArchFeaturesFromMcpu(D, A->getValue(), Args, Extensions,
                                             InvalidArg);
  else if (Triple.isOSWindows() &&
           (A = Args.getLastArg(options::OPT__SLASH_arch))) {
    // cl.exe uses /arch:armv8.2+lse while Clang's target parser expects
    // armv8.2-a+lse. Preserve /arch as an ISA choice, not an ABI switch:
    // ARM64EC keeps its distinct calling convention, symbol mangling,
    // reserved registers and hybrid import/export thunks.
    std::string ClArch = StringRef(A->getValue()).lower();
    StringRef Version = StringRef(ClArch).split('+').first;
    std::string March;
    if (Version.size() == 7 && Version.starts_with("armv8.") &&
        Version[6] >= '0' && Version[6] <= '9')
      March = Version == "armv8.0" ? "armv8-a" : Version.str() + "-a";
    else if (Version.size() == 7 && Version.starts_with("armv9.") &&
             Version[6] >= '0' && Version[6] <= '4')
      March = Version == "armv9.0" ? "armv9-a" : Version.str() + "-a";

    if (March.empty())
      success = false;
    else {
      March += StringRef(ClArch).drop_front(Version.size()).str();
      success = getAArch64ArchFeaturesFromMarch(D, March, Args, Extensions,
                                                InvalidArg);
    }
  } else if (isCPUDeterminedByTriple(Triple))
    success = getAArch64ArchFeaturesFromMcpu(
        D, getAArch64TargetCPUByTriple(Triple), Args, Extensions, InvalidArg);
  else
    // Default to 'A' profile if the architecture is not specified.
    success = getAArch64ArchFeaturesFromMarch(D, "armv8-a", Args, Extensions,
                                              InvalidArg);

  if (success && (A = Args.getLastArg(options::OPT_mtune_EQ)))
    success = getAArch64MicroArchFeaturesFromMtune(D, A->getValue(), Args,
                                                   InvalidArg);
  else if (success && (A = Args.getLastArg(options::OPT_mcpu_EQ)))
    success =
        getAArch64MicroArchFeaturesFromMcpu(D, A->getValue(), Args, InvalidArg);
  else if (success) {
    if (auto TuneCPU = getAArch64TargetTuneCPUByTriple(Triple))
      success =
          getAArch64MicroArchFeaturesFromMtune(D, *TuneCPU, Args, InvalidArg);
  }

  if (!success) {
    auto Diag = D.Diag(diag::err_drv_unsupported_option_argument);
    // A forwarded -march has no standalone Arg. If a later -mtune or -mcpu
    // validation failed instead, use that option's spelling for the error.
    if (WaMArch && !A)
      Diag << "-march=" << (InvalidArg ? StringRef(*InvalidArg) : *WaMArch);
    else if (!InvalidArg)
      Diag << A->getSpelling() << A->getValue();
    else
      Diag << A->getSpelling() << *InvalidArg;
  }

  /*
   * arm64e is an ABI, not merely an architecture spelling.  Its Darwin
   * userspace ABI relies on Armv8.3 pointer authentication, so accepting an
   * explicit pre-v8.3 CPU/architecture (or an explicit nopauth modifier)
   * creates a contradictory cc1 invocation: Clang enables the arm64e ptrauth
   * language ABI while the backend is told that the required instructions do
   * not exist.
   *
   * Keep explicit -mcpu/-march useful for tuning newer Apple CPUs, but reject
   * selections that cannot implement the ABI.
   */
  if (success && Triple.isArm64e()) {
    const bool HasArm64eArch =
        Extensions.BaseArch &&
        Extensions.BaseArch->is_superset(llvm::AArch64::ARMV8_3A);
    const bool HasPAuth =
        Extensions.Enabled.test(llvm::AArch64::AEK_PAUTH);

    if (!HasArm64eArch || !HasPAuth) {
      auto Diag = D.Diag(diag::err_drv_unsupported_option_argument);
      if (WaMArch) {
        Diag << "-march=" << *WaMArch;
      } else if (const Arg *MArch =
                     Args.getLastArg(options::OPT_march_EQ)) {
        Diag << MArch->getSpelling() << MArch->getValue();
      } else if (const Arg *MCPU =
                     Args.getLastArg(options::OPT_mcpu_EQ)) {
        Diag << MCPU->getSpelling() << MCPU->getValue();
      } else {
        // A malformed or unsupported default must be a driver error, not
        // an assertion failure while constructing cc1 arguments.
        Diag << "-target" << Triple.str();
      }
      success = false;
    }
  }

  // -mgeneral-regs-only disables all floating-point features.
  if (Args.getLastArg(options::OPT_mgeneral_regs_only)) {
    Extensions.disable(llvm::AArch64::AEK_FP);
  }

  // En/disable crc
  if (Arg *A = Args.getLastArg(options::OPT_mcrc, options::OPT_mnocrc)) {
    if (A->getOption().matches(options::OPT_mcrc))
      Extensions.enable(llvm::AArch64::AEK_CRC);
    else
      Extensions.disable(llvm::AArch64::AEK_CRC);
  }

  // At this point all hardware features are decided, so convert the extensions
  // set to a feature list.
  Extensions.toLLVMFeatureList(Features);

  if (Arg *A = Args.getLastArg(options::OPT_mtp_mode_EQ)) {
    StringRef Mtp = A->getValue();
    if (Mtp == "el3" || Mtp == "tpidr_el3")
      Features.push_back("+tpidr-el3");
    else if (Mtp == "el2" || Mtp == "tpidr_el2")
      Features.push_back("+tpidr-el2");
    else if (Mtp == "el1" || Mtp == "tpidr_el1")
      Features.push_back("+tpidr-el1");
    else if (Mtp == "tpidrro_el0")
      Features.push_back("+tpidrro-el0");
    else if (Mtp != "el0" && Mtp != "tpidr_el0")
      D.Diag(diag::err_drv_invalid_mtp) << A->getAsString(Args);
  }

  // Enable/disable straight line speculation hardening.
  if (Arg *A = Args.getLastArg(options::OPT_mharden_sls_EQ)) {
    StringRef Scope = A->getValue();
    bool EnableRetBr = false;
    bool EnableBlr = false;
    bool DisableComdat = false;
    if (Scope != "none") {
      SmallVector<StringRef, 4> Opts;
      Scope.split(Opts, ",");
      for (auto Opt : Opts) {
        Opt = Opt.trim();
        if (Opt == "all") {
          EnableBlr = true;
          EnableRetBr = true;
          continue;
        }
        if (Opt == "retbr") {
          EnableRetBr = true;
          continue;
        }
        if (Opt == "blr") {
          EnableBlr = true;
          continue;
        }
        if (Opt == "comdat") {
          DisableComdat = false;
          continue;
        }
        if (Opt == "nocomdat") {
          DisableComdat = true;
          continue;
        }
        D.Diag(diag::err_drv_unsupported_option_argument)
            << A->getSpelling() << Scope;
        break;
      }
    }

    if (EnableRetBr)
      Features.push_back("+harden-sls-retbr");
    if (EnableBlr)
      Features.push_back("+harden-sls-blr");
    if (DisableComdat) {
      Features.push_back("+harden-sls-nocomdat");
    }
  }

  if (Arg *A = Args.getLastArg(
          options::OPT_mstrict_align, options::OPT_mno_strict_align,
          options::OPT_mno_unaligned_access, options::OPT_munaligned_access)) {
    if (A->getOption().matches(options::OPT_mstrict_align) ||
        A->getOption().matches(options::OPT_mno_unaligned_access))
      Features.push_back("+strict-align");
  } else if (Triple.isOSOpenBSD())
    Features.push_back("+strict-align");

  // Generate execute-only output (no data access to code sections).
  // This only makes sense for the compiler, not for the assembler.
  // It's not needed for multilib selection and may hide an unused
  // argument diagnostic if the code is always run.
  if (!ForAS && !ForMultilib) {
    if (Arg *A = Args.getLastArg(options::OPT_mexecute_only,
                                 options::OPT_mno_execute_only)) {
      if (A->getOption().matches(options::OPT_mexecute_only)) {
        Features.push_back("+execute-only");
      }
    }
  }

  if (Args.hasArg(options::OPT_ffixed_x1))
    Features.push_back("+reserve-x1");

  if (Args.hasArg(options::OPT_ffixed_x2))
    Features.push_back("+reserve-x2");

  if (Args.hasArg(options::OPT_ffixed_x3))
    Features.push_back("+reserve-x3");

  if (Args.hasArg(options::OPT_ffixed_x4))
    Features.push_back("+reserve-x4");

  if (Args.hasArg(options::OPT_ffixed_x5))
    Features.push_back("+reserve-x5");

  if (Args.hasArg(options::OPT_ffixed_x6))
    Features.push_back("+reserve-x6");

  if (Args.hasArg(options::OPT_ffixed_x7))
    Features.push_back("+reserve-x7");

  if (Args.hasArg(options::OPT_ffixed_x9))
    Features.push_back("+reserve-x9");

  if (Args.hasArg(options::OPT_ffixed_x10))
    Features.push_back("+reserve-x10");

  if (Args.hasArg(options::OPT_ffixed_x11))
    Features.push_back("+reserve-x11");

  if (Args.hasArg(options::OPT_ffixed_x12))
    Features.push_back("+reserve-x12");

  if (Args.hasArg(options::OPT_ffixed_x13))
    Features.push_back("+reserve-x13");

  if (Args.hasArg(options::OPT_ffixed_x14))
    Features.push_back("+reserve-x14");

  if (Args.hasArg(options::OPT_ffixed_x15))
    Features.push_back("+reserve-x15");

  if (Args.hasArg(options::OPT_ffixed_x18))
    Features.push_back("+reserve-x18");

  if (Args.hasArg(options::OPT_ffixed_x20))
    Features.push_back("+reserve-x20");

  if (Args.hasArg(options::OPT_ffixed_x21))
    Features.push_back("+reserve-x21");

  if (Args.hasArg(options::OPT_ffixed_x22))
    Features.push_back("+reserve-x22");

  if (Args.hasArg(options::OPT_ffixed_x23))
    Features.push_back("+reserve-x23");

  if (Args.hasArg(options::OPT_ffixed_x24))
    Features.push_back("+reserve-x24");

  if (Args.hasArg(options::OPT_ffixed_x25))
    Features.push_back("+reserve-x25");

  if (Args.hasArg(options::OPT_ffixed_x26))
    Features.push_back("+reserve-x26");

  if (Args.hasArg(options::OPT_ffixed_x27))
    Features.push_back("+reserve-x27");

  if (Args.hasArg(options::OPT_ffixed_x28))
    Features.push_back("+reserve-x28");

  if (Args.hasArg(options::OPT_mlr_for_calls_only))
    Features.push_back("+reserve-lr-for-ra");

  if (Args.hasArg(options::OPT_fcall_saved_x8))
    Features.push_back("+call-saved-x8");

  if (Args.hasArg(options::OPT_fcall_saved_x9))
    Features.push_back("+call-saved-x9");

  if (Args.hasArg(options::OPT_fcall_saved_x10))
    Features.push_back("+call-saved-x10");

  if (Args.hasArg(options::OPT_fcall_saved_x11))
    Features.push_back("+call-saved-x11");

  if (Args.hasArg(options::OPT_fcall_saved_x12))
    Features.push_back("+call-saved-x12");

  if (Args.hasArg(options::OPT_fcall_saved_x13))
    Features.push_back("+call-saved-x13");

  if (Args.hasArg(options::OPT_fcall_saved_x14))
    Features.push_back("+call-saved-x14");

  if (Args.hasArg(options::OPT_fcall_saved_x15))
    Features.push_back("+call-saved-x15");

  if (Args.hasArg(options::OPT_fcall_saved_x18))
    Features.push_back("+call-saved-x18");

  if (Args.hasArg(options::OPT_mno_neg_immediates))
    Features.push_back("+no-neg-immediates");

  if (Arg *A = Args.getLastArg(options::OPT_mfix_cortex_a53_835769,
                               options::OPT_mno_fix_cortex_a53_835769)) {
    if (A->getOption().matches(options::OPT_mfix_cortex_a53_835769))
      Features.push_back("+fix-cortex-a53-835769");
    else
      Features.push_back("-fix-cortex-a53-835769");
  } else if (Extensions.BaseArch &&
             Extensions.BaseArch->Version.getMajor() == 8 &&
             Extensions.BaseArch->Version.getMinor() == 0) {
    if (Triple.isAndroid() || Triple.isOHOSFamily()) {
      // Enabled A53 errata (835769) workaround by default on android, providing
      // that the architecture allows running on a cortex-a53.
      Features.push_back("+fix-cortex-a53-835769");
    } else if (Triple.isOSFuchsia()) {
      std::string CPU = getCPUName(D, Args, Triple);
      if (CPU.empty() || CPU == "generic" || CPU == "cortex-a53")
        Features.push_back("+fix-cortex-a53-835769");
    }
  }

  if (Args.getLastArg(options::OPT_mno_bti_at_return_twice))
    Features.push_back("+no-bti-at-return-twice");
}

/// Is the triple {aarch64.aarch64_be}-none-elf?
bool aarch64::isAArch64BareMetal(const llvm::Triple &Triple) {
  if (Triple.getArch() != llvm::Triple::aarch64 &&
      Triple.getArch() != llvm::Triple::aarch64_be)
    return false;

  if (Triple.getVendor() != llvm::Triple::UnknownVendor)
    return false;

  if (Triple.getOS() != llvm::Triple::UnknownOS)
    return false;

  return Triple.getEnvironmentName() == "elf";
}
