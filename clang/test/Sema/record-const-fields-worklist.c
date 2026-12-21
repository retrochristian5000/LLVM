// RUN: %clang_cc1 -fsyntax-only -verify %s

// Put enough distinct records in the worklist to exceed its inline capacity.
#define RECORD(N) struct R##N { int x; }
RECORD(0);
RECORD(1);
RECORD(2);
RECORD(3);
RECORD(4);
RECORD(5);
RECORD(6);
RECORD(7);
RECORD(8);

struct Mutable {
  struct R0 a, b;
  struct R1 c;
  struct R2 d;
  struct R3 e;
  struct R4 f;
  struct R5 g;
  struct R6 h;
  struct R7 i;
  struct R8 j, k;
};

typedef const int ConstInt;
struct Leaf {
  ConstInt value; // expected-note {{declared const here}}
};

struct Nested {
  struct Leaf a, b;
};

struct Immutable {
  struct Mutable common;
  struct Nested tail;
};

void assign(struct Mutable *mutable, struct Immutable *immutable) {
  *mutable = (struct Mutable){0};
  *immutable = (struct Immutable){0}; // expected-error {{cannot assign}}
}
