#!/usr/bin/env bash

# @data_provider resolution and the per-script provider map.

_BASHUNIT_PROVIDER_HEADER_CACHE_SEEDING=false
_BASHUNIT_PROVIDER_HEADER_CACHE_PATHS=()
_BASHUNIT_PROVIDER_HEADER_CACHE_CONTENTS=()
_BASHUNIT_PROVIDER_HEADER_CACHE_ROWS=()
_BASHUNIT_PROVIDER_HEADER_CACHE_NEXT=0
_BASHUNIT_PROVIDER_SHORT_CONTENT_OUT=""

# EOF completes the snapshot; a NUL or the size limit makes it unusable.
function bashunit::helper::_read_short_provider_script() {
  _BASHUNIT_PROVIDER_SHORT_CONTENT_OUT=""
  [ -r "$1" ] || return 1
  IFS= read -r -n 513 -d '' _BASHUNIT_PROVIDER_SHORT_CONTENT_OUT 2>/dev/null <"$1" && return 1
  return 0
}

# Resolves a script path, also after set_up_before_script changed the directory.
# Writes it into the slot, which is empty when nobody can read the file.
_BASHUNIT_PROVIDER_RESOLVED_OUT=""
function bashunit::helper::_resolve_provider_script() {
  local script=$1
  if [ ! -f "$script" ]; then
    script="$BASHUNIT_WORKING_DIR/$script"
  fi
  if [ ! -f "$script" ]; then
    _BASHUNIT_PROVIDER_RESOLVED_OUT=""
    return
  fi
  _BASHUNIT_PROVIDER_RESOLVED_OUT=$script
}


# The provider of each test function in the script that was scanned last. One scan
# per file, so a test needs no process to find its provider.
_BASHUNIT_PROVIDER_MAP_SCRIPT=""
_BASHUNIT_PROVIDER_MAP_FNS=()
_BASHUNIT_PROVIDER_MAP_PROVIDERS=()
_BASHUNIT_PROVIDER_FN_OUT=""
# Whether the file has "# bashunit: no-parallel-tests".
_BASHUNIT_PROVIDER_MAP_NO_PARALLEL=false
# The same for "# bashunit: errexit".
_BASHUNIT_PROVIDER_MAP_ERREXIT=false
# The functions that the file defines at column 0, separated by spaces, and whether it
# could define others that the scan cannot see. With them, the header counts the tests
# without sourcing the file and running its providers.
_BASHUNIT_PROVIDER_MAP_TEST_FNS=""
_BASHUNIT_PROVIDER_MAP_DYNAMIC=false

_BASHUNIT_PROVIDER_OLD_FORM_NOTED=false
_BASHUNIT_PROVIDER_OLD_FORM_PLACE=""

# Warns once per run about "# data_provider". A worker leaves the place for the main process,
# which takes the one of the first file.
# Arguments: $1 - "<file>:<line>"
function bashunit::helper::note_old_provider() {
  [ "$_BASHUNIT_PROVIDER_OLD_FORM_NOTED" = false ] || return 0
  # In a file hook, stderr is the output of the hook. leave_file_code comes back to it.
  if [ -n "$_BASHUNIT_ENV_FILE_CODE" ]; then
    _BASHUNIT_PROVIDER_OLD_FORM_PLACE=$1
    return 0
  fi
  _BASHUNIT_PROVIDER_OLD_FORM_NOTED=true
  if [ -n "${_BASHUNIT_FILE_WORKER_END_MARKER:-}" ]; then
    local order="00000000$_BASHUNIT_REPORTS_FILE_ORDINAL"
    { printf '%s\n' "$1" >"$TEMP_DIR_PARALLEL_TEST_SUITE/${order: -8}.old_provider"; } 2>/dev/null || true
    return 0
  fi
  bashunit::env::warn_deprecated "\`# data_provider\` at $1" "\`# @data_provider\`"
}

function bashunit::helper::collect_old_provider() {
  local file place=""
  for file in "$TEMP_DIR_PARALLEL_TEST_SUITE"/*.old_provider; do
    [ -f "$file" ] || return 0
    IFS= read -r place <"$file" || true
    bashunit::helper::note_old_provider "$place"
    return 0
  done
}

# For awk, behind _BASHUNIT_HELPER_AWK_DEFINED_NAME
# shellcheck disable=SC2016 # awk expands these
_BASHUNIT_HELPER_AWK_PROVIDER_MAP='
    /^#[[:space:]]*bashunit:[[:space:]]*(no-parallel-tests|errexit)([[:space:],]|$)/ {
      if (/no-parallel-tests/) { no_parallel = 1 }
      if (/[[:space:],:]errexit([[:space:],]|$)/) { errexit = 1 }
      next
    }
    /^[[:space:]]*#[[:space:]]*@?data_provider[[:space:]]+/ {
      p = $0
      sub(/^[[:space:]]*#[[:space:]]*@?data_provider[[:space:]]+/, "", p)
      sub(/[[:space:]]+$/, "", p)
      pending = p
      pending_line = NR
      # Without the "@", the form from before 0.20
      pending_old = ($0 !~ /^[[:space:]]*#[[:space:]]*@/)
      next
    }
    /^[[:space:]]*#[[:space:]]*@timeout([[:space:]]|=)/ {
      v = $0
      sub(/^[[:space:]]*#[[:space:]]*@timeout[[:space:]=]+/, "", v)
      sub(/[[:space:]]+$/, "", v)
      a_timeout = v
      next
    }
    /^[[:space:]]*#[[:space:]]*@retry([[:space:]]|=)/ {
      v = $0
      sub(/^[[:space:]]*#[[:space:]]*@retry[[:space:]=]+/, "", v)
      sub(/[[:space:]]+$/, "", v)
      a_retry = v
      next
    }
    /^[[:space:]]*#[[:space:]]*@skip([[:space:]]|$)/ {
      v = $0
      sub(/^[[:space:]]*#[[:space:]]*@skip[[:space:]]*/, "", v)
      sub(/[[:space:]]+$/, "", v)
      a_skip = 1
      a_reason = v
      next
    }
    # Any other comment keeps the block open, the same rule @tag follows.
    /^[[:space:]]*#/ { next }
    {
      fn = defined_name($0)
      is_fn = (fn != "")

      # Only a definition at column 0 is sure to be there. With eval, a nested source or
      # an indented definition, the file has to be loaded to count its tests.
      if (is_fn && $0 !~ /^[[:space:]]/) {
        # One list for all, because each row of the output costs time.
        top_level_fns = top_level_fns " " fn
      } else if (is_fn) {
        dynamic = 1
      }
      # The text of a heredoc, or of a string over several lines, can look like a
      # function. Such a file is counted by loading it too. A line is only checked for an
      # open quote, because a wrong guess about the end of a text could hide a real test.
      if (index($0, "<<") > 0) {
        dynamic = 1
      }
      _t = $0
      gsub(/\\./, "", _t)
      gsub(/"[^"]*"/, "", _t)
      gsub(/\047[^\047]*\047/, "", _t)
      if (index(_t, "\047") > 0 || index(_t, "\"") > 0) {
        dynamic = 1
      }
      if (match($0, /(^|[^[:alnum:]_])eval([^[:alnum:]_]|$)/) ||
          match($0, /^[[:space:]]*(\.|source)[[:space:]]/)) {
        dynamic = 1
      }

      if (pending != "" && NR - pending_line <= 2) {
        if (is_fn) {
          printf "%s\t%s\n", fn, pending
          if (pending_old && !old_line) { old_line = pending_line }
          pending = ""
        }
      } else if (pending != "" && NR - pending_line > 2) {
        pending = ""
      }

      if (is_fn && (a_timeout != "" || a_retry != "" || a_skip != "")) {
        # Tab is an IFS whitespace character, so `read` collapses a run of them
        # and an empty interior field would shift every later one. Absent
        # values therefore travel as a sentinel. The reason is free text, and
        # `read` can take a line end for a part of its last letter, hence the "_".
        printf "@@annot@@\t%s\t%s\t%s\t%s\t%s_\n", fn,
          (a_timeout == "" ? "@@none@@" : a_timeout),
          (a_retry == "" ? "@@none@@" : a_retry),
          (a_skip == "" ? "0" : a_skip), a_reason
      }
      # A blank or code line ends the block for the next definition, whether or
      # not this line was one.
      a_timeout = ""
      a_retry = ""
      a_skip = ""
      a_reason = ""
    }
    END {
      printf "@@no_parallel@@\t%d\n", no_parallel
      if (errexit) { printf "@@errexit@@\t1\n" }
      if (old_line) { printf "@@old_provider@@\t%d\n", old_line }
      if (dynamic) { printf "@@dynamic@@\t1\n" }
      else { printf "@@testfns@@\t%s\n", top_level_fns }
    }
'

# Scans the providers, annotations and functions of a script.
# Arguments: $1 - path to the test script
function bashunit::helper::build_provider_map() {
  bashunit::helper::_resolve_provider_script "$1"
  local script=$_BASHUNIT_PROVIDER_RESOLVED_OUT

  if [ -z "$script" ]; then
    # Unreadable path: reset to an empty map keyed to this argument so a
    # follow-up lookup returns empty without rescanning.
    _BASHUNIT_PROVIDER_MAP_SCRIPT="$1"
    bashunit::helper::metadata_index_reset PROVIDER \
      "${_BASHUNIT_PROVIDER_MAP_FNS[@]+"${_BASHUNIT_PROVIDER_MAP_FNS[@]}"}"
    _BASHUNIT_PROVIDER_MAP_INDEXED=false
    _BASHUNIT_PROVIDER_MAP_FNS=()
    _BASHUNIT_PROVIDER_MAP_PROVIDERS=()
    _BASHUNIT_PROVIDER_MAP_NO_PARALLEL=false _BASHUNIT_PROVIDER_MAP_ERREXIT=false
    bashunit::helper::annotations_reset
    return
  fi

  if [ "$script" = "$_BASHUNIT_PROVIDER_MAP_SCRIPT" ]; then
    return
  fi

  local scan_rows="" cache_index="" index cache_size=${#_BASHUNIT_PROVIDER_HEADER_CACHE_PATHS[@]}
  if [ "$_BASHUNIT_PROVIDER_HEADER_CACHE_SEEDING" != true ] && [ "$cache_size" -gt 0 ]; then
    index=$_BASHUNIT_PROVIDER_HEADER_CACHE_NEXT
    if [ "${_BASHUNIT_PROVIDER_HEADER_CACHE_PATHS[index]:-}" != "$script" ]; then
      index=""
      local candidate
      for candidate in "${!_BASHUNIT_PROVIDER_HEADER_CACHE_PATHS[@]}"; do
        if [ "${_BASHUNIT_PROVIDER_HEADER_CACHE_PATHS[candidate]}" = "$script" ]; then
          index=$candidate
          break
        fi
      done
    fi
    if [ -n "$index" ]; then
      if bashunit::helper::_read_short_provider_script "$script" &&
        [ "$_BASHUNIT_PROVIDER_SHORT_CONTENT_OUT" = "${_BASHUNIT_PROVIDER_HEADER_CACHE_CONTENTS[index]}" ]; then
        scan_rows="${_BASHUNIT_PROVIDER_HEADER_CACHE_ROWS[index]}"
        cache_index=$index
      fi
      _BASHUNIT_PROVIDER_HEADER_CACHE_PATHS[index]=""
      while [ "$_BASHUNIT_PROVIDER_HEADER_CACHE_NEXT" -lt "$cache_size" ] &&
        [ -z "${_BASHUNIT_PROVIDER_HEADER_CACHE_PATHS[_BASHUNIT_PROVIDER_HEADER_CACHE_NEXT]:-}" ]; do
        _BASHUNIT_PROVIDER_HEADER_CACHE_NEXT=$((_BASHUNIT_PROVIDER_HEADER_CACHE_NEXT + 1))
      done
      if [ "$_BASHUNIT_PROVIDER_HEADER_CACHE_NEXT" -eq "$cache_size" ]; then
        _BASHUNIT_PROVIDER_HEADER_CACHE_PATHS=()
        _BASHUNIT_PROVIDER_HEADER_CACHE_CONTENTS=()
        _BASHUNIT_PROVIDER_HEADER_CACHE_ROWS=()
      fi
    fi
  fi

  _BASHUNIT_PROVIDER_MAP_SCRIPT="$script"
  bashunit::helper::metadata_index_reset PROVIDER \
    "${_BASHUNIT_PROVIDER_MAP_FNS[@]+"${_BASHUNIT_PROVIDER_MAP_FNS[@]}"}"
  _BASHUNIT_PROVIDER_MAP_INDEXED=false
  _BASHUNIT_PROVIDER_MAP_FNS=()
  _BASHUNIT_PROVIDER_MAP_PROVIDERS=()
  _BASHUNIT_PROVIDER_MAP_NO_PARALLEL=false _BASHUNIT_PROVIDER_MAP_ERREXIT=false
  _BASHUNIT_PROVIDER_MAP_TEST_FNS=""
  _BASHUNIT_PROVIDER_MAP_DYNAMIC=false

  bashunit::helper::annotations_reset

  local count=0
  local fn provider annot_timeout annot_retry annot_skip annot_reason
  if [ -z "$cache_index" ]; then
    local before_content="" can_cache=false
    if [ "$_BASHUNIT_PROVIDER_HEADER_CACHE_SEEDING" = true ] &&
      bashunit::helper::_read_short_provider_script "$script"; then
      before_content=$_BASHUNIT_PROVIDER_SHORT_CONTENT_OUT
      can_cache=true
    fi
    local awk_program="$_BASHUNIT_HELPER_AWK_DEFINED_NAME$_BASHUNIT_HELPER_AWK_PROVIDER_MAP"
    if [ "$can_cache" = true ]; then
      # The scanner must see the same bytes the cache later validates.
      scan_rows=$("$AWK" "$awk_program" 2>/dev/null <<<"$before_content") || can_cache=false
    fi
    if [ "$can_cache" = true ]; then
      index=${#_BASHUNIT_PROVIDER_HEADER_CACHE_PATHS[@]}
      _BASHUNIT_PROVIDER_HEADER_CACHE_PATHS[index]="$script"
      _BASHUNIT_PROVIDER_HEADER_CACHE_CONTENTS[index]="$before_content"
      _BASHUNIT_PROVIDER_HEADER_CACHE_ROWS[index]="$scan_rows"
    else
      bashunit::helper::scan_script "$awk_program" "$script" && scan_rows=$_BASHUNIT_HELPER_SCAN_OUT
    fi
  fi

  # A here-string avoids the descriptor leak from process substitution on Bash 3.
  while IFS=$'\t' read -r fn provider annot_timeout annot_retry annot_skip annot_reason; do
    case "$fn" in
    '') ;;
    @@no_parallel@@) [ "$provider" != 1 ] || _BASHUNIT_PROVIDER_MAP_NO_PARALLEL=true ;;
    @@errexit@@) _BASHUNIT_PROVIDER_MAP_ERREXIT=true ;;
    @@old_provider@@) bashunit::helper::note_old_provider "$1:$provider" ;;
    @@testfns@@) _BASHUNIT_PROVIDER_MAP_TEST_FNS="$provider" ;;
    @@dynamic@@) _BASHUNIT_PROVIDER_MAP_DYNAMIC=true ;;
    @@annot@@)
      [ "$annot_timeout" = "@@none@@" ] && annot_timeout=""
      [ "$annot_retry" = "@@none@@" ] && annot_retry=""
      bashunit::helper::annotations_record \
        "$provider" "$annot_timeout" "$annot_retry" "$annot_skip" "${annot_reason%_}"
      ;;
    *)
      _BASHUNIT_PROVIDER_MAP_FNS[count]="$fn"
      _BASHUNIT_PROVIDER_MAP_PROVIDERS[count]="$provider"
      count=$((count + 1))
      ;;
    esac
  done <<<"$scan_rows"

  if bashunit::helper::metadata_index_build PROVIDER \
    "${_BASHUNIT_PROVIDER_MAP_FNS[@]+"${_BASHUNIT_PROVIDER_MAP_FNS[@]}"}"; then
    _BASHUNIT_PROVIDER_MAP_INDEXED=true
  fi
  if bashunit::helper::metadata_index_build ANNOT \
    "${_BASHUNIT_ANNOT_MAP_FNS[@]+"${_BASHUNIT_ANNOT_MAP_FNS[@]}"}"; then
    _BASHUNIT_ANNOT_MAP_INDEXED=true
  fi
}


# Writes the provider of a test function into _BASHUNIT_PROVIDER_FN_OUT, or nothing.
# Arguments: $1 - test-function name
function bashunit::helper::provider_for_function() {
  local function_name=$1 index=0
  local total=${#_BASHUNIT_PROVIDER_MAP_FNS[@]}
  _BASHUNIT_PROVIDER_FN_OUT=""
  [ "$total" -gt 0 ] || return 0
  if [ "$_BASHUNIT_PROVIDER_MAP_INDEXED" = true ]; then
    bashunit::helper::metadata_index_lookup PROVIDER "$function_name"
    index=$_BASHUNIT_METADATA_INDEX_OUT
    [ -n "$index" ] || return 0
  else
    while [ "$index" -lt "$total" ]; do
      [ "${_BASHUNIT_PROVIDER_MAP_FNS[index]}" != "$function_name" ] || break
      index=$((index + 1))
    done
    [ "$index" -lt "$total" ] || return 0
  fi
  _BASHUNIT_PROVIDER_FN_OUT="${_BASHUNIT_PROVIDER_MAP_PROVIDERS[index]}"
}


# Splits the output of a provider into provider_data and provider_data_count of the caller,
# without empty rows and without spaces around a row.
# Arguments: $1 - the output
function bashunit::helper::split_provider_rows() {
  [ "$_BASHUNIT_BASH_READ_JOINS_LINES" = false ] || local LC_ALL=C
  local line
  # shellcheck disable=SC2034 # the caller reads it
  provider_data=()
  provider_data_count=0
  while IFS=" " read -r line; do
    [ -z "$line" ] && continue
    # shellcheck disable=SC2034 # the caller reads it
    provider_data[provider_data_count]="$line"
    provider_data_count=$((provider_data_count + 1))
  done <<<"$1"
}
