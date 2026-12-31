#!/usr/bin/env bash

# release.sh needs Bash 3.1 (`+=` for arrays).
if [[ "${BASH_VERSINFO[0]}" -eq 3 ]] && [[ "${BASH_VERSINFO[1]}" -lt 1 ]]; then
  # shellcheck disable=SC2317
  return 0 2>/dev/null || exit 0
fi

RELEASE_SCRIPT_DIR=""
FIXTURE_DIR=""

function set_up_before_script() {
  RELEASE_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

  # shellcheck source=/dev/null
  source "$RELEASE_SCRIPT_DIR/release.sh"

  # A small project, because release::sandbox::create copies the whole folder. bashunit deletes it at
  # the end of the run.
  FIXTURE_DIR=$(bashunit::temp_dir "release-fixture")
  echo '#!/usr/bin/env bash' >"$FIXTURE_DIR/bashunit"
  echo '#!/usr/bin/env bash' >"$FIXTURE_DIR/build.sh"
  echo '# Changelog' >"$FIXTURE_DIR/CHANGELOG.md"
  mkdir "$FIXTURE_DIR/.git" "$FIXTURE_DIR/.release-state"
  echo 'ref: refs/heads/main' >"$FIXTURE_DIR/.git/HEAD"
  echo 'state' >"$FIXTURE_DIR/.release-state/state.txt"
}

function test_sandbox_create_creates_temp_directory() {
  local original_dir
  original_dir=$(pwd)

  cd "$FIXTURE_DIR" || return
  release::sandbox::create 2>/dev/null

  assert_not_empty "$SANDBOX_DIR"
  assert_directory_exists "$SANDBOX_DIR"

  rm -rf "$SANDBOX_DIR"
  cd "$original_dir" || return
}

function test_sandbox_create_copies_project_files() {
  local original_dir
  original_dir=$(pwd)

  cd "$FIXTURE_DIR" || return
  release::sandbox::create 2>/dev/null

  assert_file_exists "$SANDBOX_DIR/bashunit"
  assert_file_exists "$SANDBOX_DIR/build.sh"
  assert_file_exists "$SANDBOX_DIR/CHANGELOG.md"

  rm -rf "$SANDBOX_DIR"
  cd "$original_dir" || return
}

function test_sandbox_create_excludes_git_directory() {
  local original_dir
  original_dir=$(pwd)

  cd "$FIXTURE_DIR" || return
  release::sandbox::create 2>/dev/null

  assert_directory_not_exists "$SANDBOX_DIR/.git"

  rm -rf "$SANDBOX_DIR"
  cd "$original_dir" || return
}

function test_sandbox_create_excludes_release_state() {
  local original_dir
  original_dir=$(pwd)

  cd "$FIXTURE_DIR" || return
  release::sandbox::create 2>/dev/null

  assert_directory_not_exists "$SANDBOX_DIR/.release-state"

  rm -rf "$SANDBOX_DIR"
  cd "$original_dir" || return
}

function test_sandbox_create_aborts_when_no_copy_method_produced_a_usable_copy() {
  local original_dir
  original_dir=$(pwd)

  local status=0
  local output
  output=$(
    cd "$FIXTURE_DIR" || exit 0
    # Without a way to copy, the folder stays empty.
    bashunit::mock tar false
    bashunit::mock cp false
    release::sandbox::create 2>&1
  ) || status=$?

  # Not EXIT_*: release.sh is sourced in a function here, so its `declare -r` are locals of it.
  assert_same 2 "$status"
  assert_contains "Failed to copy the project into the sandbox" "$output"
  local folder=${output#*"Creating sandbox at: "}
  folder=${folder%%$'\n'*}
  assert_matches "bashunit-release-sandbox" "$folder"
  assert_directory_not_exists "$folder"

  cd "$original_dir" || return
}

function test_sandbox_setup_git_initializes_repo() {
  if ! command -v git >/dev/null 2>&1; then
    bashunit::skip "git not available" && return
  fi

  local original_dir
  original_dir=$(pwd)

  cd "$FIXTURE_DIR" || return
  release::sandbox::create 2>/dev/null
  release::sandbox::setup_git 2>/dev/null

  assert_directory_exists "$SANDBOX_DIR/.git"

  rm -rf "$SANDBOX_DIR"
  cd "$original_dir" || return
}

function test_sandbox_setup_git_creates_initial_commit() {
  if ! command -v git >/dev/null 2>&1; then
    bashunit::skip "git not available" && return
  fi

  local original_dir
  original_dir=$(pwd)

  cd "$FIXTURE_DIR" || return
  release::sandbox::create 2>/dev/null
  release::sandbox::setup_git 2>/dev/null

  local commit_count
  commit_count=$(git -C "$SANDBOX_DIR" rev-list --count HEAD 2>/dev/null || echo "0")
  assert_equals "1" "$commit_count"

  rm -rf "$SANDBOX_DIR"
  cd "$original_dir" || return
}

function test_sandbox_mock_gh_handles_release_command() {
  release::sandbox::mock_gh 2>/dev/null

  local result
  result=$(gh release create "1.0.0" 2>&1)
  assert_contains "SANDBOX" "$result"

  unset -f gh
}

function test_sandbox_mock_gh_handles_api_command() {
  release::sandbox::mock_gh 2>/dev/null

  local result
  result=$(gh api /repos/test 2>&1)

  assert_successful_code

  unset -f gh
}

function test_sandbox_mock_gh_handles_auth_command() {
  release::sandbox::mock_gh 2>/dev/null

  gh auth status 2>/dev/null
  assert_successful_code

  unset -f gh
}

function test_sandbox_mock_git_push_prevents_actual_push() {
  if ! command -v git >/dev/null 2>&1; then
    bashunit::skip "git not available" && return
  fi

  release::sandbox::mock_git_push 2>/dev/null

  local result
  result=$(git push origin main 2>&1)
  assert_contains "SANDBOX" "$result"

  unset -f git
}

function test_sandbox_mock_git_push_allows_other_git_commands() {
  if ! command -v git >/dev/null 2>&1; then
    bashunit::skip "git not available" && return
  fi

  local temp_dir
  temp_dir=$(mktemp -d)

  (
    cd "$temp_dir" || return
    git init --quiet
    git config user.email "test@test.com"
    git config user.name "Test"
    echo "test" >file.txt
    git add file.txt

    release::sandbox::mock_git_push 2>/dev/null

    git commit -m "test" --quiet
    git status --short
  ) 2>/dev/null

  assert_successful_code
  rm -rf "$temp_dir"
  unset -f git 2>/dev/null || true
}
