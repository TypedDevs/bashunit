#!/usr/bin/env bash
# shellcheck disable=SC2317

set -euo pipefail

BASHUNIT_PATH="$PWD/bashunit"

function set_up() {
  TMP_DIR=$(mktemp -d)
}

function tear_down() {
  rm -rf "$TMP_DIR"
}

function test_bashunit_init_creates_structure() {
  pushd "$TMP_DIR" >/dev/null
  "$BASHUNIT_PATH" init >"$TMP_DIR/init.log"
  assert_file_exists "tests/example_test.sh"
  assert_file_exists "tests/bootstrap.sh"
  popd >/dev/null
}

function test_bashunit_init_custom_directory() {
  pushd "$TMP_DIR" >/dev/null
  "$BASHUNIT_PATH" init custom >"$TMP_DIR/init.log"
  assert_file_exists "custom/example_test.sh"
  assert_file_exists "custom/bootstrap.sh"
  popd >/dev/null
}

function test_bashunit_init_creates_github_workflow() {
  pushd "$TMP_DIR" >/dev/null
  "$BASHUNIT_PATH" init >"$TMP_DIR/init.log"
  assert_file_exists ".github/workflows/tests.yml"
  # A project that starts with 1.2.0 has to get v1, and not the v0 of today.
  assert_file_contains ".github/workflows/tests.yml" "TypedDevs/bashunit@v${BASHUNIT_VERSION%%.*}"
  popd >/dev/null
}

function test_bashunit_init_says_how_to_run_the_tests() {
  local directory
  for directory in tests "my tests"; do
    pushd "$TMP_DIR" >/dev/null
    local output
    output="$("$BASHUNIT_PATH" init "$directory")"
    popd >/dev/null

    assert_contains "> bashunit initialized in $directory"$'\n'"> Run the tests: " "$output"
    assert_contains "1 passed, 1 total" "$(cd "$TMP_DIR" && NO_COLOR=1 eval "${output##*"> Run the tests: "}" 2>&1)"
  done
}

# A shell looks for a name without a slash in the PATH.
function test_the_command_to_run_works_after_bash_bashunit() {
  local output
  printf 'function test_red() { assert_same 1 2; }\n' >"$TMP_DIR/red_test.sh"
  cp "$BASHUNIT_PATH" "$TMP_DIR/bashunit"
  ln -s "${BASHUNIT_PATH%/*}/src" "$TMP_DIR/src"

  output="$(cd "$TMP_DIR" && bash bashunit init)"
  assert_contains "> Run the tests: ./bashunit" "$output"

  output="$(cd "$TMP_DIR" && NO_COLOR=1 bash bashunit --skip-env-file red_test.sh)" || true
  assert_contains "Rerun: ./bashunit test --id red_test.sh::test_red" "$output"
}

function test_bashunit_init_starts_a_new_line_in_the_env_file() {
  local file="$TMP_DIR/.env"
  printf 'APP_MODE=dev' >"$file"

  (cd "$TMP_DIR" && "$BASHUNIT_PATH" init) >/dev/null

  assert_same 2 "$(grep -c '^[A-Z_]*=[^=]*$' "$file")"
}

function test_bashunit_init_does_not_overwrite_existing_workflow() {
  pushd "$TMP_DIR" >/dev/null
  mkdir -p ".github/workflows"
  echo "custom-workflow" >".github/workflows/tests.yml"
  "$BASHUNIT_PATH" init >"$TMP_DIR/init.log"
  assert_file_contains ".github/workflows/tests.yml" "custom-workflow"
  popd >/dev/null
}

function test_bashunit_init_updates_env() {
  bashunit::skip "flaky" && return

  pushd "$TMP_DIR" >/dev/null
  echo "BASHUNIT_BOOTSTRAP=old/bootstrap.sh" >.env
  "$BASHUNIT_PATH" init custom >"$TMP_DIR/init.log"
  assert_file_exists "custom/example_test.sh"
  assert_file_exists "custom/bootstrap.sh"
  assert_file_contains .env "#BASHUNIT_BOOTSTRAP=old/bootstrap.sh"
  assert_file_contains .env 'BASHUNIT_BOOTSTRAP="custom/bootstrap.sh"'
  popd >/dev/null
}

# `.env` is loaded as shell code, so a path with a space needs quotes there.
function test_bashunit_init_with_a_space_in_the_directory_runs_afterwards() {
  pushd "$TMP_DIR" >/dev/null
  "$BASHUNIT_PATH" init "my tests" >/dev/null

  local output
  output="$($BASHUNIT_PATH --no-color 2>&1)"
  popd >/dev/null

  assert_not_contains "No such file or directory" "$output"
  assert_contains "1 passed" "$output"
}

# `bashunit init` can run more than once.
function test_bashunit_init_does_not_duplicate_the_bootstrap_setting() {
  pushd "$TMP_DIR" >/dev/null
  "$BASHUNIT_PATH" init >"$TMP_DIR/init.log"
  "$BASHUNIT_PATH" init >>"$TMP_DIR/init.log"
  "$BASHUNIT_PATH" init >>"$TMP_DIR/init.log"

  local active commented
  active=$("$GREP" -c '^BASHUNIT_BOOTSTRAP=' .env || true)
  commented=$("$GREP" -c '^#BASHUNIT_BOOTSTRAP=' .env || true)
  popd >/dev/null

  assert_same 1 "$active"
  assert_same 0 "$commented"
}

function test_bashunit_init_keeps_the_rest_of_an_existing_env_file() {
  pushd "$TMP_DIR" >/dev/null
  printf '%s\n' 'MY_SECRET=keepme' >.env
  "$BASHUNIT_PATH" init >"$TMP_DIR/init.log"
  popd >/dev/null

  assert_file_contains "$TMP_DIR/.env" "MY_SECRET=keepme"
}

function test_bashunit_init_reports_the_env_file_it_writes() {
  pushd "$TMP_DIR" >/dev/null
  "$BASHUNIT_PATH" init >"$TMP_DIR/init.log"
  popd >/dev/null

  assert_file_contains "$TMP_DIR/init.log" ".env"
}

# The bootstrap file is optional, but a broken one must not end in a green run without tests.
function test_a_bootstrap_with_a_syntax_error_fails_the_run() {
  pushd "$TMP_DIR" >/dev/null
  printf 'function broken( {\n' >boot.sh
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  local output
  output=$(BASHUNIT_BOOTSTRAP=boot.sh "$BASHUNIT_PATH" --no-parallel t_test.sh 2>&1) || ec=$?
  popd >/dev/null

  assert_general_error "" "" "$ec"
  assert_contains "bootstrap" "$output"
}

function test_a_bootstrap_that_exits_non_zero_says_so() {
  pushd "$TMP_DIR" >/dev/null
  printf 'exit 3\n' >boot.sh
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  local output
  output=$(BASHUNIT_BOOTSTRAP=boot.sh "$BASHUNIT_PATH" --no-parallel t_test.sh 2>&1) || ec=$?
  popd >/dev/null

  assert_not_same 0 "$ec"
  assert_contains "bootstrap" "$output"
}

function test_an_absent_bootstrap_is_still_ignored() {
  pushd "$TMP_DIR" >/dev/null
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  local output
  output=$(BASHUNIT_BOOTSTRAP=tests/bootstrap.sh "$BASHUNIT_PATH" --no-parallel t_test.sh 2>&1) || ec=$?
  popd >/dev/null

  assert_same 0 "$ec"
  assert_not_contains "bootstrap" "$output"
}

# The flag loads its file at another place than the setting.
function test_an_env_flag_file_with_a_syntax_error_fails_the_run() {
  pushd "$TMP_DIR" >/dev/null
  printf 'function broken( {\n' >boot.sh
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  local output
  output=$("$BASHUNIT_PATH" --no-parallel --env boot.sh t_test.sh 2>&1) || ec=$?
  popd >/dev/null

  assert_general_error "" "" "$ec"
  assert_contains "bootstrap" "$output"
}

function test_an_env_flag_file_that_exits_says_so() {
  pushd "$TMP_DIR" >/dev/null
  printf 'exit 3\n' >boot.sh
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  local output
  output=$("$BASHUNIT_PATH" --no-parallel --env boot.sh t_test.sh 2>&1) || ec=$?
  popd >/dev/null

  assert_not_same 0 "$ec"
  assert_contains "bootstrap" "$output"
}

# `--env` takes "file arg1 arg2", so it splits its value at the first space. The message has to
# say so, because the user sees a path that they did not type.
function test_an_env_path_with_a_space_explains_the_split() {
  pushd "$TMP_DIR" >/dev/null
  printf 'BASHUNIT_SHOW_HEADER=false\n' >"my boot.sh"
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  local output
  output=$("$BASHUNIT_PATH" --no-parallel --env "my boot.sh" t_test.sh 2>&1) || ec=$?
  popd >/dev/null

  assert_general_error "" "" "$ec"
  assert_contains "space" "$output"
  assert_contains "BASHUNIT_BOOTSTRAP" "$output"
}

function test_the_bootstrap_env_var_accepts_a_path_with_a_space() {
  pushd "$TMP_DIR" >/dev/null
  printf 'BASHUNIT_SHOW_HEADER=false\n' >"my boot.sh"
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  local output
  output=$(BASHUNIT_BOOTSTRAP="my boot.sh" "$BASHUNIT_PATH" --no-parallel t_test.sh 2>&1) || ec=$?
  popd >/dev/null

  assert_same 0 "$ec"
  assert_contains "1 passed" "$output"
}

function test_a_missing_env_file_without_a_space_stays_terse() {
  pushd "$TMP_DIR" >/dev/null
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  local output
  output=$("$BASHUNIT_PATH" --no-parallel --env absent.sh t_test.sh 2>&1) || ec=$?
  popd >/dev/null

  assert_general_error "" "" "$ec"
  assert_contains "bootstrap file does not exist" "$output"
  assert_not_contains "BASHUNIT_BOOTSTRAP" "$output"
}

function test_env_arguments_after_the_file_still_work() {
  pushd "$TMP_DIR" >/dev/null
  printf 'BASHUNIT_BOOT_ARG="$1"\n' >boot.sh
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  local output
  output=$("$BASHUNIT_PATH" --no-parallel --env "boot.sh hello" t_test.sh 2>&1) || ec=$?
  popd >/dev/null

  assert_same 0 "$ec"
  assert_not_contains "cannot read the bootstrap file" "$output"
}

function test_a_healthy_env_flag_file_still_loads() {
  pushd "$TMP_DIR" >/dev/null
  printf 'BASHUNIT_SHOW_HEADER=false\n' >boot.sh
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  local output
  output=$("$BASHUNIT_PATH" --no-parallel --env boot.sh t_test.sh 2>&1) || ec=$?
  popd >/dev/null

  assert_same 0 "$ec"
  assert_contains "1 passed" "$output"
}

function provide_workflow_directories_with_whitespace() {
  bashunit::data_set 'my tests'
  bashunit::data_set $'my\ttests'
  bashunit::data_set $'my\t${{ github.repository }}'
  bashunit::data_set "my tests'\"; touch injected; #"
}

# @data_provider provide_workflow_directories_with_whitespace
function test_generated_workflow_runs_the_whole_directory_without_an_env_file() {
  local directory=$1 command output code=0
  (cd "$TMP_DIR" && "$BASHUNIT_PATH" init "$directory") >/dev/null
  command=$(awk '/^        run: \|$/ { getline; sub(/^          /, ""); print; exit }' \
    "$TMP_DIR/.github/workflows/tests.yml")
  assert_not_empty "$command"
  assert_file_not_contains "$TMP_DIR/.github/workflows/tests.yml" '${{'
  if [ -z "$command" ]; then
    return
  fi
  mkdir -p "$TMP_DIR/lib"
  printf '#!/usr/bin/env bash\nexec %q "$@"\n' "$BASHUNIT_PATH" >"$TMP_DIR/lib/bashunit"
  chmod +x "$TMP_DIR/lib/bashunit"
  rm "$TMP_DIR/.env"
  output=$(cd "$TMP_DIR" && bash -c "$command" 2>&1) || code=$?
  assert_same 0 "$code"
  assert_contains '1 passed' "$output"
  assert_file_not_exists "$TMP_DIR/injected"
}

function test_generated_workflow_keeps_the_existing_args_for_a_simple_directory() {
  (cd "$TMP_DIR" && "$BASHUNIT_PATH" init custom) >/dev/null
  assert_file_contains "$TMP_DIR/.github/workflows/tests.yml" '          args: custom'
  assert_file_not_contains "$TMP_DIR/.github/workflows/tests.yml" '        run: |'
}
