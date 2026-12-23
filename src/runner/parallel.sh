#!/usr/bin/env bash

# Returns 0 when this Bash supports `wait -n` (Bash 4.3+), 1 otherwise.
function bashunit::runner::_supports_wait_n() {
  local major="${BASH_VERSINFO[0]:-0}"
  local minor="${BASH_VERSINFO[1]:-0}"
  if [ "$major" -gt 4 ]; then
    return 0
  fi
  if [ "$major" -eq 4 ] && [ "$minor" -ge 3 ]; then
    return 0
  fi
  return 1
}

_BASHUNIT_RUNNER_RUNNING_JOBS_OUT=0

# Counts running background jobs into _BASHUNIT_RUNNER_RUNNING_JOBS_OUT. `jobs -pr`
# still needs one command substitution, but the line count is pure-bash, so this
# drops the extra `wc` fork per poll iteration on the parallel hot path.
function bashunit::runner::_count_running_jobs() {
  local running
  running=$(jobs -pr)
  if [ -z "$running" ]; then
    _BASHUNIT_RUNNER_RUNNING_JOBS_OUT=0
    return
  fi
  local newlines="${running//[!$'\n']/}"
  _BASHUNIT_RUNNER_RUNNING_JOBS_OUT=$((${#newlines} + 1))
}

# Waits for a process in a signal handler. A signal that comes at the moment when Bash 5.3
# learns of the end of a process makes it forget this end. For such a process, a `wait` returns
# only when no other child is left, and a later one without a number, also in a hook, never
# returns and prints an error all the time. The system does not know the process any more.
# Arguments: $1 - the process, which is a job of its own
function bashunit::runner::wait_in_handler() {
  if builtin kill -0 "$1" 2>/dev/null; then
    wait "$1" 2>/dev/null || true
  else
    disown "$1" 2>/dev/null || true
  fi
}

# Waits for all jobs of this shell, in a signal handler that has stopped them. `kill` does not
# help here, because `jobs` names the first process of a pipeline.
function bashunit::runner::wait_for_jobs_in_handler() {
  local IFS=$' \t\n' pid status
  for pid in $(jobs -p); do
    status=0
    wait "$pid" 2>/dev/null || status=$?
    if [ "$status" -eq 127 ]; then
      disown "$pid" 2>/dev/null || true
    fi
  done
}

function bashunit::runner::wait_for_job_slot() {
  local max_jobs="${BASHUNIT_PARALLEL_JOBS:-0}"
  if [ "$max_jobs" -le 0 ]; then
    return 0
  fi

  if bashunit::runner::_supports_wait_n; then
    # Bash 4.3+: block until any child exits. No polling, no sleep latency.
    bashunit::runner::_count_running_jobs
    while [ "$_BASHUNIT_RUNNER_RUNNING_JOBS_OUT" -ge "$max_jobs" ]; do
      wait -n 2>/dev/null || break
      bashunit::runner::_count_running_jobs
    done
    return 0
  fi

  # Bash 3.x fallback: adaptive poll starting at 50ms, growing to 200ms to
  # reduce `jobs -r` overhead on long-running tests while staying responsive.
  local delay="0.05"
  local iterations=0
  while true; do
    bashunit::runner::_count_running_jobs
    if [ "$_BASHUNIT_RUNNER_RUNNING_JOBS_OUT" -lt "$max_jobs" ]; then
      break
    fi
    "$_BASHUNIT_SLEEP" "$delay"
    iterations=$((iterations + 1))
    if [ "$iterations" -eq 4 ]; then
      delay="0.1"
    elif [ "$iterations" -eq 20 ]; then
      delay="0.2"
    fi
  done
}

function bashunit::runner::spinner() {
  if [ ! -t 1 ] || bashunit::env::is_no_progress_enabled || bashunit::env::is_machine_output_enabled; then
    return
  fi

  if bashunit::env::is_simple_output_enabled; then
    printf "\n"
  fi

  local delay=0.1
  local spin_chars="|/-\\"
  while true; do
    local i
    for ((i = 0; i < ${#spin_chars}; i++)); do
      printf "\r%s" "${spin_chars:$i:1}"
      "$_BASHUNIT_SLEEP" "$delay"
    done
  done
}
