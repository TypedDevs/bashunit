#!/usr/bin/env bash

# Finds the source lines of the commands inside of $( ... ) or <( ... ) with several lines.
#
# Bash does not number the lines of such a text from where it stands, but from the end of the
# statement, its start, or the function, depending on the version and the kind of statement.
# From 5.2 on, it even numbers the lines of a text that it has written anew. So the command
# itself is searched in the substitutions of the function that it ran in. The reported line
# only decides between several places with the same command.
#
# Needs the scanners in rules_awk.sh and functions.sh.

# Whether Bash numbers the lines of a text that it has written anew.
_BASHUNIT_COVERAGE_NUMBERS_NEW_TEXT=0
if [ "${BASH_VERSINFO[0]}" -gt 5 ] || { [ "${BASH_VERSINFO[0]}" -eq 5 ] && [ "${BASH_VERSINFO[1]}" -ge 2 ]; }; then
  _BASHUNIT_COVERAGE_NUMBERS_NEW_TEXT=1
fi

# shellcheck disable=SC2016  # the $0/$1 in here are awk's, not the shell's
_BASHUNIT_COVERAGE_AWK_SUBSTITUTIONS='
# A piece of code without what differs between the source and the way Bash prints a command:
# there, redirections stand at the end, and some spaces at other places.
function bu_plain(text) {
  gsub(/[ \t]+/, " ", text)
  gsub("[$]" _bu_sq, _bu_sq, text)
  gsub(_bu_redirection, "", text)
  gsub(/ +/, " ", text)
  gsub(/\( /, "(", text)
  gsub(/ \)/, ")", text)
  sub(/^ /, "", text)
  sub(/[ ;]+$/, "", text)
  return text
}

# Reads a file and lists its substitutions with several lines, their own lines, and the
# lines that Bash can report for them.
function bu_sub_load(path,   total, ln, n, m, up, text) {
  bu_scan_reset()
  if (_bu_redirection == "") {
    _bu_redirection = "[0-9]*[<>]+[&|]? *(\"[^\"]*\"|" _bu_sq "[^" _bu_sq "]*" _bu_sq "|[^ ;|&()]*)"
  }
  total = 0
  while ((getline text < path) > 0) { _bu_src[path, ++total] = text }
  close(path)
  m = up = 0
  bu_fn_reset()
  for (ln = 1; ln <= total; ln++) {
    text = _bu_src[path, ln]
    _bu_line = ln
    up = up || bu_scan_is_in("P")
    n = bu_scan_is_in("C")
    bu_scan_line(text)
    if (!n && !bu_scan_is_in("C") && (up || bu_scan_is_in("P") || bu_starts_subshell(text))) {
      _bu_forks[path, ln] = 1
    }
    up = text ~ /[|][ \t]*$/
    if (text ~ /^[ \t]*(function[ \t]|[A-Za-z_][^ \t()=]*[ \t]*\(\))/) { m = ln }
    _bu_function[path, ln] = m
    bu_fn_line(text, ln)
  }
  bu_fn_finish(total)
  for (n = 1; n <= fn_count; n++) {
    _bu_known[path, fnn[n]] = 1
    for (ln = fns[n]; ln <= fne[n]; ln++) { _bu_name[path, ln] = fnn[n] }
  }

  _bu_subs[path] = _bu_sub_count
  # The last one that ends is the outermost, and the others need what is known about it.
  for (n = _bu_sub_count; n > 0; n--) {
    up = 0
    for (m = n + 1; m <= _bu_sub_count; m++) {
      if (_bu_sub_open[m] <= _bu_sub_open[n] && (!up || _bu_sub_open[m] > _bu_sub_open[up])) { up = m }
    }
    _bu_parent[path, n] = up
    # The lines between its borders do not belong to the substitution around it.
    if (up) { for (ln = _bu_sub_open[n] + 1; ln < _bu_sub_close[n]; ln++) { _bu_not_own[path, up, ln] = 1 } }
  }
  for (n = _bu_sub_count; n > 0; n--) {
    _bu_around[path, n] = _bu_name[path, _bu_sub_open[n]]
    up = _bu_parent[path, n]
    _bu_is_process[path, n] = _bu_sub_sign[n] != "$" && (!up || _bu_is_process[path, up])
    bu_sub_number_lines(path, n)
    bu_sub_set_bases(path, n)
  }
}

# Whether the scanner is in a context of a kind, such as P for ( ... ).
function bu_scan_is_in(kind,   k) {
  for (k = 1; k <= _bu_sp; k++) { if (_bu_st[k] == kind) { return 1 } }
  return 0
}

# Whether a part of a line runs in a subshell: a pipe, a job in the background, $( ... ).
function bu_starts_subshell(text) {
  gsub(/[|][|]|&&|[<>]&|&>/, "", text)
  return text ~ /[|&(`]/
}

# Counts the lines of a substitution like Bash does, and lists its own ones. Those where
# another one starts or ends belong to both.
function bu_sub_number_lines(path, n,   ln, text, offset, own) {
  offset = own = 0
  for (ln = _bu_sub_open[n]; ln <= _bu_sub_close[n]; ln++) {
    text = _bu_src[path, ln]
    _bu_offset[path, n, ln] = offset
    if (!((path, n, ln) in _bu_not_own) && text !~ /^[ \t]*(#|$)/) { _bu_own_line[path, n, ++own] = ln }
    if (bu_ends_with_continuation(text)) { continue }
    if (new_text && (text ~ /^[ \t]*(#|$)/ || (ln == _bu_sub_open[n] && text ~ /\([ \t]*(#.*)?$/))) { continue }
    offset++
  }
  _bu_own_lines[path, n] = own
}

# Lists the lines from where Bash can start to count: the end of the substitution or of the
# statement, its start, or the function. In another substitution, they count from there.
function bu_sub_set_bases(path, n,   up, start, end, m, i, size) {
  up = _bu_parent[path, n]
  # A statement with several substitutions starts with the first and ends with the last one.
  start = _bu_sub_open[n]
  for (m = n - 1; m >= 0; m--) {
    while (start > 1 && bu_ends_with_continuation(_bu_src[path, start - 1])) { start-- }
    if (m && _bu_sub_close[m] == start) { start = _bu_sub_open[m] }
  }
  end = _bu_sub_close[n]
  for (m = n + 1; m <= _bu_sub_count; m++) {
    while (bu_ends_with_continuation(_bu_src[path, end])) { end++ }
    if (_bu_sub_open[m] == end) { end = _bu_sub_close[m] }
  }

  _bu_bases[path, n] = 0
  if (up) {
    if (start < _bu_sub_open[up]) { start = _bu_sub_open[up] }
    if (end > _bu_sub_close[up]) { end = _bu_sub_close[up] }
    for (i = 1; i <= _bu_bases[path, up]; i++) {
      bu_sub_add_base(path, n, _bu_base[path, up, i] + _bu_offset[path, up, _bu_sub_close[n]])
      bu_sub_add_base(path, n, _bu_base[path, up, i] + _bu_offset[path, up, end])
      bu_sub_add_base(path, n, _bu_base[path, up, i] + _bu_offset[path, up, start])
    }
  } else {
    bu_sub_add_base(path, n, _bu_sub_close[n])
    bu_sub_add_base(path, n, end)
    bu_sub_add_base(path, n, start)
    bu_sub_add_base(path, n, _bu_function[path, _bu_sub_open[n]])
  }

  while (up && _bu_parent[path, up]) { up = _bu_parent[path, up] }
  size = up ? _bu_sub_close[up] - _bu_sub_open[up] : _bu_sub_close[n] - _bu_sub_open[n]
  # Some room for a text that Bash has written anew, and for a loop around it.
  _bu_lowest[path, n] -= 2 * size + 10
  _bu_highest[path, n] += 3 * size + 10
}

function bu_sub_add_base(path, n, base,   i) {
  for (i = 1; i <= _bu_bases[path, n]; i++) { if (_bu_base[path, n, i] == base) { return } }
  if (!_bu_bases[path, n] || base < _bu_lowest[path, n]) { _bu_lowest[path, n] = base }
  if (!_bu_bases[path, n] || base > _bu_highest[path, n]) { _bu_highest[path, n] = base }
  _bu_base[path, n, ++_bu_bases[path, n]] = base
}

# How far the reported line is from the nearest one that Bash could report for a line.
function bu_sub_distance(path, n, ln, reported,   i, distance, best) {
  reported -= _bu_offset[path, n, ln]
  best = -1
  for (i = 1; i <= _bu_bases[path, n]; i++) {
    distance = reported - _bu_base[path, n, i]
    if (distance < 0) { distance = -distance }
    if (best < 0 || distance < best) { best = distance }
  }
  return best
}

# A line without its comment. One with a quote in it stays, because it can be a string.
function bu_code(text) {
  sub(/\([ \t]+#.*$/, "(", text)
  sub("[ \t]#[^\"" _bu_sq "]*$", "", text)
  return text
}

# Keeps three forms of a line: the line, the statement that starts there, and the line
# without any space, for arithmetic.
function bu_keep_statement(path, ln, key,   text, all, i) {
  all = bu_code(_bu_src[key])
  text = all
  sub(/\\$/, "", text)
  _bu_own[key] = bu_plain(text)
  for (i = ln + 1; i <= ln + 12 && length(all) < 200 && (path, i) in _bu_src; i++) {
    if (_bu_src[path, i] ~ /^[ \t]*#/) { continue }
    sub(/\\$/, " ", all)
    all = all " " bu_code(_bu_src[path, i])
  }
  _bu_statement[key] = bu_plain(all)
  gsub(/[ \t]/, "", text)
  _bu_arithmetic[key] = text
}

# Whether a command can start behind this text.
function bu_can_start(before) {
  sub(/ $/, "", before)
  return before == "" || before ~ /[;|&({!)`]$/ ||
    before ~ /(^|[^A-Za-z0-9_])(then|do|else|elif|if|while|until|time)$/
}

# Whether a command starts on a line. It can end on a later one.
# Arguments: path, line, command as bu_plain writes it, whether its end is missing
function bu_has_command(path, ln, command, cut,   key, all, own, at, from, after) {
  key = path SUBSEP ln
  if (!(key in _bu_statement)) { bu_keep_statement(path, ln, key) }
  # Each part of for ((...; ...; ...)) is a command of its own.
  if (substr(command, 1, 2) == "((") {
    gsub(/ /, "", command)
    return index(_bu_arithmetic[key], "((") && index(_bu_arithmetic[key], substr(command, 3, length(command) - 4))
  }

  all = _bu_statement[key]
  own = _bu_own[key]
  from = 1
  while ((at = index(substr(all, from), command)) > 0) {
    at += from - 1
    if (at > length(own)) { break }
    after = substr(all, at + length(command), 1)
    if (bu_can_start(substr(all, 1, at - 1)) &&
        (cut || after == "" || after ~ /[ ;|&)}`]/ || command !~ /[A-Za-z0-9_]$/)) { return 1 }
    from = at + 1
  }

  # Bash can print the commands of a substitution in another way, so only what is in front
  # of them counts when they stand on other lines.
  if (own !~ /\($/) { return 0 }
  for (at = 1; at <= length(command) && at <= length(own); at++) {
    if (substr(command, at, 1) == "(" && substr(own, length(own) - at + 1) == substr(command, 1, at) &&
        bu_can_start(substr(own, 1, length(own) - at))) { return 1 }
  }
  return 0
}

# Whether the statement on a line has a command, also in a text for eval or trap.
function bu_statement_has_command(path, ln, command, cut,   at) {
  if (!((path, ln) in _bu_src)) { return 0 }
  while (!bu_has_command(path, ln, command, cut)) {
    at = index(_bu_own[path, ln], command)
    if (at > 1 && substr(_bu_own[path, ln], at - 1, 1) ~ ("[\"" _bu_sq "]")) { return 1 }
    if (ln == 1 || !bu_ends_with_continuation(_bu_src[path, ln - 1])) { return 0 }
    ln--
  }
  return 1
}

# Lists the lines of a substitution that have a command, separated by spaces.
function bu_sub_places(path, n, command, cut,   key, i, places) {
  key = path SUBSEP n SUBSEP cut SUBSEP command
  if (!(key in _bu_places)) {
    for (i = 1; i <= _bu_own_lines[path, n]; i++) {
      if (bu_has_command(path, _bu_own_line[path, n, i], command, cut)) {
        places = places " " _bu_own_line[path, n, i]
      }
    }
    _bu_places[key] = places
  }
  return _bu_places[key]
}

# Whether a function can have a substitution. The function around it is not always known, and
# neither is one that is defined in another function. Code outside of functions runs in "source".
function bu_sub_is_in_function(path, n, name,   around) {
  around = _bu_around[path, n]
  return around == "" || around == name || (name != "source" && !((path, name) in _bu_known))
}

# Finds the substitution and the line for a command that Bash reported in a subshell, into
# _bu_found and _bu_found_line. Without one, or when the reported line is right, _bu_found is
# zero. When it is not sure that it was a subshell, it can only be a <( ... ).
function bu_sub_find(path, reported, name, command, cut, sure,   n, i, count, places, distance, best) {
  _bu_found = 0
  best = -1
  # Bash also reports a call where the function is declared.
  if (command == "" || (_bu_function[path, reported] == reported && index(command " ", name " ") == 1)) { return }
  for (n = 1; n <= _bu_subs[path]; n++) {
    if (reported < _bu_lowest[path, n] || reported > _bu_highest[path, n]) { continue }
    if (!bu_sub_is_in_function(path, n, name) || (!sure && !_bu_is_process[path, n])) { continue }
    count = split(bu_sub_places(path, n, command, cut), places, " ")
    for (i = 1; i <= count; i++) {
      distance = bu_sub_distance(path, n, places[i], reported)
      if (best < 0 || distance < best) { best = distance; _bu_found = n; _bu_found_line = places[i] }
    }
  }
  # An equal command can stand on the reported line too. When both fit, that one only counts
  # when it runs in a subshell.
  if (_bu_found && (best > 0 || !sure || (path, reported) in _bu_forks) &&
      bu_statement_has_command(path, reported, command, cut)) { _bu_found = 0 }
}
'

# Reads "<path><fs><normalized path>" and then "<path><fs><line><fs><function><fs><command>[<fs>]"
# for each command in a subshell, without the last separator when a part of the command is
# missing, and with a "?" behind the line when it is not sure that it was a subshell.
# Prints "<source line><fs>" and the same again for those with another line.
# shellcheck disable=SC2016
_BASHUNIT_COVERAGE_AWK_REAL_LINES='
FILENAME == map_file {
  p = index($0, fsc)
  if (substr($0, p + 1) != "-") { source_of[substr($0, 1, p - 1)] = substr($0, p + 1) }
  next
}
{
  p = index($0, fsc)
  path = source_of[substr($0, 1, p - 1)]
  if (path == "") { next }
  if (!(path in _bu_subs)) { bu_sub_load(path) }
  if (!_bu_subs[path]) { next }

  rest = substr($0, p + 1)
  q = index(rest, fsc)
  reported = substr(rest, 1, q - 1)
  sure = !sub(/[?]$/, "", reported)
  reported += 0
  rest = substr(rest, q + 1)
  q = index(rest, fsc)
  name = substr(rest, 1, q - 1)
  command = substr(rest, q + 1)
  cut = !sub(fsc "$", "", command)
  plain = bu_plain(command)
  bu_sub_find(path, reported, name, plain, cut, sure)
  if (!_bu_found) { next }

  records++
  record[records] = $0
  lines[records] = reported
  found[records] = _bu_found_line
  group = path SUBSEP _bu_found SUBSEP plain
  if (!(group in members)) { groups[++group_count] = group; group_cut[group] = cut }
  members[group] = members[group] " " records
}
END {
  for (g = 1; g <= group_count; g++) { bu_order_group(groups[g]) }
  for (i = 1; i <= records; i++) {
    if (found[i] != lines[i]) { print found[i] fsc record[i] }
  }
}

# When a command stands several times in a substitution and Bash reported as many lines for
# it, they belong together in their order.
function bu_order_group(group,   parts, ids, n, i, j, k, count, places, place, sorted) {
  split(group, parts, SUBSEP)
  places = split(bu_sub_places(parts[1], parts[2], parts[3], group_cut[group]), place, " ")
  if (places < 2) { return }
  n = split(members[group], ids, " ")
  count = 0
  for (i = 1; i <= n; i++) {
    for (j = 1; j <= count && sorted[j] < lines[ids[i]]; j++) { }
    if (j <= count && sorted[j] == lines[ids[i]]) { continue }
    for (k = count; k >= j; k--) { sorted[k + 1] = sorted[k] }
    sorted[j] = lines[ids[i]]
    count++
  }
  if (count != places) { return }
  for (i = 1; i <= n; i++) {
    for (j = 1; j <= count; j++) { if (sorted[j] == lines[ids[i]]) { found[ids[i]] = place[j] } }
  }
}
'

# Prints the source line of each command that Bash reported on another one.
# Arguments: $1 - "<path><fs><normalized path>" of each source file, $2 - the commands
function bashunit::coverage::awk_real_lines() {
  env LC_ALL=C "$AWK" -v map_file="$1" -v fsc="$_BASHUNIT_COVERAGE_XTRACE_FS" \
    -v new_text="$_BASHUNIT_COVERAGE_NUMBERS_NEW_TEXT" \
    "$_BASHUNIT_COVERAGE_AWK_RULES$_BASHUNIT_COVERAGE_AWK_FUNCTIONS\
$_BASHUNIT_COVERAGE_AWK_SUBSTITUTIONS$_BASHUNIT_COVERAGE_AWK_REAL_LINES" "$1" "$2"
}
