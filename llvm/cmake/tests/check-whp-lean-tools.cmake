cmake_minimum_required(VERSION 3.20)
set(LLVM_INCLUDE_TESTS OFF)
set(CLANG_INCLUDE_TESTS OFF)
set(tools LLVM_TOOL_LLVM_STRESS_BUILD LLVM_TOOL_LLVM_REDUCE_BUILD
  LLVM_TOOL_OPT_VIEWER_BUILD CLANG_TOOL_CLANG_DIFF_BUILD
  CLANG_TOOL_CLANG_IMPORT_TEST_BUILD LLVM_TOOL_LLVM_EXEGESIS_BUILD
  LLVM_TOOL_LLVM_DIFF_BUILD LLVM_TOOL_LLVM_CFI_VERIFY_BUILD
  LLVM_TOOL_LLUBI_BUILD LLVM_TOOL_LLVM_IR2VEC_BUILD)
foreach(tool IN LISTS tools)
  set(${tool} ON CACHE BOOL "")
endforeach()
# Explicitly disabled tools are never forced back on.
set(LLVM_TOOL_LLVM_STRESS_BUILD OFF CACHE BOOL "" FORCE)
set(LLVM_DISTRIBUTION_COMPONENTS clang lld llvm-libraries)
set(LLVM_WHP_LEAN_TOOLS ON CACHE BOOL "")
include("${CMAKE_CURRENT_LIST_DIR}/../modules/WHPLeanTools.cmake")
foreach(tool IN LISTS tools)
  if(${tool})
    message(FATAL_ERROR "Lean profile retained ${tool}")
  endif()
  if(NOT tool STREQUAL "LLVM_TOOL_LLVM_STRESS_BUILD" AND NOT "$CACHE{${tool}}")
    message(FATAL_ERROR "Lean profile overwrote ${tool} cache preference")
  endif()
  unset(${tool})
endforeach()

# Custom named distributions preserve exact tool and library requests, not
# the unrelated directories. A normal variable must not override OFF.
set(LLVM_DISTRIBUTION_COMPONENTS "")
set(LLVM_DISTRIBUTIONS Runtime Diagnostics)
set(LLVM_Runtime_DISTRIBUTION_COMPONENTS clang llvm-libraries)
set(LLVM_Diagnostics_DISTRIBUTION_COMPONENTS llvm-stress llvm-reduce
    LLVMExegesisX86 LLVMDiff llvm-cfi-verify clang-diff opt-viewer)
set(LLVM_IR2VEC_ENABLE_PYTHON_BINDINGS ON)
include("${CMAKE_CURRENT_LIST_DIR}/../modules/WHPLeanTools.cmake")
foreach(tool LLVM_TOOL_LLVM_REDUCE_BUILD LLVM_TOOL_LLVM_EXEGESIS_BUILD
    LLVM_TOOL_LLVM_DIFF_BUILD LLVM_TOOL_LLVM_CFI_VERIFY_BUILD
    CLANG_TOOL_CLANG_DIFF_BUILD LLVM_TOOL_OPT_VIEWER_BUILD LLVM_TOOL_LLVM_IR2VEC_BUILD)
  if(NOT ${tool})
    message(FATAL_ERROR "Custom profile lost ${tool}")
  endif()
endforeach()
foreach(tool LLVM_TOOL_LLVM_STRESS_BUILD LLVM_TOOL_LLUBI_BUILD
    CLANG_TOOL_CLANG_IMPORT_TEST_BUILD)
  if(${tool})
    message(FATAL_ERROR "Custom profile retained unrequested/disabled ${tool}")
  endif()
endforeach()
# Reconfiguration begins with a fresh normal variable scope.
foreach(tool IN LISTS tools)
  unset(${tool})
endforeach()
set(LLVM_WHP_LEAN_TOOLS OFF CACHE BOOL "" FORCE)
include("${CMAKE_CURRENT_LIST_DIR}/../modules/WHPLeanTools.cmake")
foreach(tool IN LISTS tools)
  if(NOT tool STREQUAL "LLVM_TOOL_LLVM_STRESS_BUILD" AND NOT ${tool})
    message(FATAL_ERROR "Full profile failed to restore ${tool}")
  endif()
endforeach()
if(LLVM_TOOL_LLVM_STRESS_BUILD)
  message(FATAL_ERROR "Full profile overrode disabled tool")
endif()
message(STATUS "WHP lean, full and custom tool profiles: passed")
