# Native Apple-host LLVM target validation.
#
# In the opted-in native macOS bootstrap, both LLVM_HOST_TRIPLE and
# LLVM_DEFAULT_TARGET_TRIPLE must identify macOS at the selected deployment
# version. Bootstrap compilers may still report Darwin kernel triples.
# Keep this independent of SDK discovery for non-Apple CMake tests.
function(llvm_check_native_macos_default_triple target_triple deployment_target)
  # TripleName.def recognizes macos as an alias for macosx. A major-only
  # version is also equivalent to its .0 spelling in LLVM and CMake.
  # Restrict this to the native macOS architectures and Apple vendor:
  # an unversioned triple or another platform is still invalid.
  if(NOT "${target_triple}" MATCHES
     "^(aarch64|arm64e?|x86_64)-apple-macosx?([0-9]+(\\.[0-9]+)?(\\.[0-9]+)?)$")
    message(FATAL_ERROR
      "Native macOS LLVM default target must be versioned -apple-macosx or -apple-macos, "
      "not Darwin, iOS, iPadOS, Catalyst or simulator: ${target_triple}")
  endif()
  set(target_version "${CMAKE_MATCH_2}")
  if(NOT "${target_version}" VERSION_EQUAL "${deployment_target}")
    message(FATAL_ERROR
      "Native macOS LLVM default triple version (${target_version}) "
      "does not match deployment target (${deployment_target})")
  endif()
  message(STATUS "LLVM native macOS default target: ${target_triple}")
endfunction()

# CMake's single-architecture selection is an ABI contract. AArch64 and
# arm64 are spelling aliases; arm64e is a distinct pointer-authenticated ABI.
function(llvm_check_native_macos_architecture target_triple)
  if(NOT CMAKE_OSX_ARCHITECTURES MATCHES "^(arm64|arm64e|x86_64)$")
    return() # Do not assume one default architecture for a universal build.
  endif()
  string(REGEX MATCH "^[^-]+" triple_arch "${target_triple}")
  if(triple_arch STREQUAL "aarch64")
    set(triple_arch "arm64")
  endif()
  if(NOT triple_arch STREQUAL CMAKE_OSX_ARCHITECTURES)
    message(FATAL_ERROR
      "Native macOS LLVM triple (${target_triple}) is incompatible with "
      "CMAKE_OSX_ARCHITECTURES=${CMAKE_OSX_ARCHITECTURES}")
  endif()
endfunction()

# Checking only the default leaves LLVM_HOST_TRIPLE free to retain a stale
# Darwin or iOS value. Validate the independently configured host as well.
function(llvm_check_native_macos_toolchain_triples host_triple default_triple deployment_target)
  llvm_check_native_macos_default_triple("${host_triple}" "${deployment_target}")
  llvm_check_native_macos_default_triple("${default_triple}" "${deployment_target}")
  llvm_check_native_macos_architecture("${host_triple}")
  llvm_check_native_macos_architecture("${default_triple}")
  message(STATUS "LLVM native macOS host triple: ${host_triple}")
  message(STATUS "LLVM native macOS default triple: ${default_triple}")
endfunction()
