#!/usr/bin/env bash

_BASHUNIT_STR_STRIPPED_OUT=""

# Random alphanumeric string without a fork. Here and not in globals.sh, because
# scratch.sh calls it at source time.
function bashunit::random_str() {
  local length=${1:-6}
  local chars='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
  local str=''
  local i
  for ((i = 0; i < length; i++)); do
    str="$str${chars:RANDOM%${#chars}:1}"
  done
  echo "$str"
}

_BASHUNIT_STR_TRIMMED_OUT=""

# Writes $1 without the newlines at its end into the slot. Asked with `case`: on
# Bash 3 the expansion takes seconds for a long text that does not end with one.
function bashunit::str::trim_newlines_to_slot() {
  _BASHUNIT_STR_TRIMMED_OUT=$1
  while :; do
    case "$_BASHUNIT_STR_TRIMMED_OUT" in
    *$'\n') _BASHUNIT_STR_TRIMMED_OUT=${_BASHUNIT_STR_TRIMMED_OUT%$'\n'} ;;
    *) return 0 ;;
    esac
  done
}

_BASHUNIT_STR_LPAD_OUT=""

##
# Right-aligns $2 in a field of $1 characters, into _BASHUNIT_STR_LPAD_OUT.
#
# Two bodies, because `printf -v` needs Bash 3.1 and a capture forks, see
# adrs/adr-013-bash-version-gated-fast-paths.md. Both have to give the same text.
#
# Arguments: $1 - the field width, $2 - the value to pad
##
if [ "$_BASHUNIT_BASH_GE_31" = 1 ]; then
  function bashunit::str::lpad_to_slot() {
    printf -v _BASHUNIT_STR_LPAD_OUT "%${1}s" "$2"
  }
else
  function bashunit::str::lpad_to_slot() {
    _BASHUNIT_STR_LPAD_OUT=$(printf "%${1}s" "$2")
  }
fi

# Strips ANSI escape codes and control characters, into _BASHUNIT_STR_STRIPPED_OUT.
function bashunit::str::strip_ansi_to_slot() {
  local input="$1"
  # Plain text needs no process.
  case "$input" in
  *[[:cntrl:]]*) ;;
  *)
    _BASHUNIT_STR_STRIPPED_OUT=$input
    return
    ;;
  esac
  # Without sed for a short text, because each result line comes here. Strips the CSI
  # sequences first and then the other control bytes. Only up to a length, because Bash
  # is slow at replacing in a long text.
  if [ "${#input}" -le 1024 ]; then
    local out="" rest="$input" params
    while :; do
      case "$rest" in
      *$'\x1b'\[*)
        out="$out${rest%%$'\x1b'\[*}"
        rest="${rest#*$'\x1b'\[}"
        params=""
        while :; do
          case "$rest" in
          [0-9\;]*)
            params="$params${rest%"${rest#?}"}"
            rest="${rest#?}"
            ;;
          *) break ;;
          esac
        done
        case "$rest" in
        # Same finals sed strips; anything else keeps its printable residue
        # (the ESC itself falls to the control-byte sweep, exactly like sed).
        m* | K*) rest="${rest#?}" ;;
        *) out="${out}[${params}" ;;
        esac
        ;;
      *)
        out="$out$rest"
        break
        ;;
      esac
    done
    _BASHUNIT_STR_STRIPPED_OUT=${out//[[:cntrl:]]/}
    return
  fi
  # sed reads lines, so a long text keeps its newlines.
  _BASHUNIT_STR_STRIPPED_OUT=$(printf '%s' "$input" |
    bashunit::str::edit_bytes $'s/\x1b\\[[0-9;]*[mK]//g; s/[[:cntrl:]]//g')
}

# The same, but a short text keeps its lines as well, for people to read. Newlines at both
# ends are cut.
function bashunit::str::strip_ansi_lines_to_slot() {
  local rest=$1 lines=""
  while [ "${#rest}" -le 1024 ]; do
    case "$rest" in *$'\n'*) ;; *) break ;; esac
    bashunit::str::strip_ansi_to_slot "${rest%%$'\n'*}"
    [ -z "$lines$_BASHUNIT_STR_STRIPPED_OUT" ] || lines="$lines$_BASHUNIT_STR_STRIPPED_OUT"$'\n'
    rest=${rest#*$'\n'}
  done
  bashunit::str::strip_ansi_to_slot "$rest"
  bashunit::str::trim_newlines_to_slot "$lines$_BASHUNIT_STR_STRIPPED_OUT"
  _BASHUNIT_STR_STRIPPED_OUT=$_BASHUNIT_STR_TRIMMED_OUT
}

# Runs sed for a text of the user. In the C locale: in another one, the sed of macOS stops at
# a byte that is no character, and two texts that differ are both empty.
# Arguments: $1 - the commands
function bashunit::str::edit_bytes() {
  bashunit::dependencies::run env LC_ALL=C sed -E "$1"
}

# Prints a text as one word for the shell. Before Bash 4.3, %q does not quote a tilde, and the
# text becomes the home folder.
function bashunit::str::print_quoted() {
  # Nor does it print anything for an empty text on Bash 3.0.
  [ -n "$1" ] || { printf "''"; return 0; }
  local rest=$1
  if [ "$((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1]))" -lt 403 ]; then
    # With a control character, the whole text is in quotes.
    case "$1" in
    *[[:cntrl:]]*) ;;
    *)
      while :; do
        case "$rest" in *'~'*) ;; *) break ;; esac
        case "$rest" in '~'*) ;; *) printf '%q' "${rest%%'~'*}" ;; esac
        printf '\\~'
        rest=${rest#*'~'}
      done
      [ -n "$rest" ] || return 0
      ;;
    esac
  fi
  printf '%q' "$rest"
}

_BASHUNIT_STR_WORD_OUT=""

# Writes a text as one word for the shell into the slot, for people to read. Bash 3.2 breaks
# letters outside ASCII into bytes with %q, although the shell needs no quotes for them.
function bashunit::str::word_to_slot() {
  case "$1" in
  '' | *[[:space:][:cntrl:]\"\'\\\$\`\&\|\;\(\)\<\>\*\?\[\]\{\}~#!^]*)
    _BASHUNIT_STR_WORD_OUT=$(printf '%q' "$1")
    ;;
  *) _BASHUNIT_STR_WORD_OUT=$1 ;;
  esac
}

_BASHUNIT_STR_CUT_OUT=""
# The first byte of a letter with two, three and four bytes, and the ones that follow.
# Not in the function: `declare -f` prints them as text that the awk of macOS refuses.
_BASHUNIT_STR_TWO_BYTES=$'\300-\337'
_BASHUNIT_STR_THREE_BYTES=$'\340-\357'
_BASHUNIT_STR_FOUR_BYTES=$'\360-\367'
_BASHUNIT_STR_NEXT_BYTES=$'\200-\277'

# Cuts a text that is longer than a width and ends it with "…". A text that fits stays
# as it is, others lose their colors, because the end of these is cut off as well.
# Arguments: $1 - text, $2 - width
function bashunit::str::cut_to_slot() {
  _BASHUNIT_STR_CUT_OUT=$1
  local text=$1 letter=$'\303\251'
  case "$text" in
  *$'\033'*)
    bashunit::str::strip_ansi_to_slot "$text"
    text=$_BASHUNIT_STR_STRIPPED_OUT
    ;;
  esac
  # Not by its length: Bash 3.0 can count bytes and still cut whole letters.
  local start=${text:0:$2}
  [ "$start" != "$text" ] || return 0

  # Without a UTF-8 locale, Bash cuts between bytes. Drop a letter that lost some.
  if [ "${letter:0:1}" != "$letter" ]; then
    local rest=$start following=0
    while :; do
      case "$rest" in
      *[$_BASHUNIT_STR_NEXT_BYTES]) rest=${rest%?} following=$((following + 1)) ;;
      *) break ;;
      esac
    done
    case "$following$rest" in
    1*[$_BASHUNIT_STR_TWO_BYTES] | 2*[$_BASHUNIT_STR_THREE_BYTES] | 3*[$_BASHUNIT_STR_FOUR_BYTES]) ;;
    *[$_BASHUNIT_STR_TWO_BYTES$_BASHUNIT_STR_THREE_BYTES$_BASHUNIT_STR_FOUR_BYTES]) start=${rest%?} ;;
    esac
  fi
  _BASHUNIT_STR_CUT_OUT="${start}…"
}

# A run of spaces, doubled on demand. Padding is a slice of it, because
# `printf -v` needs Bash 3.1.
_BASHUNIT_STR_SPACES="        "
_BASHUNIT_STR_RPAD_OUT=""

# Write padding to _BASHUNIT_STR_RPAD_OUT without a newline.
function bashunit::str::rpad_to_slot() {
  local left_text="$1"
  local right_word="$2"
  local width_padding="${3:-$TERMINAL_WIDTH}"
  # Subtract 1 more to account for the extra space
  local padding=$((width_padding - ${#right_word} - 1))
  if ((padding < 0)); then
    padding=0
  fi

  bashunit::str::strip_ansi_to_slot "$left_text"
  local clean_left_text=$_BASHUNIT_STR_STRIPPED_OUT

  local is_truncated=false
  # If the visible left text exceeds the padding, truncate it and add "..."
  if [ ${#clean_left_text} -gt $padding ]; then
    local truncation_length=$((padding < 3 ? 0 : padding - 3))
    clean_left_text="${clean_left_text:0:$truncation_length}"
    is_truncated=true
  fi

  local result_left_text
  local remaining_space
  if $is_truncated; then
    # Rebuild char-by-char with ANSI codes intact, applying the truncation.
    result_left_text=""
    local i=0
    local j=0
    while [ $i -lt ${#clean_left_text} ] && [ $j -lt ${#left_text} ]; do
      local char="${clean_left_text:$i:1}"
      local original_char="${left_text:$j:1}"

      # If the current character is part of an ANSI sequence, skip it and copy it
      if [ "$original_char" = $'\x1b' ]; then
        while [ "${left_text:$j:1}" != "m" ] && [ $j -lt ${#left_text} ]; do
          result_left_text="$result_left_text${left_text:$j:1}"
          ((++j))
        done
        result_left_text="$result_left_text${left_text:$j:1}" # Append the final 'm'
        ((++j))
      elif [ "$char" = "$original_char" ]; then
        # Match the actual character
        result_left_text="$result_left_text$char"
        ((++i))
        ((++j))
      else
        ((++j))
      fi
    done
    result_left_text="$result_left_text..."
    # 1: due to a blank space
    # 3: due to the appended ...
    remaining_space=$((width_padding - ${#clean_left_text} - ${#right_word} - 1 - 3))
  else
    # Not truncated: the visible text fits, so the original (ANSI intact) is
    # already correct — skip the per-character rebuild entirely.
    result_left_text="$left_text"
    remaining_space=$((width_padding - ${#clean_left_text} - ${#right_word} - 1))
  fi

  # Ensure the right word is placed exactly at the far right of the screen
  # filling the remaining space with padding
  if [ $remaining_space -lt 0 ]; then
    remaining_space=0
  fi

  while [ ${#_BASHUNIT_STR_SPACES} -lt "$remaining_space" ]; do
    _BASHUNIT_STR_SPACES="$_BASHUNIT_STR_SPACES$_BASHUNIT_STR_SPACES"
  done

  _BASHUNIT_STR_RPAD_OUT="${result_left_text}${_BASHUNIT_STR_SPACES:0:$remaining_space} $right_word"
}

##
# Escapes $1 for HTML: &, <, > and ". Multi-line input keeps its lines.
#
# For both HTML writers: the test report and the coverage pages.
#
# awk, not ${var//&/&amp;}: from Bash 5.2 on, a bare `&` in the replacement is the matched
# text, and `\&` leaves a backslash on 3.2. The same rule applies to gsub, hence the
# escaped \\& below.
# Arguments: $1 - the text to escape
##
function bashunit::str::html_escape() {
  printf '%s' "$1" | "$AWK" '{
    gsub(/&/, "\\&amp;")
    gsub(/</, "\\&lt;")
    gsub(/>/, "\\&gt;")
    gsub(/"/, "\\&quot;")
    print
  }'
}
