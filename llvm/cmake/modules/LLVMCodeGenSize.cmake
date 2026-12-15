# Optimize only the central CodeGen component, not generated target code.
option(LLVM_CODEGEN_OPTIMIZE_SIZE "Optimize LLVMCodeGen for smaller host code" OFF)

if(LLVM_CODEGEN_OPTIMIZE_SIZE)
  include(CheckCXXCompilerFlag)
  if(MSVC)
    set(LLVM_CODEGEN_SIZE_FLAG /O1)
  else()
    set(LLVM_CODEGEN_SIZE_FLAG -Os)
  endif()
  check_cxx_compiler_flag("${LLVM_CODEGEN_SIZE_FLAG}" LLVM_CODEGEN_SIZE_FLAG_SUPPORTED)
  if(NOT LLVM_CODEGEN_SIZE_FLAG_SUPPORTED)
    message(FATAL_ERROR "LLVM_CODEGEN_OPTIMIZE_SIZE requires ${LLVM_CODEGEN_SIZE_FLAG}")
  endif()
  # Other components may have different optimization-dependent macros.
  set(LLVM_CODEGEN_SIZE_PCH_ARG DISABLE_PCH_REUSE)
endif()

function(llvm_codegen_apply_size_options)
  if(LLVM_CODEGEN_OPTIMIZE_SIZE)
    foreach(target LLVMCodeGen obj.LLVMCodeGen)
      if(TARGET ${target})
        target_compile_options(${target} PRIVATE
          "$<$<AND:$<COMPILE_LANGUAGE:CXX>,$<CONFIG:Release,RelWithDebInfo>>:${LLVM_CODEGEN_SIZE_FLAG}>")
      endif()
    endforeach()
  endif()
endfunction()
