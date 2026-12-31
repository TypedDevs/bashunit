#!/usr/bin/env bash

# The awk scanner of the LCOV report and the Bash one of the Cobertura report have to find the
# same branches in each shell file of the repo.

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
}

# Extracts $1's branches with awk, in the same
# "<decision>|<kind>|<arm>[,<arm>]" shape the Bash reference prints.
# $2 overrides the scanner source, which is how the mutation below is injected.
function awk_branches() { # $1 = file, $2 = optional scanner source
  local scanner="${2:-$_BASHUNIT_COVERAGE_AWK_BRANCHES}"
  local out status=0
  out=$(env LC_ALL=C "$AWK" "$scanner"'
    BEGIN { bu_br_reset() }
    { bu_br_line($0, FNR) }
    END {
      for (i = 1; i <= br_count; i++) {
        print br_dec[i] "|" br_kind[i] "|" br_arms[i]
      }
    }
  ' "$1") || status=$?

  # An awk that fails prints nothing, which would look like a difference in each branch.
  if [ "$status" -ne 0 ]; then
    printf 'AWK-FAILED(exit %s) on %s\n' "$status" "$1"
    return 0
  fi

  if [ -n "$out" ]; then
    printf '%s\n' "$out"
  fi
}

# Only for the message, because diff costs a process per file.
function diff_of() { # $1 = bash side, $2 = awk side
  local a b
  a=$(bashunit::temp_file diff_a)
  b=$(bashunit::temp_file diff_b)
  printf '%s\n' "$1" >"$a"
  printf '%s\n' "$2" >"$b"
  diff "$a" "$b" 2>&1 || true
}


function test_both_branch_scanners_agree_on_every_shell_file_in_the_repo() {
  bashunit::skip_on windows "an awk fork per repo file takes minutes under Git Bash"

  local disagreements=""
  local file tmp_a tmp_b
  tmp_a=$(bashunit::temp_file br_a)
  tmp_b=$(bashunit::temp_file br_b)
  for file in $(cd "$ROOT_DIR" && git ls-files '*.sh'); do
    # Files and no `diff <(...) <(...)`, whose descriptors can fail on a busy machine. The shell
    # compares them, so only a difference costs a process.
    local bash_out awk_out diff_out
    bashunit::coverage::extract_branches "$ROOT_DIR/$file" >"$tmp_a" &
    awk_branches "$ROOT_DIR/$file" >"$tmp_b"
    wait
    bash_out=$(<"$tmp_a")
    awk_out=$(<"$tmp_b")

    if [ "$bash_out" != "$awk_out" ]; then
      diff_out=$(diff_of "$bash_out" "$awk_out")
      disagreements="$disagreements
$file
$diff_out"
    fi
  done

  assert_empty "$disagreements"
}

# Without one rule, the program still runs, so the test fails because of a difference and not
# because of an error of awk.
function test_the_differential_catches_a_broken_awk_scanner() {
  local fixture
  fixture="$(bashunit::temp_file)"
  printf 'if [ -n "$x" ]; then\n  echo a\nelse\n  echo b\nfi\n' >"$fixture"

  local mutated_scanner
  mutated_scanner=$(printf '%s' "$_BASHUNIT_COVERAGE_AWK_BRANCHES" |
    sed 's|} else if (first == "elif" \|\| first == "else") {|} else if (first == "@never@") {|')

  local mutated reference
  mutated=$(awk_branches "$fixture" "$mutated_scanner")
  reference=$(bashunit::coverage::extract_branches "$fixture")

  assert_not_empty "$mutated"
  assert_not_equals "$reference" "$mutated"
}

function test_the_scanners_agree_on_nested_and_mixed_constructs() {
  local fixture
  fixture="$(bashunit::temp_file)"
  {
    printf '%s\n' 'while read -r line; do'
    printf '%s\n' '  case "$line" in'
    printf '%s\n' '  a)'
    printf '%s\n' '    if [ -n "$line" ]; then'
    printf '%s\n' '      echo one'
    printf '%s\n' '    elif [ -z "$line" ]; then'
    printf '%s\n' '      echo two'
    printf '%s\n' '    else'
    printf '%s\n' '      echo three'
    printf '%s\n' '    fi'
    printf '%s\n' '    ;;'
    printf '%s\n' '  b | c) # a trailing comment'
    printf '%s\n' '    for i in 1 2; do'
    printf '%s\n' '      echo "$i"'
    printf '%s\n' '    done'
    printf '%s\n' '    ;;&'
    printf '%s\n' '  *) : ;;'
    printf '%s\n' '  esac'
    printf '%s\n' 'done'
  } >"$fixture"

  assert_same "$(bashunit::coverage::extract_branches "$fixture")" \
    "$(awk_branches "$fixture")"
}

function test_a_failing_awk_is_reported_as_a_failure_not_a_disagreement() {
  local out
  out=$(awk_branches "/definitely/not/a/file.sh")

  assert_contains "AWK-FAILED" "$out"
}
