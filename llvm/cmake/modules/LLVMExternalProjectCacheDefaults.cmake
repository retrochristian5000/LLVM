# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Keep inherited external-project cache defaults synchronized without forcing
# directory paths chosen explicitly in the child.
function(_llvm_default_path_status value output)
  set(found FALSE)
  foreach(entry IN LISTS value)
    if(IS_ABSOLUTE "${entry}")
      set(found TRUE)
      if(NOT EXISTS "${entry}")
        set(${output} MISSING PARENT_SCOPE)
        return()
      endif()
    endif()
  endforeach()
  if(found)
    set(${output} PRESENT PARENT_SCOPE)
  else()
    set(${output} NONPATH PARENT_SCOPE)
  endif()
endfunction()

# Executed in CMake's initial cache phase, before explicit child -D arguments.
function(llvm_external_project_refresh_default variable present value)
  set(marker "LLVM_WHP_INHERITED_DEFAULT_${variable}")
  get_property(cached CACHE "${variable}" PROPERTY TYPE SET)
  get_property(managed CACHE "${marker}" PROPERTY TYPE SET)
  if(cached)
    get_property(current CACHE "${variable}" PROPERTY VALUE)
    if(managed)
      get_property(previous CACHE "${marker}" PROPERTY VALUE)
      if(NOT "${current}" STREQUAL "${previous}")
        # A child override is not the old inherited default. Preserve it.
        return()
      endif()
    elseif(present AND NOT "${current}" STREQUAL "${value}")
      # Legacy CMAKE_CACHE_DEFAULT_ARGS wrote these paths as STRING entries
      # without provenance. Recover only broken absolute-path defaults when
      # the new parent supplies existing paths; keep live or typed overrides.
      get_property(type CACHE "${variable}" PROPERTY TYPE)
      _llvm_default_path_status("${current}" old_status)
      _llvm_default_path_status("${value}" new_status)
      if(NOT type STREQUAL "STRING" OR NOT old_status STREQUAL "MISSING" OR
          NOT new_status STREQUAL "PRESENT")
        return()
      endif()
    elseif(NOT present)
      return()
    endif()
  endif()

  if(present)
    set(${variable} "${value}" CACHE STRING "Inherited LLVM dependency default" FORCE)
    set(${marker} "${value}" CACHE INTERNAL "Previous inherited LLVM default" FORCE)
  elseif(managed)
    unset(${variable} CACHE)
    unset(${marker} CACHE)
  endif()
endfunction()

# Bracket-quote paths and lists literally, including semicolons, quotes,
# dollar signs and unusual bracket delimiters.
function(_llvm_default_literal value output)
  set(equals "=")
  string(FIND "${value}" "]${equals}]" collision)
  while(NOT collision EQUAL -1)
    string(APPEND equals "=")
    string(FIND "${value}" "]${equals}]" collision)
  endwhile()
  set(${output} "[${equals}[${value}]${equals}]" PARENT_SCOPE)
endfunction()

function(llvm_external_project_write_defaults script)
  _llvm_default_literal("${CMAKE_CURRENT_FUNCTION_LIST_FILE}" module)
  set(content "include(${module})\n")
  foreach(variable IN LISTS ARGN)
    get_property(present CACHE "${variable}" PROPERTY TYPE SET)
    if(present)
      get_property(value CACHE "${variable}" PROPERTY VALUE)
    else()
      set(value "")
    endif()
    _llvm_default_literal("${value}" literal)
    string(APPEND content
      "llvm_external_project_refresh_default(${variable} ${present} ${literal})\n")
  endforeach()
  # Unlike file(WRITE), file(CONFIGURE) preserves timestamps for unchanged
  # content; external project configure stamps need not be invalidated.
  file(CONFIGURE OUTPUT "${script}" CONTENT "@content@" @ONLY)
endfunction()
