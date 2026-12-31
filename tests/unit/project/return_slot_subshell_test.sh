#!/usr/bin/env bash

# A function with a return slot must not be called in a `$( )`: the subshell keeps the value, and
# the caller reads the one from before, without an error.

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
}

# The names of the functions that write to a slot. The indentation tells this from the first value
# of the slot, which stands outside of functions.
function _slot_setting_functions() { # $1 = dir to scan
  find "$1" -name '*.sh' -print0 | xargs -0 awk '
    FNR == 1 { fn = "" }
    /^function [A-Za-z0-9_:]+\(\)/ {
      fn = $2
      sub(/\(\).*/, "", fn)
      next
    }
    /^\}/ { fn = ""; next }
    fn != "" && /^[[:space:]]+_BASHUNIT_[A-Za-z0-9_]*_OUT=/ { print fn }
  ' | sort -u
}

# Those of them that some call site wraps in a command substitution.
function _slot_setters_called_in_subshell() { # $1 = dir to scan
  local fn
  local sources
  sources=$(find "$1" -name '*.sh' -print0 | xargs -0 cat)

  while IFS= read -r fn; do
    [ -z "$fn" ] && continue
    case "$sources" in
    *"\$($fn"* | *"\$( $fn"*) printf '%s\n' "$fn" ;;
    esac
  done <<EOF
$(_slot_setting_functions "$1")
EOF
}

function test_no_return_slot_helper_is_called_inside_a_command_substitution() {
  local offenders
  offenders=$(_slot_setters_called_in_subshell "$ROOT_DIR/src")

  assert_empty "$offenders"
}

# src/ has no such call, so this shows that the scan can fail.
function test_the_scan_flags_a_helper_that_is_called_in_a_subshell() {
  local dir
  dir="$(bashunit::temp_dir)"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' '_BASHUNIT_PROBE_OUT=""'
    printf '%s\n' 'function bashunit::probe::set_it() {'
    printf '%s\n' '  _BASHUNIT_PROBE_OUT="value"'
    printf '%s\n' '  echo "$_BASHUNIT_PROBE_OUT"'
    printf '%s\n' '}'
    printf '%s\n' 'function bashunit::probe::read_it() {'
    printf '%s\n' '  local x'
    printf '%s\n' '  x=$(bashunit::probe::set_it)'
    printf '%s\n' '  echo "$x$_BASHUNIT_PROBE_OUT"'
    printf '%s\n' '}'
  } >"$dir/probe.sh"

  assert_same "bashunit::probe::set_it" "$(_slot_setters_called_in_subshell "$dir")"
}

function test_the_scan_ignores_a_helper_called_in_the_callers_shell() {
  local dir
  dir="$(bashunit::temp_dir)"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' '_BASHUNIT_PROBE_OUT=""'
    printf '%s\n' 'function bashunit::probe::set_it() {'
    printf '%s\n' '  _BASHUNIT_PROBE_OUT="value"'
    printf '%s\n' '}'
    printf '%s\n' 'function bashunit::probe::read_it() {'
    printf '%s\n' '  bashunit::probe::set_it'
    printf '%s\n' '  echo "$_BASHUNIT_PROBE_OUT"'
    printf '%s\n' '}'
  } >"$dir/probe.sh"

  assert_empty "$(_slot_setters_called_in_subshell "$dir")"
}
