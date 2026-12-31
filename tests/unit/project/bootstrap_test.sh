#!/usr/bin/env bash

function test_cd_refuses_a_folder_without_a_name() {
  local status=0 before=$PWD
  cd "" 2>/dev/null || status=$?

  assert_same 1 "$status"
  assert_same "$before" "$PWD"
}

function test_cd_still_enters_a_folder() {
  local folder
  folder="$(bashunit::temp_dir)"

  assert_same "$folder" "$(cd "$folder" && echo "$PWD")"
  assert_same "$folder" "$(cd "$folder/" && cd / && cd "$OLDPWD" && echo "${PWD%/}")"
}
