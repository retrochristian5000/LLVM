# Cache native compile/link probes against the provider and the actual
# compilation context.  Do not invalidate unrelated checks or discard results
# supplied by a cross-compiling toolchain.
include_guard(GLOBAL)

function(llvm_prepare_dependency_probe result)
  cmake_parse_arguments(ARG "" "" "HEADERS;FILES;INPUTS" ${ARGN})
  if(CMAKE_CROSSCOMPILING)
    return()
  endif()

  set(inputs "llvm-dependency-probe-v1")
  foreach(var IN ITEMS
      CMAKE_VERSION CMAKE_SYSTEM_NAME CMAKE_SYSTEM_PROCESSOR
      CMAKE_C_COMPILER CMAKE_C_COMPILER_ARG1 CMAKE_C_COMPILER_ID
      CMAKE_C_COMPILER_VERSION CMAKE_C_COMPILER_TARGET
      CMAKE_C_COMPILER_EXTERNAL_TOOLCHAIN CMAKE_C_STANDARD
      CMAKE_C_STANDARD_REQUIRED CMAKE_C_EXTENSIONS
      CMAKE_CXX_COMPILER CMAKE_CXX_COMPILER_ARG1 CMAKE_CXX_COMPILER_ID
      CMAKE_CXX_COMPILER_VERSION CMAKE_CXX_COMPILER_TARGET
      CMAKE_CXX_COMPILER_EXTERNAL_TOOLCHAIN CMAKE_CXX_STANDARD
      CMAKE_CXX_STANDARD_REQUIRED CMAKE_CXX_EXTENSIONS
      CMAKE_SYSROOT CMAKE_SYSROOT_COMPILE CMAKE_SYSROOT_LINK
      CMAKE_OSX_SYSROOT CMAKE_OSX_ARCHITECTURES CMAKE_OSX_DEPLOYMENT_TARGET
      CMAKE_BUILD_TYPE CMAKE_CONFIGURATION_TYPES CMAKE_TRY_COMPILE_CONFIGURATION
      CMAKE_TRY_COMPILE_TARGET_TYPE CMAKE_LINKER LLVM_USE_LINKER LLVM_USE_SANITIZER
      CMAKE_C_FLAGS CMAKE_CXX_FLAGS CMAKE_EXE_LINKER_FLAGS
      CMAKE_REQUIRED_FLAGS CMAKE_REQUIRED_DEFINITIONS CMAKE_REQUIRED_INCLUDES
      CMAKE_REQUIRED_LIBRARIES CMAKE_REQUIRED_LINK_OPTIONS
      CMAKE_REQUIRED_LINK_DIRECTORIES ARG_HEADERS ARG_FILES ARG_INPUTS)
    string(LENGTH "${${var}}" length)
    string(APPEND inputs "\n${var}:${length}:${${var}}")
  endforeach()
  foreach(config IN ITEMS DEBUG RELEASE RELWITHDEBINFO MINSIZEREL)
    foreach(kind IN ITEMS C CXX EXE_LINKER)
      set(var "CMAKE_${kind}_FLAGS_${config}")
      string(APPEND inputs "\n${var}:${${var}}")
    endforeach()
  endforeach()
  foreach(var IN ITEMS SDKROOT DEVELOPER_DIR MACOS_SDK_VERSION
                       MACOS_SDK_VERSION_RAW MACOS_SDK_BUILD_VERSION
                       CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH)
    string(APPEND inputs "\nenv:${var}:$ENV{${var}}")
  endforeach()

  # Detect tool upgrades at unchanged paths without hashing the large
  # compiler binaries for each individual package probe.
  foreach(tool IN ITEMS CMAKE_C_COMPILER CMAKE_CXX_COMPILER CMAKE_LINKER)
    if(IS_ABSOLUTE "${${tool}}" AND EXISTS "${${tool}}")
      file(REAL_PATH "${${tool}}" real_tool)
      file(SIZE "${real_tool}" tool_size)
      file(TIMESTAMP "${real_tool}" tool_time UTC)
      string(APPEND inputs "\ntool:${real_tool}:${tool_size}:${tool_time}")
    endif()
  endforeach()

  # Resolve imported libraries, including their configuration-specific paths
  # and explicit transitive targets, without a second provider search.
  set(files ${ARG_FILES})
  set(includes ${CMAKE_REQUIRED_INCLUDES})
  set(pending ${CMAKE_REQUIRED_LIBRARIES})
  set(visited)
  while(pending)
    list(POP_FRONT pending library)
    if(library IN_LIST visited)
      continue()
    endif()
    list(APPEND visited "${library}")
    if(TARGET "${library}")
      set(properties IMPORTED_LOCATION IMPORTED_IMPLIB IMPORTED_CONFIGURATIONS
          INTERFACE_INCLUDE_DIRECTORIES INTERFACE_SYSTEM_INCLUDE_DIRECTORIES
          IMPORTED_LOCATION_NOCONFIG IMPORTED_IMPLIB_NOCONFIG
          INTERFACE_LINK_LIBRARIES INTERFACE_LINK_OPTIONS INTERFACE_LINK_DIRECTORIES
          INTERFACE_COMPILE_DEFINITIONS INTERFACE_COMPILE_OPTIONS)
      get_target_property(configs "${library}" IMPORTED_CONFIGURATIONS)
      if(configs)
        foreach(config IN LISTS configs)
          string(TOUPPER "${config}" config)
          list(APPEND properties "IMPORTED_LOCATION_${config}" "IMPORTED_IMPLIB_${config}")
        endforeach()
      endif()
      foreach(property IN LISTS properties)
        get_target_property(value "${library}" "${property}")
        if(NOT value MATCHES "-NOTFOUND$")
          string(APPEND inputs "\n${library}:${property}:${value}")
          if(property MATCHES "^IMPORTED_(LOCATION|IMPLIB)")
            list(APPEND files ${value})
          elseif(property MATCHES "^INTERFACE_.*INCLUDE_DIRECTORIES$")
            list(APPEND includes ${value})
          elseif(property STREQUAL "INTERFACE_LINK_LIBRARIES")
            list(APPEND pending ${value})
          endif()
        endif()
      endforeach()
    elseif(IS_ABSOLUTE "${library}")
      list(APPEND files "${library}")
    endif()
  endwhile()

  set(header_found FALSE)
  foreach(header IN LISTS ARG_HEADERS)
    if(IS_ABSOLUTE "${header}")
      if(EXISTS "${header}")
        set(header_found TRUE)
      endif()
      list(APPEND files "${header}")
    else()
      foreach(dir IN LISTS includes)
        if(IS_ABSOLUTE "${dir}")
          if(EXISTS "${dir}/${header}")
            set(header_found TRUE)
          endif()
          list(APPEND files "${dir}/${header}")
        endif()
      endforeach()
    endif()
  endforeach()
  # A header known only to the compiler's implicit search path has no
  # concrete file identity here; retain fresh probes rather than overcache.
  if(ARG_HEADERS AND NOT header_found)
    unset(${result} CACHE)
    unset(${result} PARENT_SCOPE)
    unset(${result}_LLVM_PROBE_KEY CACHE)
    return()
  endif()
  list(REMOVE_DUPLICATES files)
  # Hash only the concrete provider artifacts used by these small probes,
  # not whole SDKs or header trees. Detect replacement in place even when
  # filenames, size, version and timestamps are preserved.
  foreach(file IN LISTS files)
    if(IS_ABSOLUTE "${file}" AND EXISTS "${file}" AND NOT IS_DIRECTORY "${file}")
      file(SHA256 "${file}" digest)
      string(APPEND inputs "\nfile:${file}:${digest}")
    else()
      string(APPEND inputs "\nfile:${file}:missing")
    endif()
  endforeach()

  string(SHA256 key "${inputs}")
  if(NOT "${${result}_LLVM_PROBE_KEY}" STREQUAL "${key}")
    unset(${result} CACHE)
    unset(${result} PARENT_SCOPE)
    set(${result}_LLVM_PROBE_KEY "${key}" CACHE INTERNAL
        "Provider and compiler inputs for ${result}" FORCE)
  endif()
endfunction()
