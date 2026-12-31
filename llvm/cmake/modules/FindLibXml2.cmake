# Try to find the libxml2 library
#
# If successful, the following variables will be defined:
# LIBXML2_INCLUDE_DIR
# LIBXML2_LIBRARY
# LIBXML2_STATIC_LIBRARY
# LibXml2_FOUND
#
# Additionally, the following import targets will be defined:
# LibXml2::LibXml2
# LibXml2::LibXml2Static (if the static library is found)

find_package(PkgConfig QUIET)
if(PkgConfig_FOUND)
  pkg_check_modules(PC_LIBXML QUIET libxml-2.0)
else()
  set(PC_LIBXML_FOUND FALSE)
  foreach(var INCLUDEDIR INCLUDE_DIRS LIBDIR LIBRARY_DIRS)
    set(PC_LIBXML_${var} "")
  endforeach()
endif()

find_path(LIBXML2_INCLUDE_DIR NAMES libxml/xpath.h
  HINTS
  ${PC_LIBXML_INCLUDEDIR}
  ${PC_LIBXML_INCLUDE_DIRS}
  PATH_SUFFIXES libxml2
)

if(DEFINED LIBXML2_LIBRARIES AND NOT DEFINED LIBXML2_LIBRARY)
  set(LIBXML2_LIBRARY "${LIBXML2_LIBRARIES}" CACHE FILEPATH "Path to libxml2 library")
endif()

find_library(LIBXML2_LIBRARY NAMES xml2 libxml2 libxml2s libxml2_a
  HINTS
  ${PC_LIBXML_LIBDIR}
  ${PC_LIBXML_LIBRARY_DIRS}
)

find_library(LIBXML2_STATIC_LIBRARY NAMES
  "${CMAKE_STATIC_LIBRARY_PREFIX}libxml2s${CMAKE_STATIC_LIBRARY_SUFFIX}"
  "${CMAKE_STATIC_LIBRARY_PREFIX}xml2${CMAKE_STATIC_LIBRARY_SUFFIX}"
  "${CMAKE_STATIC_LIBRARY_PREFIX}libxml2${CMAKE_STATIC_LIBRARY_SUFFIX}"
  HINTS
  ${PC_LIBXML_LIBDIR}
  ${PC_LIBXML_LIBRARY_DIRS}
)

# pkg-config may refer to a different SDK or prefix from an explicitly
# selected library. Only consume provider flags for a matching directory.
function(_llvm_libxml_matches_pkgconfig library out)
  set(${out} FALSE PARENT_SCOPE)
  if(NOT PC_LIBXML_FOUND OR NOT IS_ABSOLUTE "${library}")
    return()
  endif()
  get_filename_component(library_dir "${library}" DIRECTORY)
  file(REAL_PATH "${library_dir}" library_dir)
  foreach(dir IN LISTS PC_LIBXML_LIBRARY_DIRS PC_LIBXML_LIBDIR)
    file(REAL_PATH "${dir}" provider_dir)
    if(library_dir STREQUAL provider_dir)
      set(${out} TRUE PARENT_SCOPE)
      return()
    endif()
  endforeach()
endfunction()

# Prefer the selected header's own version to unrelated pkg-config metadata.
set(LIBXML2_VERSION "")
if(LIBXML2_INCLUDE_DIR AND
   EXISTS "${LIBXML2_INCLUDE_DIR}/libxml/xmlversion.h")
  file(STRINGS "${LIBXML2_INCLUDE_DIR}/libxml/xmlversion.h"
       _libxml2_version_str REGEX [=[^#define[	 ]+LIBXML_DOTTED_VERSION[	 ]+".*"]=])
  if(_libxml2_version_str)
    string(REGEX REPLACE [=[^#define[	 ]+LIBXML_DOTTED_VERSION[	 ]+"([^"]*)".*]=] "\\1"
           LIBXML2_VERSION "${_libxml2_version_str}")
  endif()
  unset(_libxml2_version_str)
endif()
if(NOT LIBXML2_VERSION)
  if(LLVM_USE_STATIC_LIBXML2)
    _llvm_libxml_matches_pkgconfig("${LIBXML2_STATIC_LIBRARY}" _libxml2_pc_matches)
  else()
    _llvm_libxml_matches_pkgconfig("${LIBXML2_LIBRARY}" _libxml2_pc_matches)
  endif()
  if(_libxml2_pc_matches)
    set(LIBXML2_VERSION "${PC_LIBXML_VERSION}")
  endif()
endif()

include(FindPackageHandleStandardArgs)
find_package_handle_standard_args(LibXml2
  REQUIRED_VARS LIBXML2_LIBRARY LIBXML2_INCLUDE_DIR
  VERSION_VAR LIBXML2_VERSION
)

function(_llvm_libxml_apply_target target library static)
  set_target_properties(${target} PROPERTIES
    IMPORTED_LOCATION "${library}"
    INTERFACE_INCLUDE_DIRECTORIES "${LIBXML2_INCLUDE_DIR}")
  _llvm_libxml_matches_pkgconfig("${library}" pc_matches)
  if(NOT pc_matches)
    return()
  endif()

  if(static)
    set(libs ${PC_LIBXML_STATIC_LIBRARIES})
    set(dirs ${PC_LIBXML_STATIC_LIBRARY_DIRS})
    set(options ${PC_LIBXML_STATIC_LDFLAGS_OTHER})
    set(cflags ${PC_LIBXML_STATIC_CFLAGS_OTHER})
  else()
    set(libs ${PC_LIBXML_LIBRARIES})
    set(dirs ${PC_LIBXML_LIBRARY_DIRS})
    set(options ${PC_LIBXML_LDFLAGS_OTHER})
    set(cflags ${PC_LIBXML_CFLAGS_OTHER})
  endif()
  set(deps)
  foreach(lib IN LISTS libs)
    if(lib MATCHES "^(xml2|libxml2|libxml2s|xml2_a)$")
      continue()
    endif()
    # Locate private libraries in the exact advertised directories first.
    # Preserve linker search names for system libraries without a full path.
    unset(_llvm_xml2_dependency CACHE)
    unset(_llvm_xml2_dependency)
    find_library(_llvm_xml2_dependency NAMES "${lib}" HINTS ${dirs}
      NO_DEFAULT_PATH)
    if(_llvm_xml2_dependency)
      list(APPEND deps "${_llvm_xml2_dependency}")
    else()
      list(APPEND deps "${lib}")
    endif()
  endforeach()
  unset(_llvm_xml2_dependency CACHE)
  # Keep paired options together so CMake's option de-duplication cannot
  # drop the second -framework or -Xlinker introducer.
  set(link_options)
  while(options)
    list(POP_FRONT options option)
    if(option MATCHES "^-(framework|weak_framework|Xlinker|F)$" AND options)
      list(POP_FRONT options operand)
      string(REPLACE "\\" "\\\\" operand "${operand}")
      string(REPLACE "\"" "\\\"" operand "${operand}")
      list(APPEND link_options "SHELL:${option} \"${operand}\"")
    else()
      list(APPEND link_options "${option}")
    endif()
  endwhile()
  set_target_properties(${target} PROPERTIES
    INTERFACE_COMPILE_OPTIONS "${cflags}"
    INTERFACE_LINK_LIBRARIES "${deps}"
    INTERFACE_LINK_DIRECTORIES "${dirs}"
    INTERFACE_LINK_OPTIONS "${link_options}")
  if(static)
    set(LIBXML2_STATIC_DEPS "${deps}" PARENT_SCOPE)
  endif()
endfunction()

if(LibXml2_FOUND)
  if(NOT TARGET LibXml2::LibXml2)
    add_library(LibXml2::LibXml2 UNKNOWN IMPORTED)
    set(_libxml2_primary_static FALSE)
    if(LIBXML2_LIBRARY STREQUAL LIBXML2_STATIC_LIBRARY OR
       (LIBXML2_LIBRARY MATCHES "\\.a$" AND NOT LIBXML2_LIBRARY MATCHES "\\.dll\\.a$"))
      set(_libxml2_primary_static TRUE)
    endif()
    _llvm_libxml_apply_target(LibXml2::LibXml2 "${LIBXML2_LIBRARY}" ${_libxml2_primary_static})
  endif()
  if(LIBXML2_STATIC_LIBRARY AND NOT TARGET LibXml2::LibXml2Static)
    add_library(LibXml2::LibXml2Static STATIC IMPORTED)
    _llvm_libxml_apply_target(LibXml2::LibXml2Static "${LIBXML2_STATIC_LIBRARY}" TRUE)
  endif()
endif()

set(LIBXML2_INCLUDE_DIRS ${LIBXML2_INCLUDE_DIR})
set(LIBXML2_LIBRARIES ${LIBXML2_LIBRARY})
_llvm_libxml_matches_pkgconfig("${LIBXML2_LIBRARY}" _libxml2_pc_matches)
if(_libxml2_pc_matches)
  set(LIBXML2_DEFINITIONS ${PC_LIBXML_CFLAGS_OTHER})
else()
  set(LIBXML2_DEFINITIONS "")
endif()

mark_as_advanced(LIBXML2_INCLUDE_DIR LIBXML2_LIBRARY LIBXML2_STATIC_LIBRARY)
