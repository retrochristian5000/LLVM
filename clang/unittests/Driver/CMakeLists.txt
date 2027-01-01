# Build a small dedicated driver executable for CI lanes that only need
# driver regressions; retain the combined test binary by default.
option(CLANG_DRIVER_TESTS_STANDALONE "Build ClangDriverTests as a separate executable" OFF)
if(CLANG_DRIVER_TESTS_STANDALONE)
  set(driver_test_function add_distinct_clang_unittest)
else()
  set(driver_test_function add_clang_unittest)
endif()
cmake_language(CALL ${driver_test_function} ClangDriverTests
  DistroTest.cpp
  DXCModeTest.cpp
  EarlyOptionsTest.cpp
  ../../tools/driver/EarlyOptions.c
  EscapedCommandLineTest.cpp
  GCCVersionTest.cpp
  ToolChainTest.cpp
  ModuleCacheTest.cpp
  MultilibBuilderTest.cpp
  MultilibTest.cpp
  SanitizerArgsTest.cpp
  CLANG_LIBS
  clangDriver
  clangBasic
  clangFrontend # For TextDiagnosticPrinter.
  clangOptions
  clangSerialization
  LLVM_COMPONENTS
  ${LLVM_TARGETS_TO_BUILD}
  MC
  Option
  Support
  TargetParser
  )
