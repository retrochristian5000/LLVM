// REQUIRES: system-darwin || system-linux
// RUN: %python -c "import sys; f = open(sys.argv[1], 'wb'); f.truncate((1 << 32) + 17); f.close()" %t.cc
// RUN: not %clangxx -fsyntax-only %t.cc 2>&1 | FileCheck %s

// CHECK: fatal error: translation unit is too large for Clang to process: ran out of source locations
