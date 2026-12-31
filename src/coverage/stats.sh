#!/usr/bin/env bash

# Coverage percentages, the precomputed per-file stats cache and the threshold gate.

# Return slots for the class and colour helpers below.
_BASHUNIT_COVERAGE_CLASS_OUT=""
_BASHUNIT_COVERAGE_COLOR_OUT=""

# The totals of the last totals_to_slots call. With them, the threshold gate can tell
# "nothing covered" from "nothing to cover".
_BASHUNIT_COVERAGE_TOTAL_EXEC_OUT=0
_BASHUNIT_COVERAGE_TOTAL_HIT_OUT=0

##
# Sets _BASHUNIT_COVERAGE_CLASS_OUT to high/medium/low for a percentage.
# Arguments: $1 - percentage
##
function bashunit::coverage::class_to_slot() {
  local pct="$1"
  if [ "$pct" -ge "${BASHUNIT_COVERAGE_THRESHOLD_HIGH:-$_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_HIGH}" ]; then
    _BASHUNIT_COVERAGE_CLASS_OUT="high"
  elif [ "$pct" -ge "${BASHUNIT_COVERAGE_THRESHOLD_LOW:-$_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_LOW}" ]; then
    _BASHUNIT_COVERAGE_CLASS_OUT="medium"
  else
    _BASHUNIT_COVERAGE_CLASS_OUT="low"
  fi
}

##
# Sets _BASHUNIT_COVERAGE_COLOR_OUT to the colour of a class.
# Arguments: $1 - high, medium or low
##
function bashunit::coverage::color_to_slot() {
  case "$1" in
  high) _BASHUNIT_COVERAGE_COLOR_OUT="$_BASHUNIT_COLOR_PASSED" ;;
  medium) _BASHUNIT_COVERAGE_COLOR_OUT="$_BASHUNIT_COLOR_SKIPPED" ;;
  low) _BASHUNIT_COVERAGE_COLOR_OUT="$_BASHUNIT_COLOR_FAILED" ;;
  *) _BASHUNIT_COVERAGE_COLOR_OUT="" ;;
  esac
}

function bashunit::coverage::calculate_percentage() {
  local hit="$1"
  local executable="$2"
  if [ "$executable" -gt 0 ]; then
    echo $((hit * 100 / executable))
  else
    echo "0"
  fi
}

# Return slots for bashunit::coverage::_compute_file_stats.
_BASHUNIT_COVERAGE_FILE_STATS_EXEC_OUT=""
_BASHUNIT_COVERAGE_FILE_STATS_HIT_OUT=""
_BASHUNIT_COVERAGE_FILE_STATS_PCT_OUT=""
_BASHUNIT_COVERAGE_FILE_STATS_CLASS_OUT=""

# Computes one file's executable/hit/pct/class into the four slots above.
function bashunit::coverage::_compute_file_stats() {
  local file="$1"
  local stats
  stats=$(bashunit::coverage::compute_file_coverage "$file")
  bashunit::coverage::_derive_file_stats "${stats%%:*}" "${stats##*:}"
}

# The cache and the files not in it derive percentage and class in the same shell.
function bashunit::coverage::_derive_file_stats() {
  local executable="$1" hit="$2"
  _BASHUNIT_COVERAGE_FILE_STATS_EXEC_OUT="$executable"
  _BASHUNIT_COVERAGE_FILE_STATS_HIT_OUT="$hit"

  local pct=0
  if [ "$executable" -gt 0 ]; then
    pct=$((hit * 100 / executable))
  fi
  _BASHUNIT_COVERAGE_FILE_STATS_PCT_OUT="$pct"

  bashunit::coverage::class_to_slot "$pct"
  _BASHUNIT_COVERAGE_FILE_STATS_CLASS_OUT="$_BASHUNIT_COVERAGE_CLASS_OUT"
}


# The stats of each tracked file, shared by all reports.
_BASHUNIT_COVERAGE_STATS_EXEC=()
_BASHUNIT_COVERAGE_STATS_HIT=()
_BASHUNIT_COVERAGE_STATS_PCT=()
_BASHUNIT_COVERAGE_STATS_CLASS=()
_BASHUNIT_COVERAGE_STATS_PATTERNS=()
_BASHUNIT_COVERAGE_STATS_COUNT=0


# Fills the cache. Call it once before the reports.
function bashunit::coverage::precompute_file_stats() {
  # The report is about the files the user asked for, not only the ones that
  # happened to run.
  bashunit::coverage::seed_tracked_files

  _BASHUNIT_COVERAGE_STATS_EXEC=()
  _BASHUNIT_COVERAGE_STATS_HIT=()
  _BASHUNIT_COVERAGE_STATS_PCT=()
  _BASHUNIT_COVERAGE_STATS_CLASS=()
  _BASHUNIT_COVERAGE_STATS_PATTERNS=()
  _BASHUNIT_COVERAGE_STATS_COUNT=0
  bashunit::coverage::reset_lookup_namespace "_BASHUNIT_COVLOOKUP_STATS_"

  # The readers of the cache compute a file themselves that is not in it.
  bashunit::coverage::write_batch_manifest "stats-manifest" || return 0
  [ -n "$_BASHUNIT_COVERAGE_MANIFEST_OUT" ] || return 0

  local executable hit patterns file
  while IFS="$(printf '\t')" read -r executable hit patterns file; do
    [ -n "$file" ] || continue
    bashunit::coverage::_record_file_stats "$file" "$executable" "$hit" "$patterns"
  done < <(bashunit::coverage::awk_file_stats "$_BASHUNIT_COVERAGE_MANIFEST_OUT" 2>/dev/null)
}

# Appends one file to the stats cache.
function bashunit::coverage::_record_file_stats() {
  local file="$1"
  bashunit::coverage::_derive_file_stats "$2" "$3"

  local idx="$_BASHUNIT_COVERAGE_STATS_COUNT"
  _BASHUNIT_COVERAGE_STATS_EXEC[idx]="$_BASHUNIT_COVERAGE_FILE_STATS_EXEC_OUT"
  _BASHUNIT_COVERAGE_STATS_HIT[idx]="$_BASHUNIT_COVERAGE_FILE_STATS_HIT_OUT"
  _BASHUNIT_COVERAGE_STATS_PCT[idx]="$_BASHUNIT_COVERAGE_FILE_STATS_PCT_OUT"
  _BASHUNIT_COVERAGE_STATS_CLASS[idx]="$_BASHUNIT_COVERAGE_FILE_STATS_CLASS_OUT"
  _BASHUNIT_COVERAGE_STATS_PATTERNS[idx]=$4
  _BASHUNIT_COVERAGE_STATS_COUNT=$((idx + 1))
  bashunit::coverage::lookup_put "_BASHUNIT_COVLOOKUP_STATS_" "$file" "$idx"
}

##
# Fills the four slots of _compute_file_stats for a file, from the cache when it has it.
# Arguments: $1 - source file
##
function bashunit::coverage::cached_stats_to_slots() {
  local file="$1"

  if ! bashunit::coverage::lookup_get "_BASHUNIT_COVLOOKUP_STATS_" "$file"; then
    bashunit::coverage::_compute_file_stats "$file"
    return
  fi
  local idx="$_BASHUNIT_COVERAGE_LOOKUP_OUT"
  _BASHUNIT_COVERAGE_FILE_STATS_EXEC_OUT="${_BASHUNIT_COVERAGE_STATS_EXEC[idx]}"
  _BASHUNIT_COVERAGE_FILE_STATS_HIT_OUT="${_BASHUNIT_COVERAGE_STATS_HIT[idx]}"
  _BASHUNIT_COVERAGE_FILE_STATS_PCT_OUT="${_BASHUNIT_COVERAGE_STATS_PCT[idx]}"
  _BASHUNIT_COVERAGE_FILE_STATS_CLASS_OUT="${_BASHUNIT_COVERAGE_STATS_CLASS[idx]}"
}

# Set percentage totals in the caller's shell. get_percentage echoes through
# a subshell, which cannot carry the executable count to the threshold gate.
function bashunit::coverage::totals_to_slots() {
  local total_executable=0
  local total_hit=0

  if [ "$_BASHUNIT_COVERAGE_STATS_COUNT" -gt 0 ]; then
    local i
    for ((i = 0; i < _BASHUNIT_COVERAGE_STATS_COUNT; i++)); do
      total_executable=$((total_executable + _BASHUNIT_COVERAGE_STATS_EXEC[i]))
      total_hit=$((total_hit + _BASHUNIT_COVERAGE_STATS_HIT[i]))
    done
  else
    while IFS= read -r file; do
      { [ -z "$file" ] || [ ! -f "$file" ]; } && continue

      local executable hit
      executable=$(bashunit::coverage::get_executable_lines "$file")
      hit=$(bashunit::coverage::get_hit_lines "$file")

      total_executable=$((total_executable + executable))
      total_hit=$((total_hit + hit))
    done < <(bashunit::coverage::get_tracked_files)
  fi

  # The gate needs to tell "your tests cover none of it" from "there was
  # nothing to cover": both are 0%, and only the first is about coverage.
  _BASHUNIT_COVERAGE_TOTAL_EXEC_OUT=$total_executable
  _BASHUNIT_COVERAGE_TOTAL_HIT_OUT=$total_hit
}

function bashunit::coverage::get_percentage() {
  bashunit::coverage::totals_to_slots
  bashunit::coverage::calculate_percentage \
    "$_BASHUNIT_COVERAGE_TOTAL_HIT_OUT" "$_BASHUNIT_COVERAGE_TOTAL_EXEC_OUT"
}

function bashunit::coverage::check_threshold() {
  if [ -z "$BASHUNIT_COVERAGE_MIN" ]; then
    return 0
  fi

  local pct
  # Under --coverage-diff the report is about the changed lines, so the gate
  # must be too: keeping the whole-file percentage here would fail a PR for
  # untouched code it did not write.
  if bashunit::coverage::is_diff_enabled && [ -n "$_BASHUNIT_COVERAGE_DIFF_PCT_OUT" ]; then
    pct="$_BASHUNIT_COVERAGE_DIFF_PCT_OUT"
  else
    # Not `$(get_percentage)`: that subshell would take the totals with it.
    bashunit::coverage::totals_to_slots
    pct=$(bashunit::coverage::calculate_percentage \
      "$_BASHUNIT_COVERAGE_TOTAL_HIT_OUT" "$_BASHUNIT_COVERAGE_TOTAL_EXEC_OUT")
  fi

  if [ "$pct" -lt "$BASHUNIT_COVERAGE_MIN" ]; then
    local message
    if [ "$_BASHUNIT_COVERAGE_TOTAL_EXEC_OUT" -eq 0 ]; then
      # No executable source is a path/configuration failure, so an empty run must
      # not satisfy the coverage threshold or be described as measured low coverage.
      message=$(printf "%sCoverage gate failed: no executable lines were tracked%s\n%s" \
        "$_BASHUNIT_COLOR_FAILED" "$_BASHUNIT_COLOR_DEFAULT" \
        "Check --coverage-paths (BASHUNIT_COVERAGE_PATHS): it matched no shell file with executable code.")
    else
      message=$(printf "%sCoverage %d%% is below minimum %d%%%s" \
        "$_BASHUNIT_COLOR_FAILED" "$pct" "$BASHUNIT_COVERAGE_MIN" "$_BASHUNIT_COLOR_DEFAULT")
    fi
    # Under a machine --output the gate still speaks, but on stderr: on stdout
    # it would sit next to the JSON or XML document and break the parser.
    if bashunit::env::is_machine_output_enabled; then
      printf "%s\n" "$message" >&2
    else
      printf "%s\n" "$message"
    fi
    return 1
  fi

  return 0
}
