#!/usr/bin/env -S zsh -f
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Parse the existing config.guess in POSIX emulation rather than passing
# it through the macOS sh dispatcher. Do not fork a second interpreter or
# maintain a second copy of the platform detection rules.
emulate -R zsh
if (( $# == 0 )) || [[ ! -f "$1" ]]; then
  print -u2 -r -- 'usage: config.guess.zsh <config.guess> [arguments]'
  exit 2
fi
whp_config_guess=${1:A}
shift
unset ENV BASH_ENV ZDOTDIR POSIXLY_CORRECT SHELLOPTS BASHOPTS
emulate -R sh
. "$whp_config_guess" "$@"
