#!/usr/bin/env bash

# `--list` / `--dry-run`: report which tests a run would execute, without
# executing any of them.
#
# load_test_files calls this after every selection step and before any hook, so the only
# side effect is that the test files are sourced. The order comes from
# runner::order_functions_for_script, as in a run.

# JSON items are buffered because the document wraps them; text is streamed.
_BASHUNIT_LIST_JSON_ITEMS=""
_BASHUNIT_LIST_COUNT=0

_BASHUNIT_LIST_INCOMPLETE=false

# Arguments: $1 - a test file that cannot be loaded, $2 - the error
function bashunit::runner::list_load_failure() {
  _BASHUNIT_LIST_INCOMPLETE=true
  printf "%sError: cannot load '%s'%s\n%s\n" \
    "$_BASHUNIT_COLOR_FAILED" "$1" "$_BASHUNIT_COLOR_DEFAULT" "$2" >&2
}

##
# Emits one file's selected test functions in run order.
# Arguments: $1 script path, $2 space-separated test function names
##
function bashunit::runner::list_functions() {
  local script="$1"
  local fns="$2"
  local IFS=$' \t\n'

  bashunit::runner::order_functions_for_script "$script" "$fns"

  # The scan for the map below collects the names in _BASHUNIT_SEEN_TAGS. No test ids,
  # so the output can go into another command.
  if bashunit::env::is_list_tags_enabled; then
    bashunit::helper::build_tags_map "$script"
    return 0
  fi

  local wants_json=false
  if [ "$BASHUNIT_LIST_FORMAT" = "json" ]; then
    wants_json=true
    # Tags are only needed for the JSON columns; building the map per file is
    # one awk scan, so skip it entirely for text output.
    bashunit::helper::build_tags_map "$script"
  fi

  local fn
  for fn in $_BASHUNIT_RUNNER_ORDERED_FNS_OUT; do
    [ -z "$fn" ] && continue
    _BASHUNIT_LIST_COUNT=$((_BASHUNIT_LIST_COUNT + 1))

    bashunit::helper::test_id_to_slot "$script" "$fn"
    local test_id=$_BASHUNIT_HELPER_TEST_ID_OUT
    if [ "$wants_json" = false ]; then
      printf '%s\n' "$test_id"
      continue
    fi

    local name line tags tags_json tag
    name=$(bashunit::helper::normalize_test_function_name "$fn")
    line=$(bashunit::helper::get_function_line_number "$fn" "$script")
    bashunit::helper::tags_for_function "$fn"
    tags="$_BASHUNIT_TAGS_OUT"

    tags_json=""
    # On commas only, because a tag can have spaces, see bashunit::helper::_tags_contain.
    # The functions below see this IFS through dynamic scope, so it is set back at once.
    local old_ifs="$IFS"
    IFS=','
    local -a tag_list=()
    for tag in $tags; do
      tag_list[${#tag_list[@]}]="$tag"
    done
    IFS="$old_ifs"

    for tag in ${tag_list[@]+"${tag_list[@]}"}; do
      [ -z "$tag" ] && continue
      [ -n "$tags_json" ] && tags_json="$tags_json,"
      tags_json="$tags_json\"$(bashunit::reports::__json_escape "$tag")\""
    done

    bashunit::reports::__json_escape_to_slot "$test_id" true
    local escaped_id=$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT
    local item
    item="{\"file\":\"$(bashunit::reports::__json_escape "$script")\""
    item="$item,\"function\":\"$(bashunit::reports::__json_escape "$fn")\""
    item="$item,\"name\":\"$(bashunit::reports::__json_escape "$name")\""
    item="$item,\"id\":\"$escaped_id\""
    item="$item,\"line\":${line:-0}"
    item="$item,\"tags\":[$tags_json]}"

    [ -n "$_BASHUNIT_LIST_JSON_ITEMS" ] && _BASHUNIT_LIST_JSON_ITEMS="$_BASHUNIT_LIST_JSON_ITEMS,"
    _BASHUNIT_LIST_JSON_ITEMS="$_BASHUNIT_LIST_JSON_ITEMS$item"
  done
}

# Prints the tags of all files, one per line and sorted. Nothing else, also not on
# stderr, for `--list-tags | while read`.
function bashunit::runner::list_render_tags() {
  [ -z "$_BASHUNIT_SEEN_TAGS" ] && return 0

  local tag
  # A tag can have spaces.
  local old_ifs="$IFS"
  IFS=','
  for tag in $_BASHUNIT_SEEN_TAGS; do
    printf '%s\n' "$tag"
  done | bashunit::dependencies::run sort -u
  IFS="$old_ifs"
}

##
# Closes the listing: the tag names, the JSON document, or the count on stderr
# so that stdout stays a clean list of ids for piping.
##
function bashunit::runner::list_render_summary() {
  if bashunit::env::is_list_tags_enabled; then
    bashunit::runner::list_render_tags
    return 0
  fi

  if [ "$BASHUNIT_LIST_FORMAT" = "json" ]; then
    printf '{"count":%s,"tests":[%s]}\n' \
      "$_BASHUNIT_LIST_COUNT" "$_BASHUNIT_LIST_JSON_ITEMS"
    return 0
  fi

  local unit="tests"
  [ "$_BASHUNIT_LIST_COUNT" -eq 1 ] && unit="test"
  printf '%s %s\n' "$_BASHUNIT_LIST_COUNT" "$unit" >&2
}
