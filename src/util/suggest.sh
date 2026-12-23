#!/usr/bin/env bash

# "Did you mean" for names that do not exist. For error paths only: each call starts
# processes.

# Prints the line of stdin that is most like a word, or nothing when none is close.
#
# In this order: one change, such as a wrong letter. A name with more words, as
# assert_file_exists for assert_exists, or with longer ones, as assert_equals for
# assert_eq. More changes, if the name is long. A name with fewer words.
# Arguments: $1 - the word
function bashunit::suggest::closest() {
  _BASHUNIT_SUGGEST_WORD="$1" bashunit::dependencies::run env LC_ALL=C awk '
    # How many changes turn a into b: a character more, less or different, or two that
    # changed places. Any number from "enough" on is good for the caller, so it only looks at
    # places that are less than that apart, and stops when two rows have nothing below it.
    function count_changes(a, b, enough,    i, j, m, n, first, last, value, least, before, changes) {
      m = length(a); n = length(b)
      for (j = 0; j <= enough + 1; j++) changes[0, j] = j
      for (i = 1; i <= m; i++) {
        first = (i > enough ? i - enough : 1); last = (i + enough < n ? i + enough : n)
        changes[i, first - 1] = i
        before = least; least = enough
        for (j = first; j <= last; j++) {
          value = changes[i - 1, j - 1] + (substr(a, i, 1) != substr(b, j, 1))
          if (changes[i - 1, j] + 1 < value) value = changes[i - 1, j] + 1
          if (changes[i, j - 1] + 1 < value) value = changes[i, j - 1] + 1
          if (i > 1 && j > 1 && substr(a, i - 1, 2) == substr(b, j, 1) substr(b, j - 1, 1) &&
              changes[i - 2, j - 2] + 1 < value) {
            value = changes[i - 2, j - 2] + 1
          }
          changes[i, j] = value
          if (value < least) least = value
        }
        changes[i, last + 1] = enough
        if (least >= enough && before >= enough) return enough
      }
      return changes[m, n]
    }
    # The part of a name that tells it from the others of its kind.
    function rest_of(name) {
      sub(/^(-+|assert_|bashunit::)/, "", name)
      return name
    }
    function kind_of(name) {
      return substr(name, 1, length(name) - length(rest_of(name)))
    }
    function split_words(name, list) {
      sub(/^[_-]+/, "", name)
      return split(name, list, /[_-]+/)
    }
    # The place of the last word of a in b, when each word of a starts one of b in the
    # same order. With exact, they have to be the same.
    function find_words(a, m, b, n, exact,    i, j) {
      for (i = j = 1; i <= m; i++) {
        while (j <= n && (exact ? b[j] != a[i] : index(b[j], a[i]) != 1)) j++
        if (j++ > n) return 0
      }
      return j - 1
    }
    function has_not(name) {
      return ("_" name "_") ~ /[_-](no|not|never|without|skip|exclude)[_-]/
    }
    BEGIN {
      word = tolower(ENVIRON["_BASHUNIT_SUGGEST_WORD"])
      rest = rest_of(word)
      kind = kind_of(word)
      word_count = split_words(word, words)
      # A plain word can be a program that is not installed, so it has to be closer.
      limit = 1
      if (rest ~ /[_-]/ || kind != "") limit += (length(rest) > 7) + (length(rest) > 15)
      best = limit + 1
    }
    {
      name = tolower($0)
      if (has_not(name) != has_not(word)) next
      other = (kind == "" ? name : rest_of(name))
      difference = length(other) - length(rest)
      if (length(rest) > 2 && (kind == "" || kind_of(name) == kind) && difference < best && -difference < best) {
        changes = count_changes(rest, other, best)
        if (changes < best) {
          best = changes
          closest = $0
        }
      }
      # A single word is only enough where all names are of one kind.
      if (word_count < 2 && kind !~ /^-/) next
      if (length(rest) < 2) next
      name_count = split_words(name, name_words)
      place = find_words(words, word_count, name_words, name_count, 0)
      if (place && place == name_count && name_count == word_count) {
        if (same == "" || length($0) < length(same)) same = $0
      } else if (place && place == name_count) {
        if (longer == "" || length($0) < length(longer)) longer = $0
      } else if (place && place == word_count) {
        beginning = $0
        beginnings++
      } else if (name_count > 1 && find_words(name_words, name_count, words, word_count, 1)) {
        if (length($0) > length(shorter)) shorter = $0
      }
    }
    END {
      if (closest != "" && best < 2) print closest
      else if (same != "") print same
      else if (longer != "" && !beginnings) print longer
      else if (beginnings == 1) print beginning
      else if (closest != "") print closest
      else if (shorter != "") print shorter
    }
  '
}

# Prints the function that was meant by a name that does not exist: an assertion, a
# helper of bashunit, or a function of the project.
# Arguments: $1 - the name
function bashunit::suggest::closest_function() {
  local name=$1 names closest=""
  # Other frameworks write assertEquals.
  case "$name" in
  *[ABCDEFGHIJKLMNOPQRSTUVWXYZ]*)
    name=$(printf '%s\n' "$name" | bashunit::dependencies::run env LC_ALL=C sed 's/\([a-z0-9]\)\([A-Z]\)/\1_\2/g' |
      bashunit::dependencies::run tr 'ABCDEFGHIJKLMNOPQRSTUVWXYZ' 'abcdefghijklmnopqrstuvwxyz')
    ;;
  esac
  for closest in "$name" "${name#bashunit::}" "bashunit::$name" "bashunit::${name#bashunit:}"; do
    if [ "$closest" != "$1" ] && bashunit::helper::is_function "$closest"; then
      printf '%s\n' "$closest"
      return 0
    fi
  done
  # What bats, bats-assert and shunit2 call it.
  case "$name" in
  assert) closest=assert_true ;;
  assert_output) closest=assert_same ;;
  assert_line) closest=assert_contains ;;
  assert_regex | assert_regexp) closest=assert_matches ;;
  assert_fail | assert_failure) closest=assert_unsuccessful_code ;;
  assert_status) closest=assert_exit_code ;;
  assert_ne | assert_neq) closest=assert_not_equals ;;
  assert_gt | assert_greater) closest=assert_greater_than ;;
  assert_ge | assert_gte) closest=assert_greater_or_equal_than ;;
  assert_lt | assert_less) closest=assert_less_than ;;
  assert_le | assert_lte) closest=assert_less_or_equal_than ;;
  assert_null | assert_is_empty) closest=assert_empty ;;
  assert_not_null | assert_is_not_empty) closest=assert_not_empty ;;
  refute) closest=assert_false ;;
  refute_output | refute_line) closest=assert_not_contains ;;
  refute_regex | refute_regexp) closest=assert_not_matches ;;
  stub) closest=bashunit::mock ;;
  *) closest="" ;;
  esac
  if [ -n "$closest" ]; then
    printf '%s\n' "$closest"
    return 0
  fi

  # A short word is more likely a program that is not installed.
  case "$name" in
  *_* | ?????*) ;;
  *) return 0 ;;
  esac
  names=$(
    shopt -s extglob
    compgen -A function -X '@(_*|test_*|set_up*|tear_down*|bashunit::*)'
  ) || true
  closest=$(bashunit::suggest::closest "$name" <<<"$names")
  if [ -z "$closest" ]; then
    names=$(
      shopt -s extglob
      compgen -A function -X '@(!(bashunit::*)|bashunit::_*|bashunit::*::*)'
    ) || true
    closest=$(bashunit::suggest::closest "bashunit::${name#bashunit::}" <<<"$names")
  fi
  [ -z "$closest" ] || printf '%s\n' "$closest"
}

# Prints the assertion that was meant, with the prefix only if the name has it.
# Arguments: $1 - the name, such as "equal" or "assert_equal"
function bashunit::suggest::closest_assertion() {
  local closest
  closest=$(compgen -A function assert_ | bashunit::suggest::closest "assert_${1#assert_}")
  case "$1" in
  assert_*) ;;
  *) closest=${closest#assert_} ;;
  esac
  [ -z "$closest" ] || printf '%s\n' "$closest"
}

# Prints the option of `test` or `bench` that was meant.
# Arguments: $1 - the option, $2 - the subcommand
function bashunit::suggest::closest_option() {
  local options
  options=$({
    if [ "$2" = bench ]; then
      bashunit::console_header::print_bench_help
    else
      bashunit::console_header::print_test_help
    fi
  } | "$AWK" '
    {
      for (i = 1; i <= NF; i++) {
        if ($i !~ /^--/) continue
        sub(/[^-A-Za-z].*/, "", $i)
        print $i
      }
    }
  ')
  local name=${1%%=*} closest=""
  # What other test runners call it.
  case "$name" in
  --bail | --fail-fast) closest=--stop-on-failure ;;
  --env-file) closest=--env ;;
  --grep) closest=--filter ;;
  --junit | --xml | --report-xml) closest=--report-junit ;;
  --quiet) closest=--failures-only ;;
  --shuffle) closest=--random-order ;;
  --update-snapshots) closest=--snapshot-update ;;
  --retries) closest=--retry ;;
  --workers | --threads | --processes) closest=--jobs ;;
  --format | --formatter | --reporter) closest=--output ;;
  esac
  case $'\n'"$options"$'\n' in
  *$'\n'"${closest:-none}"$'\n'*) ;;
  *) closest=$(bashunit::suggest::closest "$name" <<<"$options") ;;
  esac
  [ -z "$closest" ] || printf '%s\n' "$closest"
}

# Prints the path that was meant, or "bashunit <subcommand>".
# Arguments: $1 - the missing path, $2 - subcommands that can stand there, one per line
function bashunit::suggest::closest_path() {
  local folder="" missing=${1%/} name rest entry closest
  # As far as the path exists.
  while :; do
    name=${missing%%/*}
    rest=${missing#"$name"}
    [ -n "$rest" ] && [ -d "$folder$name/" ] || break
    folder="$folder$name/"
    missing=${rest#/}
  done

  for entry in "$name" "${name%.*}"; do
    if [ -z "$rest" ] && [ -f "$folder${entry}_test.sh" ]; then
      printf '%s\n' "$folder${entry}_test.sh"
      return 0
    fi
  done

  [ -z "$folder$rest" ] || set -- "$1" ""
  closest=$({
    [ -z "$2" ] || printf '%s\n' "$2"
    for entry in "$folder"*; do
      printf '%s\n' "${entry#"$folder"}"
    done
  } | bashunit::suggest::closest "$name")
  if [ -z "$closest" ]; then
    return 0
  elif [ -e "$folder$closest$rest" ]; then
    printf '%s\n' "$folder$closest$rest"
  elif [ -e "$folder$closest" ]; then
    printf '%s\n' "$folder$closest"
  else
    printf 'bashunit %s\n' "$closest"
  fi
}
