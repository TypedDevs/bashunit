#!/usr/bin/env bash

# bashunit watch mode
# Watches test and source files for changes and re-runs tests automatically.
# Requires: inotifywait (inotify-tools) on Linux, or fswatch on macOS.

function bashunit::watch::_command_exists() {
  command -v "$1" &>/dev/null
}

function bashunit::watch::is_available() {
  if bashunit::watch::_command_exists inotifywait; then
    echo "inotifywait"
  elif bashunit::watch::_command_exists fswatch; then
    echo "fswatch"
  else
    echo "polling"
  fi
}

# The files and folders in which a change starts the next run.
_BASHUNIT_WATCH_PATHS=()

# Arguments: $1 - a path of the run, such as tests, a_test.sh::test_one or a_test.sh:12
function bashunit::watch::add_path() {
  bashunit::helper::parse_file_path_filter "$1"
  local path=$_BASHUNIT_HELPER_PARSED_PATH_OUT
  # A pattern can match more files later, so watch their folder.
  case "$path" in
  *"*"*)
    path=${path%%"*"*}
    case "$path" in
    */*) path=${path%/*}/ ;;
    *) path=. ;;
    esac
    ;;
  esac
  _BASHUNIT_WATCH_PATHS[${#_BASHUNIT_WATCH_PATHS[@]}]=$path
}

# Watches _BASHUNIT_WATCH_PATHS, or the path of the run when there are none, and src.
# Arguments: $1 - a path of the run, $@ - more paths and the options of the run
function bashunit::watch::run() {
  local path="${1:-.}"
  shift
  # Declare and assign separately: bash 3.0 does not expand a compound array
  # assignment attached to `local`, it collapses "$@" into one literal element.
  local extra_args
  extra_args=("$@")

  if [ "${#_BASHUNIT_WATCH_PATHS[@]}" -eq 0 ]; then
    _BASHUNIT_WATCH_PATHS=("$path")
  fi
  # The tests are about this code. `bashunit test --watch` includes it as well.
  if [ -d src ]; then
    _BASHUNIT_WATCH_PATHS[${#_BASHUNIT_WATCH_PATHS[@]}]=src
  fi

  local tool
  tool=$(bashunit::watch::is_available)

  if [ "$tool" = "polling" ]; then
    bashunit::watch::_print_polling_notice "${_BASHUNIT_WATCH_PATHS[*]}"
  else
    printf "%sbashunit --watch%s  watching: %s\n\n" \
      "${_BASHUNIT_COLOR_PASSED}" "${_BASHUNIT_COLOR_DEFAULT}" "${_BASHUNIT_WATCH_PATHS[*]}"
  fi

  # Run once immediately before entering the watch loop
  bashunit::watch::run_tests "$path" "${extra_args[@]+"${extra_args[@]}"}"

  local status
  while true; do
    if ! bashunit::watch::wait_for_change "$tool" "${_BASHUNIT_WATCH_PATHS[@]}"; then
      printf "\n%s%s failed: %s%s\nLooking for changes every %ss instead.\n" "${_BASHUNIT_COLOR_SKIPPED}" \
        "$tool" "${_BASHUNIT_WATCH_ERROR_OUT:-no reason given}" "${_BASHUNIT_COLOR_DEFAULT}" \
        "${BASHUNIT_WATCH_INTERVAL:-2}"
      tool=polling
      continue
    fi
    printf "\n%s[change detected — re-running tests]%s\n\n" \
      "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
    bashunit::watch::wait_for_files "${_BASHUNIT_WATCH_PATHS[@]}"
    # The first run ended well, so the options are right. A later one can end with an error
    # because a file is gone. Only Ctrl-C, or another signal to the run, ends the watch.
    status=0
    bashunit::watch::run_tests "$path" "${extra_args[@]+"${extra_args[@]}"}" || status=$?
    [ "$status" -ne 130 ] || return "$status"
  done
}

# Editors save in steps: they move the file away or empty it, and then write the new one.
# Waits a moment, and up to a second for what is gone.
function bashunit::watch::wait_for_files() {
  local tries=0
  sleep 0.1
  while [ "$tries" -lt 10 ] && [ "$(bashunit::watch::_count_missing "$@")" -gt 0 ]; do
    sleep 0.1
    tries=$((tries + 1))
  done
}

function bashunit::watch::_count_missing() {
  local path missing=0
  for path in "$@"; do
    [ -e "$path" ] || missing=$((missing + 1))
  done
  echo "$missing"
}

function bashunit::watch::run_tests() {
  local path="$1"
  shift
  local extra_args
  extra_args=("$@")
  local exact_id=false
  while [ $# -gt 0 ]; do
    if [ "$1" = '--id' ]; then
      exact_id=true
      break
    fi
    if bashunit::main::option_takes_value "$1" && [ $# -gt 1 ]; then
      shift
    fi
    shift
  done
  if [ "$exact_id" = false ]; then
    extra_args=("$path" "${extra_args[@]+"${extra_args[@]}"}")
  fi
  # Re-invoke bashunit test so state resets cleanly each run.
  _BASHUNIT_WATCH_PARENT_PID=$$ "$BASHUNIT_ROOT_DIR/bashunit" test "${extra_args[@]+"${extra_args[@]}"}"
}

function bashunit::watch::_print_polling_notice() {
  local path="$1"
  printf "%sbashunit --watch%s  polling: %s (every %ss)\n\n" \
    "${_BASHUNIT_COLOR_PASSED}" "${_BASHUNIT_COLOR_DEFAULT}" \
    "$path" "${BASHUNIT_WATCH_INTERVAL:-2}"
  printf "  No 'inotifywait' or 'fswatch' found; using pure-shell polling.\n"
  printf "  Install one for instant triggers:\n"
  printf "    Linux:  sudo apt install inotify-tools\n"
  printf "    macOS:  brew install fswatch\n\n"
}

# Lists the shell files that changed in a folder, and any other file that is watched by
# its name. Non-empty output means a rerun is due. `find -newer` is POSIX and avoids
# the GNU/BSD `stat` flag divergence.
# Arguments: $1 - a file from the start of the wait, $@ - files and folders
function bashunit::watch::_poll_changes() {
  local sentinel="$1" path
  shift
  for path in "$@"; do
    if [ -f "$path" ]; then
      find "$path" -newer "$sentinel" -print 2>/dev/null
    else
      find -H "$path" -name '*.sh' -newer "$sentinel" -print 2>/dev/null
    fi
  done
}

_BASHUNIT_WATCH_ERROR_OUT=""

# Returns 1 when the tool failed, with its error in the slot.
# Arguments: $1 - the tool, $@ - files and folders
function bashunit::watch::wait_for_change() {
  local tool="$1" path only_shell_files=true folder missing status=0
  shift
  folder="$(bashunit::temp_dir watch)"
  missing=$(bashunit::watch::_count_missing "$@")
  # The tools only watch what is there.
  [ "$missing" -eq 0 ] || tool=polling
  local -a filters=()
  # The tools have one filter for all paths, which would also hide a file like this.
  for path in "$@"; do
    case "$path" in
    *.sh) ;;
    *) [ ! -f "$path" ] || only_shell_files=false ;;
    esac
  done

  case "$tool" in
  polling)
    while true; do
      : >"$folder/sentinel"
      sleep "${BASHUNIT_WATCH_INTERVAL:-2}"
      if [ -n "$(bashunit::watch::_poll_changes "$folder/sentinel" "$@")" ] ||
        [ "$(bashunit::watch::_count_missing "$@")" -ne "$missing" ]; then
        return 0
      fi
    done
    ;;
  inotifywait)
    if [ "$only_shell_files" = true ]; then
      filters=(--include '.*\.sh$')
    fi
    inotifywait \
      --quiet \
      --recursive \
      --event modify,create,delete,move,move_self,delete_self \
      "${filters[@]+"${filters[@]}"}" \
      "$@" 2>"$folder/errors" || status=$?
    ;;
  fswatch)
    if [ "$only_shell_files" = true ]; then
      filters=(--include='.*\.sh$' --exclude='.*')
    fi
    # fswatch outputs one line per event; we only need the first one
    fswatch \
      --recursive \
      "${filters[@]+"${filters[@]}"}" \
      --one-event \
      "$@" 2>"$folder/errors" || status=$?
    ;;
  esac
  [ "$status" -ne 0 ] || return 0
  _BASHUNIT_WATCH_ERROR_OUT=$(head -n 1 "$folder/errors")
  return 1
}
