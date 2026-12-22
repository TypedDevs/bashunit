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

  while true; do
    bashunit::watch::wait_for_change "$tool" "${_BASHUNIT_WATCH_PATHS[@]}"
    printf "\n%s[change detected — re-running tests]%s\n\n" \
      "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
    bashunit::watch::run_tests "$path" "${extra_args[@]+"${extra_args[@]}"}"
  done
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

# Arguments: $1 - the tool, $@ - files and folders
function bashunit::watch::wait_for_change() {
  local tool="$1" path only_shell_files=true
  shift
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
    local sentinel
    sentinel="$(bashunit::temp_dir watch)/sentinel"
    while true; do
      : >"$sentinel"
      sleep "${BASHUNIT_WATCH_INTERVAL:-2}"
      if [ -n "$(bashunit::watch::_poll_changes "$sentinel" "$@")" ]; then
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
      --event modify,create,delete,move \
      "${filters[@]+"${filters[@]}"}" \
      "$@" 2>/dev/null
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
      "$@" 2>/dev/null
    ;;
  esac
}
