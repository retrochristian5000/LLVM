; RUN: not llc -mtriple=arm64-apple-macosx -mcpu=apple-a18-pro -aarch64-sve-vector-bits-min=512 -aarch64-sve-vector-bits-max=256 < %s 2>&1 | FileCheck %s --check-prefix=ORDER
; RUN: not llc -mtriple=arm64-apple-macosx -mcpu=apple-a18-pro -aarch64-sve-vector-bits-min=129 < %s 2>&1 | FileCheck %s --check-prefix=ALIGN

; ORDER: minimum SVE vector length exceeds maximum
; ALIGN: SVE requires vector length in multiples of 128

define void @streaming() "aarch64_pstate_sm_body" {
  ret void
}
