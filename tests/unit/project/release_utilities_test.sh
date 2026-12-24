#!/usr/bin/env bash

# release.sh requires Bash 3.1+ (uses += array syntax)
# Skip this entire test file on Bash 3.0
if [[ "${BASH_VERSINFO[0]}" -eq 3 ]] && [[ "${BASH_VERSINFO[1]}" -lt 1 ]]; then
  # shellcheck disable=SC2317
  return 0 2>/dev/null || exit 0
fi

RELEASE_SCRIPT_DIR=""
FIXTURES_DIR=""

function set_up_before_script() {
  RELEASE_SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
  FIXTURES_DIR="$(dirname "${BASH_SOURCE[0]}")/../fixtures/release"

  # Source release.sh to get access to functions
  # shellcheck source=/dev/null
  source "$RELEASE_SCRIPT_DIR/release.sh"
}

##########################
# Logging function tests
##########################

function test_log_info_outputs_blue_prefix() {
  local result
  result=$(release::log_info "Test message" 2>&1)
  assert_contains "[INFO]" "$result"
  assert_contains "Test message" "$result"
}

function test_log_success_outputs_green_prefix() {
  local result
  result=$(release::log_success "Test message" 2>&1)
  assert_contains "[OK]" "$result"
  assert_contains "Test message" "$result"
}

function test_log_warning_outputs_yellow_prefix() {
  local result
  result=$(release::log_warning "Test message" 2>&1)
  assert_contains "[WARN]" "$result"
  assert_contains "Test message" "$result"
}

function test_log_error_outputs_red_prefix() {
  local result
  result=$(release::log_error "Test message" 2>&1)
  assert_contains "[ERROR]" "$result"
  assert_contains "Test message" "$result"
}

function test_log_dry_run_outputs_dry_run_prefix() {
  local result
  result=$(release::log_dry_run "Test message" 2>&1)
  assert_contains "[DRY-RUN]" "$result"
  assert_contains "Test message" "$result"
}

function test_log_sandbox_outputs_sandbox_prefix() {
  local result
  result=$(release::log_sandbox "Test message" 2>&1)
  assert_contains "[SANDBOX]" "$result"
  assert_contains "Test message" "$result"
}

function test_log_verbose_only_outputs_when_enabled() {
  VERBOSE_MODE=false
  local result_disabled
  result_disabled=$(release::log_verbose "Test message" 2>&1)
  assert_empty "$result_disabled"

  VERBOSE_MODE=true
  local result_enabled
  result_enabled=$(release::log_verbose "Test message" 2>&1)
  assert_contains "[VERBOSE]" "$result_enabled"
  assert_contains "Test message" "$result_enabled"
  # shellcheck disable=SC2034 # Used by release::log_verbose
  VERBOSE_MODE=false
}

##########################
# Backup and rollback tests
##########################

function test_backup_init_creates_directory() {
  local temp_dir result
  temp_dir=$(mktemp -d)

  result=$(
    cd "$temp_dir" || return
    release::backup::init 2>&1
    [[ -d "$BACKUP_DIR" ]] && echo "exists"
  )

  assert_contains "exists" "$result" || true
  rm -rf "$temp_dir"
  assert_successful_code
}

function test_backup_save_file_copies_file() {
  local temp_dir
  temp_dir=$(mktemp -d)

  local result
  result=$(
    cd "$temp_dir" || return
    echo "test content" >testfile.txt
    release::backup::init
    release::backup::save_file "testfile.txt"
    cat "$BACKUP_DIR/testfile.txt"
  )

  assert_same "test content" "$result"
  rm -rf "$temp_dir"
}

function test_rollback_restore_files_restores_backup() {
  local temp_dir
  temp_dir=$(mktemp -d)

  local result
  result=$(
    cd "$temp_dir" || return
    echo "original content" >testfile.txt
    release::backup::init
    release::backup::save_file "testfile.txt"
    echo "modified content" >testfile.txt
    release::rollback::restore_files 2>/dev/null
    cat testfile.txt
  )

  assert_same "original content" "$result"
  rm -rf "$temp_dir"
}

function test_backup_save_file_preserves_subdirectory_path() {
  local temp_dir
  temp_dir=$(mktemp -d)

  local result
  result=$(
    cd "$temp_dir" || return
    mkdir -p docs
    echo "docs content" >docs/package.json
    release::backup::init
    release::backup::save_file "docs/package.json"
    cat "$BACKUP_DIR/docs/package.json"
  )

  assert_same "docs content" "$result"
  rm -rf "$temp_dir"
}

function test_rollback_restore_files_restores_nested_paths() {
  local temp_dir
  temp_dir=$(mktemp -d)

  local result
  result=$(
    cd "$temp_dir" || return
    mkdir -p docs
    echo "original docs" >docs/package.json
    echo "original root" >root.txt
    release::backup::init
    release::backup::save_file "docs/package.json"
    release::backup::save_file "root.txt"
    echo "modified docs" >docs/package.json
    echo "modified root" >root.txt
    release::rollback::restore_files 2>/dev/null
    printf '%s|%s' "$(cat docs/package.json)" "$(cat root.txt)"
  )

  assert_same "original docs|original root" "$result"
  rm -rf "$temp_dir"
}

function test_release_rollback_restores_both_lockfiles() {
  local temp_dir
  temp_dir=$(bashunit::temp_dir)
  mkdir "$temp_dir/docs"
  cp "$RELEASE_SCRIPT_DIR/package-lock.json" "$temp_dir/package-lock.json"
  cp "$RELEASE_SCRIPT_DIR/docs/package-lock.json" "$temp_dir/docs/package-lock.json"

  (
    cd "$temp_dir" || return
    release::backup::init
    release::backup::save_all
    echo 'changed root' >package-lock.json
    echo 'changed docs' >docs/package-lock.json
    release::rollback::restore_files 2>/dev/null
  )

  assert_same "$(cat "$RELEASE_SCRIPT_DIR/package-lock.json")" "$(cat "$temp_dir/package-lock.json")"
  assert_same "$(cat "$RELEASE_SCRIPT_DIR/docs/package-lock.json")" "$(cat "$temp_dir/docs/package-lock.json")"
}

function test_rollback_auto_reports_success_when_files_are_restored() {
  local temp_dir
  temp_dir=$(mktemp -d)

  local output
  output=$(
    cd "$temp_dir" || return
    echo "original content" >testfile.txt
    release::backup::init
    release::backup::save_file "testfile.txt"
    echo "modified content" >testfile.txt
    release::rollback::auto 2>&1
  )

  assert_contains "Rollback complete" "$output"
  assert_not_contains "Rollback FAILED" "$output"
  rm -rf "$temp_dir"
}

function test_rollback_auto_reports_failure_when_files_cannot_be_restored() {
  local temp_dir
  temp_dir=$(mktemp -d)

  local output
  output=$(
    cd "$temp_dir" || return
    BACKUP_DIR=""
    release::rollback::auto 2>&1
  )

  assert_contains "Rollback FAILED" "$output"
  assert_not_contains "Rollback complete" "$output"
  rm -rf "$temp_dir"
}

##########################
# Pre-flight check tests
##########################

function test_preflight_check_required_files_passes_when_all_exist() {
  # Run in the project root where all files exist
  local result
  result=$(cd "$RELEASE_SCRIPT_DIR" && release::preflight::check_required_files 2>&1)
  assert_successful_code
}

function test_preflight_check_required_files_fails_when_file_missing() {
  local temp_dir
  temp_dir=$(mktemp -d)

  local result
  result=$(cd "$temp_dir" && release::preflight::check_required_files 2>&1) || true

  assert_contains "Required files missing" "$result"
  rm -rf "$temp_dir"
}

function test_preflight_check_changelog_unreleased_passes_with_content() {
  local result
  result=$(cd "$FIXTURES_DIR" && release::preflight::check_changelog_unreleased 2>&1)
  assert_successful_code
}

function test_preflight_check_changelog_unreleased_fails_when_missing() {
  local temp_dir
  temp_dir=$(mktemp -d)
  echo "# Changelog" >"$temp_dir/CHANGELOG.md"

  local result
  result=$(cd "$temp_dir" && release::preflight::check_changelog_unreleased 2>&1) || true

  assert_contains "missing '## Unreleased' section" "$result"
  rm -rf "$temp_dir"
}

##########################
# Force mode tests
##########################

function test_confirm_action_auto_confirms_in_force_mode() {
  FORCE_MODE=true
  local result
  result=$(release::confirm_action "Test prompt" 2>&1)
  local exit_code=$?
  FORCE_MODE=false
  assert_same 0 "$exit_code"
}

##########################
# JSON output tests
##########################

function test_json_summary_generates_valid_json() {
  VERSION="0.31.0"
  CURRENT_VERSION="0.30.0"
  SANDBOX_MODE=false
  DRY_RUN=false
  FORCE_MODE=false
  COMPLETED_STEPS=("step1" "step2")

  local result
  result=$(release::json::summary "success")

  assert_contains '"status": "success"' "$result"
  assert_contains '"version": "0.31.0"' "$result"
  assert_contains '"current_version": "0.30.0"' "$result"
  assert_contains '"completed_steps": ["step1","step2"]' "$result"
}

function test_json_summary_handles_empty_steps() {
  # shellcheck disable=SC2034 # Variables used by release::json::summary
  VERSION="0.31.0"
  # shellcheck disable=SC2034
  CURRENT_VERSION="0.30.0"
  # shellcheck disable=SC2034
  SANDBOX_MODE=false
  # shellcheck disable=SC2034
  DRY_RUN=false
  # shellcheck disable=SC2034
  FORCE_MODE=false
  COMPLETED_STEPS=()

  local result
  result=$(release::json::summary "success")

  assert_contains '"completed_steps": []' "$result"
}

##########################
# State tracking tests
##########################

function test_state_record_step_adds_to_completed_steps() {
  COMPLETED_STEPS=()
  # shellcheck disable=SC2034 # Used by release::state::record_step
  VERBOSE_MODE=false

  release::state::record_step "test_step"

  assert_same "test_step" "${COMPLETED_STEPS[0]}"
}

##########################
# Error with suggestion tests
##########################

function test_error_with_suggestion_shows_both_messages() {
  local result
  result=$(release::error_with_suggestion "Test error" "Test suggestion" 2>&1)

  assert_contains "Test error" "$result"
  assert_contains "Suggestion:" "$result"
  assert_contains "Test suggestion" "$result"
}

##########################
# Get current version test
##########################

function test_get_current_version_extracts_from_bashunit() {
  local temp_dir
  temp_dir=$(mktemp -d)

  cp "$FIXTURES_DIR/mock_bashunit" "$temp_dir/bashunit"

  local result
  result=$(cd "$temp_dir" && release::get_current_version)

  assert_equals "0.29.0" "$result"

  rm -rf "$temp_dir"
}

##########################
# Build project test
##########################

function test_build_project_dry_run_does_not_execute() {
  DRY_RUN=true
  local result
  result=$(release::build_project 2>&1)
  # shellcheck disable=SC2034 # Used by release:: functions
  DRY_RUN=false

  assert_contains "DRY-RUN" "$result"
  assert_contains "Would run: ./build.sh --verify bin" "$result"
}

# @data_provider provider_release_build_exit_codes
function test_build_project_verifies_artifact_and_preserves_exit_code() {
  local expected_code=$1
  local temp_dir actual_code
  temp_dir=$(bashunit::temp_dir)
  cat >"$temp_dir/build.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >build-args
exit "${RELEASE_TEST_BUILD_EXIT_CODE:-0}"
EOF
  chmod +x "$temp_dir/build.sh"

  if (
    cd "$temp_dir" || return 1
    export RELEASE_TEST_BUILD_EXIT_CODE="$expected_code"
    release::build_project >/dev/null 2>&1
  ); then
    actual_code=0
  else
    actual_code=$?
  fi

  assert_same "$expected_code" "$actual_code"
  assert_same $'--verify\nbin' "$(cat "$temp_dir/build-args")"
}

function provider_release_build_exit_codes() {
  printf '%s\n' 0 1 7
}

##########################
# Major tag test
##########################

function test_major_tag_returns_v_prefixed_major_for_zero() {
  assert_same "v0" "$(release::major_tag "0.38.0")"
}

function test_major_tag_returns_v_prefixed_major_for_one() {
  assert_same "v1" "$(release::major_tag "1.2.3")"
}

##########################
# create_tags tests
##########################

# Builds a throwaway git repo with one commit and returns its path.
# tag.gpgsign is left false so the test needs no GPG key, while still
# exercising the annotated/-m behavior that keeps tagging gpgsign-safe.
function _create_tags_setup_repo() {
  local repo
  repo="$(mktemp -d)"
  (
    cd "$repo" || exit 1
    git init -q
    git config user.email "test@bashunit.dev"
    git config user.name "bashunit test"
    git config commit.gpgsign false
    git config tag.gpgsign false
    # A commit starts it as well, and then it works beside the test.
    git config maintenance.auto false
    git config gc.auto 0
    git commit -q --allow-empty -m "initial"
  )
  echo "$repo"
}

function test_create_tags_creates_an_annotated_version_tag() {
  local repo origin
  repo="$(_create_tags_setup_repo)"
  origin="$(pwd)"

  cd "$repo" || return 1
  release::create_tags "0.40.0" >/dev/null
  # An annotated tag is a tag object; a lightweight tag resolves to a commit.
  assert_same "tag" "$(git cat-file -t 0.40.0)"
  assert_contains "0.40.0" "$(git tag -l --format='%(contents)' 0.40.0)"

  cd "$origin" || return 1
  rm -rf "$repo"
}

function test_create_tags_moves_major_tag_to_release_commit() {
  local repo origin
  repo="$(_create_tags_setup_repo)"
  origin="$(pwd)"

  cd "$repo" || return 1
  release::create_tags "0.40.0" >/dev/null
  assert_same "tag" "$(git cat-file -t v0)"
  # v0 must point at the release commit, not the version tag object.
  assert_same "$(git rev-parse HEAD)" "$(git rev-parse 'v0^{commit}')"

  cd "$origin" || return 1
  rm -rf "$repo"
}

function test_create_tags_returns_major_tag_name() {
  local repo origin result
  repo="$(_create_tags_setup_repo)"
  origin="$(pwd)"

  cd "$repo" || return 1
  result="$(release::create_tags '0.40.0')"
  assert_same "v0" "$result"

  cd "$origin" || return 1
  rm -rf "$repo"
}

# Regression: when the major tag already exists, `git tag -f` prints
# "Updated tag 'v0' (was ...)" to stdout. That must not leak into the
# returned major tag name (it previously did, producing an invalid push
# refspec during a real release).
function test_create_tags_returns_clean_name_when_major_tag_already_exists() {
  local repo origin result
  repo="$(_create_tags_setup_repo)"
  origin="$(pwd)"

  cd "$repo" || return 1
  git tag v0 # pre-existing major tag -> -f takes the update path
  result="$(release::create_tags '0.40.0')"
  assert_same "v0" "$result" # exactly "v0", no "Updated tag ..." noise

  cd "$origin" || return 1
  rm -rf "$repo"
}

##########################
# update_latest_branch tests
##########################

# A repository with the release 0.40.0 and two remotes in $1 that have a branch latest.
# $1 is no bashunit::temp_dir: that has the name of the test, too long for git on Windows.
function _latest_setup_repo() {
  local repo
  repo="$(_create_tags_setup_repo)"
  (
    cd "$repo" || exit 1
    git branch -M main
    git branch latest
    git clone -q --bare . "$1/origin.git"
    git clone -q --bare . "$1/fork.git"
    git remote add origin "$1/origin.git"
    git remote add fork "$1/fork.git"
    git fetch -q --all
    git commit -q --allow-empty -m "release: 0.40.0"
    git tag 0.40.0
  ) >/dev/null 2>&1
  echo "$repo"
}

# Behind a fetch, git starts it in the background, and it deletes a worktree that is not
# complete yet.
function test_update_latest_branch_starts_no_clean_up_in_front_of_the_worktree() {
  local dir repo output
  dir="$(mktemp -d)"
  repo="$(_latest_setup_repo "$dir")"
  git -C "$repo" config maintenance.auto true

  output=$(cd "$repo" && GIT_TRACE=1 FORCE_MODE=true release::update_latest_branch 0.40.0 2>&1) || true

  assert_contains "git worktree add" "$output"
  assert_not_contains "--auto" "${output%%git worktree add*}"
  rm -rf "$repo" "$dir"
}

function test_update_latest_branch_when_a_fork_has_this_branch_too() {
  local dir repo output
  dir="$(mktemp -d)"
  repo="$(_latest_setup_repo "$dir")"
  git -C "$repo" branch -q -D latest

  output=$(cd "$repo" && FORCE_MODE=true release::update_latest_branch 0.40.0 2>&1) || true

  assert_contains "Updated 'latest' branch" "$output"
  assert_same "$(git -C "$repo" rev-parse 0.40.0)" "$(git -C "$dir/origin.git" rev-parse latest)"
  assert_same "main" "$(git -C "$repo" rev-parse --abbrev-ref HEAD)"
  rm -rf "$repo" "$dir"
}

function test_update_latest_branch_keeps_what_only_the_remote_branch_has() {
  local dir repo output
  dir="$(mktemp -d)"
  repo="$(_latest_setup_repo "$dir")"
  (
    git clone -q -b latest "$dir/origin.git" "$dir/other" && cd "$dir/other" || exit 1
    echo "fixed" >docs.md && git add docs.md
    git -c user.name=other -c user.email=other@bashunit.dev -c commit.gpgsign=false commit -q -m "docs: fix"
    git push -q origin latest
  ) >/dev/null 2>&1

  output=$(cd "$repo" && FORCE_MODE=true release::update_latest_branch 0.40.0 2>&1) || true

  assert_contains "Updated 'latest' branch" "$output"
  assert_same $'docs: fix\nrelease: 0.40.0' "$(git -C "$dir/origin.git" log --format=%s -2 latest)"
  rm -rf "$repo" "$dir"
}

function test_update_latest_branch_leaves_the_branches_and_files_of_the_clone_alone() {
  local dir repo own output
  dir="$(mktemp -d)"
  repo="$(_latest_setup_repo "$dir")"
  (
    cd "$repo" || exit 1
    git checkout -q latest && git commit -q --allow-empty -m "not pushed" && git checkout -q main
    echo "not committed" >notes.md && git add notes.md
  )
  own="$(git -C "$repo" rev-parse latest)"

  output=$(cd "$repo" && FORCE_MODE=true release::update_latest_branch 0.40.0 2>&1) || true

  assert_contains "Updated 'latest' branch" "$output"
  assert_same "$(git -C "$repo" rev-parse 0.40.0)" "$(git -C "$dir/origin.git" rev-parse latest)"
  assert_same "$own" "$(git -C "$repo" rev-parse latest)"
  assert_same "A  notes.md" "$(git -C "$repo" status --porcelain)"
  assert_same 1 "$(($(git -C "$repo" worktree list | wc -l)))"
  rm -rf "$repo" "$dir"
}

function test_update_latest_branch_says_what_is_left_to_do_when_it_fails() {
  local dir repo output exit_code=0
  dir="$(mktemp -d)"
  repo="$(_latest_setup_repo "$dir")"

  output=$(cd "$repo" && FORCE_MODE=true release::update_latest_branch 0.41.0 2>&1) || exit_code=$?

  assert_same 2 "$exit_code"
  assert_contains "The branch 'latest' is still the old one" "$output"
  assert_contains "git push origin HEAD:refs/heads/latest" "$output"
  assert_same "main" "$(git -C "$repo" rev-parse --abbrev-ref HEAD)"
  rm -rf "$repo" "$dir"
}
