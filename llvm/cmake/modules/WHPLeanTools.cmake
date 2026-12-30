# Keep ordinary LLVM builds unchanged. The managed compiler distribution
# can omit standalone developer utilities and their private libraries.
option(LLVM_WHP_LEAN_TOOLS "Omit optional developer tools in the WHP compiler build" OFF)
option(LLVM_TOOL_OPT_VIEWER_BUILD "Build the optimization report viewer" ON)

if(LLVM_WHP_LEAN_TOOLS)
  if(LLVM_INCLUDE_TESTS OR CLANG_INCLUDE_TESTS)
    message(FATAL_ERROR "LLVM_WHP_LEAN_TOOLS requires LLVM and Clang tests to be disabled")
  endif()

  # A custom distribution can explicitly request a normally pruned tool or
  # private library. Preserve those targets, including named distributions.
  # The llvm-libraries umbrella is deliberately not an explicit tool request:
  # otherwise every tool-private archive would defeat the lean profile.
  set(whp_requested_components ${LLVM_DISTRIBUTION_COMPONENTS})
  foreach(distribution IN LISTS LLVM_DISTRIBUTIONS)
    list(APPEND whp_requested_components
      ${LLVM_${distribution}_DISTRIBUTION_COMPONENTS})
  endforeach()

  # Normal variables shadow cache preferences so a subsequent full configure
  # restores them. Only prune directories whose libraries are tool-private.
  function(whp_prune_tool option)
    set(whp_keep_tool OFF)
    foreach(component ${ARGN})
      if(component IN_LIST whp_requested_components)
        set(whp_keep_tool ON)
      endif()
    endforeach()
    if(NOT whp_keep_tool)
      set(${option} OFF PARENT_SCOPE)
    endif()
  endfunction()

  whp_prune_tool(LLVM_TOOL_LLVM_STRESS_BUILD llvm-stress)
  whp_prune_tool(LLVM_TOOL_LLVM_REDUCE_BUILD llvm-reduce)
  whp_prune_tool(LLVM_TOOL_OPT_VIEWER_BUILD opt-viewer)
  whp_prune_tool(CLANG_TOOL_CLANG_DIFF_BUILD clang-diff)
  whp_prune_tool(CLANG_TOOL_CLANG_IMPORT_TEST_BUILD clang-import-test)
  whp_prune_tool(LLVM_TOOL_LLVM_EXEGESIS_BUILD llvm-exegesis LLVMExegesis
     LLVMExegesisAArch64 LLVMExegesisMips LLVMExegesisPowerPC
     LLVMExegesisRISCV LLVMExegesisX86)
  whp_prune_tool(LLVM_TOOL_LLVM_DIFF_BUILD llvm-diff LLVMDiff)
  whp_prune_tool(LLVM_TOOL_LLVM_CFI_VERIFY_BUILD llvm-cfi-verify LLVMCFIVerify)
  whp_prune_tool(LLVM_TOOL_LLUBI_BUILD llubi LLVMUBAwareInterpreter)
  if(NOT LLVM_IR2VEC_ENABLE_PYTHON_BINDINGS)
    whp_prune_tool(LLVM_TOOL_LLVM_IR2VEC_BUILD llvm-ir2vec
      LLVMIREmbUtils LLVMMIREmbUtils)
  endif()
  unset(whp_requested_components)
endif()
