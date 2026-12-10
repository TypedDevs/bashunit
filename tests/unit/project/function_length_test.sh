#!/usr/bin/env bash

# A function in src/ may not grow past 100 lines. The functions that already
# are longer are recorded in function_length_baseline.txt with their length,
# and that number may only go down.

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
  BASELINE="$ROOT_DIR/tests/unit/project/function_length_baseline.txt"
}

# One "<name> <lines> <file>" line per shell function under $1/src.
#
# A function starts at a column-0 `function <name>() {` and ends at the next
# line that is only a column-0 `}`, both lines counted. Anything else is not a
# shell function: src/coverage/rules_awk.sh holds awk functions, which take
# parameters. Heredoc bodies are skipped, or a function template printed from
# one would end the function that prints it.
function _function_lengths() { # $1 = dir holding src/
  find "$1/src" -name '*.sh' -type f -print0 | xargs -0 awk '
    FNR == 1 { name = ""; heredoc = "" }
    heredoc != "" {
      line = $0
      if (strip_tabs) sub(/^\t+/, "", line)
      if (line == heredoc) heredoc = ""
      next
    }
    /^function [^ ]+\(\) *\{/ {
      name = $2
      sub(/\(\).*$/, "", name)
      start = FNR
      next
    }
    /^}[[:space:]]*$/ && name != "" {
      file = FILENAME
      sub(/^.*\/src\//, "src/", file)
      print name, FNR - start + 1, file
      name = ""
      next
    }
    /^[[:space:]]*#/ { next }
    match($0, /<<-?[ ]*["\047]?[A-Za-z_][A-Za-z_0-9]*/) && substr($0, RSTART - 1, 1) != "<" {
      heredoc = substr($0, RSTART, RLENGTH)
      strip_tabs = (heredoc ~ /^<<-/)
      sub(/^<<-?[ ]*["\047]?/, "", heredoc)
    }
  '
}

# One line per function that breaks the limit or disagrees with the baseline.
function _function_length_violations() { # $1 = dir holding src/, $2 = baseline
  _function_lengths "$1" | awk -v limit=100 -v baseline="$2" '
    BEGIN {
      while ((getline line < baseline) > 0) {
        if (split(line, entry, " ") == 2) {
          recorded[entry[1]] = entry[2] + 0
        }
      }
    }
    {
      seen[$1] = 1
      if (!($1 in recorded)) {
        if ($2 > limit) {
          printf "%s (%s) is %d lines, over the %d-line limit\n", $1, $3, $2, limit
        }
        next
      }
      if ($2 > recorded[$1]) {
        printf "%s (%s) grew to %d lines, the baseline records %d\n", $1, $3, $2, recorded[$1]
      } else if ($2 <= limit) {
        printf "%s (%s) is now %d lines: remove its baseline entry\n", $1, $3, $2
      } else if ($2 < recorded[$1]) {
        printf "%s (%s) is now %d lines: lower its baseline entry from %d\n", $1, $3, $2, recorded[$1]
      }
    }
    END {
      for (name in recorded) {
        if (!(name in seen)) {
          printf "%s is in the baseline but not in src/: remove its entry\n", name
        }
      }
    }
  ' | LC_ALL=C sort
}

# Writes a src/ tree with one function of $2 lines and prints its directory.
function _tree_with_function() { # $1 = function name, $2 = lines
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/src/probe"
  awk -v name="$1" -v lines="$2" 'BEGIN {
    print "function " name "() {"
    for (i = 0; i < lines - 2; i++) print "  :"
    print "}"
  }' >"$dir/src/probe/probe.sh"
  echo "$dir"
}

function test_no_src_function_is_longer_than_its_recorded_length() {
  assert_empty "$(_function_length_violations "$ROOT_DIR" "$BASELINE")"
}

function test_the_baseline_is_sorted_by_function_name() {
  assert_same "$(LC_ALL=C sort "$BASELINE")" "$(cat "$BASELINE")"
}

function test_the_scan_counts_the_declaration_and_closing_brace_lines() {
  local dir
  dir="$(_tree_with_function "bashunit::probe::run" 5)"

  assert_same "bashunit::probe::run 5 src/probe/probe.sh" "$(_function_lengths "$dir")"
}

function test_the_scan_ignores_awk_functions_inside_a_shell_file() {
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/src"
  {
    printf '%s\n' "PROGRAM='"
    printf '%s\n' 'function bu_scan(line,   i) {'
    printf '%s\n' '  return i'
    printf '%s\n' '}'
    printf '%s\n' "'"
  } >"$dir/src/rules_awk.sh"

  assert_empty "$(_function_lengths "$dir")"
}

function test_the_scan_ignores_a_function_template_inside_a_heredoc() {
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/src"
  {
    printf '%s\n' 'function bashunit::probe::write() {'
    printf '%s\n' "  cat <<'TEMPLATE'"
    printf '%s\n' 'function test_generated() {'
    printf '%s\n' '}'
    printf '%s\n' 'TEMPLATE'
    printf '%s\n' '  # a comment naming `cat <<EOF` opens nothing'
    printf '%s\n' '  local here_string'
    printf '%s\n' '  read -r here_string <<<"TEMPLATE"'
    printf '%s\n' '}'
  } >"$dir/src/probe.sh"

  assert_same "bashunit::probe::write 9 src/probe.sh" "$(_function_lengths "$dir")"
}

function test_the_scan_ignores_a_closing_brace_that_continues_a_string() {
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/src"
  {
    printf '%s\n' 'function bashunit::probe::trim() {'
    printf '%s\n' '  echo "${1%'
    printf '%s\n' '}" "$2"'
    printf '%s\n' '}'
  } >"$dir/src/probe.sh"

  assert_same "bashunit::probe::trim 4 src/probe.sh" "$(_function_lengths "$dir")"
}

function test_a_function_at_the_limit_passes_without_a_baseline_entry() {
  local dir
  dir="$(_tree_with_function "bashunit::probe::run" 100)"

  assert_empty "$(_function_length_violations "$dir" /dev/null)"
}

function test_a_new_function_over_the_limit_is_reported() {
  local dir
  dir="$(_tree_with_function "bashunit::probe::run" 101)"

  assert_same "bashunit::probe::run (src/probe/probe.sh) is 101 lines, over the 100-line limit" \
    "$(_function_length_violations "$dir" /dev/null)"
}

function test_a_baseline_function_at_its_recorded_length_passes() {
  local dir
  dir="$(_tree_with_function "bashunit::probe::run" 150)"
  echo "bashunit::probe::run 150" >"$dir/baseline.txt"

  assert_empty "$(_function_length_violations "$dir" "$dir/baseline.txt")"
}

function test_a_baseline_function_that_grew_is_reported() {
  local dir
  dir="$(_tree_with_function "bashunit::probe::run" 151)"
  echo "bashunit::probe::run 150" >"$dir/baseline.txt"

  assert_same "bashunit::probe::run (src/probe/probe.sh) grew to 151 lines, the baseline records 150" \
    "$(_function_length_violations "$dir" "$dir/baseline.txt")"
}

function test_a_baseline_function_that_shrank_must_lower_its_entry() {
  local dir
  dir="$(_tree_with_function "bashunit::probe::run" 120)"
  echo "bashunit::probe::run 150" >"$dir/baseline.txt"

  assert_same "bashunit::probe::run (src/probe/probe.sh) is now 120 lines: lower its baseline entry from 150" \
    "$(_function_length_violations "$dir" "$dir/baseline.txt")"
}

function test_a_baseline_function_within_the_limit_must_drop_its_entry() {
  local dir
  dir="$(_tree_with_function "bashunit::probe::run" 100)"
  echo "bashunit::probe::run 150" >"$dir/baseline.txt"

  assert_same "bashunit::probe::run (src/probe/probe.sh) is now 100 lines: remove its baseline entry" \
    "$(_function_length_violations "$dir" "$dir/baseline.txt")"
}

function test_a_baseline_entry_without_a_function_is_reported() {
  local dir
  dir="$(_tree_with_function "bashunit::probe::run" 10)"
  echo "bashunit::probe::gone 150" >"$dir/baseline.txt"

  assert_same "bashunit::probe::gone is in the baseline but not in src/: remove its entry" \
    "$(_function_length_violations "$dir" "$dir/baseline.txt")"
}
