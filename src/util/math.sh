#!/usr/bin/env bash

function bashunit::math::calculate() {
  local expr="$*"

  if bashunit::dependencies::has_bc; then
    echo "$expr" | bashunit::dependencies::run bc
    return
  fi

  case "$expr" in
  *.*)
    if bashunit::dependencies::has_awk; then
      "$AWK" "BEGIN { print ($expr) }"
      return
    fi
    # Downgrade to integer math by stripping decimals
    expr=$(echo "$expr" | bashunit::dependencies::run sed -E 's/([0-9]+)\.[0-9]+/\1/g')
    ;;
  esac

  # Remove leading zeros from integers so $((...)) does not read them as octal.
  # Only fork sed when a leading zero is actually present — the common callers
  # (clock durations) never produce one, so the no-bc path stays fork-free.
  case "$expr" in
  0[0-9]* | *[!0-9.]0[0-9]*)
    expr=$(echo "$expr" | bashunit::dependencies::run sed -E 's/\b0*([1-9][0-9]*)/\1/g')
    ;;
  esac

  local result=$((expr))
  echo "$result"
}

_BASHUNIT_MATH_PADDED_OUT=""

##
# Pads $1 to exactly $2 decimal places into _BASHUNIT_MATH_PADDED_OUT, so a set
# of operands can be scaled against one shared power of ten. Pure string work,
# no fork and no arithmetic, so it is safe on any operand shape.
# Arguments: $1 - decimal operand, $2 - target number of decimal places
##
function bashunit::math::pad_to_slot() {
  local value=$1
  local places=$2

  case "$value" in
  *.*) ;;
  *) value="${value}." ;;
  esac

  local frac=${value#*.}
  while [ ${#frac} -lt "$places" ]; do
    frac="${frac}0"
  done

  _BASHUNIT_MATH_PADDED_OUT="${value%%.*}.$frac"
}

_BASHUNIT_MATH_DECIMALS_OUT=0

##
# Number of decimal places in $1 into _BASHUNIT_MATH_DECIMALS_OUT, or 0 when it
# has none. A slot rather than an echo: the caller needs this three times per
# assertion, and three `$( )` captures would cost more than the two `bc` forks
# this whole path exists to avoid.
# Arguments: $1 - decimal operand
##
function bashunit::math::decimals_to_slot() {
  local frac
  case "$1" in
  *.*)
    frac=${1#*.}
    _BASHUNIT_MATH_DECIMALS_OUT=${#frac}
    ;;
  *) _BASHUNIT_MATH_DECIMALS_OUT=0 ;;
  esac
}

_BASHUNIT_MATH_SCALED_L_OUT=""
_BASHUNIT_MATH_SCALED_R_OUT=""

##
# Scales two decimal operands to a common integer scale so they can be compared
# with plain `[ ]` arithmetic, writing them into
# _BASHUNIT_MATH_SCALED_L_OUT / _BASHUNIT_MATH_SCALED_R_OUT. No fork: the
# alternative is `bc` or `awk`, and both this and bashunit::math::is_le sit on a
# per-assertion path where that costs a subshell plus a process.
#
# Deliberately narrow. It handles a plain decimal with an optional sign and
# nothing else, and refuses anything it cannot represent exactly in 64-bit
# integer arithmetic, so callers keep their existing bc/awk chain as a fallback
# rather than this quietly returning a wrong answer.
#
# Arguments: $1 - left operand, $2 - right operand
# Returns: 0 and sets both slots, 1 when the pair must go to the fallback
##
function bashunit::math::scale_pair_to_slots() {
  local left=$1 right=$2

  # Exponent notation and anything non-numeric goes to the fallback.
  case "$left$right" in
  '' | *[!0-9.+-]* | *e* | *E*) return 1 ;;
  esac

  local left_sign=1 right_sign=1
  case "$left" in
  -*) left_sign=-1 left=${left#-} ;;
  +*) left=${left#+} ;;
  esac
  case "$right" in
  -*) right_sign=-1 right=${right#-} ;;
  +*) right=${right#+} ;;
  esac
  # A sign anywhere but the front is not a plain decimal.
  case "$left$right" in
  *-* | *+*) return 1 ;;
  esac

  local left_int left_frac right_int right_frac
  case "$left" in
  *.*) left_int=${left%%.*} left_frac=${left#*.} ;;
  *) left_int=$left left_frac="" ;;
  esac
  case "$right" in
  *.*) right_int=${right%%.*} right_frac=${right#*.} ;;
  *) right_int=$right right_frac="" ;;
  esac
  # A second dot survives the split above.
  case "$left_int$left_frac$right_int$right_frac" in
  *.*) return 1 ;;
  esac

  left_int=${left_int:-0}
  right_int=${right_int:-0}

  # Pad the shorter fraction so both sides share one scale.
  while [ ${#left_frac} -lt ${#right_frac} ]; do left_frac="${left_frac}0"; done
  while [ ${#right_frac} -lt ${#left_frac} ]; do right_frac="${right_frac}0"; done

  # 18 digits keeps the scaled value inside a signed 64-bit integer.
  if [ $((${#left_int} + ${#left_frac})) -gt 18 ] ||
    [ $((${#right_int} + ${#right_frac})) -gt 18 ]; then
    return 1
  fi

  # Strip leading zeros; $(( )) reads a leading zero as octal.
  while [ ${#left_int} -gt 1 ]; do
    case "$left_int" in 0*) left_int=${left_int#0} ;; *) break ;; esac
  done
  while [ ${#right_int} -gt 1 ]; do
    case "$right_int" in 0*) right_int=${right_int#0} ;; *) break ;; esac
  done
  local left_frac_value=${left_frac:-0} right_frac_value=${right_frac:-0}
  while [ ${#left_frac_value} -gt 1 ]; do
    case "$left_frac_value" in 0*) left_frac_value=${left_frac_value#0} ;; *) break ;; esac
  done
  while [ ${#right_frac_value} -gt 1 ]; do
    case "$right_frac_value" in 0*) right_frac_value=${right_frac_value#0} ;; *) break ;; esac
  done

  local power=1 i=0
  while [ "$i" -lt ${#left_frac} ]; do
    power=$((power * 10))
    i=$((i + 1))
  done

  _BASHUNIT_MATH_SCALED_L_OUT=$((left_sign * (left_int * power + left_frac_value)))
  _BASHUNIT_MATH_SCALED_R_OUT=$((right_sign * (right_int * power + right_frac_value)))
}

##
# Numeric <= comparison that tolerates decimal operands. Plain `[ -le ]`
# exits 2 ("integer expression expected") on a fractional value instead of
# comparing it, which silently mis-reports the wrong side as failing (see
# bashunit::benchmark::print_results, whose `@max_ms` annotation allows
# decimals).
# Arguments: $1 - left operand, $2 - right operand
# Returns: 0 when $1 <= $2, 1 otherwise
##
function bashunit::math::is_le() {
  local left="$1"
  local right="$2"

  if bashunit::math::scale_pair_to_slots "$left" "$right"; then
    [ "$_BASHUNIT_MATH_SCALED_L_OUT" -le "$_BASHUNIT_MATH_SCALED_R_OUT" ]
    return
  fi

  # More digits than the shell can count with, and awk has only 16. Two texts of
  # digits with the same length are in the order of their numbers.
  local left_sign=+ right_sign=+ places
  case "$left" in -*) left_sign=- ;; esac
  case "$right" in -*) right_sign=- ;; esac
  bashunit::math::decimals_to_slot "$left"
  places=$_BASHUNIT_MATH_DECIMALS_OUT
  bashunit::math::decimals_to_slot "$right"
  [ "$places" -ge "$_BASHUNIT_MATH_DECIMALS_OUT" ] || places=$_BASHUNIT_MATH_DECIMALS_OUT
  bashunit::math::pad_to_slot "${left#[+-]}" "$places"
  left=${_BASHUNIT_MATH_PADDED_OUT/./}
  bashunit::math::pad_to_slot "${right#[+-]}" "$places"
  right=${_BASHUNIT_MATH_PADDED_OUT/./}
  while [ "${#left}" -lt "${#right}" ]; do left="0$left"; done
  while [ "${#right}" -lt "${#left}" ]; do right="0$right"; done

  case "$left$right" in *[1-9]*) ;; *) return 0 ;; esac
  case "$left_sign$right_sign" in
  -+) return 0 ;;
  +-) return 1 ;;
  --) [[ ! "$left" < "$right" ]] ;;
  *) [[ ! "$left" > "$right" ]] ;;
  esac
}

_BASHUNIT_MATH_SUM_OUT=""

# Adds two numbers of digits only, of any length, in parts that fit into the shell.
function bashunit::math::sum_to_slot() {
  if [ "${#1}" -le 17 ] && [ "${#2}" -le 17 ]; then
    _BASHUNIT_MATH_SUM_OUT=$((10#$1 + 10#$2))
    return
  fi
  local left=$1 right=$2 sum="" carry=0 at
  while [ "${#left}" -lt "${#right}" ]; do left="0$left"; done
  while [ "${#right}" -lt "${#left}" ]; do right="0$right"; done
  while [ "${#left}" -gt 0 ]; do
    at=$((${#left} > 17 ? ${#left} - 17 : 0))
    # The 1 in front keeps the zeros behind it.
    carry=$((10#${left:at} + 10#${right:at} + carry + 100000000000000000))
    sum=${carry#?}$sum
    carry=$((${carry%?????????????????} - 1))
    left=${left:0:at} right=${right:0:at}
  done
  _BASHUNIT_MATH_SUM_OUT=$carry$sum
}

##
# Whether two decimals are not further apart than a third one, without a process and
# exact for any number of digits.
# Arguments: $1 and $2 - the decimals, $3 - how far they can be apart
##
function bashunit::math::is_within() {
  local left=$1 right=$2 delta=$3 places=0 number
  for number in "$left" "$right" "$delta"; do
    bashunit::math::decimals_to_slot "$number"
    [ "$_BASHUNIT_MATH_DECIMALS_OUT" -le "$places" ] || places=$_BASHUNIT_MATH_DECIMALS_OUT
  done
  # From here on, whole numbers of the smallest unit.
  bashunit::math::pad_to_slot "${left#+}" "$places"
  left=${_BASHUNIT_MATH_PADDED_OUT/./}
  bashunit::math::pad_to_slot "${right#+}" "$places"
  right=${_BASHUNIT_MATH_PADDED_OUT/./}
  bashunit::math::pad_to_slot "${delta#+}" "$places"
  delta=${_BASHUNIT_MATH_PADDED_OUT/./}

  case "$delta" in
  -*[1-9]*) return 1 ;;
  -*) delta=0 ;;
  esac
  case "$left $right" in
  -*" -"*) left=${left#-} right=${right#-} ;;
  *-*)
    bashunit::math::sum_to_slot "${left#-}" "${right#-}"
    bashunit::math::is_le "$_BASHUNIT_MATH_SUM_OUT" "$delta"
    return
    ;;
  esac
  bashunit::math::sum_to_slot "$left" "$delta"
  bashunit::math::is_le "$right" "$_BASHUNIT_MATH_SUM_OUT" || return 1
  bashunit::math::sum_to_slot "$right" "$delta"
  bashunit::math::is_le "$left" "$_BASHUNIT_MATH_SUM_OUT"
}

##
# Deterministically shuffles stdin lines (one item per line) with a Fisher-Yates
# driven by a seeded LCG (glibc constants). Same seed + same input always yields
# the same permutation, so a randomized run can be replayed via its seed.
# Self-contained (seeds a local state), so it is safe inside subshells/pipes and
# in --parallel where each test file shuffles in its own forked shell.
# Arguments: $1 - integer seed (non-numeric treated as 0)
##
function bashunit::math::shuffle() {
  local seed=$1
  case "$seed" in '' | *[!0-9]*) seed=0 ;; esac
  local state=$((seed & 2147483647))

  local -a items=()
  local n=0
  local line
  # `|| [ -n "$line" ]` keeps the final item when stdin has no trailing newline.
  while IFS= read -r line || [ -n "$line" ]; do
    items[n]=$line
    n=$((n + 1))
  done

  local i j tmp
  i=$((n - 1))
  while [ "$i" -gt 0 ]; do
    state=$(((1103515245 * state + 12345) & 2147483647))
    j=$((state % (i + 1)))
    tmp=${items[i]}
    items[i]=${items[j]}
    items[j]=$tmp
    i=$((i - 1))
  done

  local k=0
  while [ "$k" -lt "$n" ]; do
    printf '%s\n' "${items[k]}"
    k=$((k + 1))
  done
}

_BASHUNIT_MATH_MAX_COUNT=999999999
_BASHUNIT_MATH_COUNT_OUT=""

# Writes a whole number into the slot, without the leading zeros that make it octal in
# arithmetic. Returns 1 for any other text and for a number above the maximum.
# Arguments: $1 - text, $2 - maximum (default: _BASHUNIT_MATH_MAX_COUNT)
function bashunit::math::count_to_slot() {
  case "$1" in '' | *[!0-9]*) return 1 ;; esac
  local digits=${1#"${1%%[!0]*}"} max=${2:-$_BASHUNIT_MATH_MAX_COUNT}
  # As text, because the number may not fit into 64 bits.
  if [ "${#digits}" -gt "${#max}" ] || { [ "${#digits}" -eq "${#max}" ] && [ "$digits" \> "$max" ]; }; then
    return 1
  fi
  _BASHUNIT_MATH_COUNT_OUT=${digits:-0}
}

function bashunit::math::is_unsigned_decimal() {
  case "$1" in '' | . | *[!0-9.]* | *.*.*) return 1 ;; esac
}
