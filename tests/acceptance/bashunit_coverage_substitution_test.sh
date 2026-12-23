#!/usr/bin/env bash
set -euo pipefail

# Bash does not number the lines of a $( ... ) with several lines from where it stands. So
# the lines in it counted as not covered, and as many behind the statement as covered.

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
}

# Each line that counts says whether it runs.
function _project() {
  mkdir -p "$1/src"
  cat >"$1/src/code.sh" <<'SRC'
function returns_early() {
  local value
  value="$( # runs
    # a comment

    echo one # runs
    echo two \
      three # runs
    if [ "$1" = other ]; then # runs
      echo never # skipped
    fi
    echo four # runs
  )" && return 0 # runs
  echo never # skipped
  echo never # skipped
  echo never # skipped
  echo never # skipped
}

function declares() {
  local files=$( # runs
    printf '%s\n' b a | # runs
      sort >/dev/null # runs
    helper x # runs
  )
  [ -z "$files" ] || return 0 # runs
  echo never # skipped
  echo never # skipped
}

function helper() {
  echo "$1" # runs
}

function counts() {
  local n=0 all
  all=$( # runs
    n=$((n + 1)) # runs
    for i in 1 2; do # runs
      n=$((n + 1)) # runs
    done
    while [ "$n" -lt 4 ]; do n=$((n + 1)); done # runs
    inner=$( # runs
      echo inner # runs
    )
    echo "$inner" # runs
    n=$((n + 1)) # runs
  )
  return 0 # runs
  echo never # skipped
  echo never # skipped
}

function reads() {
  local line
  while read -r line; do # runs
    [ "$line" != c ] || echo "$line" # runs
  done < <(
    echo b # runs
    echo c # runs
    return 0 # runs
    echo never # skipped
  )
}

function has_equal_commands() {
  (
    echo same # runs
    eval 'echo text' # runs
  )
  value=$(
    :
    if [ -z "$1" ]; then # runs
      echo same # skipped
      echo text # skipped
    fi
    echo last # runs
  )
}
SRC
  cat >"$1/a_test.sh" <<'TEST'
source src/code.sh
function test_code() {
  returns_early x
  declares
  counts >/dev/null
  reads >/dev/null
  has_equal_commands yes >/dev/null
  assert_same 1 1
}
TEST
}

# @data_provider provide_engines
function test_the_lines_of_a_substitution_count_where_they_stand() {
  if [ "${BASH_VERSINFO[0]}" -eq 3 ] && [ "${BASH_VERSINFO[1]}" -lt 2 ]; then
    bashunit::skip "before Bash 3.2, the DEBUG trap does not reach a subshell" && return
  fi
  local dir ln hits text wrong="" runs=0 skipped=0
  dir="$(bashunit::temp_dir)"
  _project "$dir"

  (cd "$dir" && BASHUNIT_COVERAGE_ENGINE="$1" "$ROOT_DIR/bashunit" --skip-env-file --no-parallel \
    --coverage --coverage-paths src --coverage-report lcov.info a_test.sh >out.txt 2>&1) ||
    bashunit::fail "$(cat "$dir/out.txt")"

  while IFS=: read -r ln text; do
    hits=$(sed -n "s/^DA:$ln,//p" "$dir/lcov.info")
    case "$text:$hits" in
    *"# runs:"[1-9]*) runs=$((runs + 1)) ;;
    *"# skipped:0") skipped=$((skipped + 1)) ;;
    *) wrong="$wrong"$'\n'"$ln: $text, hits: $hits" ;;
    esac
  done < <(grep -nE '# (runs|skipped)$' "$dir/src/code.sh")
  assert_empty "$wrong"
  assert_same "31 12" "$runs $skipped"
}

function provide_engines() {
  bashunit::data_set trap
  bashunit::data_set xtrace
}
