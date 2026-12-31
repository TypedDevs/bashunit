#!/usr/bin/env bash

# Parsing the @revs/@its/@max_ms markers above a bench function.

# Reports a marker with a value that bashunit cannot use, instead of running a different
# benchmark. Always returns 1.
# Arguments: $1 - the comment, $2 - the marker, $3 - what is allowed
function bashunit::benchmark::reject_marker() {
  printf "%sError: @%s in '%s' is not a valid value, use %s.%s\n" \
    "${_BASHUNIT_COLOR_FAILED}" "$2" "$1" "$3" "${_BASHUNIT_COLOR_DEFAULT}" >&2
  return 1
}

# Prints the value behind a marker, such as 5 for "# @revs=5, @its=2". The caller has to check
# it: this can be 1.5, 1,000 or 1e3, which must not be read as 1.
# Arguments: $1 - the comment, $2 - the marker
function bashunit::benchmark::annotation_number() {
  echo "$1" | bashunit::dependencies::run env LC_ALL=C sed -e "/@$2=/!d" \
    -e "s/.*@$2=\([^@[:space:]]*\).*/\1/" -e 's|[.,;:)/]*$||'
}

_BASHUNIT_BENCH_MARKER_COUNT_OUT=1

# Writes the value of the first of these markers that the comment has into the slot, or 1.
# Arguments: $1 - the comment, $@ - the names of the marker
function bashunit::benchmark::marker_count_to_slot() {
  local annotation=$1 marker value
  shift
  _BASHUNIT_BENCH_MARKER_COUNT_OUT=1
  for marker in "$@"; do
    case "$annotation" in *"@$marker="*) ;; *) continue ;; esac
    value=$(bashunit::benchmark::annotation_number "$annotation" "$marker")
    if ! bashunit::math::count_to_slot "$value" || [ "$_BASHUNIT_MATH_COUNT_OUT" -eq 0 ]; then
      bashunit::benchmark::reject_marker "$annotation" "$marker" \
        "a whole number from 1 to $_BASHUNIT_MATH_MAX_COUNT"
      return 1
    fi
    _BASHUNIT_BENCH_MARKER_COUNT_OUT=$_BASHUNIT_MATH_COUNT_OUT
    return 0
  done
}

function bashunit::benchmark::parse_annotations() {
  local fn_name=$1
  local script=$2
  local revs its max_ms=""

  bashunit::helper::scan_script "$_BASHUNIT_HELPER_AWK_DEFINED_NAME"'
    defined_name($0) == "'"$fn_name"'" { print prev; exit }
    { prev = $0 }
  ' "$script"
  local annotation=$_BASHUNIT_HELPER_SCAN_OUT

  bashunit::benchmark::marker_count_to_slot "$annotation" revs revolutions || return 1
  revs=$_BASHUNIT_BENCH_MARKER_COUNT_OUT
  bashunit::benchmark::marker_count_to_slot "$annotation" its iterations || return 1
  its=$_BASHUNIT_BENCH_MARKER_COUNT_OUT

  case "$annotation" in
  *"@max_ms="*)
    max_ms=$(bashunit::benchmark::annotation_number "$annotation" max_ms)
    max_ms=${max_ms%ms}
    if ! bashunit::math::is_unsigned_decimal "$max_ms"; then
      bashunit::benchmark::reject_marker "$annotation" max_ms "a number such as 50 or 1.5"
      return 1
    fi
    ;;
  esac

  if [ -n "$max_ms" ]; then
    echo "$revs" "$its" "$max_ms"
  else
    echo "$revs" "$its"
  fi
}

