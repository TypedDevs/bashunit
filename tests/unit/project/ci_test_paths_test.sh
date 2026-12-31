#!/usr/bin/env bash

# Each test path in the workflows has to exist and to have tests. A pattern without a match does
# not fail in CI: the job runs something else, or nothing.

WORKFLOW=""
ROOT_DIR=""

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
  WORKFLOW="$ROOT_DIR/.github/workflows/tests.yml"
}

# Without the file, the other tests would have nothing to check.
function test_the_workflow_being_checked_exists() {
  assert_file_exists "$WORKFLOW"
}

# Each configured test_path, one per line, quotes stripped.
function ci_test_paths() {
  grep -oE 'test_path: "[^"]+"' "$WORKFLOW" | sed 's/test_path: "//; s/"$//'
}

# The checks below collect what does not exist, so they pass when nobody finds a path. The number
# of paths shows that the search still works.
function test_the_extractors_still_find_the_paths_they_parse() {
  assert_greater_than 8 "$(cd "$ROOT_DIR" && ci_test_paths | wc -l)"
  assert_greater_than 1 "$(cd "$ROOT_DIR" && ci_referenced_test_paths | wc -l)"
}


function test_every_ci_test_path_resolves_to_at_least_one_test_file() {
  local unresolved=""
  local line
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    # Drop flags and their values: what remains is the path or glob CI runs.
    local rest="$line"
    case "$rest" in
    --shard*)
      # Drops the flag and then its value.
      rest="${rest#--shard }"
      rest="${rest#* }"
      ;;
    esac

    local found=0
    local token
    for token in $rest; do
      # Unquoted on purpose: these are globs and must expand here.
      local match
      for match in $token; do
        if [ -e "$match" ]; then
          found=1
          break
        fi
      done
      [ "$found" -eq 1 ] && break
    done

    if [ "$found" -eq 0 ]; then
      unresolved="$unresolved$line
"
    fi
  done <<EOF
$(cd "$ROOT_DIR" && ci_test_paths)
EOF

  assert_empty "$unresolved"
}

# Not only `test_path:` in tests.yml: a step of any workflow can name a path.
function ci_referenced_test_paths() {
  # Without comments, and only where a path can start: test-action.yml writes a file
  # `sample_tests/pass_test.sh`. The grep of BusyBox does not know --include, so the files are
  # named by a pattern.
  "$GREP" -hv '^[[:space:]]*#' "$ROOT_DIR"/.github/workflows/*.yml 2>/dev/null |
    "$GREP" -oE '(^|[[:space:]"'"'"'=])tests/[A-Za-z0-9_*/.-]+' |
    sed 's/^[^t]//' | LC_ALL=C sort -u
}

function test_every_tests_path_named_by_any_workflow_resolves() {
  local unresolved=""
  local token
  while IFS= read -r token; do
    [ -z "$token" ] && continue
    case "$token" in
    */) continue ;;
    esac

    local found=0
    local match
    for match in $token; do
      if [ -e "$match" ]; then
        found=1
        break
      fi
    done

    if [ "$found" -eq 0 ]; then
      unresolved="$unresolved$token
"
    fi
  done <<EOF
$(cd "$ROOT_DIR" && ci_referenced_test_paths | "$GREP" -v '^tests/$')
EOF

  assert_empty "$unresolved"
}
