include(CMakeCheckCompilerFlagCommonPatterns)

# Test compiler can compile simple C/C++/Objective-C program without invoking
# the linker.
#
# try_compile_only(
#   OUTPUT_VAR
#   [SOURCE source_text]
#   [FLAGS flag_0 [ flag_1 ]]
# )
#
# OUTPUT_VAR - The variable name to store the result. The result is a boolean
#              `True` or `False`.
#
# SOURCE     - Optional. If specified use source the source text string
#              specified. If not specified source code will be used that is C,
#              C++, and Objective-C compatible.
#
# FLAGS      - Optional. If specified pass the one or more specified flags to
#              the compiler.
#
# EXAMPLES:
#
# try_compile_only(HAS_F_NO_RTTI FLAGS "-fno-rtti")
#
# try_compile_only(HAS_CXX_AUTO_TYPE_DECL
#   SOURCE "int foo(int x) { auto y = x + 1; return y;}"
#   FLAGS "-x" "c++" "-std=c++11" "-Werror=c++11-extensions"
# )
#
function(try_compile_only output)
  # PARSE_ARGV preserves semicolons in the original source argument.
  cmake_parse_arguments(PARSE_ARGV 1 ARG "" "SOURCE" "FLAGS")
  if(ARG_UNPARSED_ARGUMENTS OR ARG_KEYWORDS_MISSING_VALUES)
    message(FATAL_ERROR "Unexpected or incomplete arguments to try_compile_only")
  endif()
  if(NOT DEFINED ARG_SOURCE)
    set(ARG_SOURCE "int foo(int x, int y) { return x + y; }\n")
  endif()
  set(probe_dir "${CMAKE_BINARY_DIR}${CMAKE_FILES_DIRECTORY}")
  file(MAKE_DIRECTORY "${probe_dir}")
  set(SIMPLE_C "${probe_dir}/src.c")
  set(test_object "${probe_dir}/test.o")
  file(WRITE "${SIMPLE_C}" "${ARG_SOURCE}\n")
  # Do not allow a stale object to satisfy a new compiler probe.
  file(REMOVE "${test_object}")

  # Parse the compiler rule before substituting paths and argument lists.
  # In particular, Xcode and SDK paths can contain spaces.
  separate_arguments(rule NATIVE_COMMAND "${CMAKE_C_COMPILE_OBJECT}")
  separate_arguments(base_flags NATIVE_COMMAND "${CMAKE_C_FLAGS}")
  separate_arguments(compiler_arg1 NATIVE_COMMAND "${CMAKE_C_COMPILER_ARG1}")
  set(TRY_COMPILE_FLAGS ${base_flags} ${ARG_FLAGS})
  if(CMAKE_C_COMPILER_ID MATCHES Clang AND CMAKE_C_COMPILER_TARGET)
    list(APPEND TRY_COMPILE_FLAGS "--target=${CMAKE_C_COMPILER_TARGET}")
  endif()

  set(test_compile_command)
  foreach(arg IN LISTS rule)
    if(arg STREQUAL "<CMAKE_C_COMPILER>")
      list(APPEND test_compile_command "${CMAKE_C_COMPILER}" ${compiler_arg1})
    elseif(arg STREQUAL "<FLAGS>")
      list(APPEND test_compile_command ${TRY_COMPILE_FLAGS})
    else()
      string(REPLACE "<OBJECT>" "${test_object}" arg "${arg}")
      string(REPLACE "<SOURCE>" "${SIMPLE_C}" arg "${arg}")
      # Preserve the existing treatment of unused rule substitutions.
      string(REGEX REPLACE "<[A-Za-z0-9_]*>" "" arg "${arg}")
      if(NOT arg STREQUAL "")
        list(APPEND test_compile_command "${arg}")
      endif()
    endif()
  endforeach()

  execute_process(
    COMMAND ${test_compile_command}
    RESULT_VARIABLE result
    OUTPUT_VARIABLE TEST_OUTPUT
    ERROR_VARIABLE TEST_ERROR
  )

  CHECK_COMPILER_FLAG_COMMON_PATTERNS(_CheckCCompilerFlag_COMMON_PATTERNS)
  set(ERRORS_FOUND OFF)
  foreach(var ${_CheckCCompilerFlag_COMMON_PATTERNS})
    if("${var}" STREQUAL "FAIL_REGEX")
      continue()
    endif()
    if("${TEST_ERROR}" MATCHES "${var}" OR "${TEST_OUTPUT}" MATCHES "${var}")
      set(ERRORS_FOUND ON)
    endif()
  endforeach()

  if("${result}" STREQUAL "0" AND NOT ERRORS_FOUND AND EXISTS "${test_object}")
    set(${output} True PARENT_SCOPE)
  else()
    file(APPEND "${probe_dir}/CMakeError.log"
        "Testing compiler for supporting " ${ARGN} ":\n"
        "Command: ${test_compile_command}\n"
        "${TEST_OUTPUT}\n${TEST_ERROR}\n${result}\n")
    set(${output} False PARENT_SCOPE)
  endif()
endfunction()

function(builtin_check_c_compiler_flag flag output)
  if(NOT DEFINED ${output})
    message(STATUS "Performing Test ${output}")
    separate_arguments(probe_flags NATIVE_COMMAND "${flag} ${CMAKE_REQUIRED_FLAGS}")
    try_compile_only(result FLAGS ${probe_flags})
    set(${output} ${result} CACHE INTERNAL "Compiler supports ${flag}")
    if(${result})
      message(STATUS "Performing Test ${output} - Success")
    else()
      message(STATUS "Performing Test ${output} - Failed")
    endif()
  endif()
endfunction()

function(builtin_check_c_compiler_source output source)
  if(NOT DEFINED ${output})
    message(STATUS "Performing Test ${output}")
    try_compile_only(result SOURCE "${source}")
    set(${output} ${result} CACHE INTERNAL "Compiler supports source probe ${output}")
    if(${result})
      message(STATUS "Performing Test ${output} - Success")
    else()
      message(STATUS "Performing Test ${output} - Failed")
    endif()
  endif()
endfunction()
