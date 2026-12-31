#!/usr/bin/env bash

# The table of modules in ADR-011 has to name each folder of src/, and its numbers of files have
# to add up. `doubles/` is sourced by assert/index.sh and not by the entry point, so it is easy
# to forget.

ADR=""
ROOT_DIR=""

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
  ADR="$ROOT_DIR/adrs/adr-011-source-layout-and-build-pipeline.md"
}

# Without the file, the other tests would compare two empty texts.
function test_the_adr_being_checked_exists() {
  assert_file_exists "$ADR"
}

function adr_table_modules() {
  grep -E '^\| [0-9]+ \| `[a-z]+/`' "$ADR" |
    sed 's/^| *[0-9]* *| *`\([a-z]*\)\/` *|.*/\1/' | LC_ALL=C sort
}

# With `find`, because git refuses to read the repo in the container of the Bash 3.0 jobs.
function src_modules() {
  (cd "$ROOT_DIR" && find src -name '*.sh' | cut -d/ -f2 | LC_ALL=C sort -u)
}

function test_every_src_module_has_a_row_in_the_adr_table() {
  assert_same "$(src_modules)" "$(adr_table_modules)"
}

function adr_table_file_total() {
  grep -E '^\| [0-9]+ \| `[a-z]+/`' "$ADR" | awk -F'|' '{ sum += $4 } END { print sum + 0 }'
}

function src_file_total() {
  (cd "$ROOT_DIR" && find src -name '*.sh' | wc -l | tr -d ' ')
}

function test_adr_table_file_counts_account_for_every_src_file() {
  assert_same "$(src_file_total)" "$(adr_table_file_total)"
}
