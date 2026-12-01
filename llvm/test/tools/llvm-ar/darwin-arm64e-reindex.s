# REQUIRES: aarch64-registered-target
# RUN: llvm-mc -triple=arm64e-apple-macosx13.0 -filetype=obj %s -o %t.o
# RUN: rm -f %t.a
# RUN: llvm-ar --format=darwin rcs %t.a %t.o
# RUN: cp %t.a %t.good.a
# RUN: %python -c "from pathlib import Path; p=Path(r'%t.a'); b=p.read_bytes(); assert b.count(b'_real\\0') >= 2; p.write_bytes(b.replace(b'_real\\0', b'_fake\\0', 1))"
# RUN: llvm-nm --print-armap %t.a | FileCheck %s --check-prefix=STALE
# RUN: llvm-ranlib %t.a
# RUN: llvm-nm --print-armap %t.a | FileCheck %s --check-prefix=FRESH
# RUN: cmp %t.a %t.good.a
# RUN: %python -c "from pathlib import Path; p=Path(r'%t.a'); b=p.read_bytes(); p.write_bytes(b.replace(b'_real\\0', b'_fake\\0', 1))"
# RUN: llvm-ar s %t.a
# RUN: cmp %t.a %t.good.a

# STALE: _fake in
# FRESH: _real in

.text
.globl _real
_real:
  ret
