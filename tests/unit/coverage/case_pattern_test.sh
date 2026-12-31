#!/usr/bin/env bash

# `(a)` alone on its line is a pattern in a case and a subshell elsewhere, so the text of the
# line does not say whether it can run.

function set_up() {
  FILE="$(bashunit::temp_dir)/source.sh"
  _BASHUNIT_COVERAGE_DATA_FILE="$(bashunit::temp_file)"
}

# Prints the numbers of the lines that count, as the reports in awk see them.
function _counted_by_awk() {
  printf '\t%s\n' "$FILE" >"$_BASHUNIT_COVERAGE_DATA_FILE.manifest"
  bashunit::coverage::awk_lcov_report "$_BASHUNIT_COVERAGE_DATA_FILE.manifest" |
    sed -n 's/^DA:\([0-9]*\),.*/\1/p' | tr '\n' ' '
}

# The same for the reports in Bash.
function _counted_by_bash() {
  local line lineno=0
  bashunit::coverage::load_hits_by_line "$FILE"
  while IFS= read -r line || [ -n "$line" ]; do
    lineno=$((lineno + 1))
    ! bashunit::coverage::is_executable_line "$line" "$lineno" || printf '%s ' "$lineno"
  done <"$FILE"
}

# @data_provider provide_code
function test_a_case_pattern_does_not_count() { # $1 = lines that count, $@ = the code
  local expected=$1
  shift
  printf '%s\n' "$@" >"$FILE"

  assert_same "$expected" "$(_counted_by_awk)"
  assert_same "$expected" "$(_counted_by_bash)"
}

function provide_code() {
  bashunit::data_set '1 3 7 ' 'case "$1" in' '  (case)' '    :' '    ;;' '  (a|b)' '    # Nothing.' '    ls' \
    '    ;;' 'esac'
  bashunit::data_set '1 3 ' 'case "$1" in' '  ( spaced )' '    ls' 'esac'
  bashunit::data_set '1 3 ' 'case "$1" in' '  ("a b") # a comment' '    ls' 'esac'
  bashunit::data_set '1 3 ' 'case "$1" in' '  (esac)' '    ls' 'esac'
  bashunit::data_set '1 3 5 ' 'case "$1" in' '  @(a|b))' '    ls ;&' '  (+(c))' '    ls ;;&' '  (d)' 'esac'
  # A command stands behind the pattern.
  bashunit::data_set '1 2 3 ' 'case "$1" in' '  (a) ls ;;' '  (b) (ls) ;;' 'esac'
  bashunit::data_set '1 2 ' 'case x in (a) ls ;; esac' '(ls)'
  # A subshell, also in the body of a pattern.
  bashunit::data_set '1 2 4 5 ' '(ls)' 'case "$1" in' '  (a)' '    (ls)' '    ( ls ) # a comment' '    ;;' 'esac'
  bashunit::data_set '1 3 6 7 ' 'case "$1" in' '  (a)' '    case "$2" in' '    (b)' '      ;;' '    esac; ls' \
    '    (ls)' '    ;;' '  (c)' '    ;;' 'esac'
  # The pattern is behind the end of the one before.
  bashunit::data_set '1 3 5 ' 'case "$1" in' '  (a)' '    ls' '    ;; (b)' '    ls' 'esac'
  # Only a backslash or a quote takes a pattern to the next line.
  # shellcheck disable=SC1003
  bashunit::data_set '1 4 ' 'case "$1" in' '  (a | \' '    b)' '    ls' 'esac'
  bashunit::data_set '1 4 ' 'case "$1" in' '  ("a' 'b")' '    ls' 'esac'
  bashunit::data_set '1 2 4 7 8 ' 'x="$(' '  case "$1" in' '  (a)' '    ls' '    ;;' '  esac' ')"' '(ls)'
  # Nothing runs in an arm without a command.
  bashunit::data_set '1 6 ' 'case "$1" in' '  a) ;;' '  (b | c);; # a comment' '  "d")  ;&' '  @(e|f)) ;;&# g' \
    '  h) ls ;;' '  *) ;;' 'esac'
  bashunit::data_set '1 2 3 4 5 ' 'case "$1" in' '  a) : ;;' '  b) ls ;;' '  (c) (ls) ;;' '  "$(ls)") ;;' 'esac'
  # The command in the pattern runs.
  bashunit::data_set '1 2 3 ' 'case "$1" in' '  ("$(ls)")' '    ls' 'esac'
  # Text, and no code.
  bashunit::data_set '1 3 4 5 6 ' 'case "$1" in' '  (a)' '    cat <<EOF ;;' '(b)' 'EOF' '  (c) ls ;;' 'esac'
}

function test_the_statistics_of_all_files_know_the_patterns_of_each() {
  local other="${FILE%.sh}-other.sh"
  printf '%s\n' 'case "$1" in' '  (a)' '    ls' '    ;;' '  (b)' 'esac' >"$FILE"
  printf '%s\n' '(ls)' '(ls)' >"$other"
  _BASHUNIT_COVERAGE_TRACKED_FILES="$_BASHUNIT_COVERAGE_DATA_FILE.tracked"
  printf '%s\n' "$FILE" "$other" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  # shellcheck disable=SC2034 # The seeding reads it.
  BASHUNIT_COVERAGE_PATHS=""
  bashunit::coverage::precompute_file_stats
  # The reports must not scan the files again.
  bashunit::spy bashunit::coverage::scan_reset

  bashunit::coverage::cached_stats_to_slots "$FILE"
  assert_same 2 "$_BASHUNIT_COVERAGE_FILE_STATS_EXEC_OUT"
  assert_same '1 3 ' "$(_counted_by_bash)"
  FILE=$other
  assert_same '1 2 ' "$(_counted_by_bash)"
  assert_have_never_been_called bashunit::coverage::scan_reset
}
