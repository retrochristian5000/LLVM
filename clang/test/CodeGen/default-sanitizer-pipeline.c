// RUN: %clang --target=x86_64-unknown-linux-gnu -S -emit-llvm %s -o - | FileCheck %s --check-prefix=DEFAULT --implicit-check-not=__sanitizer_cov
// RUN: %clang --target=x86_64-unknown-linux-gnu -S -emit-llvm -fsanitize-coverage=trace-pc-guard %s -o - | FileCheck %s --check-prefix=COVERAGE
// RUN: %clang --target=x86_64-unknown-linux-gnu -S -emit-llvm -O1 -mllvm -sanitizer-early-opt-ep -fsanitize-coverage=trace-pc-guard %s -o - | FileCheck %s --check-prefix=COVERAGE

// Coverage alone must still register the pass, without any -fsanitize option.
// DEFAULT-LABEL: define{{.*}} @load(
// COVERAGE-LABEL: define{{.*}} @load(
// COVERAGE: call void @__sanitizer_cov_trace_pc_guard(
int load(int *p) {
  return *p;
}
