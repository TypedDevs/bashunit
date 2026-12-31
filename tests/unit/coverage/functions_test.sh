#!/usr/bin/env bash
# shellcheck disable=SC2317

function set_up() {
  isolate_coverage_state
}

function tear_down() {
  restore_coverage_state
}

function test_coverage_extract_functions_finds_basic_function() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
function my_func() {
  echo "hello"
}
EOF

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_contains "my_func" "$result"

  rm -f "$temp_file"
}

function test_coverage_extract_functions_finds_namespaced_function() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
function bashunit::helper::do_thing() {
  echo "hello"
}
EOF

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_contains "bashunit::helper::do_thing" "$result"

  rm -f "$temp_file"
}

function test_coverage_extract_functions_finds_multiple_functions() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
function func_one() {
  echo "one"
}
function func_two() {
  echo "two"
}
EOF

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_contains "func_one" "$result"
  assert_contains "func_two" "$result"

  rm -f "$temp_file"
}

function test_coverage_extract_functions_spans_nested_braces() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
function outer() {
  local map="${x:-fallback}"
  if [ -n "$map" ]; then
    echo "deep"
  fi
}
function after() {
  echo "after"
}
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_same "outer|2|7
after|8|10" "$result"

  rm -f "$temp_file"
}

function test_coverage_extract_functions_reports_a_single_line_function() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
function one_liner() { echo "hi"; }
bare_liner() { echo "there"; }
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_same "one_liner|2|2
bare_liner|3|3" "$result"

  rm -f "$temp_file"
}

# The three declaration spellings bash accepts, `name()`, `function name()` and
# `function name` with no parentheses at all, and the names that it accepts.
function test_coverage_extract_functions_accepts_every_declaration_spelling() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
bare() {
  echo "a"
}
function keyword() {
  echo "b"
}
function no_parens {
  echo "c"
}
  indented() {
    echo "d"
  }
function on_the_next_line
{
  echo "e"
}
with-dash() {
  echo "f"
}
function with.dot { echo "g"; }
año_nuevo() { # with a comment
  echo "h"
}
9lives() {
  echo "i"
}
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_same "bare|2|4
keyword|5|7
no_parens|8|10
indented|11|13
on_the_next_line|14|17
with-dash|18|20
with.dot|21|21
año_nuevo|22|24
9lives|25|27" "$result"

  rm -f "$temp_file"
}

# A file can be cut off.
function test_coverage_extract_functions_closes_an_unclosed_function_at_eof() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
function unclosed() {
  echo "no closing brace"
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_same "unclosed|2|3" "$result"

  rm -f "$temp_file"
}

# A declaration needs `()` or `function`: a call is not a definition, also not one
# with braces.
function test_coverage_extract_functions_rejects_non_declarations() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
call_me arg
mkdir {src,lib}
cat {a,b} |
  sort
list=()
functions {a}
real_fn() {
  echo "yes"
}
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_same "real_fn|8|10" "$result"

  rm -f "$temp_file"
}

# A brace in a comment or a text is no code. Counting it would keep the function open and hide
# all functions behind it.
function test_coverage_extract_functions_ignores_a_brace_in_a_comment() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
function first() {
  # a stray { in a comment
  echo "one"
}
function second() {
  echo "two"
}
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_same "first|2|5
second|6|8" "$result"

  rm -f "$temp_file"
}

function test_coverage_extract_functions_ignores_a_brace_in_a_string() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
function first() {
  local open="{"
  local close='}'
  echo "$open$close"
}
function second() {
  echo "two"
}
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_same "first|2|6
second|7|9" "$result"

  rm -f "$temp_file"
}

# An awk program is a text with many lines, and has braces of its own.
function test_coverage_extract_functions_ignores_a_multi_line_quoted_program() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
PROGRAM='
{ print "{" }
END { print "}" }
'
function after_program() {
  echo "after"
}
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_same "after_program|6|8" "$result"

  rm -f "$temp_file"
}

function test_coverage_extract_functions_skips_a_heredoc_body() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
function emits() {
  cat <<'BODY'
function not_a_function() {
BODY
  echo "done"
}
function after_heredoc() {
  echo "after"
}
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_same "emits|2|7
after_heredoc|8|10" "$result"

  rm -f "$temp_file"
}

# `<<<` has no lines to skip.
function test_coverage_extract_functions_treats_a_here_string_as_one_line() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
function reads() {
  local item
  while IFS= read -r item; do
    echo "$item"
  done <<<"$list"
}
function after_here_string() {
  echo "after"
}
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_same "reads|2|7
after_here_string|8|10" "$result"

  rm -f "$temp_file"
}

# Bash itself knows the lines with `extdebug`. Only in the subshell, because the option changes
# others of the runner.
function test_coverage_extract_functions_agrees_with_bash_on_the_hard_shapes() {
  local temp_file
  temp_file="$(bashunit::temp_file extract_oracle).sh"
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
PROGRAM='
{ print "{" }
END { print "}" }
'
function first() {
  # a stray { in a comment
  local brace="{"
  echo "$brace"
}
function second() {
  cat <<'BODY'
function not_a_function() {
BODY
  echo "done"
}
third() { echo "one line"; }
function fourth() {
  local closing
  closing=$(printf '%s' "}")
  echo "$closing"
}
FIXTURE

  local oracle
  oracle=$(
    shopt -s extdebug
    # shellcheck source=/dev/null
    source "$temp_file"
    local fn
    for fn in first second third fourth; do
      declare -F "$fn"
    done | awk '{ print $1 "|" $2 }'
  )

  local extracted
  extracted=$(bashunit::coverage::extract_functions "$temp_file" | awk -F'|' '{ print $1 "|" $2 }')

  assert_same "$oracle" "$extracted"
}

# An expansion has braces, but that is no function.
function test_coverage_extract_functions_ignores_assignment_with_expansion() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
URL="https://${host}/api"
PATH_="$HOME/${sub}"
function real_fn() {
  echo "hello"
}
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_not_contains "URL" "$result"
  assert_not_contains "PATH_" "$result"
  assert_contains "real_fn" "$result"

  rm -f "$temp_file"
}

# A "|" also separates the fields of a record.
function test_coverage_extract_functions_ignores_assignment_containing_a_pipe() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
PS4_LIKE="x|${LINENO}"
function real_fn() {
  echo "hello"
}
FIXTURE

  local result
  result=$(bashunit::coverage::extract_functions "$temp_file")

  assert_not_contains "PS4_LIKE" "$result"
  assert_contains "real_fn" "$result"

  rm -f "$temp_file"
}

function test_coverage_extract_functions_emits_three_fields_per_record() {
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'FIXTURE'
#!/usr/bin/env bash
PS4_LIKE="x|${LINENO}"
function real_fn() { echo "hi"; }
function bashunit::ns::other() {
  echo "there"
}
FIXTURE

  local malformed
  malformed=$(bashunit::coverage::extract_functions "$temp_file" |
    awk -F'|' 'NF != 3 || $2 !~ /^[0-9]+$/ || $3 !~ /^[0-9]+$/')

  assert_empty "$malformed"

  rm -f "$temp_file"
}
