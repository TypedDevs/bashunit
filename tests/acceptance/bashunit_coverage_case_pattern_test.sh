#!/usr/bin/env bash
set -euo pipefail

function test_a_case_pattern_with_a_parenthesis_lowers_no_report() {
  local dir root=$PWD output
  dir="$(bashunit::temp_dir)"
  mkdir "$dir/src"
  cat >"$dir/src/thing.sh" <<'SH'
function thing() {
  case "$1" in
    (case)
      # Nothing to do.
      ;;
    (other) echo other ;;
    nothing) ;;
    *)
      echo else
      ;;
  esac
}
SH
  cat >"$dir/a_test.sh" <<'SH'
source src/thing.sh
function test_things() {
  local thing
  for thing in case other nothing else; do thing "$thing"; done
  assert_same 1 1
}
SH

  output=$(cd "$dir" && BASHUNIT_COVERAGE_SHOW_UNCOVERED=true BASHUNIT_COVERAGE_SHOW_FUNCTIONS=true \
    "$root/bashunit" --skip-env-file --no-color --coverage --coverage-paths src/ --coverage-exclude vendor/ \
    --coverage-report lcov.info --coverage-report-html html --coverage-report-cobertura cobertura.xml a_test.sh)

  assert_contains "Total: 3/3 (100%)" "$output"
  assert_matches "thing +3/ +3 lines \(100%\)" "$output"
  assert_not_contains "Uncovered Lines" "$output"
  local page="$dir/html/files/src_thing_sh.html"
  assert_same "2 6 9" "$(sed -n 's/^DA:\([0-9]*\),.*/\1/p' "$dir/lcov.info" | xargs)"
  assert_same "2 6 9" "$(sed -n 's/.*<line number="\([0-9]*\)".*/\1/p' "$dir/cobertura.xml" | sort -un | xargs)"
  assert_same "2 6 9" "$(sed -n 's/.*id="line-\([0-9]*\)" class="covered.*/\1/p' "$page" | xargs)"
  assert_file_not_contains "$page" 'class="uncovered'
}

function test_coverage_diff_does_not_count_a_case_pattern() {
  local dir root=$PWD output
  dir="$(bashunit::temp_dir)"
  mkdir "$dir/src"
  printf '%s\n' 'function thing() {' '  case "$1" in' '  *) echo else ;;' '  esac' '}' >"$dir/src/thing.sh"
  printf '%s\n' 'source src/thing.sh' 'function test_a() { thing a; assert_same 1 1; }' >"$dir/a_test.sh"
  git -C "$dir" init -q
  git -C "$dir" add .
  git -C "$dir" -c user.name=a -c user.email=a@b.c -c commit.gpgsign=false commit -qm base
  printf '%s\n' 'function thing() {' '  case "$1" in' '  (a)' '    echo a' '    ;;' '  *) echo else ;;' '  esac' '}' \
    >"$dir/src/thing.sh"

  output=$(cd "$dir" && "$root/bashunit" --skip-env-file --no-color --coverage --coverage-paths src/ \
    --coverage-exclude vendor/ --coverage-diff HEAD a_test.sh)

  assert_contains "1/1" "$(printf '%s' "$output" | tr -d ' ')"
}
