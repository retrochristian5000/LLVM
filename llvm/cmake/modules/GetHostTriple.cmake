# Returns the host triple.
# Invokes config.guess

# Resolve a single interpreter and exercise the dialect it will use. A path
# under /bin is not proof that its capabilities match the build's selection.
function(_llvm_config_guess_shell requested output)
  if(IS_ABSOLUTE "${requested}")
    set(shell "${requested}")
  elseif("${requested}" MATCHES "/")
    get_filename_component(shell "${requested}" ABSOLUTE)
  else()
    unset(_llvm_guess_program CACHE)
    find_program(_llvm_guess_program NAMES "${requested}" NO_CMAKE_FIND_ROOT_PATH)
    set(shell "${_llvm_guess_program}")
    unset(_llvm_guess_program CACHE)
  endif()
  if(NOT shell OR NOT EXISTS "${shell}" OR IS_DIRECTORY "${shell}")
    set(${output} "" PARENT_SCOPE)
    return()
  endif()
  set(clean_env "${CMAKE_COMMAND}" -E env
    --unset=ENV --unset=BASH_ENV --unset=ZDOTDIR
    --unset=POSIXLY_CORRECT --unset=SHELLOPTS --unset=BASHOPTS)
  execute_process(COMMAND ${clean_env} "${shell}" -f -c [=[
if test -n "${ZSH_VERSION:-}"; then
  printf zsh
elif test -n "${BASH_VERSION:-}"; then
  printf bash
else
  printf posix
fi
]=]
    RESULT_VARIABLE status OUTPUT_VARIABLE dialect ERROR_QUIET TIMEOUT 10)
  if(NOT status STREQUAL "0")
    set(${output} "" PARENT_SCOPE)
    return()
  endif()
  set(probe_command "${shell}")
  if(dialect STREQUAL "zsh")
    list(APPEND probe_command --emulate sh -f)
    set(command "${shell}" -f
      "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../config.guess.zsh")
  elseif(dialect STREQUAL "bash")
    list(APPEND probe_command --posix)
    set(command ${probe_command})
  elseif(dialect STREQUAL "posix")
    set(command "${shell}")
  else()
    set(${output} "" PARENT_SCOPE)
    return()
  endif()
  execute_process(COMMAND ${clean_env} ${probe_command} -c
    [=[words="one two"; set -- $words; test "$#" = 2 && test "$1" = one && test "$2" = two && printf llvm-posix-shell-ok]=]
    RESULT_VARIABLE status OUTPUT_VARIABLE marker ERROR_QUIET TIMEOUT 10)
  if(NOT status STREQUAL "0" OR NOT marker STREQUAL "llvm-posix-shell-ok")
    set(${output} "" PARENT_SCOPE)
    return()
  endif()
  set(${output} "${command}" PARENT_SCOPE)
endfunction()

function(_llvm_select_config_guess_shell output)
  set(requested "${LLVM_CONFIG_GUESS_SHELL}")
  if(NOT requested AND CMAKE_HOST_APPLE AND
      "$ENV{WHP_BUILD_FRONTEND_KIND}" STREQUAL "zsh")
    set(requested "$ENV{WHP_BUILD_FRONTEND_SHELL}")
  endif()
  if(NOT requested)
    set(requested "$ENV{WHP_BUILD_BASH}")
  endif()
  if(NOT requested)
    set(requested "${CMAKE_WHP_BUILD_SHELL_EFFECTIVE}")
  endif()
  if(NOT requested)
    set(requested "$ENV{CONFIG_SHELL}")
  endif()
  if(requested)
    _llvm_config_guess_shell("${requested}" selected)
    if(NOT selected)
      message(FATAL_ERROR "Selected LLVM config.guess shell is not usable: ${requested}")
    endif()
    set(${output} "${selected}" PARENT_SCOPE)
    return()
  endif()
  if(CMAKE_HOST_APPLE)
    set(candidates zsh bash /bin/zsh /bin/bash dash ksh sh /bin/sh)
  elseif(CMAKE_HOST_UNIX AND NOT MSYS)
    # Prefer discoverable, capability-tested shells before the host sh
    # dispatcher. Zsh is invoked in POSIX emulation, not native syntax.
    set(candidates bash zsh dash ksh sh /bin/sh)
  else()
    # MSYS needs its own POSIX path translation, not an arbitrary WSL Bash.
    set(candidates sh)
  endif()
  foreach(candidate IN LISTS candidates)
    _llvm_config_guess_shell("${candidate}" selected)
    if(selected)
      set(${output} "${selected}" PARENT_SCOPE)
      return()
    endif()
  endforeach()
  message(FATAL_ERROR "No usable POSIX interpreter for LLVM config.guess")
endfunction()

function( get_host_triple var )
  if( MSVC OR CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC")
    if( CMAKE_C_COMPILER_ARCHITECTURE_ID MATCHES "ARM64.*" )
      set( value "aarch64-pc-windows-msvc" )
    elseif( CMAKE_C_COMPILER_ARCHITECTURE_ID MATCHES "ARM.*" )
      set( value "armv7-pc-windows-msvc" )
    elseif( CMAKE_C_COMPILER_ARCHITECTURE_ID STREQUAL "x64" )
      set( value "x86_64-pc-windows-msvc" )
    elseif( CMAKE_C_COMPILER_ARCHITECTURE_ID STREQUAL "X86" )
      set( value "i686-pc-windows-msvc" )
    elseif( CMAKE_SIZEOF_VOID_P EQUAL 8 )
      set( value "x86_64-pc-windows-msvc" )
    else()
      set( value "i686-pc-windows-msvc" )
    endif()
  elseif( MINGW AND NOT MSYS )
    # LLVM_HOST_TRIPLE identifies the ABI of the LLVM executable, not the
    # processor running CMake. Prefer the compiler's explicit target, then
    # the target-machine processor supplied by the toolchain.
    set(target_arch "")
    foreach(lang C CXX)
      if(CMAKE_${lang}_COMPILER_TARGET)
        string(REGEX MATCH "^[^-]+" target_arch "${CMAKE_${lang}_COMPILER_TARGET}")
        break()
      endif()
    endforeach()
    if(NOT target_arch)
      set(target_arch "${CMAKE_SYSTEM_PROCESSOR}")
    endif()
    if(NOT target_arch AND NOT CMAKE_CROSSCOMPILING)
      set(target_arch "${CMAKE_HOST_SYSTEM_PROCESSOR}")
    endif()
    string(TOLOWER "${target_arch}" target_arch)
    # CMake may report generic ARM or AMD64 while the compiler is in a
    # different bitness mode. Use the compiler's pointer width to resolve it.
    if(target_arch MATCHES "^(arm|aarch64|thumb)")
      if(CMAKE_SIZEOF_VOID_P EQUAL 8)
        set(value "aarch64-w64-windows-gnu")
      else()
        set(value "armv7-w64-windows-gnu")
      endif()
    elseif(CMAKE_SIZEOF_VOID_P EQUAL 8)
      set(value "x86_64-w64-windows-gnu")
    else()
      set(value "i686-w64-windows-gnu")
    endif()
  elseif( CMAKE_SYSTEM_NAME MATCHES "OS390" )
    set( value "s390x-ibm-zos" )
  elseif( CMAKE_SYSTEM_NAME STREQUAL "AIX" )
    # We defer to dynamic detection of the host AIX version.
    if( CMAKE_SIZEOF_VOID_P EQUAL 8 )
      set( value "powerpc64-ibm-aix" )
    else()
      set( value "powerpc-ibm-aix" )
    endif()
  elseif(CMAKE_HOST_APPLE AND CMAKE_SYSTEM_NAME STREQUAL "Darwin" AND
      NOT CMAKE_CROSSCOMPILING AND
      (CMAKE_C_COMPILER_TARGET OR CMAKE_CXX_COMPILER_TARGET))
    # An explicitly targeted native compiler is not described by uname.
    # Keep its macOS version and ABI, rather than inferring a kernel triple.
    set(value "")
    set(target_arch "")
    foreach(lang C CXX)
      if(CMAKE_${lang}_COMPILER_TARGET)
        set(candidate "${CMAKE_${lang}_COMPILER_TARGET}")
        if(NOT candidate MATCHES
            "^(aarch64|arm64e?|x86_64)-(apple|unknown)-(darwin|macos|macosx)[0-9.]*$")
          message(FATAL_ERROR "Invalid native macOS ${lang} compiler target: ${candidate}")
        endif()
        set(arch "${CMAKE_MATCH_1}")
        if(CMAKE_OSX_ARCHITECTURES MATCHES "^(arm64|arm64e|x86_64)$")
          # CMake passes -arch to the compiler, which selects the actual
          # Mach-O slice even if the driver's initial triple differs.
          set(arch "${CMAKE_OSX_ARCHITECTURES}")
        endif()
        if(arch STREQUAL "arm64")
          set(arch "aarch64")
        endif()
        if(target_arch AND NOT target_arch STREQUAL arch)
          message(FATAL_ERROR "Native C and C++ compiler targets select different Mach-O ABIs")
        endif()
        set(target_arch "${arch}")
        if(NOT value)
          string(REGEX REPLACE "^[^-]+" "${arch}" value "${candidate}")
        endif()
      endif()
    endforeach()
  elseif(CMAKE_CROSSCOMPILING AND
      (CMAKE_C_COMPILER_TARGET OR CMAKE_CXX_COMPILER_TARGET))
    # config.guess describes the build computer, which cannot identify an
    # explicitly cross-compiled executable's OS, architecture or ABI.
    set(value "${CMAKE_C_COMPILER_TARGET}")
    if(NOT value)
      set(value "${CMAKE_CXX_COMPILER_TARGET}")
    endif()
    if(NOT value MATCHES "^[^; \t\r\n]+-[^; \t\r\n]+$")
      message(FATAL_ERROR "Invalid explicit compiler target for LLVM host triple: '${value}'")
    endif()
  else()
    if(CMAKE_HOST_SYSTEM_NAME STREQUAL Windows AND NOT MSYS)
      message(WARNING "unable to determine host target triple")
    else()
      set(config_guess "${LLVM_MAIN_SRC_DIR}/cmake/config.guess")
      # Honor the actual build interpreter and keep platform fallbacks
      # independent from any broken shell symlink on PATH.
      _llvm_select_config_guess_shell(config_guess_shell)
      execute_process(COMMAND "${CMAKE_COMMAND}" -E env
        --unset=ENV --unset=BASH_ENV --unset=ZDOTDIR
        --unset=POSIXLY_CORRECT --unset=SHELLOPTS --unset=BASHOPTS
        ${config_guess_shell} "${config_guess}"
        RESULT_VARIABLE TT_RV
        OUTPUT_VARIABLE TT_OUT
        ERROR_VARIABLE TT_ERR
        OUTPUT_STRIP_TRAILING_WHITESPACE)
      if(NOT TT_RV STREQUAL "0")
        message(FATAL_ERROR
          "Failed to execute ${config_guess} using ${config_guess_shell}: ${TT_RV}\n${TT_ERR}")
      endif()
      if(NOT TT_OUT MATCHES "^[^; \t\r\n]+-[^; \t\r\n]+-[^; \t\r\n]+$")
        message(FATAL_ERROR
          "Invalid host triple from ${config_guess}: '${TT_OUT}'\n${TT_ERR}")
      endif()
      set(value "${TT_OUT}")
      # config.guess describes the running machine, not the Mach-O ABI
      # selected for the LLVM executables. For native single-slice Darwin
      # builds, CMake's architecture is authoritative; preserve the OS
      # version from config.guess without collapsing arm64e to arm64.
      if(CMAKE_HOST_APPLE AND CMAKE_SYSTEM_NAME STREQUAL "Darwin" AND
         NOT CMAKE_CROSSCOMPILING AND
         CMAKE_OSX_ARCHITECTURES MATCHES "^(arm64|arm64e|x86_64)$" AND
         value MATCHES "^[^-]+-(apple|unknown)-darwin[0-9.]*$")
        set(native_arch "${CMAKE_OSX_ARCHITECTURES}")
        if(native_arch STREQUAL "arm64")
          set(native_arch "aarch64")
        endif()
        string(REGEX REPLACE "^[^-]+" "${native_arch}" value "${value}")
      endif()
    endif()
  endif()
  set( ${var} ${value} PARENT_SCOPE )
endfunction( get_host_triple var )
