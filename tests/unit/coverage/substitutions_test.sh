#!/usr/bin/env bash
set -euo pipefail

# The lines that Bash reported for the commands of each substitution in the code below:
# where the command stands, then what 3.2 to 5.1, 5.2 and 5.3 say. A "~" at the end means
# that the command goes on in another line.
function _recorded() {
  cat <<'EOF'
6|24|21|21|echo first
6|24|21|21|sed 's/a/b/' > /dev/null
7|25|22|22|echo second third
9|26|23|23|n=$((n + 1))
10|27|24|24|for i in 1
11|28|26|26|n=$((n + 1))
13|30|28|28|((n < 9))
13|30|28|28|echo "fourth" 1>&2
14|34|||inner=$( # don't stop here~
14||29|29|inner=$(echo fifth)
16|36|29|29|echo fifth
18|35|30|30|helper "$inner"
23|23|23|23|helper "$inner"
24|24|24|24|echo "helps $1"
19|36|31|31|cd /
19|36|31|31|pwd
20|38|33|33|IFS='~
28|28|27|27|[ "$1" ]
29|29|28|28|echo "sixth"
31|31|30|30|echo seventh
34|36|35|33|echo eighth
36|36|35|33|echo ninth
41|27|26|26|echo tenth
EOF
}

function _code() {
  cat <<'EOF'
function assigns() {
  local out n=0
  out=$(
    # a comment

    echo first | sed 's/a/b/' >/dev/null
    echo second \
      third
    n=$((n + 1))
    for i in 1; do
      n=$((n + 1))
    done
    ((n < 9)) && echo >&2 "fourth"
    inner=$( # don't stop here
      # the only command
      echo fifth
    )
    helper "$inner"
    (cd / && pwd)
    IFS=$'\n' read -r line <<<"a b" || exit 3
  )
}
function helper() {
  echo "helps $1"
}
function declares() {
  local a=1 b=$(
    if [ "$1" ]; then
      echo "sixth"
    fi
    echo seventh
  )
  echo "$(
    echo eighth
  )" "$(
    echo ninth
  )"
  while read -r line; do
    echo "$line"
  done < <(
    echo tenth
  )
}
EOF
}

# Prints "<line> <command>" for "<reported line>|<function>|<command>" rows of the given code.
# Arguments: $1 - file with the code, $2 - 1 for a Bash that numbers a rewritten text
function _find_lines() {
  local dir separator=$_BASHUNIT_COVERAGE_XTRACE_FS
  dir="$(bashunit::temp_dir)"
  printf '%s%s%s\n' code.sh "$separator" "$1" >"$dir/map"
  awk -v fs="$separator" '{
    sub(/[|]/, fs)
    sub(/[|]/, fs)
    if (!sub(/~$/, "")) { $0 = $0 fs }
    print "code.sh" fs $0
  }' >"$dir/commands"

  _BASHUNIT_COVERAGE_NUMBERS_NEW_TEXT=$2
  bashunit::coverage::awk_real_lines "$dir/map" "$dir/commands" >"$dir/lines"
  awk -F "$separator" -v lines="$dir/lines" '
    FILENAME == lines { line[substr($0, length($1) + 2)] = $1; next }
    { print ($0 in line ? line[$0] : $2 + 0) " " $4 }' "$dir/lines" "$dir/commands"
}

# @data_provider provide_bash_versions
function test_a_command_is_found_where_it_stands() {
  local code expected actual
  code="$(bashunit::temp_file)"
  _code >"$code"

  expected="$(_recorded | awk -F '|' -v column="$1" '$column != "" { sub(/~$/, "", $5); print $1 " " $5 }')"
  actual="$(_recorded | awk -F '|' -v column="$1" '$column != "" {
    print $column "|" ($1 < 23 ? "assigns" : $1 < 27 ? "helper" : "declares") "|" $5
  }' | _find_lines "$code" "$2")"

  assert_same "$expected" "$actual"
}

function provide_bash_versions() {
  bashunit::data_set 2 0
  bashunit::data_set 3 1
  bashunit::data_set 4 1
}

function test_a_file_without_such_a_substitution_keeps_its_lines() {
  local code
  code="$(bashunit::temp_file)"
  printf '%s\n' 'x=$(echo a)' '(' '  echo a' ')' >"$code"

  assert_same $'1 echo a\n3 echo a\n9 echo a' \
    "$(printf '%s\n' '1|source|echo a' '3|source|echo a' '9|source|echo a' | _find_lines "$code" 0)"
}

# The function runs in the substitution, on lines that are right.
function test_the_lines_of_a_function_stay() {
  local code
  code="$(bashunit::temp_file)"
  printf '%s\n' 'f() {' '  echo "$1"' '}' 'x=$(' '  f 1' '  echo "$1"' ')' >"$code"

  assert_same $'1 f 1\n2 echo "$1"\n5 f 1\n6 echo "$1"' \
    "$(printf '%s\n' '1|f|f 1' '2|f|echo "$1"' '8|source|f 1' '9|source|echo "$1"' | _find_lines "$code" 0)"
}

# The numbers are those of Bash 3.2.
function test_an_equal_command_outside_of_the_substitution_keeps_its_line() {
  local code
  code="$(bashunit::temp_file)"
  cat >"$code" <<'EOF'
function many() {
  (
    echo same
    eval 'echo text'
    echo two \
      lines
  )
  x=$(
    :
    echo same
    echo text
    echo two lines
  )
}
function other() {
  echo two \
    lines
}
EOF

  assert_same $'3 echo same\n4 echo text\n6 echo two lines\n17 echo two lines\n10 echo same\n12 echo two lines' \
    "$(printf '%s\n' '3|many|echo same' '4|many|echo text' '6|many|echo two lines' '17|other|echo two lines' \
      '15|many|echo same' '17|many|echo two lines' | _find_lines "$code" 0)"
}

# The end of such a function is not known: a body in ( ... ), or a "}" in quotes.
function test_a_command_is_found_behind_the_end_that_a_function_seems_to_have() {
  local code
  code="$(bashunit::temp_file)"
  printf '%s\n' 'body() (' '  :' '  x=$(' '    echo one' '  )' ')' \
    'quotes() {' '  x="${1%"}"}"' '  x=$(' '    echo two' '  )' '}' >"$code"

  assert_same $'4 echo one\n10 echo two' \
    "$(printf '%s\n' '6|body|echo one' '12|quotes|echo two' | _find_lines "$code" 0)"
}

# Before Bash 4.4, it is not always sure that a command ran in a subshell. A "?" says so.
function test_a_command_that_may_run_in_the_shell_of_the_test_is_only_searched_in_a_process() {
  local code
  code="$(bashunit::temp_file)"
  cat >"$code" <<'EOF'
function reads() {
  x=$(
    echo one
  )
  while read -r line; do
    echo "$line"
  done < <(
    echo one
    echo two
  )
  echo two
}
EOF

  assert_same $'11 echo two\n8 echo one\n9 echo two\n3 echo one' \
    "$(printf '%s\n' '11?|reads|echo two' '11?|reads|echo one' '12?|reads|echo two' '5|reads|echo one' |
      _find_lines "$code" 0)"
}

function test_a_command_that_is_not_in_the_source_keeps_its_line() {
  local code
  code="$(bashunit::temp_file)"
  printf '%s\n' 'x=$(' '  eval "$code"' ')' >"$code"

  assert_same $'2 eval "$code"\n4 rm -rf x' \
    "$(printf '%s\n' '4|source|eval "$code"' '4|source|rm -rf x' | _find_lines "$code" 0)"
}
