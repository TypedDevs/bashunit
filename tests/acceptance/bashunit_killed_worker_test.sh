#!/usr/bin/env bash
set -euo pipefail

# The system kills a process when memory runs out. A worker of a parallel run that
# ended like this took its tests with it, and the run was green.

function set_up() {
  DIR="$(bashunit::temp_dir)"
  # /proc for Alpine, where ps cannot look up a single process.
  cat >"$DIR/killed_test.sh" <<'SH'
function parent_of() {
  local stat
  if [ -r "/proc/$1/stat" ]; then
    read -r stat <"/proc/$1/stat"
    set -- ${stat##*) }
    echo "$2"
  else
    ps -o ppid= -p "$1"
  fi
}
function kill_worker() {
  local pid level
  pid=$(exec sh -c 'echo $PPID')
  for level in $1; do
    pid=$(parent_of "$pid")
  done
  kill -9 $pid
  sleep 1
}
function test_first() { assert_same 1 1; }
function test_victim() { [ -z "${LEVELS:-}" ] || kill_worker "$LEVELS"; assert_same 1 1; }
function test_last() { assert_same 1 1; }
SH
  printf 'function test_in_other_file() { assert_same 1 1; }\n' >"$DIR/other_test.sh"
}

# Arguments: the options of the run
function _run() {
  STATUS=0
  OUTPUT=$(BASHUNIT_RERUN_CACHE_DIR="$DIR/cache" ./bashunit --skip-env-file --no-color --parallel \
    "$@" "$DIR/killed_test.sh" "$DIR/other_test.sh" 2>&1) || STATUS=$?
  TOTALS=$(printf '%s\n' "$OUTPUT" | grep '^Tests:' | tr -s ' ')
}

# @data_provider provide_job_limits
function test_a_killed_worker_fails_its_test() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi

  LEVELS="worker" _run --jobs "$1" --report-junit "$DIR/junit.xml"

  assert_same "1 Tests: 3 passed, 1 failed, 4 total" "$STATUS $TOTALS"
  assert_contains "✗ Error: Victim" "$OUTPUT"
  assert_contains "was killed" "$OUTPUT"
  assert_contains "test --id $DIR/killed_test.sh::test_victim" "$OUTPUT"
  assert_file_contains "$DIR/junit.xml" 'tests="4"'

  _run --rerun-failed
  assert_same "0 Tests: 1 passed, 1 total" "$STATUS $TOTALS"
}

function provide_job_limits() {
  bashunit::data_set 1
  bashunit::data_set 4
}

function test_a_killed_file_worker_fails_the_run() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi

  LEVELS="worker file" _run --jobs 1

  assert_same 1 "$STATUS"
  assert_contains "$DIR/killed_test.sh" "$OUTPUT"
  assert_contains "was killed" "$OUTPUT"
}

# @data_provider provide_harmless_files
function test_a_worker_that_was_not_killed_is_not_reported() {
  printf '%s\nfunction test_harmless() { assert_same 1 1; }\n' "$2" >"$DIR/harmless_test.sh"
  mkdir "$DIR/tmp"

  local status=0 output
  # A relative path has to survive a hook that changes the folder.
  output=$(root=$PWD && cd "$DIR" && TMPDIR=tmp "$root/bashunit" --skip-env-file --no-color --jobs "$1" \
    harmless_test.sh other_test.sh 2>&1) || status=$?

  assert_same "0 Tests: 2 passed, 2 total" \
    "$status $(printf '%s\n' "$output" | grep '^Tests:' | tr -s ' ')"
}

function provide_harmless_files() {
  bashunit::data_set 4 'function tear_down_after_script() { cd /; }'
  bashunit::data_set 4 'function set_up_before_script() { cd /; }'
  # One job, so that the other file starts after the hook. While it runs, it writes into the
  # folder, and then rm can fail.
  bashunit::data_set 1 'function tear_down_after_script() { rm -rf "$_BASHUNIT_RUN_OUTPUT_DIR"; }'
}
