#!/usr/bin/env bash

# release.sh requires Bash 3.1+ (uses += array syntax)
# Skip this entire test file on Bash 3.0
if [[ "${BASH_VERSINFO[0]}" -eq 3 ]] && [[ "${BASH_VERSINFO[1]}" -lt 1 ]]; then
  # shellcheck disable=SC2317
  return 0 2>/dev/null || exit 0
fi

RELEASE_SCRIPT_DIR=""

function set_up_before_script() {
  RELEASE_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

  # Source release.sh to get access to functions
  # shellcheck source=/dev/null
  source "$RELEASE_SCRIPT_DIR/release.sh"
}

function test_release_preflight_uses_repository_api_when_homepage_is_unavailable() {
  bashunit::mock curl 28
  bashunit::mock gh true
  bashunit::spy gh

  local status=0
  release::preflight::check_network || status=$?

  assert_equals 0 "$status"
  assert_have_been_called_with gh api "repos/${GITHUB_REPO_PATH}"
}

function test_release_preflight_rejects_unavailable_repository_api() {
  bashunit::mock curl true
  bashunit::mock gh false

  local status=0
  local output
  output=$(release::preflight::check_network 2>&1) || status=$?

  assert_equals 1 "$status"
  assert_contains "Cannot access GitHub API for ${GITHUB_REPO_PATH}" "$output"
}

##########################
# release::validate_semver tests
##########################

function test_validate_semver_accepts_valid_version() {
  # Should not exit (no output means success)
  local result
  result=$(release::validate_semver "0.30.0" 2>&1) || true
  assert_empty "$result"
}

function test_validate_semver_accepts_major_version() {
  local result
  result=$(release::validate_semver "1.0.0" 2>&1) || true
  assert_empty "$result"
}

function test_validate_semver_accepts_large_numbers() {
  local result
  result=$(release::validate_semver "10.20.30" 2>&1) || true
  assert_empty "$result"
}

function test_validate_semver_rejects_two_part_version() {
  local result
  result=$(release::validate_semver "0.30" 2>&1) || true
  assert_contains "Invalid version format" "$result"
}

function test_validate_semver_rejects_v_prefix() {
  local result
  result=$(release::validate_semver "v0.30.0" 2>&1) || true
  assert_contains "Invalid version format" "$result"
}

function test_validate_semver_rejects_prerelease_suffix() {
  local result
  result=$(release::validate_semver "0.30.0-beta" 2>&1) || true
  assert_contains "Invalid version format" "$result"
}

function test_validate_semver_rejects_empty_string() {
  local result
  result=$(release::validate_semver "" 2>&1) || true
  assert_contains "Invalid version format" "$result"
}

function test_validate_semver_rejects_text() {
  local result
  result=$(release::validate_semver "latest" 2>&1) || true
  assert_contains "Invalid version format" "$result"
}

##########################
# release::increment_minor tests
##########################

function test_increment_minor_bumps_minor_version() {
  assert_equals "0.34.0" "$(release::increment_minor "0.33.0")"
}

function test_increment_minor_resets_patch_to_zero() {
  assert_equals "1.3.0" "$(release::increment_minor "1.2.5")"
}

function test_increment_minor_handles_zero_minor() {
  assert_equals "2.1.0" "$(release::increment_minor "2.0.0")"
}

function test_increment_minor_handles_large_numbers() {
  assert_equals "10.21.0" "$(release::increment_minor "10.20.30")"
}

##########################
# release::version_gt tests
##########################

function test_version_gt_returns_true_when_patch_greater() {
  release::version_gt "0.29.1" "0.29.0"
  assert_successful_code
}

function test_version_gt_returns_true_when_minor_greater() {
  release::version_gt "0.30.0" "0.29.0"
  assert_successful_code
}

function test_version_gt_returns_true_when_major_greater() {
  release::version_gt "1.0.0" "0.99.99"
  assert_successful_code
}

function test_version_gt_returns_false_when_equal() {
  assert_unsuccessful_code "$(release::version_gt "0.29.0" "0.29.0")"
}

function test_version_gt_returns_false_when_less() {
  assert_unsuccessful_code "$(release::version_gt "0.28.0" "0.29.0")"
}

function test_version_gt_returns_false_when_patch_less() {
  assert_unsuccessful_code "$(release::version_gt "0.29.0" "0.29.1")"
}

function test_version_gt_handles_large_numbers() {
  release::version_gt "10.20.31" "10.20.30"
  assert_successful_code
}

# Data provider for version comparison
# @data_provider provider_release::version_gt_true
function test_version_gt_with_provider_returns_true() {
  local v1="$1"
  local v2="$2"
  release::version_gt "$v1" "$v2"
  assert_successful_code
}

function provider_release::version_gt_true() {
  bashunit::data_set "0.30.0" "0.29.0"
  bashunit::data_set "1.0.0" "0.99.99"
  bashunit::data_set "0.29.1" "0.29.0"
  bashunit::data_set "2.0.0" "1.99.99"
}

# @data_provider provider_release::version_gt_false
function test_version_gt_with_provider_returns_false() {
  local v1="$1"
  local v2="$2"
  assert_unsuccessful_code "$(release::version_gt "$v1" "$v2")"
}

function provider_release::version_gt_false() {
  bashunit::data_set "0.29.0" "0.29.0"
  bashunit::data_set "0.28.0" "0.29.0"
  bashunit::data_set "0.29.0" "0.30.0"
  bashunit::data_set "0.99.99" "1.0.0"
}

##########################
# Version of shfmt
##########################

function _check_shfmt_version() { # $1 = what `shfmt --version` prints
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/.github/workflows"
  echo '  go install mvdan.cc/sh/v3/cmd/shfmt@v3.13.1' >"$dir/.github/workflows/build.yml"
  bashunit::mock shfmt <<<"$1"
  (cd "$dir" && release::preflight::check_shfmt_version 2>&1)
}

# Go prints the version with a "v", Homebrew without it.
function test_preflight_accepts_the_shfmt_that_builds_the_file_for_npm() {
  assert_empty "$(_check_shfmt_version v3.13.1)"
  assert_empty "$(_check_shfmt_version 3.13.1)"
}

function test_preflight_rejects_another_shfmt_than_the_one_for_npm() {
  local output exit_code=0
  output=$(_check_shfmt_version 3.15.0) || exit_code=$?

  assert_same 1 "$exit_code"
  assert_contains "shfmt is 3.15.0, but CI builds the file for npm with 3.13.1" "$output"
}

function test_the_workflow_that_builds_for_npm_names_its_shfmt() {
  assert_matches '^[0-9]+\.[0-9]+\.[0-9]+$' "$(release::pinned_shfmt_version)"
}

function test_release_preflight_refuses_a_git_state_that_it_cannot_read() {
  bashunit::mock git 128

  local status=0 output
  output=$(release::preflight::check_git_clean 2>&1) || status=$?

  assert_same 1 "$status"
  assert_contains "Cannot read the state of the git working directory" "$output"
}
