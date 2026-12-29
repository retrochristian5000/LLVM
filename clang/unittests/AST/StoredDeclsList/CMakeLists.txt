# Keep the declaration-list regression runnable without compiling the
# combined AllClangUnitTests binary and its unrelated test sources.
add_distinct_clang_unittest(StoredDeclsListTests
  StoredDeclsListTest.cpp
  CLANG_LIBS
  clangAST
  clangBasic
  clangFrontend
  clangTooling
  LLVM_COMPONENTS
  Support
  TargetParser
  )
