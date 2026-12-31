#!/usr/bin/env bash

# Coverage run configuration: data-file locations, tracked-file roots and engine selection.

# With :-, to keep the values of a parent bashunit process.
_BASHUNIT_COVERAGE_DATA_FILE="${_BASHUNIT_COVERAGE_DATA_FILE:-}"
_BASHUNIT_COVERAGE_TRACKED_FILES="${_BASHUNIT_COVERAGE_TRACKED_FILES:-}"

# Whether to track each file, as "<file>:0" or "<file>:1", so it is decided once.
_BASHUNIT_COVERAGE_TRACKED_CACHE_FILE="${_BASHUNIT_COVERAGE_TRACKED_CACHE_FILE:-}"

# Which tests hit each line, for the tooltips of the HTML report.
_BASHUNIT_COVERAGE_TEST_HITS_FILE="${_BASHUNIT_COVERAGE_TEST_HITS_FILE:-}"

# Engine picked once in init and inherited by every worker, so the per-test
# enable path never re-forks resolve_engine
_BASHUNIT_COVERAGE_ENGINE_RESOLVED="${_BASHUNIT_COVERAGE_ENGINE_RESOLVED:-}"

_BASHUNIT_COVERAGE_IS_PARALLEL=""

# Without coverage paths, finds the source files whose names start like a test file:
# tests/unit/assert_test.sh -> assert*.sh
function bashunit::coverage::auto_discover_paths() {
  local project_root
  project_root="$(pwd)"
  local -a discovered_paths=()
  local discovered_paths_count=0
  local test_file

  for test_file in "$@"; do
    local file_basename
    file_basename=$(basename "$test_file")

    local source_name="${file_basename%_test.sh}"
    [ "$source_name" = "$file_basename" ] && source_name="${file_basename%Test.sh}"
    [ "$source_name" = "$file_basename" ] && continue # Not a test file pattern

    local found_file
    while IFS= read -r -d '' found_file; do
      case "$found_file" in
      *test* | *Test* | *vendor* | *node_modules*) continue ;;
      esac
      discovered_paths[discovered_paths_count]="$found_file"
      discovered_paths_count=$((discovered_paths_count + 1))
    done < <(find "$project_root" -name "${source_name}*.sh" -type f -print0 2>/dev/null)
  done

  # Return unique paths, comma-separated
  if [ "$discovered_paths_count" -gt 0 ]; then
    printf '%s\n' "${discovered_paths[@]}" | sort -u | tr '\n' ',' | sed 's/,$//'
  fi
}

function bashunit::coverage::init() {
  if ! bashunit::env::is_coverage_enabled; then
    return 0
  fi

  # In a bashunit that a test starts, coverage stays off: its data would go to the
  # files of the parent.
  if [ -n "$_BASHUNIT_COVERAGE_DATA_FILE" ]; then
    export BASHUNIT_COVERAGE=false
    return 0
  fi

  # mktemp, because a name from $$ and $RANDOM can collide in a shared folder.
  local coverage_dir
  coverage_dir=$("$MKTEMP" -d "$BASHUNIT_TEMP_DIR/bashunit-coverage.XXXXXXXX")

  _BASHUNIT_COVERAGE_DATA_FILE="${coverage_dir}/hits.dat"
  _BASHUNIT_COVERAGE_TRACKED_FILES="${coverage_dir}/files.dat"
  _BASHUNIT_COVERAGE_TRACKED_CACHE_FILE="${coverage_dir}/cache.dat"
  _BASHUNIT_COVERAGE_TEST_HITS_FILE="${coverage_dir}/test_hits.dat"

  : >"$_BASHUNIT_COVERAGE_DATA_FILE"
  : >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  _BASHUNIT_COVERAGE_SEEDED=false
  : >"$_BASHUNIT_COVERAGE_TRACKED_CACHE_FILE"
  : >"$_BASHUNIT_COVERAGE_TEST_HITS_FILE"

  _BASHUNIT_COVERAGE_DISKCACHE_FILE=""
  _BASHUNIT_COVERAGE_DISKCACHE_KEYS=()
  _BASHUNIT_COVERAGE_DISKCACHE_VALUES=()
  _BASHUNIT_COVERAGE_DISKCACHE_COUNT=0
  # A second run in the same shell must not see the tracking decisions and normalized
  # paths of the first one.
  bashunit::coverage::build_trap_glob
  export _BASHUNIT_COVERAGE_TRAP_GLOB
  bashunit::coverage::invalidate_hits_aggregation
  bashunit::coverage::reset_lookup_namespace "_BASHUNIT_COVLOOKUP_FILE_"
  _BASHUNIT_COVERAGE_IS_PARALLEL=""
  _BASHUNIT_COVERAGE_STATS_EXEC=()
  _BASHUNIT_COVERAGE_STATS_HIT=()
  _BASHUNIT_COVERAGE_STATS_PCT=()
  _BASHUNIT_COVERAGE_STATS_CLASS=()
  _BASHUNIT_COVERAGE_STATS_PATTERNS=()
  _BASHUNIT_COVERAGE_STATS_COUNT=0
  bashunit::coverage::reset_lookup_namespace "_BASHUNIT_COVLOOKUP_STATS_"

  _BASHUNIT_COVERAGE_ENGINE_RESOLVED=$(bashunit::coverage::resolve_engine)

  export _BASHUNIT_COVERAGE_DATA_FILE
  export _BASHUNIT_COVERAGE_TRACKED_FILES
  export _BASHUNIT_COVERAGE_TRACKED_CACHE_FILE
  export _BASHUNIT_COVERAGE_TEST_HITS_FILE
  export _BASHUNIT_COVERAGE_ENGINE_RESOLVED
}

##
# Whether this Bash can send xtrace to a private file descriptor.
# BASH_XTRACEFD and the {fd}> auto-allocation it relies on both landed in 4.1;
# below that, xtrace can only reach stderr, where it would intermix with the
# output of the code under test.
# Returns: 0 when supported, 1 otherwise
##
function bashunit::coverage::xtrace_is_supported() {
  if [ "${BASH_VERSINFO[0]}" -gt 4 ]; then
    return 0
  fi
  [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -ge 1 ]
}

##
# Resolve BASHUNIT_COVERAGE_ENGINE (auto|xtrace|trap) to the engine to run.
# Anything unrecognised, and any xtrace request this Bash cannot honour, falls
# back to the trap engine: it is slower but available everywhere.
# Returns: prints "xtrace" or "trap"
##
function bashunit::coverage::resolve_engine() {
  case "${BASHUNIT_COVERAGE_ENGINE:-auto}" in
  xtrace | auto)
    if bashunit::coverage::xtrace_is_supported; then
      echo "xtrace"
    else
      echo "trap"
    fi
    ;;
  *) echo "trap" ;;
  esac
}

##
# The engine this run is actually using.
# Prefers the value resolved once in init and exported to every worker, so a
# worker reports what it ran rather than re-deciding.
# Returns: prints "xtrace" or "trap"
##
function bashunit::coverage::engine_in_use() {
  if [ -n "$_BASHUNIT_COVERAGE_ENGINE_RESOLVED" ]; then
    echo "$_BASHUNIT_COVERAGE_ENGINE_RESOLVED"
    return 0
  fi
  bashunit::coverage::resolve_engine
}

# Report an explicit xtrace downgrade. auto falling back to trap is expected,
# including on macOS Bash 3.2. Return 0 when downgraded, 1 otherwise.
function bashunit::coverage::engine_was_downgraded() {
  if [ "${BASHUNIT_COVERAGE_ENGINE:-auto}" != "xtrace" ]; then
    return 1
  fi
  if bashunit::coverage::xtrace_is_supported; then
    return 1
  fi
  return 0
}
