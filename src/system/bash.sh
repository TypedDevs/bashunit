#!/usr/bin/env bash

# What the running Bash can do, decided once at load time.
#
# A flag lets a module define two bodies for one helper with an `if/else` at column 0, so
# a newer Bash skips the fork that Bash 3.0 needs. At load time, because a check in each
# call costs more than it saves on short helpers.
#
# The version is in the name of the flag, so bash_compatibility_test.sh can compare it with
# what a construct needs. adrs/adr-013-bash-version-gated-fast-paths.md has the rules.
#
# Major and minor are compared one by one, or 5.10 could count as less than 5.3.

_BASHUNIT_BASH_GE_31=0

if [ "${BASH_VERSINFO[0]}" -gt 3 ]; then
  _BASHUNIT_BASH_GE_31=1
elif [ "${BASH_VERSINFO[0]}" -eq 3 ] && [ "${BASH_VERSINFO[1]}" -ge 1 ]; then
  _BASHUNIT_BASH_GE_31=1
fi

# From Bash 5.0 to 5.2, `read` takes what is behind an unfinished UTF-8 letter, such as an
# accent in Latin-1, for a part of this letter, also the separator. A function that reads text
# of the user sets a local LC_ALL=C there, because this locale has no such letters.
_BASHUNIT_BASH_READ_JOINS_LINES=false
case "${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]}" in
5.0 | 5.1 | 5.2) _BASHUNIT_BASH_READ_JOINS_LINES=true ;;
esac
