// RUN: %clang_cc1 -triple x86_64-pc-windows-msvc -fdump-record-layouts-complete -fsyntax-only %s | FileCheck %s --check-prefix=WITH
// RUN: %clang_cc1 -triple x86_64-pc-windows-msvc -vtordisp-mode=1 -fdump-record-layouts-complete -fsyntax-only %s | FileCheck %s --check-prefix=WITH
// RUN: %clang_cl --target=x86_64-pc-windows-msvc /vd2 /Zs -Xclang -fdump-record-layouts-complete -- %s | FileCheck %s --check-prefix=WITH
// RUN: %clang_cl --target=x86_64-pc-windows-msvc /vd0 /Zs -Xclang -fdump-record-layouts-complete -- %s | FileCheck %s --check-prefix=WITHOUT --implicit-check-not='vtordisp for'
// RUN: not %clang_cc1 -triple x86_64-pc-windows-msvc -vtordisp-mode=3 -fsyntax-only %s 2>&1 | FileCheck %s --check-prefix=BAD-ENUM
// RUN: not %clang_cl --target=x86_64-pc-windows-msvc /vd4 /Zs -- %s 2>&1 | FileCheck %s --check-prefix=BAD-ALIAS

// WITH: struct Derived
// WITH: (vtordisp for vbase Base)
// WITHOUT: struct Derived
// BAD-ENUM: error: invalid value '3' in '-vtordisp-mode=3'
// BAD-ALIAS: error: invalid value '4' in '-vtordisp-mode=4'

struct Base {
  virtual void f();
};

struct Derived : virtual Base {
  Derived();
  void f() override;
};

Derived::Derived() {}
void Derived::f() {}
