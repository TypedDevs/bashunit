#!/usr/bin/env bash

# Functions that look like a test or a hook but never run, such as `testLogin` or
# `setUp`. The run is green without them, so it lists them at the end.

# Lines "<file>:<line>\t<name>\t<name that runs>".
_BASHUNIT_RUNNER_LOOKALIKES=""

# Prints "<name>\t<name that runs>" for the names that look like a test or a hook.
# Arguments: $1 - names of functions, one per line
function bashunit::runner::names_that_run() {
  bashunit::dependencies::run env LC_ALL=C awk '
    function add_hooks(hook, keys,    count, list, i) {
      count = split(keys, list, " ")
      for (i = 1; i <= count; i++) hooks[list[i]] = hook
    }
    BEGIN {
      add_hooks("set_up", "setup beforeeach beforetest")
      add_hooks("tear_down", "teardown aftereach aftertest")
      add_hooks("set_up_before_script", "setupbeforescript setupbeforeclass beforeall beforeclass " \
        "beforescript setupall setupfile setupsuite onetimesetup")
      add_hooks("tear_down_after_script", "teardownafterscript teardownafterclass afterall afterclass " \
        "afterscript teardownall teardownfile teardownsuite onetimeteardown")
    }
    {
      name = ""
      key = tolower($0)
      gsub(/[_-]/, "", key)
      if (key in hooks) {
        name = hooks[key]
      } else if ($0 !~ /^test_/ && $0 ~ /^(test|Test|TEST)[[:upper:][:digit:]_-]/) {
        rest = substr($0, 5)
        sub(/^[_-]/, "", rest)
        name = "test_" tolower(substr(rest, 1, 1)) substr(rest, 2)
      }
      if (name != "" && name != $0) print $0 "\t" name
    }
  ' <<<"$1"
}

# Looks once per run: the functions of a test file stay defined in the main shell,
# and only a run that has such names reads the files.
# Arguments: $@ - the test files of the run
function bashunit::runner::find_lookalikes() {
  _BASHUNIT_RUNNER_LOOKALIKES=""
  [ "$#" -gt 0 ] || return 0
  local names
  names=$(
    shopt -s extglob
    compgen -A function -X \
      '!@(test[!_]*|T[eE][sS][tT]*|[sS][eE][tT]*|[tT][eE][aA][rR]*|[bB]efore*|[aA]fter*|one*)' || true
  )
  [ -n "$names" ] || return 0
  names=$(bashunit::runner::names_that_run "$names")
  [ -n "$names" ] || return 0

  # Listed is what a file defines, if nothing else in the file mentions it, and no
  # function of this shell or file without such a definition does. The list of files is
  # input, because awk takes an argument such as x=1_test.sh for a variable.
  _BASHUNIT_RUNNER_LOOKALIKES=$(
    {
      printf '%s\n' "$names" "" "$@" ""
      declare -f
    } | bashunit::dependencies::run env LC_ALL=C awk "$_BASHUNIT_HELPER_AWK_DEFINED_NAME"'
    function count_mentions(line, mentions,    count, words, i) {
      count = split(line, words, /[][[:space:]!"#$%&\047()*+,.\/:;<=>?@\\^`{|}~]+/)
      for (i = 1; i <= count; i++) if (words[i] in wanted) mentions[words[i]]++
    }
    function scan_file(file,    line, name, number, mentions, places) {
      split("", mentions)
      while ((getline line < file) > 0) {
        number++
        if (line ~ /^[[:space:]]*#/) continue
        count_mentions(line, mentions)
        name = defined_name(line)
        if (!(name in wanted)) continue
        mentions[name]--
        if (name in places) continue
        places[name] = ++found_count
        found[found_count] = file ":" number "\t" name "\t" wanted[name]
        found_name[found_count] = name
      }
      close(file)
      for (name in mentions) {
        if (!(name in places)) used[name] = 1
        else if (mentions[name] > own_calls[name]) delete found[places[name]]
      }
    }
    part < 2 && $0 == "" { part++; next }
    part == 0 { tab = index($0, "\t"); wanted[substr($0, 1, tab - 1)] = substr($0, tab + 1); next }
    part == 1 { files[++file_count] = $0; next }
    /^[^[:space:]]/ && (name = defined_name($0)) != "" { current = name; next }
    current !~ /^(bashunit::|assert_)/ {
      split("", mentions)
      count_mentions($0, mentions)
      for (name in mentions) {
        if (name == current) own_calls[name] += mentions[name]
        else used[name] = 1
      }
    }
    END {
      for (i = 1; i <= file_count; i++) scan_file(files[i])
      for (i = 1; i <= found_count; i++) {
        if ((i in found) && !(found_name[i] in used)) print found[i]
      }
    }
  ' 2>/dev/null
  ) || true
}

# Whether the run was asked for a part of the tests. It then says nothing about the
# others, unless it found no test at all.
# Arguments: $1 - filter, $2 - tag filter
function bashunit::runner::should_find_lookalikes() {
  [ "$_BASHUNIT_RUNNER_FOUND_TESTS" = true ] || return 0
  [ -z "$1$2${_BASHUNIT_EXACT_FUNCTION:-}" ] && [ "${#_BASHUNIT_SELECTION_PATHS[@]}" -eq 0 ] &&
    ! bashunit::rerun::is_enabled
}
