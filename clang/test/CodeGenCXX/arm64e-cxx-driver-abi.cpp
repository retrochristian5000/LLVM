// REQUIRES: aarch64-registered-target
// RUN: %clangxx -target arm64e-apple-macos13 -mcpu=apple-a18-pro -O0 -S %s -o - | FileCheck %s --check-prefix=AUTH
// RUN: %clangxx -target arm64e-apple-macos13 -mcpu=apple-a18-pro -O2 -S %s -o - | FileCheck %s --check-prefix=AUTH
// RUN: %clangxx -target arm64-apple-macos13 -mcpu=apple-a18-pro -O2 -S %s -o - | FileCheck %s --check-prefix=PLAIN
// RUN: %clangxx -target arm64e-apple-macos13 -mcpu=apple-a18-pro -DREJECT -fsyntax-only -Xclang -verify %s
// RUN: %clangxx -target arm64e-apple-macos13 -mcpu=apple-a18-pro -DREJECT -fno-ptrauth-returns -fsyntax-only %s
// RUN: %clangxx -target arm64-apple-macos13 -mcpu=apple-a18-pro -DREJECT -fsyntax-only %s

struct Widget {
  virtual int method(int);
};

using Member = int (Widget::*)(int);

// Virtual dispatch needs the authenticated, address-diverse vtable entry.
// AUTH-LABEL: _call_virtual:
// AUTH: pacibsp
// AUTH: blraa x{{[0-9]+}}, x{{[0-9]+}}
// AUTH: retab
// PLAIN-LABEL: _call_virtual:
// PLAIN-NOT: pacibsp
// PLAIN: blr x{{[0-9]+}}
// PLAIN-NOT: retab
// PLAIN: ret{{[ \t]*$}}
extern "C" int call_virtual(Widget *obj, int x) {
  return obj->method(x) + 1;
}

// A member-function pointer uses the ABI's type discriminator, not the
// ordinary C function-pointer representation.
// AUTH-LABEL: _call_member:
// AUTH: pacibsp
// AUTH: blraa x{{[0-9]+}}, x{{[0-9]+}}
// AUTH: retab
// PLAIN-LABEL: _call_member:
// PLAIN-NOT: pacibsp
// PLAIN: blr x{{[0-9]+}}
// PLAIN-NOT: retab
// PLAIN: ret{{[ \t]*$}}
extern "C" int call_member(Widget *obj, Member method, int x) {
  return (obj->*method)(x) + 1;
}

#ifdef REJECT
struct Overrides {
  // A method-local request must not be silently dropped under the default ABI.
  __attribute__((target("branch-protection=pac-ret+leaf")))
  int leaf(); // expected-error@-1 {{invalid or misplaced branch protection specification 'pac-ret+leaf'}}
  __attribute__((target("branch-protection=standard")))
  int standard(); // expected-error@-1 {{invalid or misplaced branch protection specification 'standard'}}
  __attribute__((target("branch-protection=gcs")))
  int gcs(); // expected-error@-1 {{invalid or misplaced branch protection specification 'gcs'}}
  __attribute__((target("branch-protection=bti"))) int bti();
  __attribute__((target("branch-protection=none"))) int none();
};
#endif
