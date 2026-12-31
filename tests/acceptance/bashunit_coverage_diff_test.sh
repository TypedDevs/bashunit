#!/usr/bin/env bash
set -euo pipefail

# Creates a repository with a source file, a test for a part of it, and a `base` branch on the
# first commit.
function _diff_project() {
  local repo
  repo="$(cd "$(bashunit::temp_dir diff_project)" && pwd)"
  (
    cd "$repo" || exit 1
    git init -q
    git symbolic-ref HEAD refs/heads/main
    git config user.email "test@bashunit.dev"
    git config user.name "bashunit test"
    git config commit.gpgsign false
    {
      echo '#!/usr/bin/env bash'
      echo 'function covered() { COVERED_OUT="covered"; }'
      echo 'function uncovered() { UNCOVERED_OUT="uncovered"; }'
    } >lib.sh
    {
      echo "source \"$repo/lib.sh\""
      echo 'function test_covered() { covered; assert_not_empty "$COVERED_OUT"; }'
    } >suite_test.sh
    git add .
    git commit -q -m "initial"
    git branch base
  ) >/dev/null 2>&1
  echo "$repo"
}

function _run_diff_coverage() { # $1 repo, $2.. extra args
  local repo="$1"
  shift
  (
    cd "$repo" || exit 1
    BASHUNIT_COVERAGE_PATHS="$repo" \
      BASHUNIT_COVERAGE_REPORT="" \
      "$OLDPWD/bashunit" --no-parallel --coverage "$@" ./suite_test.sh 2>&1
  ) | sed 's/\x1B\[[0-9;]*m//g'
}

function test_diff_coverage_reports_only_changed_lines() {
  local repo
  repo="$(_diff_project)"
  (cd "$repo" && sed 's/COVERED_OUT="covered"/COVERED_OUT="covered now"/' lib.sh >tmp && mv tmp lib.sh)

  local output
  output="$(_run_diff_coverage "$repo" --coverage-diff base)"

  assert_contains "Diff Coverage (vs base)" "$output"
  assert_contains "Total: 1/1 (100%)" "$output"
}

function test_diff_coverage_reports_an_uncovered_changed_line() {
  local repo
  repo="$(_diff_project)"
  (cd "$repo" && sed 's/UNCOVERED_OUT="uncovered"/UNCOVERED_OUT="uncovered now"/' lib.sh >tmp && mv tmp lib.sh)

  local output
  output="$(_run_diff_coverage "$repo" --coverage-diff base)"

  assert_contains "Total: 0/1 (0%)" "$output"
}

# Without a line to cover, 0% would fail the check.
function test_diff_coverage_is_one_hundred_when_nothing_executable_changed() {
  local repo
  repo="$(_diff_project)"
  printf '\n# just a comment\n' >>"$repo/lib.sh"

  local output
  output="$(_run_diff_coverage "$repo" --coverage-diff base)"

  assert_contains "No changed executable lines." "$output"
  assert_contains "Total: 0/0 (100%)" "$output"
}

function test_without_the_flag_the_whole_file_report_is_unchanged() {
  local repo
  repo="$(_diff_project)"

  local output
  output="$(_run_diff_coverage "$repo")"

  assert_contains "Coverage Report" "$output"
  assert_not_contains "Diff Coverage" "$output"
}

# Only the changed lines count, also when most of the file is not covered.
# Prints the exit code, because the other helper ends with sed.
function _diff_coverage_code() { # $1 repo, $2.. extra args
  local repo="$1"
  shift
  local code=0
  (
    cd "$repo" || exit 1
    BASHUNIT_COVERAGE_PATHS="$repo" \
      BASHUNIT_COVERAGE_REPORT="" \
      "$OLDPWD/bashunit" --no-parallel --coverage "$@" ./suite_test.sh
  ) >/dev/null 2>&1 || code=$?
  echo "$code"
}

function test_the_threshold_gates_on_the_diff_percentage() {
  local repo
  repo="$(_diff_project)"
  (cd "$repo" && sed 's/COVERED_OUT="covered"/COVERED_OUT="covered now"/' lib.sh >tmp && mv tmp lib.sh)

  assert_equals 0 "$(_diff_coverage_code "$repo" --coverage-diff base --coverage-min 100)"
}

function test_the_threshold_still_fails_on_an_uncovered_change() {
  local repo
  repo="$(_diff_project)"
  (cd "$repo" && sed 's/UNCOVERED_OUT="uncovered"/UNCOVERED_OUT="uncovered now"/' lib.sh >tmp && mv tmp lib.sh)

  assert_equals 1 "$(_diff_coverage_code "$repo" --coverage-diff base --coverage-min 100)"
}

function test_an_unresolvable_base_ref_fails_loudly() {
  local repo
  repo="$(_diff_project)"

  local output
  output="$(_run_diff_coverage "$repo" --coverage-diff no-such-ref || true)"

  assert_contains "does not resolve to a commit" "$output"
}

function test_an_unresolvable_base_ref_exits_non_zero() {
  local repo
  repo="$(_diff_project)"

  assert_equals 1 "$(_diff_coverage_code "$repo" --coverage-diff no-such-ref)"
}

function test_a_base_without_a_common_commit_fails_loudly() {
  local repo output ec=0
  repo="$(_diff_project)"
  (cd "$repo" && git checkout -q --orphan other && git commit -q -am "other history") >/dev/null 2>&1

  output="$(_run_diff_coverage "$repo" --coverage-diff base --coverage-min 90 || true)"
  ec="$(_diff_coverage_code "$repo" --coverage-diff base --coverage-min 90)"

  assert_same 1 "$ec"
  assert_contains "Error: --coverage-diff needs a common commit of 'base' and HEAD, and there is none." "$output"
  assert_contains "git fetch --unshallow" "$output"
}

function test_running_outside_a_repository_fails_loudly() {
  local dir
  dir="$(cd "$(bashunit::temp_dir not_a_repo)" && pwd)"
  {
    echo '#!/usr/bin/env bash'
    echo 'function covered() { echo "covered"; }'
  } >"$dir/lib.sh"
  {
    echo "source \"$dir/lib.sh\""
    echo 'function test_covered() { assert_not_empty "$(covered)"; }'
  } >"$dir/suite_test.sh"

  # Before the cd.
  local root="$PWD"
  local output
  output="$( (cd "$dir" && "$root/bashunit" --no-parallel --coverage \
    --coverage-diff base ./suite_test.sh 2>&1) | sed 's/\x1B\[[0-9;]*m//g' || true)"

  assert_contains "needs a git repository" "$output"
}

# The report also has to know a new file that no test runs.
function test_a_new_file_no_test_executed_is_reported_at_zero() {
  local repo
  repo="$(_diff_project)"
  {
    echo '#!/usr/bin/env bash'
    echo 'function never_called() {'
    echo '  echo "one"'
    echo '  echo "two"'
    echo '}'
  } >"$repo/brand_new.sh"

  local output
  output="$(_run_diff_coverage "$repo" --coverage-diff base)"

  assert_contains "brand_new.sh" "$output"
  assert_matches "brand_new.sh[[:space:]]+0/" "$output"
}

function test_the_gate_fails_for_a_new_untested_file() {
  local repo
  repo="$(_diff_project)"
  {
    echo '#!/usr/bin/env bash'
    echo 'function never_called() {'
    echo '  echo "one"'
    echo '}'
  } >"$repo/brand_new.sh"

  local ec=0
  (
    cd "$repo" || exit 1
    BASHUNIT_COVERAGE_PATHS="$repo" BASHUNIT_COVERAGE_REPORT="" \
      "$OLDPWD/bashunit" --no-parallel --coverage --coverage-diff base \
      --coverage-min 90 ./suite_test.sh >/dev/null 2>&1
  ) || ec=$?

  assert_equals "1" "$ec"
}

function test_no_changed_executable_lines_still_passes_the_gate() {
  local repo
  repo="$(_diff_project)"
  printf 'docs only\n' >"$repo/README.md"

  local ec=0
  (
    cd "$repo" || exit 1
    BASHUNIT_COVERAGE_PATHS="$repo" BASHUNIT_COVERAGE_REPORT="" \
      "$OLDPWD/bashunit" --no-parallel --coverage --coverage-diff base \
      --coverage-min 90 ./suite_test.sh >/dev/null 2>&1
  ) || ec=$?

  assert_equals "0" "$ec"
}

function test_a_changed_file_outside_the_coverage_paths_is_not_counted() {
  local repo
  repo="$(_diff_project)"
  mkdir -p "$repo/outside"
  {
    echo '#!/usr/bin/env bash'
    echo 'function elsewhere() { echo "x"; }'
  } >"$repo/outside/other.sh"

  local output
  output="$(
    cd "$repo" || exit 1
    BASHUNIT_COVERAGE_PATHS="$repo/lib.sh" BASHUNIT_COVERAGE_REPORT="" \
      "$OLDPWD/bashunit" --no-parallel --coverage --coverage-diff base \
      ./suite_test.sh 2>&1 | sed 's/\x1B\[[0-9;]*m//g'
  )"

  assert_not_contains "other.sh" "$output"
}

function test_a_deleted_file_does_not_break_the_report() {
  local repo
  repo="$(_diff_project)"
  # With `|| true`, because strict mode would end the test.
  (cd "$repo" && git rm -q lib.sh) >/dev/null 2>&1 || true

  # With `|| true`, because the tests of this project need the deleted file and fail.
  local output
  output="$(_run_diff_coverage "$repo" --coverage-diff base || true)"

  assert_contains "Diff Coverage" "$output"
}
