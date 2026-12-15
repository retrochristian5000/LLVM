cmake_minimum_required(VERSION 3.20)
# Exercise the same policy used by the full LLVM configure.
set(LLVM_INCLUDE_TESTS OFF)
set(CLANG_INCLUDE_TESTS OFF)
set(LLVM_TOOL_LLVM_REDUCE_BUILD ON CACHE BOOL "")
set(CLANG_TOOL_CLANG_DIFF_BUILD ON CACHE BOOL "")
set(LLVM_TOOL_LLVM_STRESS_BUILD OFF CACHE BOOL "")
set(LLVM_WHP_LEAN_TOOLS ON CACHE BOOL "")
include("${CMAKE_CURRENT_LIST_DIR}/../modules/WHPLeanTools.cmake")
foreach(tool LLVM_TOOL_LLVM_STRESS_BUILD LLVM_TOOL_LLVM_REDUCE_BUILD
             LLVM_TOOL_OPT_VIEWER_BUILD CLANG_TOOL_CLANG_DIFF_BUILD
             CLANG_TOOL_CLANG_IMPORT_TEST_BUILD)
  if(${tool})
    message(FATAL_ERROR "Lean profile failed to disable ${tool}")
  endif()
endforeach()
if(NOT "$CACHE{LLVM_TOOL_LLVM_REDUCE_BUILD}" OR
   NOT "$CACHE{CLANG_TOOL_CLANG_DIFF_BUILD}" OR
   "$CACHE{LLVM_TOOL_LLVM_STRESS_BUILD}" OR
   NOT "$CACHE{LLVM_TOOL_OPT_VIEWER_BUILD}")
  message(FATAL_ERROR "Lean profile overwrote saved tool selections")
endif()
# Reconfiguration begins with a new variable scope; simulate that by
# clearing the normal overrides before applying the disabled profile.
foreach(tool LLVM_TOOL_LLVM_STRESS_BUILD LLVM_TOOL_LLVM_REDUCE_BUILD
             LLVM_TOOL_OPT_VIEWER_BUILD CLANG_TOOL_CLANG_DIFF_BUILD
             CLANG_TOOL_CLANG_IMPORT_TEST_BUILD)
  unset(${tool})
endforeach()
set(LLVM_WHP_LEAN_TOOLS OFF CACHE BOOL "" FORCE)
include("${CMAKE_CURRENT_LIST_DIR}/../modules/WHPLeanTools.cmake")
if(NOT LLVM_TOOL_LLVM_REDUCE_BUILD OR NOT CLANG_TOOL_CLANG_DIFF_BUILD OR
   LLVM_TOOL_LLVM_STRESS_BUILD OR NOT LLVM_TOOL_OPT_VIEWER_BUILD)
  message(FATAL_ERROR "Disabling lean profile did not restore choices")
endif()
message(STATUS "WHP lean tool policy: passed")
