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

# @data_provider provide_times
function test_the_time_of_bash_becomes_a_number() {
  local CPU_SECONDS=$1
  cpu_seconds_to_number

  assert_same "$2" "$CPU_SECONDS"
}

function provide_times() {
  bashunit::data_set 0.123 0.123
  bashunit::data_set 0,123 0.123
  bashunit::data_set 0.:00 1
  bashunit::data_set 11,:00 12
}
