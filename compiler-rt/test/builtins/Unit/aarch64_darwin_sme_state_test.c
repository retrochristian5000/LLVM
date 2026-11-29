// REQUIRES: aarch64-target-arch, native-run, system-darwin
// RUN: %clang_builtins -x assembler-with-cpp -march=armv8a+sme -c %S/../../../lib/builtins/aarch64/arm_apple_sme_abi.s -o %t.o
// RUN: %clang_builtins %s %t.o %librt -o %t && %run %t

#include <assert.h>
#include <stdint.h>
#include <sys/sysctl.h>

struct sme_state {
  uint64_t state;
  uint64_t tpidr2;
};

// Use a separate C identifier so we can deliberately seed the otherwise
// unspecified incoming X0 register. The Mach-O symbol is __arm_sme_state.
extern struct sme_state query_sme_state(uint64_t seed)
    __asm__("___arm_sme_state");

int main(void) {
  int has_sme = 0;
  size_t size = sizeof(has_sme);
  if (sysctlbyname("hw.optional.arm.FEAT_SME", &has_sme, &size, 0, 0) ||
      size != sizeof(has_sme) || !has_sme)
    return 0;

  struct sme_state clean = query_sme_state(0);
  struct sme_state dirty = query_sme_state(UINT64_MAX);
  const uint64_t capabilities = UINT64_C(0xc000000000000000);
  const uint64_t reserved = UINT64_C(0x3ffffffffffffffc);
  assert((clean.state & capabilities) == capabilities);
  assert((dirty.state & capabilities) == capabilities);
  assert((clean.state & reserved) == 0);
  assert((dirty.state & reserved) == 0);
  assert(clean.state == dirty.state);
  assert(clean.tpidr2 == dirty.tpidr2);
  return 0;
}
