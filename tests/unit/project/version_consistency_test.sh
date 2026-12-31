#!/usr/bin/env bash

# The version stands in several files, and `release.sh` changes all of them. They can still
# differ after a release that stopped, an edit by hand or a merge, and nothing else notices it:
# action.yml and install.sh install an old version, package.json has a wrong one on npm, and the
# docs name an old tag.

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
  EXPECTED=$("$GREP" -oE 'BASHUNIT_VERSION="[0-9]+\.[0-9]+\.[0-9]+"' "$ROOT_DIR/bashunit" |
    head -1 | "$GREP" -oE '[0-9]+\.[0-9]+\.[0-9]+')
}

# Without a version, the other tests would compare two empty texts.
function test_the_entrypoint_version_was_actually_found() {
  assert_matches "^[0-9]+\.[0-9]+\.[0-9]+$" "$EXPECTED"
}

function test_the_action_pins_the_current_version() {
  local pinned
  pinned=$("$GREP" -oE "default: '[0-9]+\.[0-9]+\.[0-9]+'" "$ROOT_DIR/action.yml" |
    head -1 | "$GREP" -oE '[0-9]+\.[0-9]+\.[0-9]+')

  assert_same "$EXPECTED" "$pinned"
}

function test_the_installer_pins_the_current_version() {
  local pinned
  pinned=$("$GREP" -oE 'LATEST_BASHUNIT_VERSION="[0-9]+\.[0-9]+\.[0-9]+"' "$ROOT_DIR/install.sh" |
    head -1 | "$GREP" -oE '[0-9]+\.[0-9]+\.[0-9]+')

  assert_same "$EXPECTED" "$pinned"
}

function test_the_docs_name_the_tag_of_the_current_major_version() {
  local tags
  tags=$("$GREP" -oE 'TypedDevs/bashunit@v[0-9]+' "$ROOT_DIR/docs/installation.md" | sort -u)

  assert_same "TypedDevs/bashunit@v${EXPECTED%%.*}" "$tags"
}

function test_the_npm_package_declares_the_current_version() {
  local declared
  declared=$("$GREP" -oE '"version": "[0-9]+\.[0-9]+\.[0-9]+"' "$ROOT_DIR/package.json" |
    head -1 | "$GREP" -oE '[0-9]+\.[0-9]+\.[0-9]+')

  assert_same "$EXPECTED" "$declared"
}
