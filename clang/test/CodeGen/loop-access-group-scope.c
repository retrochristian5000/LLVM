// RUN: %clang_cc1 -triple x86_64-unknown-linux-gnu -emit-llvm -disable-llvm-passes -o - %s | FileCheck %s

extern void ordinary_before(void), outer_before(void), inner_call(void);
extern void outer_after(void), ordinary_after(void);

void access_group_scope(int n) {
  // CHECK-LABEL: define{{.*}} @access_group_scope(
  for (int i = 0; i < n; ++i) {
    // CHECK: call void @ordinary_before(){{$}}
    ordinary_before();
  }
#pragma clang loop vectorize(assume_safety)
  for (int i = 0; i < n; ++i) {
    // CHECK: call void @outer_before(), !llvm.access.group ![[OUTER:[0-9]+]]
    outer_before();
#pragma clang loop vectorize(assume_safety)
    for (int j = 0; j < n; ++j) {
      // CHECK: call void @inner_call(), !llvm.access.group ![[BOTH:[0-9]+]]
      inner_call();
    }
    // CHECK: call void @outer_after(), !llvm.access.group ![[OUTER]]
    outer_after();
  }
  for (int i = 0; i < n; ++i) {
    // CHECK: call void @ordinary_after(){{$}}
    ordinary_after();
  }
}

// CHECK: ![[OUTER]] = distinct !{}
// CHECK: ![[BOTH]] = !{![[OUTER]], ![[INNER:[0-9]+]]}
// CHECK: ![[INNER]] = distinct !{}
