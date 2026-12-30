# Check whether the configured archive tools support deterministic archives.
# Keep the probe in CMake's private files directory, not in the build root:
# a project may legitimately have an archive named t.a there.
function(llvm_check_archive_determinism result)
  set(probe "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles/LLVMArchiveDeterminism.a")
  file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles")
  file(REMOVE "${probe}")
  set(supported FALSE)
  execute_process(COMMAND "${CMAKE_AR}" rD "${probe}"
                  RESULT_VARIABLE ar_result
                  OUTPUT_QUIET ERROR_QUIET)
  if("${ar_result}" STREQUAL "0")
    execute_process(COMMAND "${CMAKE_RANLIB}" -D "${probe}"
                    RESULT_VARIABLE ranlib_result
                    OUTPUT_QUIET ERROR_QUIET)
    if("${ranlib_result}" STREQUAL "0")
      set(supported TRUE)
    endif()
  endif()
  # A failing archiver can create a partial archive before it exits.
  file(REMOVE "${probe}")
  set(${result} "${supported}" PARENT_SCOPE)
endfunction()
