// RUN: clang-tblgen -I %p/../../include %s --gen-clang-builtins | FileCheck %s
// RUN: not clang-tblgen -I %p/../../include %s --gen-clang-builtins -DMIXED_PREFIXES 2>&1 | FileCheck %s --check-prefix=MIXED
// RUN: not clang-tblgen -I %p/../../include %s --gen-clang-builtins -DPREFIXED_ATOMIC 2>&1 | FileCheck %s --check-prefix=ATOMIC

include "clang/Basic/BuiltinsBase.td"

def FirstPrefix : NamePrefix<"__builtin_first_">;
def SecondPrefix : NamePrefix<"__builtin_second_">;

def First : Builtin {
  let Prototype = "void()";
  let Spellings = ["one"];
  let RequiredNamePrefix = FirstPrefix;
}

def Another : Builtin {
  let Prototype = "void()";
  let Spellings = ["two"];
  let RequiredNamePrefix = FirstPrefix;
}

// CHECK-DAG: BI__builtin_first_one,
// CHECK-DAG: BI__builtin_first_two,

#ifdef MIXED_PREFIXES
// MIXED: :[[# @LINE + 1]]:{{[0-9]+}}: error: builtin 'Mixed' requires prefix '__builtin_second_', but the table already uses '__builtin_first_'
def Mixed : Builtin {
  let Prototype = "void()";
  let Spellings = ["one"];
  let RequiredNamePrefix = SecondPrefix;
}
#endif

#ifdef PREFIXED_ATOMIC
// ATOMIC: :[[# @LINE + 1]]:{{[0-9]+}}: error: atomic builtin 'PrefixedAtomic' cannot require a name prefix
def PrefixedAtomic : AtomicBuiltin {
  let Prototype = "void()";
  let Spellings = ["atomic"];
  let RequiredNamePrefix = FirstPrefix;
}
#endif
