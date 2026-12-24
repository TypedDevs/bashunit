#!/usr/bin/env bash

# Prints a value in base64, or with "nul" as it is, with "_" and a NUL behind it. `read` can
# take a NUL for a part of an unfinished UTF-8 letter in front of it.
# Arguments: $1 - the value, $2 - base64 or nul
function bashunit::runner::print_provider_value() {
  if [ "$2" = nul ]; then
    printf '%s_\0' "$1"
  else
    printf '%s\n' "$(bashunit::helper::encode_base64 "$1")"
  fi
}

# Prints each value of a row.
# Arguments: $1 - the row, $2 - base64 (default) or nul
function bashunit::runner::parse_data_provider_args() {
  local input="$1"
  local current_arg=""
  local in_quotes=false
  local had_quotes=false # Track if arg was quoted (to preserve empty quoted strings)
  local quote_char=""
  local ansi_quoted=false raw=""
  local escaped=false
  local IFS=$' \t\n'
  local i=0
  local arg=""
  local output_format="${2:-base64}"
  local -a args=()
  local args_count=0

  # Check for unescaped shell metacharacters that would break eval or cause
  # globbing. Combines the leading-metachar case and the embedded-metachar
  # case into a single regex to avoid a second grep subprocess per call.
  local has_metachar=false
  if [ "$(echo "$input" | "$GREP" -cE '(^|[^\])[|&;*]' || true)" -gt 0 ]; then
    has_metachar=true
  fi

  # An odd trailing backslash escapes eval's closing parenthesis.
  local trailing="${input##*[!\\]}"
  if [ $((${#trailing} % 2)) -eq 1 ]; then
    has_metachar=true
  fi

  # Syntax errors in eval exit its shell; serialize there so expansions run only once.
  if [ "$has_metachar" = false ] && (
    local -a eval_args=()
    local eval_args_count=0
    local arg
    # MSYS reparses compound array assignments and drops expanded carriage returns.
    eval 'for arg in '"$input"'; do
      eval_args[eval_args_count]="$arg"
      eval_args_count=$((eval_args_count + 1))
    done' 2>/dev/null || exit 1
    [ "$eval_args_count" -gt 0 ] || exit 1
    local last_idx=$((eval_args_count - 1))
    if [ -z "${eval_args[$last_idx]}" ]; then
      unset 'eval_args[$last_idx]'
    fi
    for arg in "${eval_args[@]+"${eval_args[@]}"}"; do
      bashunit::runner::print_provider_value "$arg" "$output_format"
    done
  ); then
    return 0
  fi

  # Fallback: parse args from the input string into an array, respecting quotes and escapes
  local i
  for ((i = 0; i < ${#input}; i++)); do
    local char="${input:$i:1}"
    if [ "$ansi_quoted" = true ]; then
      case "$char" in
      "\\") raw="$raw${input:$i:2}" && i=$((i + 1)) ;;
      "'")
        # Bash knows all of its escapes, such as \E and \001. The text cannot end the quotes.
        eval "current_arg=\"\$current_arg\"\$'$raw'"
        ansi_quoted=false
        ;;
      *) raw="$raw$char" ;;
      esac
    elif [ "$escaped" = true ]; then
      case "$char" in
      t) current_arg="$current_arg"$'\t' ;;
      n) current_arg="$current_arg"$'\n' ;;
      *) current_arg="$current_arg$char" ;;
      esac
      escaped=false
    elif [ "$char" = "\\" ]; then
      escaped=true
    elif [ "$in_quotes" = false ]; then
      case "$char" in
      "$")
        # Handle $'...' syntax
        if [ "${input:$i:2}" = "$'" ]; then
          ansi_quoted=true
          had_quotes=true
          raw=""
          # Skip the $
          i=$((i + 1))
        else
          current_arg="$current_arg$char"
        fi
        ;;
      "'" | '"')
        in_quotes=true
        had_quotes=true
        quote_char="$char"
        ;;
      " " | $'\t')
        # Add if non-empty OR if was quoted (to preserve empty quoted strings like '')
        if [ -n "$current_arg" ] || [ "$had_quotes" = true ]; then
          args[args_count]="$current_arg"
          args_count=$((args_count + 1))
        fi
        current_arg=""
        had_quotes=false
        ;;
      *)
        current_arg="$current_arg$char"
        ;;
      esac
    elif [ "$char" = "$quote_char" ]; then
      in_quotes=false
      quote_char=""
    else
      current_arg="$current_arg$char"
    fi
  done
  if [ "$in_quotes" = true ] || [ "$ansi_quoted" = true ]; then
    return 2
  fi
  if [ -n "$current_arg" ] || [ "$had_quotes" = true ]; then
    args[args_count]="$current_arg"
    args_count=$((args_count + 1))
  fi
  # As above, only the empty text that data_set writes at the end is no value.
  if [ "$args_count" -gt 0 ] && [ -z "${args[args_count - 1]}" ]; then
    args_count=$((args_count - 1))
    unset 'args[args_count]'
  fi
  local arg
  for arg in ${args+"${args[@]}"}; do
    bashunit::runner::print_provider_value "$arg" "$output_format"
  done
}
