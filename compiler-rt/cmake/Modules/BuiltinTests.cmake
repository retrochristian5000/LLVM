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

# Cache only results belonging to the current probe and toolchain inputs.
# Metadata checks avoid hashing a potentially large compiler for every probe.
function(builtin_probe_signature output kind input)
  file(SHA256 "${CMAKE_CURRENT_FUNCTION_LIST_FILE}" helper_hash)
  set(identity "${helper_hash}")
  foreach(var IN ITEMS
      CMAKE_VERSION CMAKE_HOST_SYSTEM_NAME CMAKE_SYSTEM_NAME
      CMAKE_SYSTEM_PROCESSOR CMAKE_CROSSCOMPILING
      CMAKE_C_COMPILER CMAKE_C_COMPILER_ID CMAKE_C_COMPILER_VERSION
      CMAKE_C_COMPILER_ARG1 CMAKE_C_COMPILER_TARGET
      CMAKE_C_COMPILE_OBJECT CMAKE_C_FLAGS CMAKE_REQUIRED_FLAGS
      CMAKE_SYSROOT CMAKE_SYSROOT_COMPILE CMAKE_OSX_SYSROOT
      CMAKE_OSX_ARCHITECTURES CMAKE_OSX_DEPLOYMENT_TARGET)
    string(SHA256 field "${${var}}")
    string(APPEND identity ":${var}=${field}")
  endforeach()
  foreach(var IN ITEMS PATH SDKROOT DEVELOPER_DIR TOOLCHAINS
      MACOSX_DEPLOYMENT_TARGET IPHONEOS_DEPLOYMENT_TARGET
      TVOS_DEPLOYMENT_TARGET WATCHOS_DEPLOYMENT_TARGET XROS_DEPLOYMENT_TARGET
      CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH
      COMPILER_PATH GCC_EXEC_PREFIX CCC_OVERRIDE_OPTIONS CLANG_NO_DEFAULT_CONFIG)
    string(SHA256 field "$ENV{${var}}")
    string(APPEND identity ":env:${var}=${field}")
  endforeach()
  if(EXISTS "${CMAKE_C_COMPILER}" AND NOT IS_DIRECTORY "${CMAKE_C_COMPILER}")
    file(REAL_PATH "${CMAKE_C_COMPILER}" compiler_path)
    file(TIMESTAMP "${compiler_path}" compiler_mtime "%s" UTC)
    file(SIZE "${compiler_path}" compiler_size)
    string(SHA256 field "${compiler_path}:${compiler_mtime}:${compiler_size}")
    string(APPEND identity ":compiler=${field}")
  else()
    string(APPEND identity ":compiler=missing")
  endif()
  foreach(sdk IN ITEMS "${CMAKE_OSX_SYSROOT}" "${CMAKE_SYSROOT}"
      "${CMAKE_SYSROOT_COMPILE}" "$ENV{SDKROOT}")
    if(IS_DIRECTORY "${sdk}")
      file(REAL_PATH "${sdk}" sdk_path)
      string(SHA256 field "${sdk_path}")
      string(APPEND identity ":sdk=${field}")
      foreach(metadata IN ITEMS SDKSettings.json SDKSettings.plist)
        if(EXISTS "${sdk_path}/${metadata}")
          file(SHA256 "${sdk_path}/${metadata}" field)
          string(APPEND identity ":${metadata}=${field}")
        endif()
      endforeach()
    endif()
  endforeach()
  string(SHA256 input_hash "${input}")
  string(SHA256 signature "${identity}:${kind}:${input_hash}")
  set(${output} "${signature}" PARENT_SCOPE)
endfunction()

function(builtin_probe_cache_hit output signature hit)
  set(${hit} FALSE PARENT_SCOPE)
  if(NOT DEFINED ${output})
    return()
  endif()
  # Preserve ordinary variables and explicit non-INTERNAL cache overrides.
  if(NOT DEFINED CACHE{${output}})
    set(${hit} TRUE PARENT_SCOPE)
    return()
  endif()
  get_property(cache_type CACHE "${output}" PROPERTY TYPE)
  if(NOT cache_type STREQUAL "INTERNAL" OR
      NOT "${${output}}" STREQUAL "$CACHE{${output}}")
    set(${hit} TRUE PARENT_SCOPE)
    return()
  endif()
  if("$CACHE{${output}_BUILTIN_PROBE_SIGNATURE}" STREQUAL "${signature}")
    set(${hit} TRUE PARENT_SCOPE)
  endif()
endfunction()

function(builtin_check_c_compiler_flag flag output)
  builtin_probe_signature(signature flag "${flag}")
  builtin_probe_cache_hit("${output}" "${signature}" hit)
  if(NOT hit)
    message(STATUS "Performing Test ${output}")
    separate_arguments(probe_flags NATIVE_COMMAND "${flag} ${CMAKE_REQUIRED_FLAGS}")
    try_compile_only(result FLAGS ${probe_flags})
    set(${output} ${result} CACHE INTERNAL "Compiler supports ${flag}")
    set(${output}_BUILTIN_PROBE_SIGNATURE "${signature}" CACHE INTERNAL
        "Inputs for compiler probe ${output}")
    if(result)
      message(STATUS "Performing Test ${output} - Success")
    else()
      message(STATUS "Performing Test ${output} - Failed")
    endif()
  endif()
endfunction()

function(builtin_check_c_compiler_source output source)
  builtin_probe_signature(signature source "${source}")
  builtin_probe_cache_hit("${output}" "${signature}" hit)
  if(NOT hit)
    message(STATUS "Performing Test ${output}")
    try_compile_only(result SOURCE "${source}")
    set(${output} ${result} CACHE INTERNAL "Compiler supports source probe ${output}")
    set(${output}_BUILTIN_PROBE_SIGNATURE "${signature}" CACHE INTERNAL
        "Inputs for compiler probe ${output}")
    if(result)
      message(STATUS "Performing Test ${output} - Success")
    else()
      message(STATUS "Performing Test ${output} - Failed")
    endif()
  endif()
endfunction()
