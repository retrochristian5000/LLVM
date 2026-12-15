# Keep the ordinary LLVM build unchanged. The managed compiler distribution
# can omit standalone developer utilities that are not part of compilation.
option(LLVM_WHP_LEAN_TOOLS "Omit optional developer tools in the WHP compiler build" OFF)
option(LLVM_TOOL_OPT_VIEWER_BUILD "Build the optimization report viewer" ON)

if(LLVM_WHP_LEAN_TOOLS)
  if(LLVM_INCLUDE_TESTS OR CLANG_INCLUDE_TESTS)
    message(FATAL_ERROR "LLVM_WHP_LEAN_TOOLS requires LLVM and Clang tests to be disabled")
  endif()
  # Normal variables intentionally shadow, rather than overwrite, cache
  # preferences. Turning the profile off restores the original choices.
  set(LLVM_TOOL_LLVM_STRESS_BUILD OFF)
  set(LLVM_TOOL_LLVM_REDUCE_BUILD OFF)
  set(LLVM_TOOL_OPT_VIEWER_BUILD OFF)
  set(CLANG_TOOL_CLANG_DIFF_BUILD OFF)
  set(CLANG_TOOL_CLANG_IMPORT_TEST_BUILD OFF)
endif()
