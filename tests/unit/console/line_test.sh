#!/usr/bin/env bash

# --- print_line ---------------------------------------------------------------

# Bash writes each line of a text on its own, so the failures of two workers could mix.
function test_a_failure_of_a_parallel_run_is_printed_in_one_piece() {
  local mixed
  mixed="$(
    export _BASHUNIT_PARALLEL_ENABLED=true BASHUNIT_SIMPLE_OUTPUT=false
    for worker in 1 2 3 4; do _print_failures "$worker" & done | "$AWK" '
      # Each block has the lines "<name> 1" to "<name> 4".
      $2 != 1 && ($1 != name || $2 != line + 1) { mixed++ }
      { name = $1; line = $2 }
      END { print NR " lines, " mixed + 0 " in the wrong place" }'
  )"

  assert_same "640 lines, 0 in the wrong place" "$mixed"
}

function _print_failures() {
  local i name
  for ((i = 0; i < 40; i++)); do
    name="$1.$i"
    bashunit::console_results::print_line "failed" "$name 1"$'\n'"$name 2"$'\n'"$name 3"$'\n'"$name 4"
  done
}
