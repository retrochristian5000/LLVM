# Returns the host triple.
# Invokes config.guess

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
    # CMake doesn't provide COMPILER_ARCHITECTURE_ID for Clang/GCC,
    # but it does for MSVC.
    if( CMAKE_HOST_SYSTEM_PROCESSOR MATCHES "ARM.*" )
      if( CMAKE_SIZEOF_VOID_P EQUAL 8 )
        set( value "aarch64-w64-windows-gnu" )
      else()
        set( value "armv7-w64-windows-gnu" )
      endif()
    else()
      if( CMAKE_SIZEOF_VOID_P EQUAL 8 )
        set( value "x86_64-w64-windows-gnu" )
      else()
        set( value "i686-w64-windows-gnu" )
      endif()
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
  else()
    if(CMAKE_HOST_SYSTEM_NAME STREQUAL Windows AND NOT MSYS)
      message(WARNING "unable to determine host target triple")
    else()
      set(config_guess "${LLVM_MAIN_SRC_DIR}/cmake/config.guess")
      # Pick the dialect before config.guess is parsed. Apple's sh can
      # dispatch to different implementations; use native Zsh in explicit
      # sh emulation without consulting PATH or changing system symlinks.
      # Other Unix systems retain their system POSIX shell; MSYS retains
      # its own PATH-based POSIX interpreter.
      if(CMAKE_HOST_APPLE AND EXISTS "/bin/zsh")
        set(config_guess_shell /bin/zsh -f
          "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/../config.guess.zsh")
      elseif(CMAKE_HOST_UNIX AND EXISTS "/bin/sh" AND NOT MSYS)
        set(config_guess_shell /bin/sh)
      else()
        set(config_guess_shell sh)
      endif()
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
