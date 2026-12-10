#!/usr/bin/env bash

# A return slot (`_BASHUNIT_<PKG>_<FN>_OUT`) has one writer. Its file-scope
# declaration belongs next to that writer, or a reader of the helper cannot
# find where the slot starts, and two files can reset it in different orders.

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
}

# One line per slot assigned in more than one file: the slot, then each file.
function _slots_assigned_in_several_files() { # $1 = dir to scan
  find "$1" -name '*.sh' -print0 | xargs -0 awk '
    match($0, /^[[:space:]]*_BASHUNIT_[A-Za-z0-9_]*_OUT=/) {
      slot = substr($0, RSTART, RLENGTH - 1)
      sub(/^[[:space:]]*/, "", slot)
      file = FILENAME
      sub(/^.*\/src\//, "src/", file)
      print slot " " file
    }
  ' | sort -u | awk '
    $1 == last { files = files " " $2; count++; next }
    { if (count > 1) print last files; last = $1; files = " " $2; count = 1 }
    END { if (count > 1) print last files }
  '
}

function test_every_return_slot_is_assigned_in_one_file() {
  assert_empty "$(_slots_assigned_in_several_files "$ROOT_DIR/src")"
}

# The tree is expected to be clean, so prove the scan can still fail.
function test_the_scan_reports_a_slot_assigned_in_two_files() {
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/src"
  {
    printf '%s\n' '_BASHUNIT_PROBE_OUT=""'
  } >"$dir/src/declares.sh"
  {
    printf '%s\n' 'function bashunit::probe::set_it() {'
    printf '%s\n' '  _BASHUNIT_PROBE_OUT="value"'
    printf '%s\n' '}'
  } >"$dir/src/writes.sh"

  assert_same "_BASHUNIT_PROBE_OUT src/declares.sh src/writes.sh" \
    "$(_slots_assigned_in_several_files "$dir/src")"
}

function test_the_scan_ignores_a_slot_declared_beside_its_writer() {
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/src"
  {
    printf '%s\n' '_BASHUNIT_PROBE_OUT=""'
    printf '%s\n' 'function bashunit::probe::set_it() {'
    printf '%s\n' '  _BASHUNIT_PROBE_OUT="value"'
    printf '%s\n' '}'
  } >"$dir/src/probe.sh"

  assert_empty "$(_slots_assigned_in_several_files "$dir/src")"
}
