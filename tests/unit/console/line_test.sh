#!/usr/bin/env bash

# --- print_line ---------------------------------------------------------------

# Bash writes each line of a text on its own, so the failures of two workers could mix.
function test_a_failure_of_a_parallel_run_is_printed_in_one_piece() {
  assert_same "640 lines, 0 in the wrong place" "$(_print_failures_of_four_workers | _check_lines)"
}

# In a file, all workers share one position. Many programs let the system copy a text, which
# does not lock it, so one worker overwrites the lines of another.
function test_no_failure_of_a_parallel_run_is_lost_in_a_file() {
  local file
  file="$(bashunit::temp_file)"

  for _ in 1 2 3; do
    _print_failures_of_four_workers >"$file"

    assert_same "640 lines, 0 in the wrong place" "$(_check_lines <"$file")"
  done
}

function _print_failures_of_four_workers() {
  (
    export BASHUNIT_PARALLEL_RUN=true BASHUNIT_SIMPLE_OUTPUT=false
    bashunit::parallel::resolve_enabled
    local worker
    for worker in 1 2 3 4; do _print_failures "$worker" & done
    wait
  )
}

# Each block has the lines "<name> 1" to "<name> 4".
function _check_lines() {
  "$AWK" '
    $2 != 1 && ($1 != name || $2 != line + 1) { mixed++ }
    { name = $1; line = $2 }
    END { print NR " lines, " mixed + 0 " in the wrong place" }'
}

function _print_failures() {
  local i name
  for ((i = 0; i < 40; i++)); do
    name="$1.$i"
    bashunit::console_results::print_line "failed" "$name 1"$'\n'"$name 2"$'\n'"$name 3"$'\n'"$name 4"
  done
}
