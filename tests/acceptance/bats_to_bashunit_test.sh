#!/usr/bin/env bash

function set_up_before_script() {
  ROOT_DIR="$PWD"
  CONVERTER="$PWD/tools/bats-to-bashunit.sh"
  GUIDE="$PWD/docs/migrating-from-bats.md"
  SUITE="tests/acceptance/fixtures/bats"
}

function set_up() {
  DIR="$(bashunit::temp_dir)"
}

# Converts the file a.bats in $DIR.
function convert_test() {
  bash "$CONVERTER" "$DIR/a.bats" >"$DIR/log" 2>&1
  CONVERTED="$(cat "$DIR/a_test.sh")"
}

# Prints the code block of the guide with this title.
function guide_block() {
  awk -v start="\`\`\`bash [$1]" '$0 == start { on = 1; next } /^```/ { on = 0 } on' "$GUIDE"
}

# Prints the rows of a table of the guide, as "code of bats => code of bashunit".
function guide_table() {
  awk -v title="### $1" '
    /^#/ { on = $0 == title }
    on && /^\| `.*` \| `.*` \|$/ {
      gsub(/\\\|/, "|")
      split_at = index($0, "` | `")
      print substr($0, 4, split_at - 4) " => " substr($0, split_at + 5, length($0) - split_at - 7)
    }' "$GUIDE"
}

# The step by hand, as the guide shows it.
function finish_by_hand() {
  local content marked
  content=$(cat "$1")
  marked=$(guide_block Marked)
  assert_contains "$marked" "$content"
  printf '%s%s%s\n' "${content%%"$marked"*}" "$(guide_block Finished)" "${content#*"$marked"}" >"$1"
}

function test_a_suite_passes_after_the_step_by_hand() {
  cp -R "$SUITE/." "$DIR"
  local output status=0

  output=$(bash "$CONVERTER" "$DIR/test") || status=$?
  assert_same 0 "$status"
  assert_same "$DIR/test/test_helper/common.bash -> $DIR/test/test_helper/common.sh
$DIR/test/notes.bats -> $DIR/test/notes_test.sh
$DIR/test/notes_test.sh:49: use assert_exec with --stdout and --stderr" "$output"

  output=$(run_bashunit --no-parallel "$DIR/test" 2>&1) || true
  assert_contains "5 passed, 1 skipped, 1 failed, 7 total" "$(printf '%s\n' "$output" | strip_ansi)"

  finish_by_hand "$DIR/test/notes_test.sh"
  output=$(run_bashunit --no-parallel "$DIR/test" 2>&1) || status=$?
  assert_same 0 "$status"
  assert_contains "6 passed, 1 skipped, 7 total" "$(printf '%s\n' "$output" | strip_ansi)"
}

# @data_provider provide_tables
function test_a_table_of_the_guide_is_true() {
  local rows
  rows=$(guide_table "$1")
  assert_greater_than 5 "$(printf '%s\n' "$rows" | wc -l)"

  assert_lines_are_converted <<<"$rows"
}

function provide_tables() {
  bashunit::data_set "Commands and conditions"
  bashunit::data_set "bats-assert"
  bashunit::data_set "bats-file"
}

function test_the_example_of_the_guide_is_true() {
  guide_block bats >"$DIR/a.bats"
  convert_test
  assert_same "$(guide_block Converted)" "${CONVERTED#*$'\n'}"

  local output status=0
  cp "$SUITE/notes.sh" "$DIR"
  guide_block "Written by hand" >"$DIR/hand_test.sh"
  output=$(cd "$DIR" && "$ROOT_DIR/bashunit" --skip-env-file --no-parallel a_test.sh hand_test.sh 2>&1) || status=$?
  assert_same 0 "$status"
  assert_contains "2 passed, 2 total" "$(printf '%s\n' "$output" | strip_ansi)"
}

function test_the_guide_explains_each_mark() {
  local reason missing=""
  while IFS= read -r reason; do
    "$GREP" -qF -e "$reason" "$GUIDE" || missing="$missing$reason"$'\n'
  done <<<"$(sed -nE 's/^.*todo\("(([^"\\]|\\.)*).*$/\1/p' "$CONVERTER" | tr -d "\\\\")"

  assert_empty "$missing"
}

function test_the_converted_suite_looks_like_this() {
  cp -R "$SUITE/." "$DIR"

  bash "$CONVERTER" "$DIR/test" >/dev/null

  assert_match_snapshot "$(cat "$DIR/test/notes_test.sh" "$DIR/test/test_helper/common.sh")"
}

# Prints what the script says about the paths in $DIR, and its status.
function convert_paths() {
  local output status=0
  output=$(cd "$DIR" && bash "$CONVERTER" "$@" 2>&1) || status=$?
  printf '%s\nstatus %s\n' "$output" "$status"
}

function test_no_file_is_overwritten() {
  mkdir "$DIR/linked"
  echo "load helper" | tee "$DIR/own.bats" "$DIR/linked/a.bats" >/dev/null
  echo 'go() { run "$@"; }' >"$DIR/helper.bash"
  echo "mine" | tee "$DIR/own_test.sh" "$DIR/helper.sh" >/dev/null
  # Git Bash on Windows cannot make a link that leads nowhere.
  ln -s nowhere "$DIR/linked/a_test.sh" 2>/dev/null || touch "$DIR/linked/a_test.sh"

  assert_same "Error: helper.sh exists already
Error: own_test.sh exists already
Error: linked/a_test.sh exists already
status 1" "$(convert_paths own.bats linked/a.bats)"
  assert_same "mine mine" "$(cat "$DIR/own_test.sh") $(cat "$DIR/helper.sh")"
  assert_file_not_exists "$DIR/linked/nowhere"
}

function test_a_second_run_has_the_same_result() {
  echo "load helper" >"$DIR/a.bats"
  echo 'go() { run "$@"; }' >"$DIR/helper.bash"
  local first
  first=$(convert_paths a.bats)
  assert_same "helper.bash -> helper.sh
a.bats -> a_test.sh
status 0" "$first"

  assert_same "$first" "$(convert_paths a.bats)"
}

function test_an_unfinished_file_is_removed() {
  echo '@test "a" { true; }' >"$DIR/a.bats"
  mkdir "$DIR/bin"
  printf '#!/bin/sh\nhead -c 9 "$@"\nexit 1\n' >"$DIR/bin/cat"
  chmod +x "$DIR/bin/cat"
  local output
  output=$(PATH="$DIR/bin:$PATH" convert_paths a.bats)

  assert_same "Error: cannot write a_test.sh
status 1" "$output"
  assert_file_not_exists "$DIR/a_test.sh"
}

function test_a_link_to_a_test_file_is_converted_too() {
  if bashunit::check_os::is_windows; then bashunit::skip "Git Bash copies the file instead" && return; fi
  echo '@test "a" { true; }' >"$DIR/a.bats"
  mkdir -p "$DIR/other/deep"
  ln -s ../a.bats "$DIR/other/a.bats"
  ln -s a.bats "$DIR/b.bats"

  assert_same "a.bats -> a_test.sh
b.bats -> b_test.sh
other/a.bats -> other/a_test.sh
status 0" "$(convert_paths a.bats b.bats other/a.bats other/../a.bats)"
}

function test_two_files_with_the_same_target() {
  echo '@test "one" { true; }' >"$DIR/a.bats"
  echo '@test "two" { true; }' >"$DIR/a_test.bats"

  assert_same "a.bats -> a_test.sh
Error: a_test.sh exists already
status 1" "$(convert_paths a.bats a.bats a_test.bats)"
}

function test_a_test_file_is_not_written_without_its_helper() {
  mkdir "$DIR/helpers"
  echo "load helpers/tools" >"$DIR/a.bats"
  echo 'go() { run "$@"; }' >"$DIR/helpers/tools.bash"
  chmod a-w "$DIR/helpers"
  if [ -w "$DIR/helpers" ]; then bashunit::skip "this user can write everywhere" && return; fi

  assert_same "Error: cannot write helpers/tools.sh
status 1" "$(convert_paths a.bats)"
  assert_file_not_exists "$DIR/a_test.sh"

  chmod u+w "$DIR/helpers"
  assert_contains "a.bats -> a_test.sh" "$(convert_paths a.bats)"
}

function test_a_file_that_cannot_be_read_is_named() {
  echo '@test "a" { true; }' >"$DIR/a.bats"
  chmod a-r "$DIR/a.bats"
  if [ -r "$DIR/a.bats" ]; then bashunit::skip "this user can read everything" && return; fi

  assert_same "Error: cannot read a.bats
status 1" "$(convert_paths a.bats)"
}

function test_a_folder_is_read_with_its_subfolders() {
  if bashunit::check_os::is_windows; then bashunit::skip "Git Bash copies the folder instead" && return; fi
  mkdir -p "$DIR/suite/unit/deep" "$DIR/suite/.hidden" "$DIR/suite/bats/bin" "$DIR/suite/bats/test" \
    "$DIR/suite/libs/bats-assert/src" "$DIR/suite/module/.git" "$DIR/suite/node_modules" "$DIR/linked"
  touch "$DIR/suite/bats/bin/bats" "$DIR/suite/libs/bats-assert/load.bash" "$DIR/suite/setup_suite.bash"
  ln -s ../../linked "$DIR/suite/unit/link"
  ln -s .. "$DIR/suite/unit/loop"
  local path
  for path in suite/a suite/unit/deep/b suite/.hidden/c linked/d \
    suite/bats/test/x suite/libs/bats-assert/x suite/module/x suite/node_modules/x; do
    echo '@test "x" { true; }' >"$DIR/$path.bats"
  done

  assert_same "suite/.hidden/c.bats -> suite/.hidden/c_test.sh
suite/a.bats -> suite/a_test.sh
suite/unit/deep/b.bats -> suite/unit/deep/b_test.sh
suite/unit/link/d.bats -> suite/unit/link/d_test.sh
status 0
suite/bats: left out, it is another project
suite/libs/bats-assert: left out, it is another project
suite/module: left out, it is another project
suite/node_modules: left out, it is another project
suite/setup_suite.bash: bashunit has no setup_suite, use a bootstrap file
suite/unit/link: bashunit does not follow this link, name the folder when you run the tests" "$(convert_paths suite/ |
    LC_ALL=C sort | awk '/ -> / { print; next } { rest = rest $0 "\n" } END { printf "%s", rest }')"
}

function test_wrong_arguments_are_named() {
  touch "$DIR/script.sh"
  local output status=0

  output=$(bash "$CONVERTER" "$DIR" "$DIR/none.bats" "$DIR/script.sh" 2>&1) || status=$?
  assert_same 1 "$status"
  assert_same "Error: no .bats file in $DIR
Error: no such file: $DIR/none.bats
Error: not a .bats or .bash file: $DIR/script.sh" "$output"

  status=0
  output=$(bash "$CONVERTER" 2>&1) || status=$?
  assert_same 1 "$status"
  assert_contains "Usage: bats-to-bashunit.sh" "$output"
}

# Converts the lines of a test. Each line of the standard input holds one and its conversion.
function assert_lines_are_converted() {
  bashunit::assert_once
  local line expected="function test_lines() {"
  echo '@test "lines" {' >"$DIR/a.bats"
  while IFS= read -r line; do
    printf '  %s\n' "${line%% => *}" >>"$DIR/a.bats"
    expected="$expected"$'\n'"  ${line##* => }"
  done
  echo '}' >>"$DIR/a.bats"

  convert_test

  assert_same "$expected"$'\n}' "function ${CONVERTED##*function }"
  assert_same "$DIR/a.bats -> $DIR/a_test.sh" "$(cat "$DIR/log")"
}

function test_assertions_and_conditions_are_converted() {
  assert_lines_are_converted <<'EOF'
assert_success => assert_same 0 "$status"
assert_failure => assert_not_same 0 "$status"
assert_failure 3 => assert_same 3 "$status"
assert_output "a b" => assert_same "a b" "$output"
assert_output "" => assert_empty "$output"
assert_output => assert_not_empty "$output"
assert_output --partial "$x" => assert_contains "$x" "$output"
assert_output --partial "" => assert_contains "" "$output"
assert_output --regexp 'a+[^b]' => assert_matches 'a+[^b]' "$output"
assert_line --regexp '^a+$' => assert_matches '^a+$' "$output"
assert_output -p -- --x => assert_contains --x "$output"
refute_output => assert_empty "$output"
refute_output --partial x => assert_not_contains x "$output"
assert_line --index 1 "x" => assert_same "x" "${lines[1]}"
assert_line -n 0 -p "x" => assert_contains "x" "${lines[0]}"
assert_line "x" => assert_contains $'\n'"x"$'\n' $'\n'"$output"$'\n'
refute_line --partial "x" => assert_not_contains "x" "$output"
assert_equal "$actual" "expected" => assert_same "expected" "$actual"
assert_not_equal "$actual" 1 => assert_not_same 1 "$actual"
assert_regex "$value" 'x+' => assert_matches 'x+' "$value"
assert_regex "${lines[1]}" '^x' => assert_matches '^x' "${lines[1]}"
assert_file_exist "$file" => assert_file_exists "$file"
assert_dir_not_exists x => assert_directory_not_exists x
assert_file_contains "$file" "text" => assert_file_contains "$file" "text"
assert_exist x => assert_true [ -e x ]
assert_fifo_exists "$pipe" => assert_true [ -p "$pipe" ]
assert_no_sticky_bit x => assert_false [ -k x ]
assert_file_empty "$file" => assert_false [ -s "$file" ]
assert_file_not_empty "$file" => assert_is_file_not_empty "$file"
assert_file_not_executable "$file" => assert_false [ -x "$file" ]
dir="$(temp_make)"; temp_del "$dir" => dir="$(bashunit::temp_dir)"; :
assert [ -d "$dir" ] => assert_directory_exists "$dir"
assert grep -q x file => assert_true grep -q x file
refute grep -q x file => assert_false grep -q x file
refute [ -L x ] => assert_is_not_symlink x
[ "$status" -eq 0 ] => assert_same 0 "$status"
[ $status -ne 0 ] => assert_not_same 0 "$status"
[ "${#lines[@]}" -ge 2 ] => assert_greater_or_equal_than 2 "${#lines[@]}"
[ "$(wc -l <f)" -ne 3 ] => assert_true [ "$(wc -l <f)" -ne 3 ]
[ "$a" = "b c" ] => assert_same "b c" "$a"
[ "b" == "$a" ] => assert_same "b" "$a"
[ "$a" -eq "$b" ] => assert_true [ "$a" -eq "$b" ]
[ ! "$a" != "b" ] => assert_same "b" "$a"
test -f "$file" => assert_file_exists "$file"
[ ! -d x ] => assert_directory_not_exists x
[ -z "$a" ] => assert_empty "$a"
[ -n "$a" ] => assert_not_empty "$a"
[ "$a" -nt "$b" ] => assert_true [ "$a" -nt "$b" ]
[ -x a -a -x b ] => assert_true [ -x a -a -x b ]
[[ $output == *"a b"* ]] => assert_contains "a b" "$output"
[[ "$output" != *"a"* ]] => assert_not_contains "a" "$output"
[[ "$output" == "a"* ]] => assert_string_starts_with "a" "$output"
[[ "$output" == *"$end" ]] => assert_string_ends_with "$end" "$output"
[[ "$output" == *$end ]] => [[ "$output" == *$end ]]
[[ "$output" != $pattern ]] => [[ "$output" != $pattern ]]
[[ $output == "$x"$y ]] => [[ $output == "$x"$y ]]
[[ $output == {a,b} ]] => [[ $output == {a,b} ]]
[[ a* == "$output" ]] => [[ a* == "$output" ]]
[[ status -eq 0 ]] => [[ status -eq 0 ]]
[[ $x"b" == ab ]] => [[ $x"b" == ab ]]
[ $x = a ] => assert_same a "$x"
[ $x != a ] => assert_true [ $x != a ]
[ -n $x ] => assert_true [ -n $x ]
[ $(wc -l <f) -eq 3 ] => assert_true [ $(wc -l <f) -eq 3 ]
[ -f $dir/file ] => assert_file_exists "$dir/file"
[ ! -x "$file" ] => assert_true [ ! -x "$file" ]
[[ $output == "a" ]]; echo x => assert_same "a" "$output"; echo x
[[ "$output" == "a"*"b" ]] => [[ "$output" == "a"*"b" ]]
[[ "$output" == a?c ]] => [[ "$output" == a?c ]]
[[ "$output" =~ "a.b" ]] => assert_contains "a.b" "$output"
[[ "$output" =~ b[0-9]+ ]] => assert_matches 'b[0-9]+' "$output"
[[ "$output" =~ ^b ]] => [[ "$output" =~ ^b ]]
[[ "$output" =~ a\ b ]] => [[ "$output" =~ a\ b ]]
[[ "$output" =~ $regex ]] => [[ "$output" =~ $regex ]]
[[ "${lines[0]}" =~ ^a\ b$ ]] => assert_matches '^a b$' "${lines[0]}"
[[ -n "$a" && -n "$b" ]] => [[ -n "$a" && -n "$b" ]]
[ "$a" = b ] || return 1 => [ "$a" = b ] || return 1
EOF
}

function test_other_commands_are_converted() {
  assert_lines_are_converted <<'EOF'
if [ "$a" = b ]; then skip; fi => if [ "$a" = b ]; then bashunit::skip_if true; fi
command -v jq || skip "no jq" => command -v jq || bashunit::skip_if true "no jq"
fail "no way" => bashunit::fail "no way"
echo "assert_success" # assert_success => echo "assert_success" # assert_success
words=(run skip) => words=(run skip)
echo "# text" >&3 => echo "# text" >&2
x=$(cmd 3>&1 1>&2 2>&3) => x=$(cmd 3>&1 1>&2 2>&3)
echo x >&31 => echo x >&31
cd "$BATS_TEST_TMPDIR" => cd "$TEST_TMPDIR"
ls "$BATS_TMPDIR/x" => ls "${TMPDIR:-/tmp}/x"
run cmd "a b" => output=$(cmd "a b" 2>&1) && status=0 || status=$?
run -- cmd 2>/dev/null => output=$(cmd 2>&1) && status=0 || status=$?
A=1 run cmd <in >out => output=$(A=1 cmd <in 2>&1) && status=0 || status=$?
if true; then run cmd; fi => if true; then output=$(cmd 2>&1) && status=0 || status=$?; fi
if a; [ "$x" = 1 ]; then b; fi => if a; [ "$x" = 1 ]; then b; fi
{ [ "$x" = 1 ]; } || y=1 => { [ "$x" = 1 ]; } || y=1
if ( [ "$x" = 1 ] ); then y=1; fi => if ( [ "$x" = 1 ] ); then y=1; fi
ok() ( [ "$1" = a ] ); [ "$x" = 1 ] => ok() ( [ "$1" = a ] ); assert_same 1 "$x"
case $x in skip) y=1;; esac => case $x in skip) y=1;; esac
[ "$x" = 1 ] || assert_success => [ "$x" = 1 ] || assert_same 0 "$status"
assert_success || return 1 => assert_same 0 "$status" || return 1
EOF
}

function test_a_run_checks_its_status_and_fills_the_lines() {
  cat >"$DIR/a.bats" <<'EOF'
@test "run" {
  run -3 cmd
  [ "${lines[0]}" = x ]
  run ! cmd \
    second
  run -"$code" cmd
  run cat <<TEXT
  it's $BATS_TEST_DIRNAME
TEXT
  assert_success
}
EOF

  convert_test

  assert_contains 'function test_run() {
  output=$(cmd 2>&1) && status=0 || status=$?
  IFS=$'"'\\n'"' read -r -d '"''"' -a lines <<<"$output" || true
  assert_same 3 "$status"
  assert_same x "${lines[0]}"
  output=$(cmd \
    second 2>&1) && status=0 || status=$?
  assert_not_same 0 "$status"
  output=$(cmd 2>&1) && status=0 || status=$?
  assert_same "$code" "$status"
  { output=$(cat 2>&1) && status=0 || status=$?; } <<TEXT
  it'"'"'s $TEST_DIRNAME
TEXT
  assert_same 0 "$status"
}' "$CONVERTED"
}

# Prints the names of the tests in which a run fills $lines.
function tests_with_lines() {
  awk '/^function test_/ { name = $2 } /-a lines/ { print name }' "$DIR/a_test.sh" | uniq
}

function test_a_run_fills_the_lines_only_when_they_are_used() {
  cat >"$DIR/a.bats" <<'EOF'
@test "next run" {
  run a
  if x; then
    run b
  fi
  run c
  [ "$output" = 1 ]
}
@test "branch" {
  if x; then
    run a
  else
    run b
  fi
  [ "${#lines[@]}" -eq 2 ]
}
@test "loop" {
  for x in 1 2; do
    [ "$lines" != "$x" ]
    run a
  done
}
@test "other test" {
  run a
}
@test "text" {
  run a
  cat <<T
run b
T
  [ "${#lines[@]}" -eq 2 ]
}
@test "index" { run a; assert_line --partial --index 0 "x"; }
own() { local lines=$1; echo "$lines"; }
EOF
  convert_test

  assert_same "test_branch()
test_loop()
test_text()
test_index()" "$(tests_with_lines)"

  echo 'first() { echo "${lines[0]}"; }' >>"$DIR/a.bats"
  rm "$DIR/a_test.sh"
  convert_test
  assert_same 6 "$(tests_with_lines | wc -l | tr -d ' ')"
}

function test_text_is_not_converted() {
  local text='@test "text" {
  x=$(cat <<'"'T'"'
it'"'"'s text
run foo
[ "$a" = b ]
T
  )
  y="
run foo
$(case $z in run) echo "a)" ;; esac)
"
  cat <<T
run foo
T
}'
  printf '%s\n' "$text" >"$DIR/a.bats"

  convert_test

  assert_same "function test_text() {${text#*\{}" "function ${CONVERTED##*function }"
}

function test_conditions_of_several_lines_stay() {
  local body='  if [ "$a" = 1 ] && # both
    [ "$b" = 2 ]; then
    true
  fi
  while read -r line
    [ -n "$line" ]
  do
    true
  done
  {
    [ "$a" = 1 ]
  } || b=2
  for x in 1 2; do
    [ "$x" = 1 ]
  done >/dev/null && b=3
  set +e
  [ "$a" = 1 ]
  set -e
}'
  printf '%s\n' '@test "several" {' "$body" >"$DIR/a.bats"

  convert_test

  assert_same "function test_several() {"$'\n'"$body" "function ${CONVERTED##*function }"
}

function test_hooks_tags_and_other_functions_are_converted() {
  cat >"$DIR/a.bats" <<'EOF'
# bats file_tags=unit
setup_file()
{
  echo "$BATS_FILE_TMPDIR"
}
setup() { cd "$BATS_TEST_TMPDIR"; }
teardown() {
  load 'libs/bats-support/load'
}
function teardown_file {
  true
}
is_ready() { [ -f ready ]; }
assert_ready() {
  is_ready
}

# bats test_tags=a, b
@test 'it is "ready": 50% (日本)' {
  assert_ready
}
@test "it is ready 50 日本" { is_ready; }
second_one() { #@test
  assert_ready
}
EOF

  convert_test

  assert_same '#!/usr/bin/env bash
# bashunit: errexit

# @tags unit
function set_up_before_script()
{
  FILE_TMPDIR="$(bashunit::temp_dir)"
  echo "$FILE_TMPDIR"
}
function set_up() { TEST_TMPDIR="$(bashunit::temp_dir)"; cd "$TEST_TMPDIR"; }
function tear_down_after_script() {
  true
}
is_ready() { [ -f ready ]; }
assert_ready() {
  bashunit::assert_once
  is_ready
}

# @tag a
# @tag b
function test_it_is_ready_50_日本() {
  assert_ready
}
function test_it_is_ready_50_日本_2() { is_ready; }
function test_second_one() {
  assert_ready
}' "$CONVERTED"
}

function test_functions_of_the_suite_keep_their_name() {
  cat >"$DIR/helper.bash" <<'EOF'
run() { "$@"; }
assert_success() { [ "$1" = "text" ]; }
EOF
  cat >"$DIR/a.bats" <<'EOF'
load helper
@test "own" {
  run cmd
  assert_success "text"
  assert_failure
}
EOF

  convert_test

  assert_contains '  run cmd
  assert_success "text"
  assert_not_same 0 "$status"' "$CONVERTED"
}

function test_a_helper_file_keeps_its_name_when_nothing_changes_in_it() {
  mkdir "$DIR/lib"
  echo 'one() { echo 1; }' >"$DIR/lib/plain.bash"
  echo 'two() { echo "$BATS_TEST_DIRNAME"; }' >"$DIR/lib/two.bash"
  echo 'three() { load lib/plain; }' >"$DIR/three.bash"
  cat >"$DIR/a.bats" <<'EOF'
load lib/plain
load "$BATS_TEST_DIRNAME/lib/two.bash"
load "$HELPERS/three"
@test "a" { true; }
EOF

  bash "$CONVERTER" "$DIR/a.bats" "$DIR/three.bash" >"$DIR/log"

  assert_contains 'source "$TEST_DIRNAME/lib/plain.bash"
source "$TEST_DIRNAME/lib/two.sh"
source "$HELPERS/three.sh"' "$(cat "$DIR/a_test.sh")"
  assert_same 'two() { echo "$TEST_DIRNAME"; }' "$(cat "$DIR/lib/two.sh")"
  assert_same 'three() { source "$TEST_DIRNAME/lib/plain.bash"; }' "$(cat "$DIR/three.sh")"
  assert_file_not_exists "$DIR/lib/plain.sh"
}

function test_helpers_of_source_and_of_one_line_are_converted() {
  echo 'go() { run "$@"; }' | tee "$DIR/one.bash" "$DIR/two.bash" "$DIR/three.bash" >/dev/null
  echo 'go() { status=1; case $1 in run) ;; esac; }' >"$DIR/tool.bash"
  cat >"$DIR/a.bats" <<'EOF'
source "$BATS_TEST_DIRNAME/one.bash"
. "${BATS_TEST_DIRNAME}"/tool.bash
source "$BATS_TEST_DIRNAME/libs/bats-assert/load.bash"
setup() { load two; }
if true; then load three; fi
EOF

  convert_test

  assert_same '#!/usr/bin/env bash
# bashunit: errexit

TEST_DIRNAME="$(cd "$(bashunit::current_dir)" && pwd)"
source "$TEST_DIRNAME/one.sh"
. "${TEST_DIRNAME}"/tool.bash
function set_up() { source "$TEST_DIRNAME/two.sh"; }
if true; then source "$TEST_DIRNAME/three.sh"; fi' "$CONVERTED"
  assert_file_not_exists "$DIR/tool.sh"
}

function test_a_command_of_the_test_can_read_the_temporary_folder() {
  cat >"$DIR/a.bats" <<'EOF'
@test "child" { run bash -c 'ls "$BATS_TEST_TMPDIR"'; }
EOF

  convert_test

  assert_contains 'export TEST_TMPDIR="$(bashunit::temp_dir)"' "$CONVERTED"
}

function test_the_temporary_folders_are_always_set() {
  cat >"$DIR/a.bats" <<'EOF'
load helper
LOG="$BATS_TEST_TMPDIR/log"
CACHE="$BATS_FILE_TMPDIR/cache"
@test "a" { touch "$LOG" "$CACHE" "$BATS_TEST_TMPDIR/x"; [ -e "$LOG" ]; }
@test "b" { [ ! -e "$BATS_TEST_TMPDIR/x" ]; [ -e "$CACHE" ]; [ -d "$BATS_FILE_TMPDIR" ]; own; }
EOF
  cat >"$DIR/helper.bash" <<'EOF'
setup() { OWN=1; }
setup_file() { touch "$BATS_FILE_TMPDIR/x"; }
own() { [ "$OWN" = 1 ]; [ -e "$BATS_FILE_TMPDIR/x" ]; [ "$BATS_FILE_TMPDIR/cache" = "$CACHE" ]; }
EOF

  convert_test

  assert_contains 'TEST_DIRNAME="$(cd "$(bashunit::current_dir)" && pwd)"
TEST_TMPDIR="$(bashunit::temp_dir)"
FILE_TMPDIR="$(bashunit::temp_dir)"

function set_up() {
  TEST_TMPDIR="$(bashunit::temp_dir)"
}

source "$TEST_DIRNAME/helper.sh"
# TODO(bats): bashunit runs this once per file, bats before each test; does it belong in set_up?
LOG="$TEST_TMPDIR/log"' "$CONVERTED"
  assert_same 'function set_up() { TEST_TMPDIR="$(bashunit::temp_dir)"; OWN=1; }' "$(head -1 "$DIR/helper.sh")"
  assert_contains '{ [ -d "${FILE_TMPDIR:-}" ] || FILE_TMPDIR="$(bashunit::temp_dir)"; touch "${FILE_TMPDIR:?}/x"' \
    "$(cat "$DIR/helper.sh")"
  assert_contains "2 passed" "$(run_bashunit --no-parallel "$DIR/a_test.sh" 2>&1 | strip_ansi)"
}

function test_a_helper_that_is_loaded_later_or_never_does_not_set_the_folder() {
  echo 'setup() { MODE=1; }' >"$DIR/helper.bash"
  cat >"$DIR/a.bats" <<'EOF'
[ -z "$NEVER_SET" ] || load helper
@test "a" { [ -d "$BATS_TEST_TMPDIR" ]; [ -z "$MODE" ]; }
@test "b" { load helper; setup; [ "$MODE" = 1 ]; [ -d "$BATS_TEST_TMPDIR" ]; }
EOF

  convert_test

  assert_contains 'function set_up() {
  TEST_TMPDIR="$(bashunit::temp_dir)"
}' "$CONVERTED"
  assert_contains "2 passed" "$(run_bashunit --no-parallel "$DIR/a_test.sh" 2>&1 | strip_ansi)"
}

# A setup that does not run for the tests of the file cannot set their folder.
function test_a_test_without_a_temporary_folder_fails() {
  echo 'setup() { MODE=1; }' >"$DIR/common.sh"
  cat >"$DIR/a.bats" <<'EOF'
load common.sh
@test "a" { [ -d "$BATS_TEST_TMPDIR" ]; }
EOF
  convert_test
  assert_contains '# TODO(bats): convert this file by hand, its name does not end in .bash' "$CONVERTED"
  assert_contains 'function set_up() {
  TEST_TMPDIR="$(bashunit::temp_dir)"
}' "$CONVERTED"
  assert_contains 'assert_directory_exists "${TEST_TMPDIR:?}"' "$CONVERTED"
  assert_contains "1 passed" "$(run_bashunit --no-parallel "$DIR/a_test.sh" 2>&1 | strip_ansi)"

  cat >"$DIR/a.bats" <<'EOF'
setup() (
  touch "$BATS_TEST_TMPDIR/x"
)
@test "a" { echo "x" >"$BATS_TEST_TMPDIR/y"; [ 1 = 1 ]; }
EOF
  rm "$DIR/a_test.sh"
  convert_test
  local output
  output=$(run_bashunit --no-parallel "$DIR/a_test.sh" 2>&1 | strip_ansi) || true
  assert_contains "TEST_TMPDIR: " "$output"
  assert_contains "1 failed, 1 total" "$output"
}

function test_a_helper_with_a_variable_in_its_path_is_found() {
  mkdir -p "$DIR/project/lib" "$DIR/project/test/unit" "$DIR/project/.git" "$DIR/lib"
  echo "ref: main" >"$DIR/project/.git/HEAD"
  echo 'other() { run "$@"; }' >"$DIR/lib/outside.bash"
  echo 'tool() { status=1; }' >"$DIR/project/lib/tool.bash"
  echo 'go() { run "$@"; }' >"$DIR/project/test/helper.bash"
  cat >"$DIR/project/test/unit/a.bats" <<'EOF'
load "${ROOT?}/lib/tool.bash"
source "$(dirname "$BATS_TEST_DIRNAME")/helper.bash"
load "$ROOT/lib/$NAME"
load "$ROOT/lib/outside"
load "$ROOT/lib"
load "it's ../helper"
load "$(dirname "$ROOT")/project/twice"
load ../helper
EOF
  touch "$DIR/project/test/twice.bash" "$DIR/project/test/unit/twice.bash"

  assert_same "test/helper.bash -> test/helper.sh
test/unit/a.bats -> test/unit/a_test.sh
test/unit/a_test.sh:7: the script did not find this file, name it as well
test/unit/a_test.sh:9: the script did not find this file, name it as well
test/unit/a_test.sh:11: the script did not find this file, name it as well
test/unit/a_test.sh:13: the script did not find this file, name it as well
test/unit/a_test.sh:15: the script did not find this file, name it as well
status 0" "$(cd "$DIR/project" && bash "$CONVERTER" test 2>&1; echo "status $?")"
  local converted
  converted=$(cat "$DIR/project/test/unit/a_test.sh")
  assert_contains 'source "${ROOT?}/lib/tool.bash"
source "$(dirname "$TEST_DIRNAME")/helper.sh"' "$converted"
  assert_contains 'source "$(dirname "$ROOT")/project/twice.bash"' "$converted"
}

function test_a_block_without_its_only_command_stays_valid() {
  cat >"$DIR/a.bats" <<'EOF'
setup() {
  # the libraries
  load libs/bats-support/load
  load libs/bats-assert/load
}
load_libs () {
  load libs/bats-support/load
}
function loadMore {
  if [ -d x ]; then
    load libs/bats-support/load
  else
    # comment
    load libs/bats-assert/load

    load libs/bats-file/load
  fi
  (
    load libs/bats-file/load
  )
  if
    load libs/bats-file/load
  then
    true
  fi
}
teardown() {
  load libs/bats-file/load
}

@test "a" {
  bats_require_minimum_version 1.5.0

  case x in
    x)
      temp_del x ;;
    *)
      temp_del y
      ;;
  esac
}
EOF

  convert_test

  assert_same '#!/usr/bin/env bash
# bashunit: errexit

function set_up() {
  # the libraries
  :
}
load_libs () {
  :
}
function loadMore {
  if [ -d x ]; then
    :
  else
    # comment
    :
  fi
  (
    :
  )
  if
    :
  then
    true
  fi
}
function test_a() {
  case x in
    x)
      : ;;
    *)
      :
      ;;
  esac
}' "$CONVERTED"
}

function test_names_of_the_suite_are_not_used_twice() {
  cat >"$DIR/a.bats" <<'EOF'
test_x() { :; }
setup() { :; }
assert_contains() { [[ "$1" == *"$2"* ]]; }
@test "y" {
  setup
  [[ "$output" == *a* ]]
  run -1 cmd
}
@test "x" {
  expected=1
  assert_output - <<T
text
T
  [[ "$output" =~ a(b) ]]
  echo "${BASH_REMATCH[1]}"
}
EOF

  convert_test

  assert_contains 'function test_y() {
  set_up
  [[ "$output" == *a* ]]
  output=$(cmd 2>&1) && status=0 || status=$?
  assert_same 1 "$status"
}' "$CONVERTED"
  assert_contains 'function test_x_2() {
  expected=1
  { expected_text=$(cat); } <<T
text
T
  assert_same "$expected_text" "$output"
  [[ "$output" =~ a(b) ]]' "$CONVERTED"
}

function test_what_needs_work_by_hand_is_marked() {
  cat >"$DIR/a.bats" <<'EOF'
load bats-mock/stub
mkdir -p cache
bats::on_failure() { :; }
test_data() { :; }
# bats file_tags=a
# bats file_tags=b
@test "marks" {
  run --separate-stderr cmd
  run bats_pipe a \| b
  run cmd | grep x
  assert_output --unknown "x" "y"
  assert_stderr "x"
  assert_file_contains f '^x'
  assert_success <<<"x"
  echo "$BATS_TEST_NAME"
  bats_pipe a \| b
  run --keep-empty-lines cmd
  x=$(run cmd; assert_output "$y")
  ! assert_output "x"
  assert_file_not_contains f "a.b"
  load tools.sh
  load missing
  touch "$BATS_RUN_TMPDIR/x"
  assert_output --regexp "^x"
  assert_file_empty x
}
assert_false() { ! "$@"; }
DIR=$(cd . && mktemp -d)
@test "one line" { run assert_output "x"; }
echo it's
EOF
  echo 'go() { run "$@"; }' >"$DIR/tools.sh"

  convert_test

  assert_same "6: bashunit has no version of this library
8: bashunit runs this once per file, bats before each test; does it belong in set_up?
10: bashunit has no bats::on_failure
12: bashunit runs this function as a test, give it another name
15: bashunit adds these tags to every test of the file
18: use assert_exec with --stdout and --stderr
20: write the pipe into output=\$(...)
22: a pipe hides the result of run, write it into output=\$(...)
24: compare with \"\$output\", for example with assert_same
26: bashunit has no assert_stderr
28: bats-file reads this text as a regular expression, bashunit as plain text
30: a bashunit assertion does not read the standard input
32: bashunit does not set BATS_TEST_NAME
34: bashunit has no bats_pipe
36: bashunit has no run
38: bashunit has no run
39: bashunit has no assert_output
41: a failed assertion always fails the test, use a condition
43: bats-file reads this text as a regular expression, bashunit as plain text
45: convert this file by hand, its name does not end in .bash
47: the script did not find this file, name it as well
49: bashunit does not set BATS_RUN_TMPDIR
51: assert_matches looks at each line, so ^ and $ mean its start and its end
53: the suite has its own assert_false
57: bashunit runs this once per file, bats before each test; does it belong in set_up?
59: bashunit has no run
61: the script cannot read the command that starts here" "$(sed -n 's/^.*a_test.sh:\([0-9]*: \)/\1/p' "$DIR/log")"
  assert_contains 'touch "${BATS_RUN_TMPDIR:?}/x"' "$CONVERTED"
  assert_contains '# TODO(bats): bashunit has no run
function test_one_line() { run assert_output "x"; }' "$CONVERTED"
}
