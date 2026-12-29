# Get the linker version on Darwin
function(get_darwin_linker_version variable)
  # Do not use a shell pipeline: linker paths can contain spaces, and head
  # reports its own success even if the linker could not be launched.
  execute_process(
    COMMAND "${CMAKE_LINKER}" -v
    RESULT_VARIABLE LINK_RESULT
    OUTPUT_VARIABLE LINK_OUTPUT
    ERROR_VARIABLE LINK_OUTPUT
    OUTPUT_STRIP_TRAILING_WHITESPACE
    )
  set(LINK_VERSION)
  # Classic and current Apple ld, followed by LLD's own version banner.
  if ("${LINK_OUTPUT}" MATCHES "PROJECT:ld(64)?-([0-9.]+)")
    set(LINK_VERSION "${CMAKE_MATCH_2}")
  elseif ("${LINK_OUTPUT}" MATCHES "ld64-([0-9.]+)")
    set(LINK_VERSION "${CMAKE_MATCH_1}")
  elseif ("${LINK_OUTPUT}" MATCHES "(^|\n)LLD[ 	]+([0-9.]+)")
    set(LINK_VERSION "${CMAKE_MATCH_2}")
  endif()

  # Some ld variants print a version and then complain that no object
  # files were specified. That is a valid version query, not a failed
  # launch. Do not accept arbitrary failures or parse numbers in errors.
  if (NOT LINK_RESULT STREQUAL "0" AND
      NOT (LINK_RESULT STREQUAL "1" AND LINK_VERSION AND
           "${LINK_OUTPUT}" MATCHES "no (object|input) files"))
    message(FATAL_ERROR "${CMAKE_LINKER} failed with status ${LINK_RESULT}: ${LINK_OUTPUT}")
  endif()
  if (NOT LINK_VERSION)
    # Preserve the successful legacy banner fallback, but only examine
    # its first line; never mistake a later diagnostic for a version.
    string(REGEX MATCH "^[^\r\n]*" LINK_BANNER "${LINK_OUTPUT}")
    if ("${LINK_BANNER}" MATCHES "[Vv]ersion[ 	]+([0-9.]+)")
      set(LINK_VERSION "${CMAKE_MATCH_1}")
    endif()
  endif()
  if (NOT LINK_VERSION)
    message(FATAL_ERROR "Unable to determine Darwin linker version from ${CMAKE_LINKER}: ${LINK_OUTPUT}")
  endif()
  set(${variable} "${LINK_VERSION}" PARENT_SCOPE)
endfunction()
