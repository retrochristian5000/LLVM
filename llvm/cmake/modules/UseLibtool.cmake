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
  # Some cctools releases print the version alongside a usage diagnostic.
  if(result MATCHES "^[0-9]+$" AND version MATCHES "cctools-([0-9.]+)")
    set(${valid} TRUE PARENT_SCOPE)
    if(NOT CMAKE_MATCH_1 VERSION_LESS "862")
      set(${warning_flag} "-no_warning_for_no_symbols" PARENT_SCOPE)
    endif()
  elseif(result STREQUAL "0" AND version MATCHES "LLVM version [0-9]")
    set(${valid} TRUE PARENT_SCOPE)
    set(${warning_flag} "-no_warning_for_no_symbols" PARENT_SCOPE)
  endif()
endfunction()

set(LIBTOOL_NO_WARNING_FLAG "")
if(CMAKE_LIBTOOL)
  _llvm_probe_darwin_libtool("${CMAKE_LIBTOOL}" _llvm_libtool_valid
    LIBTOOL_NO_WARNING_FLAG)
  if(NOT _llvm_libtool_valid)
    message(FATAL_ERROR "CMAKE_LIBTOOL does not identify a usable Darwin libtool: ${CMAKE_LIBTOOL}")
  endif()
else()
  set(_llvm_libtool_candidates "")
  if(NOT CMAKE_XCRUN)
    find_program(CMAKE_XCRUN NAMES xcrun NO_CMAKE_FIND_ROOT_PATH)
  endif()
  if(CMAKE_XCRUN)
    execute_process(COMMAND "${CMAKE_XCRUN}" -find libtool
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
      break()
    endif()
  endforeach()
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
