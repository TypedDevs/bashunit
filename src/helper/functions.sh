#!/usr/bin/env bash

# Generic shell-function utilities.

# `declare` of Bash 3.0 refuses the name of a function that is no identifier, such
# as `lib::rows`, although Bash can call it. There, `type` finds the function and
# only the file tells its line.
if [ "$_BASHUNIT_BASH_GE_31" = 1 ]; then
  function bashunit::helper::is_function() {
    declare -F -- "$1" >/dev/null 2>&1
  }

  function bashunit::helper::function_source() {
    declare -f -- "$1"
  }

  # Prints "<name> <line> <file>" of each function. Call it in a subshell: Bash 4.4
  # and newer clear errtrace and functrace, which strict error tracing requires,
  # when extdebug ends.
  # Arguments: $1 - the file that defines them, $@ - names
  function bashunit::helper::function_places() {
    shift
    shopt -s extdebug
    declare -F -- "$@" 2>/dev/null
  }
else
  function bashunit::helper::is_function() {
    [ "$(type -t -- "$1" 2>/dev/null)" = function ]
  }

  function bashunit::helper::function_source() {
    local definition
    definition="$(type -- "$1")"
    printf '%s\n' "${definition#*$'\n'}"
  }

  function bashunit::helper::function_places() {
    local file=$1 name line IFS=$' \t\n'
    shift
    shopt -s extdebug
    declare -F -- "$@" 2>/dev/null
    # Only a name that `declare` refuses is worth a scan of the file. Spelled out,
    # because a range such as a-z also has an ñ in some languages.
    case "$*" in
    *[!abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_\ ]*) ;;
    *) return 0 ;;
    esac
    # Like `declare`, only the last definition of a name.
    bashunit::helper::scan_script "$_BASHUNIT_HELPER_AWK_DEFINED_NAME"'
      (name = defined_name($0)) ~ /[^A-Za-z0-9_]/ { lines[name] = NR }
      END { for (name in lines) print name, lines[name] }
    ' "$file"
    while read -r name line; do
      case " $* " in
      *" $name "*) printf '%s %s %s\n' "$name" "$line" "$file" ;;
      esac
    done <<EOF
$_BASHUNIT_HELPER_SCAN_OUT
EOF
  }
fi

# Arguments: $1 - eg: "do_something"
#
function bashunit::helper::execute_function_if_exists() {
  local fn_name="$1"

  if bashunit::helper::is_function "$fn_name"; then
    "$fn_name"
    return $?
  fi

  return 0
}


# Arguments: $1 - eg: "do_something"
#
function bashunit::helper::unset_if_exists() {
  unset "$1" 2>/dev/null
}

