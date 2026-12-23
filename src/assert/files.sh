#!/usr/bin/env bash

_BASHUNIT_ASSERT_WRONG_PATH_OUT=""

# Writes into the slot why there is nothing to look at behind a path, or nothing. Without
# this, a wrong path passes an assertion that something is empty or not there.
# Arguments: $1 - what it should be: "file", "directory", or "text" for all that is no
#            directory, such as the output of a command in <(ls); $2 - the path
function bashunit::assert::wrong_path_to_slot() {
  _BASHUNIT_ASSERT_WRONG_PATH_OUT=""
  if [ ! -e "$2" ]; then
    _BASHUNIT_ASSERT_WRONG_PATH_OUT="but it does not exist"
    return
  fi
  case "$1" in
  file) [ -f "$2" ] || _BASHUNIT_ASSERT_WRONG_PATH_OUT="but it is not a file" ;;
  text) [ ! -d "$2" ] || _BASHUNIT_ASSERT_WRONG_PATH_OUT="but it is a directory" ;;
  directory) [ -d "$2" ] || _BASHUNIT_ASSERT_WRONG_PATH_OUT="but it is not a directory" ;;
  esac
}

function assert_file_exists() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ ! -f "$expected" ]; then
    local reason="to exist, but it does not"
    [ ! -e "$expected" ] || reason="to be a file, but it is not"
    bashunit::assert::fail_with "${3:-}" "${expected}" "$reason"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_file_not_exists() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ -f "$expected" ]; then
    bashunit::assert::fail_with "${3:-}" "${expected}" "to not exist, but it does"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_file() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ ! -f "$expected" ]; then
    local reason="to be a file, but it does not exist"
    [ ! -e "$expected" ] || reason="to be a file, but it is not"
    bashunit::assert::fail_with "${3:-}" "${expected}" "$reason"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_file_empty() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  bashunit::assert::wrong_path_to_slot text "$expected"
  if [ -s "$expected" ] || [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ]; then
    bashunit::assert::fail_with "${3:-}" "${expected}" \
      "to be empty, ${_BASHUNIT_ASSERT_WRONG_PATH_OUT:-but it is not}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_file_readable() {
  bashunit::assert::should_skip && return 0

  if [ $# -lt 1 ]; then
    bashunit::assert::usage_error "${FUNCNAME[0]}" 1 "path" "$#"
    return 2
  fi

  local expected="$1"
  bashunit::assert::wrong_path_to_slot file "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to be readable, $_BASHUNIT_ASSERT_WRONG_PATH_OUT"
    return
  fi

  if [ ! -r "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to be readable, but it is not"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_file_not_readable() {
  bashunit::assert::should_skip && return 0

  if [ $# -lt 1 ]; then
    bashunit::assert::usage_error "${FUNCNAME[0]}" 1 "path" "$#"
    return 2
  fi

  local expected="$1"
  bashunit::assert::wrong_path_to_slot file "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not be readable, $_BASHUNIT_ASSERT_WRONG_PATH_OUT"
    return
  fi

  if [ -r "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not be readable, but it is"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_file_writable() {
  bashunit::assert::should_skip && return 0

  if [ $# -lt 1 ]; then
    bashunit::assert::usage_error "${FUNCNAME[0]}" 1 "path" "$#"
    return 2
  fi

  local expected="$1"
  bashunit::assert::wrong_path_to_slot file "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to be writable, $_BASHUNIT_ASSERT_WRONG_PATH_OUT"
    return
  fi

  if [ ! -w "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to be writable, but it is not"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_file_not_writable() {
  bashunit::assert::should_skip && return 0

  if [ $# -lt 1 ]; then
    bashunit::assert::usage_error "${FUNCNAME[0]}" 1 "path" "$#"
    return 2
  fi

  local expected="$1"
  bashunit::assert::wrong_path_to_slot file "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not be writable, $_BASHUNIT_ASSERT_WRONG_PATH_OUT"
    return
  fi

  if [ -w "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not be writable, but it is"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_file_executable() {
  bashunit::assert::should_skip && return 0

  if [ $# -lt 1 ]; then
    bashunit::assert::usage_error "${FUNCNAME[0]}" 1 "path" "$#"
    return 2
  fi

  local expected="$1"
  bashunit::assert::wrong_path_to_slot file "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to be executable, $_BASHUNIT_ASSERT_WRONG_PATH_OUT"
    return
  fi

  if [ ! -x "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to be executable, but it is not"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_file_not_executable() {
  bashunit::assert::should_skip && return 0

  if [ $# -lt 1 ]; then
    bashunit::assert::usage_error "${FUNCNAME[0]}" 1 "path" "$#"
    return 2
  fi

  local expected="$1"
  bashunit::assert::wrong_path_to_slot file "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not be executable, $_BASHUNIT_ASSERT_WRONG_PATH_OUT"
    return
  fi

  if [ -x "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not be executable, but it is"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_file_not_empty() {
  bashunit::assert::should_skip && return 0

  if [ $# -lt 1 ]; then
    bashunit::assert::usage_error "${FUNCNAME[0]}" 1 "path" "$#"
    return 2
  fi

  local expected="$1"
  bashunit::assert::wrong_path_to_slot file "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not be empty, $_BASHUNIT_ASSERT_WRONG_PATH_OUT"
    return
  fi

  if [ ! -s "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not be empty, but it is"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_files_equals() {
  bashunit::assert::should_skip && return 0

  local expected="$1"
  local actual="$2"
  local file
  for file in "$expected" "$actual"; do
    if [ ! -f "$file" ]; then
      local reason="to exist, but it does not"
      [ ! -e "$file" ] || reason="to be a file, but it is not"
      bashunit::assert::fail_with "" "$file" "$reason"
      return
    fi
  done

  if ! bashunit::dependencies::run diff -q -- "$expected" "$actual" >/dev/null 2>&1; then
    bashunit::assert::fail_with "" "${expected}" "to have the same content as" "${actual}" \
      "Diff" "$(bashunit::dependencies::run diff -u "$expected" "$actual" | bashunit::dependencies::run sed '1,2d')"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_files_not_equals() {
  bashunit::assert::should_skip && return 0

  local expected="$1"
  local actual="$2"
  local file
  for file in "$expected" "$actual"; do
    if [ ! -f "$file" ]; then
      local reason="to exist, but it does not"
      [ ! -e "$file" ] || reason="to be a file, but it is not"
      bashunit::assert::fail_with "" "$file" "$reason"
      return
    fi
  done

  local diff_status=0 answer
  answer=$(bashunit::dependencies::run diff -q -- "$expected" "$actual" 2>/dev/null) || diff_status=$?

  # The status alone can be the one of a program that did not start.
  if [ "$diff_status" -ne 1 ] || [ -z "$answer" ]; then
    local reason="to have other content than"
    if [ "$diff_status" -ne 0 ]; then
      reason="to be readable, like"
    fi
    bashunit::assert::fail_with "" "${expected}" "$reason" "${actual}"
    return
  fi

  bashunit::state::add_assertions_passed
}

_BASHUNIT_ASSERT_SEARCH_OUT=""

# Writes into the slot whether a file has a text, "found" or "missing", or why nobody can
# tell. Otherwise, a file that cannot be read is one without the text.
# Arguments: $1 - the file, or "-" for the standard input, $2 - the text
function bashunit::assert::search_file_to_slot() {
  if [ "$1" != - ]; then
    bashunit::assert::wrong_path_to_slot text "$1"
    if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ]; then
      _BASHUNIT_ASSERT_SEARCH_OUT="to be a file, $_BASHUNIT_ASSERT_WRONG_PATH_OUT"
      return
    fi
  fi
  local status=0 content
  case "$2" in
  *$'\n'*)
    # For grep, each line would be a text of its own. The "x" keeps the last line ends.
    if { content=$("$CAT" -- "$1" && builtin printf x); } 2>/dev/null; then
      case "${content%x}" in *"$2"*) ;; *) status=1 ;; esac
    else
      status=2
    fi
    ;;
  *)
    # -F, because the text is no pattern: `a.c` does not match `abc`. With `-e` and `--`,
    # a text and a file can start with a dash. In the C locale, because the grep of macOS
    # finds nothing in a line with a byte that is not UTF-8.
    /usr/bin/env LC_ALL=C "$GREP" -F -q -e "$2" -- "$1" 2>/dev/null || status=$?
    ;;
  esac
  case "$status" in
  0) _BASHUNIT_ASSERT_SEARCH_OUT=found ;;
  1) _BASHUNIT_ASSERT_SEARCH_OUT=missing ;;
  *) _BASHUNIT_ASSERT_SEARCH_OUT="to be readable, but it is not" ;;
  esac
}

function assert_file_contains() {
  bashunit::assert::should_skip && return 0

  bashunit::assert::search_file_to_slot "$1" "$2"
  case "$_BASHUNIT_ASSERT_SEARCH_OUT" in
  found) bashunit::state::add_assertions_passed ;;
  missing) bashunit::assert::fail_with "" "$1" "to contain" "$2" ;;
  *) bashunit::assert::fail_with "" "$1" "$_BASHUNIT_ASSERT_SEARCH_OUT" ;;
  esac
}

function assert_file_not_contains() {
  bashunit::assert::should_skip && return 0

  bashunit::assert::search_file_to_slot "$1" "$2"
  case "$_BASHUNIT_ASSERT_SEARCH_OUT" in
  missing) bashunit::state::add_assertions_passed ;;
  found) bashunit::assert::fail_with "" "$1" "to not contain" "$2" ;;
  *) bashunit::assert::fail_with "" "$1" "$_BASHUNIT_ASSERT_SEARCH_OUT" ;;
  esac
}

##
# Normalizes an octal file mode to its decimal value, dropping leading zeros
# (so "0755" and "755" compare equal). Echoes nothing on invalid octal input.
# Arguments: $1 - octal mode string
##
function bashunit::assert::_octal_to_decimal() {
  local mode="$1"
  case "$mode" in
  '' | *[!0-7]*) return 1 ;;
  esac
  printf '%d' "$((8#$mode))"
}

##
# Asserts a file has the expected octal permission mode (e.g. "644", "0755").
# Arguments: $1 - expected octal mode, $2 - file path
##
function assert_file_permissions() {
  bashunit::assert::should_skip && return 0

  local expected="$1"
  local file="$2"

  if [ ! -e "$file" ]; then
    bashunit::assert::fail_with "" "${file}" \
      "to have permissions ${expected}, but it does not exist"
    return
  fi

  local actual
  actual="$(bashunit::dependencies::run stat -c '%a' "$file" 2>/dev/null ||
    bashunit::dependencies::run stat -f '%Lp' "$file" 2>/dev/null)"

  local expected_dec actual_dec
  expected_dec="$(bashunit::assert::_octal_to_decimal "$expected")"
  actual_dec="$(bashunit::assert::_octal_to_decimal "$actual")"

  if [ "$expected_dec" != "$actual_dec" ]; then
    bashunit::assert::fail_with "" "${file}" \
      "to have permissions ${expected}, but it has ${actual}"
    return
  fi

  bashunit::state::add_assertions_passed
}

##
# Whether $1 is a symbolic link, regardless of whether its target resolves.
#
# Every other filesystem assertion here follows the link: -f and -e report on
# the target, so a link and the file it points at are indistinguishable, and a
# dangling link reads as "does not exist" -- the same answer as a path that was
# never created. This is the one that can tell them apart.
#
# Arguments: $1 - path, $2 - unused, $3 - optional label override
##
function assert_is_symlink() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ ! -L "$expected" ]; then
    bashunit::assert::fail_with "${3:-}" "${expected}" "to be a symlink, but it is not"
    return
  fi

  bashunit::state::add_assertions_passed
}

##
# Whether $1 exists and is not a symbolic link.
# Arguments: $1 - path, $2 - unused, $3 - optional label override
##
function assert_is_not_symlink() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ -L "$expected" ]; then
    bashunit::assert::fail_with "${3:-}" "${expected}" "to not be a symlink, but it is"
    return
  fi

  bashunit::state::add_assertions_passed
}

##
# Whether $2 is a symlink pointing at $1.
#
# Compares the target as written, via `readlink`, not the fully resolved path.
# Two reasons: it is what the test author wrote in the first place, so a failure
# names something they recognise; and `readlink -f` is GNU-only, so resolving
# would need a second implementation for BSD/macOS. A relative link therefore
# compares as the relative string it is.
#
# Arguments: $1 - expected target, $2 - path, $3 - optional label override
##
function assert_symlink_to() {
  bashunit::assert::should_skip && return 0

  if [ $# -lt 2 ]; then
    bashunit::assert::usage_error "${FUNCNAME[0]}" 2 "expected_target, path" "$#"
    return 2
  fi

  local expected="$1"
  local path="$2"

  if [ ! -L "$path" ]; then
    bashunit::assert::fail_with "${3:-}" "${path}" "to be a symlink, but it is not"
    return
  fi

  local actual
  actual=$(bashunit::dependencies::run readlink "$path")

  if [ "$actual" != "$expected" ]; then
    bashunit::assert::fail_with "${3:-}" "${expected}" \
      "to be the target of ${path}, but got" "${actual}"
    return
  fi

  bashunit::state::add_assertions_passed
}
