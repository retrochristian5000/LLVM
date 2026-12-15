# atomic builtins are required for threading support.

INCLUDE(CheckCXXSourceCompiles)
INCLUDE(CheckLibraryExists)

# Preserve cross-toolchain preseeded checks. Native results depend on the
# actual compile/link settings, not just the name of the capability.
if(NOT CMAKE_CROSSCOMPILING)
  set(_llvm_atomic_inputs "")
  foreach(var IN ITEMS
      CMAKE_VERSION CMAKE_SYSTEM_NAME CMAKE_SYSTEM_PROCESSOR
      CMAKE_C_COMPILER CMAKE_C_COMPILER_ARG1
      CMAKE_C_COMPILER_ID CMAKE_C_COMPILER_VERSION
      CMAKE_C_COMPILER_TARGET CMAKE_C_COMPILER_EXTERNAL_TOOLCHAIN
      CMAKE_C_STANDARD CMAKE_C_STANDARD_REQUIRED CMAKE_C_EXTENSIONS
      CMAKE_CXX_COMPILER CMAKE_CXX_COMPILER_ARG1
      CMAKE_CXX_COMPILER_ID CMAKE_CXX_COMPILER_VERSION
      CMAKE_CXX_COMPILER_TARGET CMAKE_CXX_COMPILER_EXTERNAL_TOOLCHAIN
      CMAKE_CXX_STANDARD CMAKE_CXX_STANDARD_REQUIRED CMAKE_CXX_EXTENSIONS
      CMAKE_SYSROOT CMAKE_SYSROOT_COMPILE CMAKE_SYSROOT_LINK
      CMAKE_OSX_SYSROOT CMAKE_OSX_ARCHITECTURES CMAKE_OSX_DEPLOYMENT_TARGET
      CMAKE_BUILD_TYPE CMAKE_CONFIGURATION_TYPES CMAKE_TRY_COMPILE_CONFIGURATION
      CMAKE_TRY_COMPILE_TARGET_TYPE CMAKE_LINKER LLVM_USE_LINKER
      CMAKE_C_FLAGS CMAKE_CXX_FLAGS CMAKE_EXE_LINKER_FLAGS
      CMAKE_REQUIRED_FLAGS CMAKE_REQUIRED_DEFINITIONS
      CMAKE_REQUIRED_INCLUDES CMAKE_REQUIRED_LIBRARIES
      CMAKE_REQUIRED_LINK_OPTIONS CMAKE_REQUIRED_LINK_DIRECTORIES)
    string(LENGTH "${${var}}" _llvm_atomic_len)
    string(APPEND _llvm_atomic_inputs "${var}:${_llvm_atomic_len}:${${var}}\n")
  endforeach()
  foreach(cfg IN ITEMS DEBUG RELEASE RELWITHDEBINFO MINSIZEREL)
    foreach(kind IN ITEMS C CXX EXE_LINKER)
      set(var "CMAKE_${kind}_FLAGS_${cfg}")
      string(LENGTH "${${var}}" _llvm_atomic_len)
      string(APPEND _llvm_atomic_inputs "${var}:${_llvm_atomic_len}:${${var}}\n")
    endforeach()
  endforeach()
  foreach(var IN ITEMS SDKROOT DEVELOPER_DIR MACOS_SDK_VERSION
                       MACOS_SDK_VERSION_RAW MACOS_SDK_BUILD_VERSION
                       CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH LIBRARY_PATH)
    string(LENGTH "$ENV{${var}}" _llvm_atomic_len)
    string(APPEND _llvm_atomic_inputs "env:${var}:${_llvm_atomic_len}:$ENV{${var}}\n")
  endforeach()
  string(SHA256 _llvm_atomic_key "${_llvm_atomic_inputs}")
  if(NOT "${LLVM_ATOMIC_PROBE_KEY}" STREQUAL "${_llvm_atomic_key}")
    foreach(var IN ITEMS HAVE_CXX_ATOMICS_WITHOUT_LIB HAVE_LIBATOMIC
        HAVE_CXX_ATOMICS_WITH_LIB HAVE_CXX_ATOMICS64_WITHOUT_LIB
        HAVE_CXX_LIBATOMICS64 HAVE_CXX_ATOMICS64_WITH_LIB LLVM_HAS_ATOMICS)
      unset(${var} CACHE)
      unset(${var})
    endforeach()
    set(LLVM_ATOMIC_PROBE_KEY "${_llvm_atomic_key}" CACHE INTERNAL
        "Inputs to LLVM native atomic capability checks" FORCE)
  endif()
  unset(_llvm_atomic_inputs)
  unset(_llvm_atomic_len)
  unset(_llvm_atomic_key)
endif()

# Sometimes linking against libatomic is required for atomic ops, if
# the platform doesn't support lock-free atomics.

function(check_working_cxx_atomics varname)
  set(OLD_CMAKE_REQUIRED_FLAGS ${CMAKE_REQUIRED_FLAGS})
  set(CMAKE_REQUIRED_FLAGS "${CMAKE_REQUIRED_FLAGS} -std=c++11")
  CHECK_CXX_SOURCE_COMPILES("
#include <atomic>
std::atomic<int> x;
std::atomic<short> y;
std::atomic<char> z;
int main() {
  ++z;
  ++y;
  return ++x;
}
" ${varname})
  set(CMAKE_REQUIRED_FLAGS ${OLD_CMAKE_REQUIRED_FLAGS})
endfunction(check_working_cxx_atomics)

function(check_working_cxx_atomics64 varname)
  set(OLD_CMAKE_REQUIRED_FLAGS ${CMAKE_REQUIRED_FLAGS})
  set(CMAKE_REQUIRED_FLAGS "-std=c++11 ${CMAKE_REQUIRED_FLAGS}")
  CHECK_CXX_SOURCE_COMPILES("
#include <atomic>
#include <cstdint>
std::atomic<uint64_t> x (0);
int main() {
  uint64_t i = x.load(std::memory_order_relaxed);
  (void)i;
  return 0;
}
" ${varname})
  set(CMAKE_REQUIRED_FLAGS ${OLD_CMAKE_REQUIRED_FLAGS})
endfunction(check_working_cxx_atomics64)


set(_llvm_needs_libatomic OFF)

# Check for (non-64-bit) atomic operations.
if(MSVC)
  set(HAVE_CXX_ATOMICS_WITHOUT_LIB True)
elseif(LLVM_COMPILER_IS_GCC_COMPATIBLE OR CMAKE_CXX_COMPILER_ID MATCHES "XL")
  # First check if atomics work without the library.
  check_working_cxx_atomics(HAVE_CXX_ATOMICS_WITHOUT_LIB)
  # If not, check if the library exists, and atomics work with it.
  if(NOT HAVE_CXX_ATOMICS_WITHOUT_LIB)
    check_library_exists(atomic __atomic_fetch_add_4 "" HAVE_LIBATOMIC)
    if(HAVE_LIBATOMIC)
      list(APPEND CMAKE_REQUIRED_LIBRARIES "atomic")
      check_working_cxx_atomics(HAVE_CXX_ATOMICS_WITH_LIB)
      if (NOT HAVE_CXX_ATOMICS_WITH_LIB)
        message(FATAL_ERROR "Host compiler must support std::atomic!")
      endif()
      set(_llvm_needs_libatomic ON)
    else()
      message(FATAL_ERROR "Host compiler appears to require libatomic, but cannot find it.")
    endif()
  endif()
endif()

# Check for 64 bit atomic operations.
if(MSVC)
  set(HAVE_CXX_ATOMICS64_WITHOUT_LIB True)
elseif(LLVM_COMPILER_IS_GCC_COMPATIBLE OR CMAKE_CXX_COMPILER_ID MATCHES "XL")
  # First check if atomics work without the library.
  check_working_cxx_atomics64(HAVE_CXX_ATOMICS64_WITHOUT_LIB)
  # If not, check if the library exists, and atomics work with it.
  if(NOT HAVE_CXX_ATOMICS64_WITHOUT_LIB)
    check_library_exists(atomic __atomic_load_8 "" HAVE_CXX_LIBATOMICS64)
    if(HAVE_CXX_LIBATOMICS64)
      list(APPEND CMAKE_REQUIRED_LIBRARIES "atomic")
      check_working_cxx_atomics64(HAVE_CXX_ATOMICS64_WITH_LIB)
      if (NOT HAVE_CXX_ATOMICS64_WITH_LIB)
        message(FATAL_ERROR "Host compiler must support 64-bit std::atomic!")
      endif()
      set(_llvm_needs_libatomic ON)
    else()
      message(FATAL_ERROR "Host compiler appears to require libatomic for 64-bit operations, but cannot find it.")
    endif()
  endif()
endif()

# Set variable LLVM_ATOMIC_LIB specifying flags for linking against libatomic.
if(_llvm_needs_libatomic)
  # Use options --push-state, --as-needed and --pop-state if linker is known to support them.
  # Use single option -Wl of compiler driver to avoid incorrect re-ordering of options by CMake.
  if(LLVM_LINKER_IS_GNULD OR LLVM_LINKER_IS_GOLD OR LLVM_LINKER_IS_LLD OR LLVM_LINKER_IS_MOLD)
    set(LLVM_ATOMIC_LIB "-Wl,--push-state,--as-needed,-latomic,--pop-state")
  else()
    set(LLVM_ATOMIC_LIB "-latomic")
  endif()
else()
  set(LLVM_ATOMIC_LIB)
endif()

unset(_llvm_needs_libatomic)

## TODO: This define is only used for the legacy atomic operations in
## llvm's Atomic.h, which should be replaced.  Other code simply
## assumes C++11 <atomic> works.
CHECK_CXX_SOURCE_COMPILES("
#ifdef _MSC_VER
#include <windows.h>
#endif
int main() {
#ifdef _MSC_VER
        volatile LONG val = 1;
        MemoryBarrier();
        InterlockedCompareExchange(&val, 0, 1);
        InterlockedIncrement(&val);
        InterlockedDecrement(&val);
#else
        volatile unsigned long val = 1;
        __sync_synchronize();
        __sync_val_compare_and_swap(&val, 1, 0);
        __sync_add_and_fetch(&val, 1);
        __sync_sub_and_fetch(&val, 1);
#endif
        return 0;
      }
" LLVM_HAS_ATOMICS)

if( NOT LLVM_HAS_ATOMICS )
  message(STATUS "Warning: LLVM will be built thread-unsafe because atomic builtins are missing")
endif()
