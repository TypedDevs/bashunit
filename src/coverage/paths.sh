#!/usr/bin/env bash

# Which files coverage tracks, and the hot-path caches behind that decision.

# The decision for each path is a variable with the path in its name, because searching in one
# long text is slow on Bash 3.2. Two paths can have the same name, so the value has the path
# as well.
_BASHUNIT_COVERAGE_LOOKUP_OUT=""

_BASHUNIT_COVERAGE_LOOKUP_KEY_OUT=""

# The name of the variable for a path, into _BASHUNIT_COVERAGE_LOOKUP_KEY_OUT. A slot, because
# this runs for each line.
# Arguments: $1 - namespace prefix, $2 - path
function bashunit::coverage::lookup_key_to_slot() {
  _BASHUNIT_COVERAGE_LOOKUP_KEY_OUT="$1${2//[^a-zA-Z0-9]/_}"
}

##
# Stores a value under a path key.
# Arguments: $1 - namespace prefix, $2 - path, $3 - value
##
function bashunit::coverage::lookup_put() {
  bashunit::coverage::lookup_key_to_slot "$1" "$2"
  local key=$_BASHUNIT_COVERAGE_LOOKUP_KEY_OUT
  eval "${key}_PATH=\$2"
  eval "${key}_VALUE=\$3"
}

##
# Reads the value stored for a path into _BASHUNIT_COVERAGE_LOOKUP_OUT.
# Returns 1 when absent, or when the slot holds a different path (a key
# collision, which must read as a miss).
# Arguments: $1 - namespace prefix, $2 - path
##
function bashunit::coverage::lookup_get() {
  bashunit::coverage::lookup_key_to_slot "$1" "$2"
  local path_var="${_BASHUNIT_COVERAGE_LOOKUP_KEY_OUT}_PATH"
  local value_var="${_BASHUNIT_COVERAGE_LOOKUP_KEY_OUT}_VALUE"

  _BASHUNIT_COVERAGE_LOOKUP_OUT=""
  if [ "${!path_var:-}" != "$2" ]; then
    return 1
  fi
  _BASHUNIT_COVERAGE_LOOKUP_OUT="${!value_var:-}"
  return 0
}

##
# Drops every entry of one namespace, so a second run in the same shell cannot
# inherit a stale decision.
# Arguments: $1 - namespace prefix
##
function bashunit::coverage::reset_lookup_namespace() {
  local name
  for name in $(compgen -v "$1"); do
    unset "$name"
  done
}

function bashunit::coverage::normalize_path() {
  local file="$1"

  [ -f "$file" ] || {
    # `builtin printf`, because a test can have a double of printf.
    builtin printf '%s' "$file"
    return 0
  }

  # With the links resolved: on macOS, /tmp is /private/tmp.
  local dir="${file%/*}" base="${file##*/}"
  if [ "$dir" = "$file" ]; then
    dir="."
  elif [ -z "$dir" ]; then
    dir="/"
  fi

  builtin printf '%s/%s' "$(cd "$dir" 2>/dev/null && pwd)" "$base"
}

function bashunit::coverage::get_tracked_files() {
  if [ ! -f "$_BASHUNIT_COVERAGE_TRACKED_FILES" ]; then
    return
  fi
  sort -u "$_BASHUNIT_COVERAGE_TRACKED_FILES"
}

# The pattern in the DEBUG trap for paths that coverage can track, so that others need no
# function call. It may let too much through, because should_track decides. BASH_SOURCE has the
# path as `source` got it, so each folder is there in three forms. Empty means no pattern.
_BASHUNIT_COVERAGE_TRAP_GLOB=""

# Wraps $1 in single quotes for the code of the trap.
# Arguments: $1 - the literal string
function bashunit::coverage::_single_quote() {
  local value=$1
  # From variables, because Bash changes the backslashes in the text of a replacement. q is a
  # quote, esc is quote-backslash-quote-quote.
  local q="'"
  local esc="$q\\$q$q"
  printf "%s%s%s" "$q" "${value//$q/$esc}" "$q"
}

function bashunit::coverage::build_trap_glob() {
  _BASHUNIT_COVERAGE_TRAP_GLOB=""

  [ -n "${BASHUNIT_COVERAGE_PATHS:-}" ] || return 0

  local glob=""
  local cwd
  cwd=$(pwd)
  local old_ifs="$IFS"
  IFS=','
  local path resolved relative
  for path in $BASHUNIT_COVERAGE_PATHS; do
    [ -n "$path" ] || continue
    case "$path" in
    /*) resolved="$path" ;;
    *) resolved="$cwd/$path" ;;
    esac

    # A file can be sourced by a relative path, such as "src/util/str.sh".
    relative="$path"
    case "$relative" in
    "$cwd"/*) relative="${relative#"$cwd"/}" ;;
    esac

    # Quoted, or a space ends the pattern and a "[" or "?" has a meaning. Only `*` and `|` stay
    # syntax.
    local q_resolved q_relative
    q_resolved=$(bashunit::coverage::_single_quote "$resolved")
    q_relative=$(bashunit::coverage::_single_quote "$relative")

    if [ -n "$glob" ]; then
      glob="$glob|"
    fi
    glob="$glob${q_resolved}*|${q_relative}*|./${q_relative}*|*/${q_relative}/*|*/${q_relative}"
  done
  IFS="$old_ifs"

  _BASHUNIT_COVERAGE_TRAP_GLOB="$glob"
}

# Adds all source files of the coverage paths, so that a file that no test runs counts too.
_BASHUNIT_COVERAGE_SEEDED=false

function bashunit::coverage::seed_tracked_files() {
  # Once per run, for the report. A run that only records does not search the project.
  if [ "$_BASHUNIT_COVERAGE_SEEDED" = true ]; then
    return 0
  fi
  _BASHUNIT_COVERAGE_SEEDED=true

  [ -n "${BASHUNIT_COVERAGE_PATHS:-}" ] || return 0
  [ -n "$_BASHUNIT_COVERAGE_TRACKED_FILES" ] || return 0

  local old_ifs="$IFS"
  IFS=','
  local path
  for path in $BASHUNIT_COVERAGE_PATHS; do
    [ -n "$path" ] || continue
    IFS="$old_ifs"
    bashunit::coverage::_seed_one_path "$path"
    IFS=','
  done
  IFS="$old_ifs"
}

# Adds the files of one coverage path. Not with should_track, which needs a subshell for each
# path. `find` gets an absolute folder, and the patterns to exclude are matched the same way.
# Arguments: $1 - configured path
function bashunit::coverage::_seed_one_path() {
  local path="$1"
  local root

  case "$path" in
  /*) root="$path" ;;
  *) root="$(pwd)/$path" ;;
  esac

  if [ -f "$root" ]; then
    root="$(bashunit::coverage::normalize_path "$root")"
    bashunit::coverage::_seed_emit "$root"
    return 0
  fi
  [ -d "$root" ] || return 0
  root="$(cd "$root" && pwd)"

  local file
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    bashunit::coverage::_seed_emit "$file"
  done < <(find "$root" -type f -name '*.sh')
}

##
# Writes one already-absolute path to the tracked list unless an exclude
# pattern matches it.
##
function bashunit::coverage::_seed_emit() {
  local file="$1"
  local old_ifs="$IFS"
  IFS=','
  local pattern
  for pattern in ${BASHUNIT_COVERAGE_EXCLUDE:-}; do
    case "$file" in
    *$pattern*)
      IFS="$old_ifs"
      return 0
      ;;
    esac
  done
  IFS="$old_ifs"

  printf '%s\n' "$file" >>"$_BASHUNIT_COVERAGE_TRACKED_FILES"
}

# The decisions of all processes, read once from the disk. What another worker adds later is
# decided again here.
_BASHUNIT_COVERAGE_DISKCACHE_FILE=""
_BASHUNIT_COVERAGE_DISKCACHE_KEYS=()
_BASHUNIT_COVERAGE_DISKCACHE_VALUES=()
_BASHUNIT_COVERAGE_DISKCACHE_COUNT=0

function bashunit::coverage::_diskcache_load() {
  local cache_file="$1"
  [ "$_BASHUNIT_COVERAGE_DISKCACHE_FILE" = "$cache_file" ] && return 0

  _BASHUNIT_COVERAGE_DISKCACHE_FILE="$cache_file"
  _BASHUNIT_COVERAGE_DISKCACHE_KEYS=()
  _BASHUNIT_COVERAGE_DISKCACHE_VALUES=()
  _BASHUNIT_COVERAGE_DISKCACHE_COUNT=0
  [ -f "$cache_file" ] || return 0

  local line idx=0
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    _BASHUNIT_COVERAGE_DISKCACHE_KEYS[idx]="${line%:*}"
    _BASHUNIT_COVERAGE_DISKCACHE_VALUES[idx]="${line##*:}"
    idx=$((idx + 1))
  done <"$cache_file"
  _BASHUNIT_COVERAGE_DISKCACHE_COUNT=$idx
}

# Sets _BASHUNIT_COVERAGE_DISKCACHE_OUT to the cached decision, or returns 1.
_BASHUNIT_COVERAGE_DISKCACHE_OUT=""

function bashunit::coverage::_diskcache_get() {
  local file="$1" idx=0
  while [ "$idx" -lt "$_BASHUNIT_COVERAGE_DISKCACHE_COUNT" ]; do
    if [ "${_BASHUNIT_COVERAGE_DISKCACHE_KEYS[idx]}" = "$file" ]; then
      _BASHUNIT_COVERAGE_DISKCACHE_OUT="${_BASHUNIT_COVERAGE_DISKCACHE_VALUES[idx]}"
      return 0
    fi
    idx=$((idx + 1))
  done
  return 1
}

# Records a decision in the file and in the copy this process is reading.
function bashunit::coverage::_diskcache_put() {
  local cache_file="$1" file="$2" decision="$3"
  { [ -n "$cache_file" ] && [ -f "$cache_file" ]; } || return 0

  echo "${file}:${decision}" >>"$cache_file"
  local idx="$_BASHUNIT_COVERAGE_DISKCACHE_COUNT"
  _BASHUNIT_COVERAGE_DISKCACHE_KEYS[idx]="$file"
  _BASHUNIT_COVERAGE_DISKCACHE_VALUES[idx]="$decision"
  _BASHUNIT_COVERAGE_DISKCACHE_COUNT=$((idx + 1))
}

function bashunit::coverage::should_track() {
  local file="$1"

  [ -z "$file" ] && return 1

  [ -z "$_BASHUNIT_COVERAGE_TRACKED_FILES" ] && return 1

  # "<file>:0" is excluded and "<file>:1" tracked. A parallel run has a file for each process.
  local cache_file="$_BASHUNIT_COVERAGE_TRACKED_CACHE_FILE"
  if bashunit::parallel::is_enabled && [ -n "$cache_file" ]; then
    cache_file="${cache_file}.$$"
    if [ ! -f "$cache_file" ] && [ -d "${cache_file%/*}" ]; then
      : >"$cache_file"
    fi
  fi
  if [ -n "$cache_file" ]; then
    bashunit::coverage::_diskcache_load "$cache_file"
    if bashunit::coverage::_diskcache_get "$file"; then
      [ "$_BASHUNIT_COVERAGE_DISKCACHE_OUT" = "1" ] && return 0 || return 1
    fi
  fi

  local normalized_file
  normalized_file=$(bashunit::coverage::normalize_path "$file")

  local old_ifs="$IFS"
  IFS=','
  local pattern
  for pattern in $BASHUNIT_COVERAGE_EXCLUDE; do
    case "$normalized_file" in
    *$pattern*)
      IFS="$old_ifs"
      bashunit::coverage::_diskcache_put "$cache_file" "$file" "0"
      return 1
      ;;
    esac
  done

  local matched=false
  local path
  for path in $BASHUNIT_COVERAGE_PATHS; do
    local resolved_path
    case "$path" in
    /*)
      resolved_path="$path"
      ;;
    *)
      resolved_path="$(pwd)/$path"
      ;;
    esac
    # Without double slashes, as in "$TMPDIR/src" when TMPDIR ends in one, or the path is not the
    # start of the file. No subshell, because this runs for each file.
    while [ "$resolved_path" != "${resolved_path//\/\//\/}" ]; do
      resolved_path="${resolved_path//\/\//\/}"
    done

    case "$normalized_file" in
    "$resolved_path"*)
      matched=true
      break
      ;;
    esac
  done
  IFS="$old_ifs"

  if [ "$matched" = "false" ]; then
    bashunit::coverage::_diskcache_put "$cache_file" "$file" "0"
    return 1
  fi

  bashunit::coverage::_diskcache_put "$cache_file" "$file" "1"

  # A parallel run has a file for each process.
  local tracked_file="$_BASHUNIT_COVERAGE_TRACKED_FILES"
  if bashunit::parallel::is_enabled; then
    tracked_file="${_BASHUNIT_COVERAGE_TRACKED_FILES}.$$"
  fi

  if [ -d "$(dirname "$tracked_file")" ]; then
    if ! grep -q "^${normalized_file}$" "$tracked_file" 2>/dev/null; then
      echo "$normalized_file" >>"$tracked_file"
    fi
  fi

  return 0
}

_BASHUNIT_COVERAGE_SAFE_NAME_OUT=""

# Sets _BASHUNIT_COVERAGE_SAFE_NAME_OUT to the page name for a source path.
# Arguments: $1 - source file
function bashunit::coverage::path_to_filename_to_slot() {
  local file="$1"
  local display_file="${file#"$PWD"/}"
  local safe_name="${display_file//\//_}"
  _BASHUNIT_COVERAGE_SAFE_NAME_OUT="${safe_name//./_}"
}
