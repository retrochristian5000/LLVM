# Prepare one object to test the actual archive operation in a normal
# configure. In script-mode selection tests only the CLI dialect is checked.
function(_llvm_libtool_probe_object output)
  set(${output} "" PARENT_SCOPE)
  if(CMAKE_SCRIPT_MODE_FILE)
    return()
  endif()
  if(CMAKE_C_COMPILER_LOADED)
    set(lang C)
    set(ext c)
  elseif(CMAKE_CXX_COMPILER_LOADED)
    set(lang CXX)
    set(ext cpp)
  else()
    return()
  endif()
  set(dir "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles/LLVMProbes/libtool")
  file(MAKE_DIRECTORY "${dir}")
  file(WRITE "${dir}/probe.${ext}" "int llvm_libtool_probe(void) { return 42; }\n")
  separate_arguments(compiler_arg NATIVE_COMMAND "${CMAKE_${lang}_COMPILER_ARG1}")
  separate_arguments(flags NATIVE_COMMAND "${CMAKE_${lang}_FLAGS}")
  if(CMAKE_${lang}_COMPILER_TARGET AND CMAKE_${lang}_COMPILER_ID MATCHES "Clang")
    list(APPEND flags "--target=${CMAKE_${lang}_COMPILER_TARGET}")
  endif()
  foreach(arch IN LISTS CMAKE_OSX_ARCHITECTURES)
    list(APPEND flags -arch "${arch}")
  endforeach()
  set(sdk "${CMAKE_OSX_SYSROOT}")
  if(sdk AND NOT IS_ABSOLUTE "${sdk}")
    if(NOT CMAKE_XCRUN)
      message(FATAL_ERROR "Cannot resolve target SDK '${sdk}' without xcrun")
    endif()
    execute_process(COMMAND "${CMAKE_XCRUN}" --sdk "${sdk}" --show-sdk-path
      RESULT_VARIABLE sdk_result OUTPUT_VARIABLE resolved_sdk
      ERROR_QUIET OUTPUT_STRIP_TRAILING_WHITESPACE TIMEOUT 10)
    if(NOT sdk_result STREQUAL "0" OR NOT IS_DIRECTORY "${resolved_sdk}")
      message(FATAL_ERROR "Cannot resolve target SDK '${sdk}'")
    endif()
    set(sdk "${resolved_sdk}")
  endif()
  if(sdk)
    list(APPEND flags -isysroot "${sdk}")
  endif()
  # Darwin alone does not identify macOS: legacy iOS toolchains use the
  # Darwin system name too. Use CMake's platform-specific compiler flag
  # rather than inventing a macOS deployment target.
  if(CMAKE_OSX_DEPLOYMENT_TARGET AND
     CMAKE_${lang}_OSX_DEPLOYMENT_TARGET_FLAG MATCHES "=$")
    list(APPEND flags "${CMAKE_${lang}_OSX_DEPLOYMENT_TARGET_FLAG}${CMAKE_OSX_DEPLOYMENT_TARGET}")
  endif()
  file(REMOVE "${dir}/probe.o")
  execute_process(COMMAND "${CMAKE_${lang}_COMPILER}" ${compiler_arg} ${flags}
    -c "${dir}/probe.${ext}" -o "${dir}/probe.o"
    RESULT_VARIABLE result OUTPUT_VARIABLE diagnostics ERROR_VARIABLE diagnostics
    TIMEOUT 30)
  file(REMOVE "${dir}/probe.${ext}")
  if(NOT result STREQUAL "0" OR NOT EXISTS "${dir}/probe.o")
    file(REMOVE "${dir}/probe.o")
    message(FATAL_ERROR "Cannot compile Darwin libtool probe object: ${diagnostics}")
  endif()
  set(${output} "${dir}/probe.o" PARENT_SCOPE)
endfunction()

# Apple libtool and GNU Libtool are different tools. Check the selected
# provider before installing Darwin archive rules, including version output
# written to stderr by Apple cctools.
function(_llvm_probe_darwin_libtool executable valid warning_flag)
  set(${valid} FALSE PARENT_SCOPE)
  set(${warning_flag} "" PARENT_SCOPE)
  if(NOT IS_ABSOLUTE "${executable}" OR NOT EXISTS "${executable}" OR
     IS_DIRECTORY "${executable}")
    return()
  endif()
  execute_process(COMMAND "${executable}" -V
    RESULT_VARIABLE result OUTPUT_VARIABLE version ERROR_VARIABLE version
    OUTPUT_STRIP_TRAILING_WHITESPACE TIMEOUT 10)
  # A generic LLVM version is insufficient: llvm-ar, llvm-nm and other
  # multicall tools can return the same banner with -V.
  if(version MATCHES "GNU [Ll]ibtool")
    return()
  endif()
  set(warning "")
  if(result MATCHES "^[0-9]+$" AND version MATCHES "Apple[^\n]*cctools-([0-9.]+)")
    if(NOT CMAKE_MATCH_1 VERSION_LESS "862")
      set(warning "-no_warning_for_no_symbols")
    endif()
  elseif(result STREQUAL "0" AND version MATCHES "LLVM version [0-9]")
    set(warning "-no_warning_for_no_symbols")
  else()
    return()
  endif()
  execute_process(COMMAND "${executable}" -help
    RESULT_VARIABLE help_result OUTPUT_VARIABLE help ERROR_VARIABLE help
    TIMEOUT 10)
  if(NOT help_result MATCHES "^[0-9]+$" OR NOT help MATCHES "-static" OR
     NOT help MATCHES "-o[ \t]")
    return()
  endif()

  if(_llvm_libtool_probe_input)
    set(archive "${_llvm_libtool_probe_input}.a")
    file(REMOVE "${archive}")
    execute_process(COMMAND "${executable}" -static ${warning}
      -o "${archive}" "${_llvm_libtool_probe_input}"
      RESULT_VARIABLE archive_result OUTPUT_QUIET ERROR_QUIET TIMEOUT 30)
    set(magic "")
    if(archive_result STREQUAL "0" AND EXISTS "${archive}")
      file(SIZE "${archive}" size)
      if(size GREATER 8)
        file(READ "${archive}" magic LIMIT 8 HEX)
      endif()
    endif()
    file(REMOVE "${archive}")
    # Universal archives have a Mach-O universal header around ar slices.
    if(NOT magic MATCHES "^(213c617263683e0a|cafebabe|cafebabf)")
      return()
    endif()
  endif()
  set(${valid} TRUE PARENT_SCOPE)
  set(${warning_flag} "${warning}" PARENT_SCOPE)
endfunction()

# Auto-discovered tools follow the selected SDK/developer directory on
# reconfigure. A separately supplied path remains an explicit override.
if(DEFINED LLVM_AUTO_DARWIN_LIBTOOL AND
   CMAKE_LIBTOOL STREQUAL LLVM_AUTO_DARWIN_LIBTOOL)
  unset(CMAKE_LIBTOOL CACHE)
  unset(CMAKE_LIBTOOL)
else()
  unset(LLVM_AUTO_DARWIN_LIBTOOL CACHE)
endif()
if(NOT CMAKE_XCRUN)
  find_program(CMAKE_XCRUN NAMES xcrun NO_CMAKE_FIND_ROOT_PATH)
endif()
_llvm_libtool_probe_object(_llvm_libtool_probe_input)
set(LIBTOOL_NO_WARNING_FLAG "")
if(CMAKE_LIBTOOL)
  _llvm_probe_darwin_libtool("${CMAKE_LIBTOOL}" _llvm_libtool_valid
    LIBTOOL_NO_WARNING_FLAG)
  if(NOT _llvm_libtool_valid)
    if(_llvm_libtool_probe_input)
      file(REMOVE "${_llvm_libtool_probe_input}")
    endif()
    message(FATAL_ERROR "CMAKE_LIBTOOL does not identify a usable Darwin libtool: ${CMAKE_LIBTOOL}")
  endif()
else()
  set(_llvm_libtool_candidates "")
  if(CMAKE_XCRUN)
    set(_llvm_xcrun_sdk)
    if(CMAKE_OSX_SYSROOT)
      list(APPEND _llvm_xcrun_sdk --sdk "${CMAKE_OSX_SYSROOT}")
    endif()
    execute_process(COMMAND "${CMAKE_XCRUN}" ${_llvm_xcrun_sdk} --find libtool
      RESULT_VARIABLE _llvm_xcrun_result OUTPUT_VARIABLE _llvm_xcrun_libtool
      ERROR_QUIET OUTPUT_STRIP_TRAILING_WHITESPACE TIMEOUT 10)
    if(_llvm_xcrun_result STREQUAL "0")
      list(APPEND _llvm_libtool_candidates "${_llvm_xcrun_libtool}")
    endif()
  endif()

  # A failed xcrun call must not set CMAKE_LIBTOOL to a nonempty, unusable
  # path: find_program would then treat that value as an existing result.
  foreach(_llvm_libtool_name llvm-libtool-darwin libtool)
    unset(_llvm_libtool_path CACHE)
    unset(_llvm_libtool_path)
    find_program(_llvm_libtool_path NAMES "${_llvm_libtool_name}"
      NO_CMAKE_FIND_ROOT_PATH)
    if(_llvm_libtool_path)
      list(APPEND _llvm_libtool_candidates "${_llvm_libtool_path}")
    endif()
  endforeach()
  unset(_llvm_libtool_path CACHE)

  # Continue past a GNU Libtool or stale executable earlier in PATH.
  file(TO_CMAKE_PATH "$ENV{PATH}" _llvm_libtool_dirs)
  foreach(_llvm_dir IN LISTS CMAKE_PROGRAM_PATH _llvm_libtool_dirs)
    foreach(_llvm_libtool_name llvm-libtool-darwin libtool)
      list(APPEND _llvm_libtool_candidates "${_llvm_dir}/${_llvm_libtool_name}")
    endforeach()
  endforeach()
  if(CMAKE_HOST_APPLE)
    list(APPEND _llvm_libtool_candidates "/usr/bin/libtool")
  endif()
  list(REMOVE_DUPLICATES _llvm_libtool_candidates)
  foreach(_llvm_candidate IN LISTS _llvm_libtool_candidates)
    _llvm_probe_darwin_libtool("${_llvm_candidate}" _llvm_libtool_valid
      LIBTOOL_NO_WARNING_FLAG)
    if(_llvm_libtool_valid)
      set(CMAKE_LIBTOOL "${_llvm_candidate}" CACHE FILEPATH
        "Darwin libtool executable" FORCE)
      set(CMAKE_LIBTOOL "${_llvm_candidate}")
      set(LLVM_AUTO_DARWIN_LIBTOOL "${_llvm_candidate}" CACHE INTERNAL
        "Last automatically selected Darwin libtool" FORCE)
      break()
    endif()
  endforeach()
endif()

if(_llvm_libtool_probe_input)
  file(REMOVE "${_llvm_libtool_probe_input}")
endif()
get_property(languages GLOBAL PROPERTY ENABLED_LANGUAGES)
if(CMAKE_LIBTOOL)
  message(STATUS "Found Darwin libtool - ${CMAKE_LIBTOOL}")
  foreach(lang ${languages})
    set(CMAKE_${lang}_CREATE_STATIC_LIBRARY
      "\"${CMAKE_LIBTOOL}\" -static ${LIBTOOL_NO_WARNING_FLAG} -o <TARGET> <LINK_FLAGS> <OBJECTS>")
  endforeach()
endif()

# If DYLD_LIBRARY_PATH is set we need to set it on archiver commands
if(DYLD_LIBRARY_PATH)
  set(dyld_envar "DYLD_LIBRARY_PATH=${DYLD_LIBRARY_PATH}")
  foreach(lang ${languages})
    foreach(cmd ${CMAKE_${lang}_CREATE_STATIC_LIBRARY})
      list(APPEND CMAKE_${lang}_CREATE_STATIC_LIBRARY_NEW
           "${dyld_envar} ${cmd}")
    endforeach()
    set(CMAKE_${lang}_CREATE_STATIC_LIBRARY
      ${CMAKE_${lang}_CREATE_STATIC_LIBRARY_NEW})
  endforeach()
endif()
