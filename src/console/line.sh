#!/usr/bin/env bash

# The output primitive every result line goes through.

_BASHUNIT_TOTAL_TESTS_COUNT=0

# Bash writes each line of a text on its own, so in a parallel run, the lines of another
# worker could get in between. With these options, dd writes it in one step. Others, such as
# cat, let the system copy it, which can overwrite what another worker writes to the same file.
function bashunit::console_results::print_in_one_piece() {
  case "$1" in
  *$'\n'*)
    if bashunit::parallel::is_enabled && [ -n "$_BASHUNIT_PARALLEL_DD" ] &&
      "$_BASHUNIT_PARALLEL_DD" bs=1048576 conv=notrunc 2>/dev/null <<<"$1"; then
      return 0
    fi
    ;;
  esac
  printf '%s\n' "$1"
}

# Emit one progress entry in verbose or simple mode. Rendering stays in
# console code so state owns counters and payloads without a parallel call cycle.
# Arguments are the test type and an already formatted line.
function bashunit::console_results::print_line() {
  local type=$1
  local line=$2

  ((_BASHUNIT_TOTAL_TESTS_COUNT++)) || true

  bashunit::state::add_test_output "$type" "$line"

  if [ -n "$_BASHUNIT_STATE_OUTPUT" ]; then
    # Who captures the text of an assertion looks at it, so it is the same in each mode.
    if [ "$BASH_SUBSHELL" -gt "$_BASHUNIT_STATE_SUBSHELL_DEPTH" ] && ! bashunit::state::prints_to_output 1; then
      bashunit::console_results::print_in_one_piece "$line"
      return
    fi
    if [ -n "$_BASHUNIT_HOOK_DEPTH" ]; then
      # What a hook of the file prints says why it failed. In a data provider, it would be data.
      [ -z "$_BASHUNIT_ENV_FILE_CODE" ] || bashunit::console_results::print_in_one_piece "$line"
      return
    fi
    # The error that the file cannot be loaded has the text.
    case "$_BASHUNIT_ENV_FILE_CODE$_BASHUNIT_LOADING_BOOTSTRAP:$type" in ?*:fail*) return ;; esac
  fi

  if bashunit::env::is_no_progress_enabled; then
    return
  fi

  # The other formats render one document at the end of the run, so a progress
  # char here would sit in front of it and break the parser.
  if bashunit::env::is_machine_output_enabled; then
    return
  fi

  if ! bashunit::env::is_simple_output_enabled; then
    bashunit::console_results::print_in_one_piece "$line"
    return
  fi

  local char
  case "$type" in
  successful) char="." ;;
  failure) char="${_BASHUNIT_COLOR_FAILED}F${_BASHUNIT_COLOR_DEFAULT}" ;;
  failed) char="${_BASHUNIT_COLOR_FAILED}F${_BASHUNIT_COLOR_DEFAULT}" ;;
  failed_snapshot) char="${_BASHUNIT_COLOR_FAILED}F${_BASHUNIT_COLOR_DEFAULT}" ;;
  skipped) char="${_BASHUNIT_COLOR_SKIPPED}S${_BASHUNIT_COLOR_DEFAULT}" ;;
  incomplete) char="${_BASHUNIT_COLOR_INCOMPLETE}I${_BASHUNIT_COLOR_DEFAULT}" ;;
  snapshot) char="${_BASHUNIT_COLOR_SNAPSHOT}N${_BASHUNIT_COLOR_DEFAULT}" ;;
  risky) char="${_BASHUNIT_COLOR_RISKY}R${_BASHUNIT_COLOR_DEFAULT}" ;;
  error) char="${_BASHUNIT_COLOR_FAILED}E${_BASHUNIT_COLOR_DEFAULT}" ;;
  *) char="?" && bashunit::log "warning" "unknown test type '$type'" ;;
  esac

  if bashunit::parallel::is_enabled; then
    printf "%s" "$char"
  else
    if ((_BASHUNIT_TOTAL_TESTS_COUNT % 50 == 0)); then
      printf "%s\n" "$char"
    else
      printf "%s" "$char"
    fi
  fi
}
