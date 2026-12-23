#!/usr/bin/env bash

# Line capture: DEBUG-trap and xtrace engines, buffering, teardown and parallel merge.

# In-memory buffer for coverage data (reduces file I/O)


# Field separator inside an xtrace PS4 prefix. A control character keeps the
# parse correct for paths containing spaces or colons.
_BASHUNIT_COVERAGE_XTRACE_FS=$'\034'
_BASHUNIT_COVERAGE_LINE='${LINENO:-}'
# The depth of the shell of the test, to see whether a command runs in a subshell. Before Bash
# 4.4, a <( ... ) does not change it. So each command is recorded there like one in a subshell,
# with a "?" behind the line when it is not sure.
_BASHUNIT_COVERAGE_DEPTH=0
_BASHUNIT_COVERAGE_NOT_SURE="?"
_BASHUNIT_COVERAGE_IS_SUBSHELL='(BASH_SUBSHELL>_BASHUNIT_COVERAGE_DEPTH)'
if [ "${BASH_VERSINFO[0]}" -lt 4 ] || { [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -lt 4 ]; }; then
  _BASHUNIT_COVERAGE_LINE="$_BASHUNIT_COVERAGE_LINE\${_BASHUNIT_COVERAGE_NOT_SURE:$_BASHUNIT_COVERAGE_IS_SUBSHELL}"
  _BASHUNIT_COVERAGE_IS_SUBSHELL=1
fi
# The function and the start of a command in a subshell, and nothing in the shell of the test:
# the line that Bash reports for a command in a $( ... ) is often wrong, see substitutions_awk.sh.
_BASHUNIT_COVERAGE_FUNCTION="\${FUNCNAME[0]:0:$_BASHUNIT_COVERAGE_IS_SUBSHELL*200}"
_BASHUNIT_COVERAGE_COMMAND="\${BASH_COMMAND:0:$_BASHUNIT_COVERAGE_IS_SUBSHELL*100}"
# Bash replicates only PS4's *first* character once per nesting level, so the
# literal '|' that follows it always marks where the path begins, whatever the
# trace depth.
_BASHUNIT_COVERAGE_XTRACE_PS4='@|${BASH_SOURCE}'"$_BASHUNIT_COVERAGE_XTRACE_FS"
_BASHUNIT_COVERAGE_XTRACE_PS4="$_BASHUNIT_COVERAGE_XTRACE_PS4$_BASHUNIT_COVERAGE_LINE"
_BASHUNIT_COVERAGE_XTRACE_PS4="$_BASHUNIT_COVERAGE_XTRACE_PS4$_BASHUNIT_COVERAGE_XTRACE_FS"
_BASHUNIT_COVERAGE_XTRACE_PS4="$_BASHUNIT_COVERAGE_XTRACE_PS4$_BASHUNIT_COVERAGE_FUNCTION"
_BASHUNIT_COVERAGE_XTRACE_PS4="$_BASHUNIT_COVERAGE_XTRACE_PS4$_BASHUNIT_COVERAGE_XTRACE_FS"
_BASHUNIT_COVERAGE_XTRACE_PS4="$_BASHUNIT_COVERAGE_XTRACE_PS4$_BASHUNIT_COVERAGE_COMMAND"
_BASHUNIT_COVERAGE_XTRACE_PS4="$_BASHUNIT_COVERAGE_XTRACE_PS4$_BASHUNIT_COVERAGE_XTRACE_FS "

# Per-shell xtrace state. Empty FD means the xtrace engine is not active, which
# is what disable_trap dispatches on.
_BASHUNIT_COVERAGE_XTRACE_FD=""
_BASHUNIT_COVERAGE_XTRACE_FILE=""
_BASHUNIT_COVERAGE_XTRACE_SAVED_PS4=""

# Return slots for _resolve_output_files
_BASHUNIT_COVERAGE_DATA_TARGET_OUT=""
_BASHUNIT_COVERAGE_HITS_TARGET_OUT=""


# Name kept from the trap-only era: this is the seam runner/exec.sh and
# runner/hooks.sh already call around every test body and lifecycle hook.
function bashunit::coverage::enable_trap() {
  if ! bashunit::env::is_coverage_enabled; then
    return 0
  fi

  local engine="${_BASHUNIT_COVERAGE_ENGINE_RESOLVED:-}"
  if [ -z "$engine" ]; then
    engine=$(bashunit::coverage::resolve_engine)
  fi

  _BASHUNIT_COVERAGE_DEPTH=$BASH_SUBSHELL
  if [ "$engine" = "xtrace" ]; then
    bashunit::coverage::_enable_xtrace
    return 0
  fi

  # Enable trap inheritance into functions
  set -T

  # Set DEBUG trap to record line execution
  # Use ${VAR:-} to handle unset variables when set -u is active (in subshells)
  #
  # The `case` runs inside the trap, before any function call: a line from a
  # file no coverage path can admit is rejected there instead of paying a call
  # into record_line to be rejected inside it.
  # shellcheck disable=SC2064  # the body is built here on purpose: what must
  # survive to trap time is the ${BASH_SOURCE}/${LINENO} inside the
  # single-quoted string, and the glob has to be baked in as syntax.
  local record='bashunit::coverage::record_line "${BASH_SOURCE[0]:-}"'
  record="$record \"$_BASHUNIT_COVERAGE_LINE\" \"$_BASHUNIT_COVERAGE_COMMAND\" \"$_BASHUNIT_COVERAGE_FUNCTION\""
  if [ -n "${_BASHUNIT_COVERAGE_TRAP_GLOB:-}" ]; then
    # The alternation has to reach the trap as syntax, not as an expanded
    # variable: `case $x in $pattern)` does not split a `|` that arrived
    # through a parameter.
    local guarded='case "${BASH_SOURCE[0]:-}" in '
    guarded="$guarded${_BASHUNIT_COVERAGE_TRAP_GLOB}) $record ;; esac"
    # shellcheck disable=SC2064
    trap "$guarded" DEBUG
  else
    # shellcheck disable=SC2064
    trap "$record" DEBUG
  fi
}

function bashunit::coverage::disable_trap() {
  if [ -n "$_BASHUNIT_COVERAGE_XTRACE_FD" ]; then
    bashunit::coverage::_disable_xtrace
    return 0
  fi

  trap - DEBUG
  set +T
}

# Point xtrace at a per-worker trace file and mark the test boundary.
#
# The trace is *appended to and never parsed here*: parsing per test costs an
# awk fork plus a full pass per test, which measured ~27x the cost of capturing
# and cancelled the engine's whole reason to exist. Attribution that the trap
# engine reads from globals is written into the trace as a sentinel instead, and
# bashunit::coverage::finalize does one pass over everything after the run.
#
# Concurrent workers only ever run within a single test file, so the dispatcher
# ordinal that already names their .result files also keeps traces apart —
# BASHPID is Bash 4.0+ and banned by the compatibility gate.
function bashunit::coverage::_enable_xtrace() {
  local coverage_dir="${_BASHUNIT_COVERAGE_DATA_FILE%/*}"
  _BASHUNIT_COVERAGE_XTRACE_FILE="${coverage_dir}/xtrace.$$.${_BASHUNIT_RUNNER_RESULT_ORDINAL:-0}.trace"

  exec {_BASHUNIT_COVERAGE_XTRACE_FD}>>"$_BASHUNIT_COVERAGE_XTRACE_FILE"

  local test_ctx=""
  if [ -n "${_BASHUNIT_COVERAGE_CURRENT_TEST_FILE:-}" ] &&
    [ -n "${_BASHUNIT_COVERAGE_CURRENT_TEST_FN:-}" ]; then
    test_ctx="${_BASHUNIT_COVERAGE_CURRENT_TEST_FILE}:${_BASHUNIT_COVERAGE_CURRENT_TEST_FN}"
  fi
  builtin printf '%sTEST%s%s\n' "$_BASHUNIT_COVERAGE_XTRACE_FS" \
    "$_BASHUNIT_COVERAGE_XTRACE_FS" "$test_ctx" >&"$_BASHUNIT_COVERAGE_XTRACE_FD"

  _BASHUNIT_COVERAGE_XTRACE_SAVED_PS4="${PS4:-}"
  BASH_XTRACEFD=$_BASHUNIT_COVERAGE_XTRACE_FD
  PS4=$_BASHUNIT_COVERAGE_XTRACE_PS4
  set -x
}

# Stop tracing and undo anything the test body may have changed. Restoring PS4
# is what keeps a test that sets its own xtrace from corrupting later traces.
function bashunit::coverage::_disable_xtrace() {
  set +x
  PS4=$_BASHUNIT_COVERAGE_XTRACE_SAVED_PS4

  local fd="$_BASHUNIT_COVERAGE_XTRACE_FD"
  _BASHUNIT_COVERAGE_XTRACE_FD=""
  _BASHUNIT_COVERAGE_XTRACE_FILE=""

  unset BASH_XTRACEFD
  exec {fd}>&-
}


# Reads a line of a trace into trace_path, trace_line, trace_function, trace_command, which
# ends with the separator when it is complete, and trace_test, which only the records of the
# trap engine have. Returns 0 for any other line.
_BASHUNIT_COVERAGE_XTRACE_READ_AWK='
BEGIN { FS = fsc }
function bu_read_trace(   rest) {
  if (NF < 4 || $1 !~ /^@+[|]./) { return 0 }
  trace_path = substr($1, index($1, "|") + 1)
  trace_line = $2
  trace_function = $3
  trace_command = $4
  trace_test = ""
  # The rest of a command with several lines stands on the lines behind this one.
  if (trace_command == "" || NF == 4) { return 1 }

  rest = $5
  if (rest ~ /^[=-]/) {
    trace_test = substr(rest, 2)
  } else if (rest ~ /^ (for|case|select|\(\() / && substr(trace_command, 1, 2) != substr(rest, 2, 2)) {
    # Before Bash 5.3, BASH_COMMAND still is the command before these.
    trace_command = substr(rest, 2, 100)
  }
  if (length(trace_command) < 100 && rest !~ /^-/) { trace_command = trace_command fsc }
  return 1
}
'

# Collect the distinct source paths a trace mentions, so the shell can make the
# should_track decision awk cannot, and the distinct commands of subshells.
_BASHUNIT_COVERAGE_XTRACE_PATHS_AWK='
bu_read_trace() {
  if (!(trace_path in seen)) { seen[trace_path] = 1; print trace_path }
  if (trace_command != "") {
    command = trace_path fsc trace_line fsc trace_function fsc trace_command
    if (!(command in seen_commands)) { seen_commands[command] = 1; print command > commands_out }
  }
}
'

# Emit hit records, attributing each to the test named by the last sentinel.
_BASHUNIT_COVERAGE_XTRACE_EMIT_AWK='
FILENAME == map_file {
  if ($2 != "-") { tracked[$1] = $2 }
  next
}
FILENAME == lines_file {
  real_line[substr($0, length($1) + 2)] = $1
  next
}
$1 == "" && $2 == "TEST" { ctx = $3; next }
bu_read_trace() && trace_path in tracked {
  line = trace_line
  if (trace_command != "") {
    key = trace_path fsc line fsc trace_function fsc trace_command
    if (key in real_line) { line = real_line[key] }
  }
  record = tracked[trace_path] ":" (line + 0)
  print record >> data_out
  if (trace_test != "" || ctx != "") { print record "|" (trace_test != "" ? trace_test : ctx) >> hits_out }
}
'


##
# Fold every trace into the hit records the reports read. The trap engine only
# leaves one for commands in a subshell. Must be called after the last test and
# before aggregate_parallel, from the main shell.
##
function bashunit::coverage::finalize() {
  bashunit::coverage::invalidate_hits_aggregation
  [ -n "$_BASHUNIT_COVERAGE_DATA_FILE" ] || return 0

  local coverage_dir="${_BASHUNIT_COVERAGE_DATA_FILE%/*}"
  local -a traces=()
  local trace
  for trace in "$coverage_dir"/xtrace.*.trace; do
    [ -f "$trace" ] || continue
    traces[${#traces[@]}]="$trace"
  done
  [ "${#traces[@]}" -gt 0 ] || return 0

  local map_file="${coverage_dir}/xtrace-map.dat"
  local paths_file="${coverage_dir}/xtrace-paths.dat"
  local commands_file="${coverage_dir}/xtrace-commands.dat"
  local lines_file="${coverage_dir}/xtrace-lines.dat"
  : >"$map_file"
  : >"$commands_file"
  : >"$lines_file"

  env LC_ALL=C "$AWK" -v fsc="$_BASHUNIT_COVERAGE_XTRACE_FS" -v commands_out="$commands_file" \
    "$_BASHUNIT_COVERAGE_XTRACE_READ_AWK$_BASHUNIT_COVERAGE_XTRACE_PATHS_AWK" "${traces[@]}" >"$paths_file"

  local path
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    if bashunit::coverage::should_track "$path"; then
      builtin printf '%s\034%s\n' "$path" \
        "$(bashunit::coverage::normalize_path "$path")" >>"$map_file"
    else
      builtin printf '%s\034-\n' "$path" >>"$map_file"
    fi
  done <"$paths_file"

  if [ -s "$commands_file" ]; then
    bashunit::coverage::awk_real_lines "$map_file" "$commands_file" >"$lines_file"
  fi

  env LC_ALL=C "$AWK" \
    -v map_file="$map_file" \
    -v lines_file="$lines_file" \
    -v fsc="$_BASHUNIT_COVERAGE_XTRACE_FS" \
    -v data_out="$_BASHUNIT_COVERAGE_DATA_FILE" \
    -v hits_out="$_BASHUNIT_COVERAGE_TEST_HITS_FILE" \
    "$_BASHUNIT_COVERAGE_XTRACE_READ_AWK$_BASHUNIT_COVERAGE_XTRACE_EMIT_AWK" \
    "$map_file" "$lines_file" "${traces[@]}"

  rm -f "$paths_file" "$commands_file" "$lines_file" "${traces[@]}"
}

# Leaves a command of a subshell to finalize, which looks for its line.
# Arguments: $1 - source file, $2 - the line that Bash reports, $3 - the start of the command,
#   $4 - the function
function bashunit::coverage::_trace_command() {
  local command=${3%%$'\n'*} complete="=" test=""
  if [ "$command" != "$3" ] || [ "${#3}" -ge 100 ]; then
    complete="-"
  fi
  if [ -n "${_BASHUNIT_COVERAGE_CURRENT_TEST_FN:-}" ]; then
    test="${_BASHUNIT_COVERAGE_CURRENT_TEST_FILE:-}:$_BASHUNIT_COVERAGE_CURRENT_TEST_FN"
  fi
  builtin printf '@|%s\034%s\034%s\034%s\034%s%s\n' "$1" "$2" "$4" "$command" "$complete" "$test" \
    >>"${_BASHUNIT_COVERAGE_DATA_FILE%/*}/xtrace.$$.subshells.trace"
}

# Arguments: $1 - source file, $2 - line, and maybe in a subshell $3 - the start of the
#   command, $4 - the function
function bashunit::coverage::record_line() {
  local file="$1"
  local lineno="$2"

  # Skip if no file or line
  { [ -z "$file" ] || [ -z "$lineno" ]; } && return 0

  # Skip if coverage data file doesn't exist (trap inherited by child process)
  [ -z "$_BASHUNIT_COVERAGE_DATA_FILE" ] && return 0

  # One cache, not two: the decision and the normalized path live under a
  # single key, so a line pays the ${file//[^a-zA-Z0-9]/_} key rebuild once
  # instead of twice. Value is "0" or "1 <normalized path>".
  local entry="" decision="" normalized_file=""
  if bashunit::coverage::lookup_get "_BASHUNIT_COVLOOKUP_FILE_" "$file"; then
    entry="$_BASHUNIT_COVERAGE_LOOKUP_OUT"
    decision="${entry%% *}"
    [ "$decision" = "0" ] && return 0
    normalized_file="${entry#* }"
  else
    if bashunit::coverage::should_track "$file"; then
      decision=1
      normalized_file=$(bashunit::coverage::normalize_path "$file")
      bashunit::coverage::lookup_put "_BASHUNIT_COVLOOKUP_FILE_" "$file" \
        "1 $normalized_file"
    else
      bashunit::coverage::lookup_put "_BASHUNIT_COVLOOKUP_FILE_" "$file" "0"
      return 0
    fi
  fi

  if [ -n "${3-}" ]; then
    bashunit::coverage::_trace_command "$normalized_file" "$lineno" "$3" "$4"
    return 0
  fi

  # Append each hit immediately because an in-memory buffer dies with its test
  # subshell. Single-line writes also interleave better between parallel workers.
  # builtin printf prevents a test double from shadowing the coverage writer.
  bashunit::coverage::_resolve_output_files
  builtin printf '%s:%s\n' "$normalized_file" "$lineno" \
    >>"$_BASHUNIT_COVERAGE_DATA_TARGET_OUT"

  if [ -n "${_BASHUNIT_COVERAGE_CURRENT_TEST_FILE:-}" ] &&
    [ -n "${_BASHUNIT_COVERAGE_CURRENT_TEST_FN:-}" ]; then
    builtin printf '%s:%s|%s:%s\n' "$normalized_file" "$lineno" \
      "$_BASHUNIT_COVERAGE_CURRENT_TEST_FILE" "$_BASHUNIT_COVERAGE_CURRENT_TEST_FN" \
      >>"$_BASHUNIT_COVERAGE_HITS_TARGET_OUT"
  fi

  # The report must not read counts that predate these records.
  _BASHUNIT_COVERAGE_HITS_AGGREGATED=false
  _BASHUNIT_COVERAGE_HITS_BY_LINE_FILE=""
}

# Resolve the parallel-safe destinations for hit records into the return slots
# _BASHUNIT_COVERAGE_DATA_TARGET_OUT and _BASHUNIT_COVERAGE_HITS_TARGET_OUT.
function bashunit::coverage::_resolve_output_files() {
  # Cache the parallel check to avoid function calls
  if [ -z "$_BASHUNIT_COVERAGE_IS_PARALLEL" ]; then
    if bashunit::parallel::is_enabled; then
      _BASHUNIT_COVERAGE_IS_PARALLEL="yes"
    else
      _BASHUNIT_COVERAGE_IS_PARALLEL="no"
    fi
  fi

  if [ "$_BASHUNIT_COVERAGE_IS_PARALLEL" = "yes" ]; then
    _BASHUNIT_COVERAGE_DATA_TARGET_OUT="${_BASHUNIT_COVERAGE_DATA_FILE}.$$"
    _BASHUNIT_COVERAGE_HITS_TARGET_OUT="${_BASHUNIT_COVERAGE_TEST_HITS_FILE}.$$"
  else
    _BASHUNIT_COVERAGE_DATA_TARGET_OUT="$_BASHUNIT_COVERAGE_DATA_FILE"
    _BASHUNIT_COVERAGE_HITS_TARGET_OUT="$_BASHUNIT_COVERAGE_TEST_HITS_FILE"
  fi
}

# Invalidate earlier aggregation so the report can read all recorded hits.
function bashunit::coverage::flush_buffer() {
  bashunit::coverage::invalidate_hits_aggregation
}

function bashunit::coverage::aggregate_parallel() {
  bashunit::coverage::invalidate_hits_aggregation
  # Aggregate per-process coverage files created during parallel execution
  local base_file="$_BASHUNIT_COVERAGE_DATA_FILE"
  local tracked_base="$_BASHUNIT_COVERAGE_TRACKED_FILES"
  local test_hits_base="$_BASHUNIT_COVERAGE_TEST_HITS_FILE"

  # Find and merge all per-process coverage data files
  # Use nullglob to handle case when no files match
  local pid_files pid_file
  pid_files=$(ls -1 "${base_file}."* 2>/dev/null) || true
  if [ -n "$pid_files" ]; then
    while IFS= read -r pid_file; do
      [ -f "$pid_file" ] || continue
      cat "$pid_file" >>"$base_file"
      rm -f "$pid_file"
    done <<<"$pid_files"
  fi

  # Find and merge all per-process tracked files lists
  pid_files=$(ls -1 "${tracked_base}."* 2>/dev/null) || true
  if [ -n "$pid_files" ]; then
    while IFS= read -r pid_file; do
      [ -f "$pid_file" ] || continue
      cat "$pid_file" >>"$tracked_base"
      rm -f "$pid_file"
    done <<<"$pid_files"
  fi

  # Find and merge all per-process test hits files
  if [ -n "$test_hits_base" ]; then
    pid_files=$(ls -1 "${test_hits_base}."* 2>/dev/null) || true
    if [ -n "$pid_files" ]; then
      while IFS= read -r pid_file; do
        [ -f "$pid_file" ] || continue
        cat "$pid_file" >>"$test_hits_base"
        rm -f "$pid_file"
      done <<<"$pid_files"
    fi
  fi

  # Deduplicate tracked files
  if [ -f "$tracked_base" ]; then
    sort -u "$tracked_base" -o "$tracked_base"
  fi
}

function bashunit::coverage::cleanup() {
  if [ -n "$_BASHUNIT_COVERAGE_DATA_FILE" ]; then
    local coverage_dir
    coverage_dir=$(dirname "$_BASHUNIT_COVERAGE_DATA_FILE")
    rm -rf "$coverage_dir"
  fi
}
