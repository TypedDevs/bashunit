#!/usr/bin/env bash

# Rewrites bats test files as bashunit test files. It does the mechanical part of a migration
# and marks what is left with "TODO(bats)". See https://bashunit.com/migrating-from-bats

set -eu

function usage() {
  cat <<'EOF'
Usage: bats-to-bashunit.sh <file or folder>...

Writes a bashunit version next to each bats file, and next to each helper file it loads:
  test/greet.bats        -> test/greet_test.sh
  test/test_helper.bash  -> test/test_helper.sh

It also reads the subfolders of a folder. When the path of a load has a variable, name that
helper file as well.

The original files stay as they are, and no existing file is overwritten.
A line that needs work by hand gets a "TODO(bats)" comment above it.
EOF
}

# Arguments: $1 - a bats file or a helper file
function target_of() {
  case "$1" in
  *[_-]test.bats) printf '%s\n' "${1%?test.bats}_test.sh" ;;
  *.bats) printf '%s\n' "${1%.bats}_test.sh" ;;
  *.bash) printf '%s\n' "${1%.bash}.sh" ;;
  *) return 1 ;;
  esac
}

IFS= read -r -d '' CONVERTER <<'AWK' || true
# ---- Reading a file like the shell does ----

# The skip functions return the position behind the part of s that starts at p. They return 0
# when the part goes on in the next line, and keep the text that ends it in wanted.
function goes_on(ending) {
  wanted = ending
  return 0
}

function skip_quote(s, p, quote, escapes,   c) {
  while (p <= length(s)) {
    c = substr(s, p, 1)
    if (c == quote) return p + 1
    p += (escapes && c == "\\") ? 2 : 1
  }
  return goes_on(quote)
}

function skip_double_quote(s, p,   c) {
  while (p && p <= length(s)) {
    c = substr(s, p, 1)
    if (c == "\"") return p + 1
    p = c ~ /[\\$`]/ ? skip_part(s, p, 1) : p + 1
  }
  return goes_on("\"")
}

# Commands in brackets can have comments, heredocs, and the single ")" of a case.
function skip_brackets(s, p, opening, closing, quoted,   c, depth, commands, cases, depth_of, n, end, tabs, i) {
  depth = 1
  commands = opening == "(" && substr(s, p, 1) != "("
  while (p && p <= length(s)) {
    c = substr(s, p, 1)
    if (c == closing && !(cases && depth == depth_of[cases]) && --depth == 0) return p + 1
    if (c == opening) depth++
    if (c == opening || c == closing) p++
    else if (!commands) p = skip_part(s, p, quoted)
    else if (c == "#" && substr(s, p - 1, 1) ~ /[ \t\n(;]/) p = skip_comment(s, p)
    else if (c == "\n") {
      p++
      for (i = 1; i <= n && p; i++) p = skip_heredoc(s, p, end[i], tabs[i])
      n = 0
    } else if (substr(s, p, 3) == "<<<") p += 3
    else if (match(substr(s, p, 100), /^<<-?[ \t]*[^ \t\n;&|<>()]+/)) {
      tabs[++n] = substr(s, p + 2, 1) == "-"
      end[n] = substr(s, p + 2 + tabs[n], RLENGTH - 2 - tabs[n])
      sub(/^[ \t]+/, "", end[n])
      end[n] = unquote(end[n])
      p += RLENGTH
    } else if (substr(s, p - 1, 1) !~ /[A-Za-z0-9_$.\/-]/ && match(substr(s, p, 5), /^(case[ \t]|esac)/)) {
      if (c == "c") depth_of[++cases] = depth
      else if (cases) cases--
      p += 4
    } else p = skip_part(s, p, 0)
  }
  return goes_on(closing)
}

function skip_heredoc(s, p, end, tabs,   size, text) {
  while (p <= length(s)) {
    size = index(substr(s, p) "\n", "\n")
    text = substr(s, p, size - 1)
    if (tabs) sub(/^\t+/, "", text)
    p += size
    if (text == end) return p - 1
  }
  return 0
}

function skip_comment(s, p) {
  while (p <= length(s) && substr(s, p, 1) != "\n") p++
  return p
}

function skip_part(s, p, quoted,   c, two) {
  c = substr(s, p, 1)
  two = substr(s, p, 2)
  if (c == "\\") return p + 2
  if (c == "`") return skip_quote(s, p + 1, "`", 1)
  if (two == "$(") return skip_brackets(s, p + 2, "(", ")", 0)
  if (two == "${") return skip_brackets(s, p + 2, "{", "}", quoted)
  if (c == "\"") return skip_double_quote(s, p + 1)
  if (quoted) return p + 1
  if (c == "'") return skip_quote(s, p + 1, "'", 0)
  if (two == "$'") return skip_quote(s, p + 2, "'", 1)
  if (two == "<(" || two == ">(") return skip_brackets(s, p + 2, "(", ")", 0)
  return p + 1
}

function add_token(type, from, to) {
  tokens++
  type_of[tokens] = type
  from_of[tokens] = from
  to_of[tokens] = to
  text_of[tokens] = substr(line, from, to - from + 1)
}

# Splits the global line into words, redirects, separators and a comment. Returns 0 when the
# command goes on in the next line.
function split_line(   p, c, two, start, in_condition, starts_command) {
  split("", type_of)
  split("", text_of)
  tokens = heredocs = literal_heredoc = 0
  p = starts_command = 1
  while (p <= length(line)) {
    c = substr(line, p, 1)
    two = substr(line, p, 2)
    if (c ~ /[ \t\n]/) { p++; continue }
    if (two == "\\\n") { p += 2; continue }
    start = p
    if (c == "#" && !in_condition) {
      p = skip_comment(line, p)
      add_token("comment", start, p - 1)
      continue
    }
    if (starts_command && two == "((") {
      p = skip_brackets(line, p + 1, "(", ")", 0)
      if (!p) return 0
      add_token("word", start, p - 1)
      starts_command = 0
      continue
    }
    if (!in_condition && c ~ /[;|&<>()]/ && two != "<(" && two != ">(") {
      if (substr(line, p, 3) ~ /^<<[<-]/) p += 3
      else if (two ~ /^(;;|\|\||&&|\|&|&>|>>|<<|>&|<&|>\||<>)$/) p += 2
      else p++
      add_token(two ~ /^([<>]|&>)/ ? "redirect" : "separator", start, p - 1)
      if (type_of[tokens] == "separator") starts_command = 1
      continue
    }
    while (p && p <= length(line)) {
      c = substr(line, p, 1)
      two = substr(line, p, 2)
      if (c == "\\" && p == length(line)) return goes_on("")
      if (c ~ /[ \t\n]/ || two == "\\\n") break
      if (c == "(" && substr(line, start, p - start) ~ /^[A-Za-z_][A-Za-z0-9_]*\+?=$/) {
        p = skip_brackets(line, p + 1, "(", ")", 0)
        continue
      }
      if (c == ";" || !in_condition && c ~ /[|&<>()]/ && two != "<(" && two != ">(") break
      p = skip_part(line, p, 0)
    }
    if (!p) return 0
    add_token("word", start, p - 1)
    if (tokens > 1 && text_of[tokens - 1] ~ /^<<-?$/) {
      heredoc_end[++heredocs] = unquote(text_of[tokens])
      heredoc_tabs[heredocs] = text_of[tokens - 1] == "<<-"
      literal_heredoc = text_of[tokens] ~ /['"\\]/
    }
    if (starts_command && text_of[tokens] == "[[") in_condition = 1
    if (text_of[tokens] == "]]") in_condition = 0
    starts_command = starts_command && text_of[tokens] ~ /^(then|do|else|if|elif|while|until|!|\{)$/
  }
  if (in_condition) return goes_on("]]")
  p = type_of[tokens] == "comment" ? tokens - 1 : tokens
  if (!heredocs && type_of[p] == "separator" && text_of[p] ~ /^(&&|\|\||\||\|&)$/) return goes_on("")
  return 1
}

# Reads the command that starts in line i of the input into the global line. Returns the number
# of its last line, or 0 when it has no end.
function read_command(i,   last, text) {
  last = has_no_end ? i + 50 : inputs
  cases_before = cases
  line = input[i]
  while (!split_line())
    do {
      if (i >= last || i >= inputs) {
        has_no_end = 1
        return 0
      }
      text = input[++i]
      line = line "\n" text
      if (wanted != "'") gsub(/\\./, "", text)
    } while (wanted != "" && index(text, wanted) == 0)
  mark_patterns()
  return i
}

# The patterns of a case are no commands.
function mark_patterns(   k, i, open) {
  cases = cases_before
  for (k = 1; k <= tokens; k++) {
    if (type_of[k] == "word" && is_start(k)) {
      if (text_of[k] == "case") cases++
      if (text_of[k] == "esac" && cases) cases--
    }
    if (type_of[k] != "separator") continue
    if (text_of[k] == "(") open++
    else if (text_of[k] == ")" && open) open--
    else if (text_of[k] == ")" && cases)
      for (i = k - 1; i > 0 && text_of[i] !~ /^(;;|in)$/; i--) if (type_of[i] == "word") type_of[i] = "pattern"
  }
}

# The number of the last line of the heredocs that follow the command in line i.
function end_of_heredocs(i,   h, text) {
  for (h = 1; h <= heredocs; h++)
    while (++i < inputs) {
      text = input[i]
      if (heredoc_tabs[h]) sub(/^\t+/, "", text)
      if (text == heredoc_end[h]) break
    }
  return i
}

# ---- Words and commands ----

function unquote(word,   c, p, inner, quote) {
  for (p = 1; p <= length(word); p++) {
    c = substr(word, p, 1)
    if (quote == "" && c ~ /['"]/) quote = c
    else if (c == quote) quote = ""
    else if (c == "\\" && quote != "'") inner = inner substr(word, ++p, 1)
    else inner = inner c
  }
  return inner
}

# What a word has outside of double quotes: "q" for a quote or backslash, "$" for a value,
# "*" for a pattern, and nothing for plain text.
function parts_of(word,   p, two, parts) {
  for (p = 1; p && p <= length(word); p = two ~ /^\$[@*#?$!0-9-]/ ? p + 2 : skip_part(word, p, 0)) {
    two = substr(word, p, 2)
    if (two ~ /^(['"\\]|\$['"])/) parts = parts "q"
    else if (two ~ /^(`|\$[A-Za-z0-9_{(@*#?$!-])/) parts = parts "$"
    else if (two ~ /^([*?[{]|[@!+]\()/ || p == 1 && two ~ /^~/) parts = parts "*"
  }
  return parts
}

# The word as one argument of a command, which splits $x where [[ ]] does not. Returns "" when
# quotes around the word would change it.
function argument(word,   parts) {
  parts = parts_of(word)
  if (parts !~ /[$*]/) return word
  return parts ~ /[*q]/ ? "" : "\"" word "\""
}

function quoted(word,   text) {
  text = argument(word)
  return text == "" ? word : text
}

function rest_from(k, last) {
  return k > last ? "" : substr(line, from_of[k], to_of[last] - from_of[k] + 1)
}

# Whether token k is the first word of a command.
function is_start(k) {
  return k == 1 || type_of[k - 1] == "separator" || text_of[k - 1] == "{" || \
    text_of[k - 1] ~ /^(then|do|else|if|elif|while|until|!)$/ && is_start(k - 1)
}

# Reads the header of a test or a function in the global line: its name or title, and whether
# it is a test. Returns the token that ends it, which is "{" when that is in the same line.
function read_header(   k) {
  title = name = ""
  is_test = text_of[1] == "@test"
  if (is_test) {
    for (k = 2; k <= tokens && text_of[k] != "{"; k++) title = title " " unquote(text_of[k])
    title = substr(title, 2)
    return k > tokens ? 0 : k
  }
  k = text_of[1] == "function" ? 2 : 1
  if (text_of[k] !~ /^[A-Za-z_][A-Za-z0-9_:.-]*$/) return 0
  if (text_of[k + 1] == "(" && text_of[k + 2] == ")") {
    name = text_of[k]
    k += 2
  } else if (k == 2) name = text_of[k]
  else return 0
  is_test = type_of[tokens] == "comment" && text_of[tokens] ~ /^#[ \t]*@test[ \t]*$/
  return text_of[k + 1] ~ /^[{(]$/ ? k + 1 : k
}

function indent_of(text) {
  sub(/[^ \t].*$/, "", text)
  return text
}

# Whether the function whose header ends at token k also ends in the global line.
function ends_in_line(k) {
  if (text_of[k] ~ /^[{(]$/) return end_of_group(k)
  return k < (type_of[tokens] == "comment" ? tokens - 1 : tokens)
}

# Keeps in kind whether the lines belong to a test, a hook or another function, one level deep.
function enter_function(k, new_kind) {
  outer_kind = indent == "" ? "" : kind
  outer_indent = kind_indent
  outer_start = kind_start
  outer_closer = kind_closer
  kind = new_kind
  kind_indent = indent
  kind_start = at
  kind_closer = text_of[k] == "(" ? ")" : "}"
}

function leave_function() {
  kind = outer_kind
  kind_indent = outer_indent
  kind_start = outer_start
  kind_closer = outer_closer
  outer_kind = outer_closer = ""
}

function opens_group(k) {
  if (type_of[k] == "separator") return text_of[k] == "("
  return is_start(k) && text_of[k] ~ /^(\{|if|for|while|until|case)$/
}

function closes_group(k) {
  if (type_of[k] == "separator") return text_of[k] == ")" && type_of[k - 1] != "pattern"
  return is_start(k) && text_of[k] ~ /^(\}|fi|done|esac)$/
}

# The token that closes the group which token k opens, or 0 when that is in another line.
function end_of_group(k,   open) {
  for (; k <= tokens; k++) {
    if (opens_group(k)) open++
    else if (closes_group(k) && --open <= 0) return k
  }
  return 0
}

# ---- The files of the suite ----

function read_file(file,   text) {
  inputs = cases = has_no_end = 0
  kind = kind_closer = outer_kind = outer_closer = ""
  while ((getline text <file) > 0) {
    sub(/\r$/, "", text)
    input[++inputs] = text
  }
  close(file)
}

function shell_quoted(text,   n, i, parts, result) {
  n = split(text, parts, "'")
  result = parts[1]
  for (i = 2; i <= n; i++) result = result "'\\''" parts[i]
  return "'" result "'"
}

# The shell looks for the files, because mawk ends when it reads a folder.
function exists(file) {
  if (!(file in is_file)) is_file[file] = system("[ -f " shell_quoted(file) " ] && [ -r " shell_quoted(file) " ]") == 0
  return is_file[file]
}

function is_same_file(one, other) {
  return system("[ " shell_quoted(one) " -ef " shell_quoted(other) " ]") == 0
}

function base_of(path) {
  sub(/.*\//, "", path)
  return path
}

function without_folder(path) {
  sub(/^\$(BATS_TEST_DIRNAME|\{BATS_TEST_DIRNAME[^}]*\})\//, "", path)
  return path
}

# a/b/../c without its detour, unless b is a link to somewhere else
function shortest(path,   short) {
  short = path
  while (match(short, /(^|\/)[^\/.][^\/]*\/\.\.\//))
    short = substr(short, 1, RSTART - 1) (substr(short, RSTART, 1) == "/" ? "/" : "") substr(short, RSTART + RLENGTH)
  return short != path && is_same_file(short, path) ? short : path
}

function found_at(command, path) {
  if (command == "load" && exists(path ".bash")) return shortest(path ".bash")
  return exists(path) ? shortest(path) : ""
}

# The file that "load path" or "source path" reads, or "" when it is not found. For a path with
# another variable, it is the file with this name on the command line, or the only one with the
# rest of the path in a folder around the test file. The search ends at the current folder, or
# at the one of the Git repository.
function find_helper(command, path,   i, inside, up, found, result) {
  inside = without_folder(path)
  if (inside !~ /[$`]/) {
    if (inside !~ /^\// && (command == "load" || inside != path)) inside = folder inside
    return found_at(command, inside)
  }
  for (i in named)
    if (base_of(named[i]) == base_of(inside) || base_of(named[i]) == base_of(inside) ".bash") return named[i]
  sub(/^.*[$`][^\/]*\//, "", inside)
  if (inside ~ /[$`]/) return ""
  for (i = 1; i < 10; i++) {
    found = found_at(command, folder up inside)
    if (found != "" && result != "") return ""
    if (found != "") result = found
    # In a worktree or a submodule, .git is a file.
    if (is_same_file(folder up ".", ".") || exists(folder up ".git/HEAD") || exists(folder up ".git")) return result
    up = up "../"
  }
  return ""
}

function is_bats_library(path) {
  return path ~ /(^|\/)bats-(core|support|assert|file)(\/|$)/
}

function sets_lines(text) {
  return text ~ /(^|[ \t;(])lines\+?=/ || \
    text ~ /(local|declare|typeset|read|mapfile|readarray)[ \t][^;|&#]*[ \t]lines([ \t;=)]|$)/
}

function has_lines(text) {
  return text ~ /\$(lines|\{[#!]?lines)([^A-Za-z0-9_]|$)/ || text ~ /(assert|refute)_line[ \t].*(-n|--index)/
}

# Reads what is needed before the conversion, from a file and the files that it loads.
function scan(file,   i, k, last, list, n, in_test, has_own_lines) {
  if (file == "" || file in scanned) return
  scanned[file] = 1
  read_file(file)
  for (i = 1; i <= inputs; i++) {
    if (input[i] ~ /^[ \t]*(#.*)?$/) continue
    last = read_command(i)
    if (!last) continue
    indent = indent_of(input[i])
    if (text_of[1] == kind_closer && indent == kind_indent) leave_function()
    k = read_header()
    if (k) {
      has_own_lines = 0
      if (name != "") own[name] = 1
      if (name in HOOKS) {
        uses_bats[file] = 1
        if (kind == "") {
          has_hook[file] = 1
          # That of a helper file sets the folder too, but the test can load it later, or never.
          # In "setup() (", what it sets is lost.
          if (indent == "" && file ~ /\.(bash|bats)$/ && (text_of[k] == "{" || text_of[k] != "(" && k == tokens)) {
            if (file == path) sets_folder[name] = 1
          } else is_doubtful[name] = 1
        }
      }
      if (name ~ /^(assert|refute)(_|$)/) has_assertion[file] = 1
      if (!ends_in_line(k)) enter_function(k, is_test ? "test" : "function")
    } else if (kind == "") {
      if (line ~ /BATS_TEST_TMPDIR/) needs_early_test_tmp = 1
      if (line ~ /BATS_FILE_TMPDIR/) needs_early_file_tmp = 1
    }
    in_test = file == path && (k ? is_test : kind == "test")
    if (file == path) keep_structure(i)
    if (sets_lines(line)) has_own_lines = 1
    if (has_lines(line) && !has_own_lines && !in_test) every_run_has_lines = 1
    if (line ~ /(^|[^A-Za-z0-9_])expected([^A-Za-z0-9_]|$)/) expected_name = "expected_text"
    if (line ~ /exec[^;&|]*[ \t]3[<>]/) has_own_3 = 1
    if (line ~ /BASH_REMATCH/) reads_match = 1
    for (k = 1; k <= tokens; k++) {
      if (type_of[k] != "word" || !is_start(k)) continue
      if (text_of[k] ~ /^(run|skip|load|fail|(assert|refute)(_.*)?)$/) called[file] = called[file] " " text_of[k]
      if (text_of[k] ~ /^(load|source|\.)$/ && !is_bats_library(unquote(text_of[k + 1])))
        list[++n] = find_helper(text_of[k], unquote(text_of[k + 1]))
    }
    for (k = i; k <= last; k++) read_text(file, input[k], 0)
    i = end_of_heredocs(last)
    for (; k <= i; k++) read_text(file, input[k], 1)
  }
  for (i = 1; i <= n; i++) scan(list[i])
}

# What the scan needs from each line, also from the text of a heredoc.
function read_text(file, text, in_heredoc) {
  if (text ~ /BATS_[A-Z]/) uses_bats[file] = 1
  if (text ~ /BATS_([A-Z]+_)?(TMPDIR|DIRNAME|FILENAME)/) has_folder[file] = 1
  if (text ~ /BATS_TEST_DIRNAME/) needs_folder = 1
  if (text ~ /BATS_TEST_TMPDIR/) needs_test_tmp = 1
  if (text ~ /BATS_FILE_TMPDIR/) needs_file_tmp = 1
  if (has_lines(text)) uses_lines_somewhere = 1
  if (is_read_by_script(text, in_heredoc)) export = "export "
}

# Keeps how the command in line i opens and closes groups, to look at it from other lines.
function keep_structure(i,   k) {
  first_word[i] = text_of[1]
  for (k = 1; k <= tokens; k++) {
    depth_change[i] += opens_group(k) - closes_group(k)
    if (text_of[k] == ";;") has_arm[i] = 1
  }
  if (!closes_group(1)) return
  for (k = 1; type_of[k + 1] ~ /^(word|redirect)$/; k++) continue
  is_used_end[i] = text_of[k + 1] ~ CHAIN
}

# Whether a script that the test writes or starts reads a variable of bats: bash -c 'ls "$X"'
function is_read_by_script(text, in_heredoc) {
  if (text ~ /\\\$\{?BATS_/ || in_heredoc && literal_heredoc && text ~ /BATS_/) return 1
  return !in_heredoc && text ~ /'[^']*\$\{?BATS_/
}

# Whether the file calls commands of bats. The suite can have functions with the same names.
function calls_bats(file,   n, i, list) {
  n = split(called[file], list, " ")
  for (i = 1; i <= n; i++) if (!(list[i] in own)) return 1
  return 0
}

# The word with another ending: "$DIR/helper.bash" with .sh
function with_ending(word, ending,   quote) {
  quote = word ~ /["']$/ ? substr(word, length(word)) : ""
  word = substr(word, 1, length(word) - length(quote))
  sub(/\.bash$/, "", word)
  return word ending quote
}

# load and source
function convert_load(command, k, last,   path, file, found, word) {
  path = unquote(text_of[k + 1])
  if (is_bats_library(path)) return DROP
  if (command == "bats_load_library" || path ~ /(^|\/)bats-/) {
    todo("bashunit has no version of this library")
    return ""
  }
  found = find_helper(command, path)
  if (found == "" && (command == "load" || path ~ /\.bash$/)) todo("the script did not find this file, name it as well")
  if (found ~ /\.bash$/ && (found in uses_bats || calls_bats(found) || command == "load" && found in has_assertion)) {
    file = found
    print file
  } else if (found !~ /\.bash$/ && (calls_bats(found) || found in has_hook || found in has_folder))
    todo("convert this file by hand, its name does not end in .bash")
  if (command != "load") {
    if (file == "") return ""
    return command " " with_ending(text_of[k + 1], ".sh") (k + 1 < last ? " " rest_from(k + 2, last) : "")
  }
  path = without_folder(path)
  word = path ~ /^\$/ ? quoted(text_of[k + 1]) : "\"" path "\""
  if (found == "" ? path !~ /\.[a-z]+$/ : found ~ /\.bash$/) word = with_ending(word, file == "" ? ".bash" : ".sh")
  if (path ~ /^[\/$~]/) return "source " word
  needs_folder = 1
  return "source \"$TEST_DIRNAME/" substr(word, 2)
}

# ---- What bats calls it, and what bashunit calls it ----

function name_of(title,   base, name, n) {
  base = tolower(title)
  gsub(/[^a-z0-9\200-\377]+/, "_", base)
  gsub(/^_+|_+$/, "", base)
  sub(/^test_/, "", base)
  if (base == "") base = "case"
  name = base
  for (n = 2; name in used || ("test_" name) in own; n++) name = base "_" n
  used[name] = 1
  return "test_" name
}

function todo(reason) {
  if (index(todos, reason "\n") == 0) todos = todos indent "# TODO(bats): " reason "\n"
}

function run_command(k, last,   mode, command, copied, from, i) {
  for (k++; k <= last && (text_of[k] ~ /^["']?-./ || unquote(text_of[k]) == "!"); k++) {
    if (text_of[k] == "--") { k++; break }
    if (text_of[k] == "--separate-stderr") {
      todo("use assert_exec with --stdout and --stderr")
      return ""
    }
    mode = unquote(text_of[k])
    if (mode != "!" && mode !~ /^-([0-9]+$|\$)/) break
    if (mode != "!") mode = quoted(substr(mode, 2))
  }
  if (text_of[k] == "bats_pipe") {
    todo("write the pipe into output=$(...)")
    return ""
  }
  if (k > last) return ""
  # An unknown option, a command that only bats has, or what bats does not find as a command.
  if (heredocs > 1 || text_of[k] ~ /^(-|\[\[$|\(\(|[A-Za-z_][A-Za-z0-9_]*=)/ ||
    text_of[k] ~ /^(run|skip|fail|(assert|refute)(_.*)?)$/ && !(text_of[k] in own)) {
    todo("bashunit has no run")
    return ""
  }
  copied = from_of[k]
  if (text_of[k] == "load") {
    command = convert_load("load", k, k + 1)
    copied = to_of[k + 1] + 1
  }
  # bats reads all output of the command, a redirect of the output behind run changes nothing.
  for (i = k; i <= last; i++) {
    if (type_of[i] != "redirect" || text_of[i] !~ />|^<<-?$/) continue
    from = text_of[i - 1] ~ /^[0-9]+$/ && to_of[i - 1] + 1 == from_of[i] ? from_of[i - 1] : from_of[i]
    command = command substr(line, copied, from - copied)
    copied = to_of[++i] + 1
  }
  command = command substr(line, copied, to_of[last] - copied + 1)
  sub(/[ \t]+$/, "", command)
  command = with_heredoc("output=$(" run_prefix command " 2>&1) && status=0 || status=$?")
  if (needs_lines()) command = command BREAK "IFS=$'\\n' read -r -d '' -a lines <<<\"$output\" || true"
  if (mode == "") return command
  return command BREAK (mode == "!" ? "assert_not_same 0" : "assert_same " mode) " \"$status\""
}

# Bash 3 cannot read every heredoc inside of $(...), so the text goes to the whole command.
function with_heredoc(command,   i) {
  for (i = 1; i < tokens; i++) if (text_of[i] ~ /^<<-?$/) return "{ " command "; } " rest_from(i, i + 1)
  return command
}

# Whether the code behind a run in the current line uses $lines, up to the next run. In a
# branch or a loop this can be any line of the test.
function needs_lines(   i, depth, everywhere) {
  if (kind != "test") return uses_lines_somewhere || !is_test_file
  if (every_run_has_lines) return 1
  for (i = at; i <= inputs && (i <= at || first_word[i] != "@test"); i++) {
    if (has_lines(input[i])) return 1
    if (everywhere) continue
    if (i > at && depth <= 0 && first_word[i] == "run") return 0
    if (depth == 0 && (first_word[i] ~ /^(else|elif|done)$/ || has_arm[i])) {
      everywhere = 1
      i = kind_start - 1
    } else depth += depth_change[i]
  }
  return 0
}

# assert_output, assert_line and their opposites.
function compare_output(command, k, last,   mode, at_index, expected, text, no, reader) {
  text = "\"$output\""
  if (heredocs) {
    reader = with_heredoc(expected_name "=$(cat)") BREAK
    while (type_of[last] != "redirect") last--
    last--
  }
  for (k++; k <= last; k++) {
    if (text_of[k] ~ /^(--partial|-p)$/) mode = "partial"
    else if (text_of[k] ~ /^(--regexp|-e)$/) mode = "regexp"
    else if (text_of[k] ~ /^(--index|-n)$/) at_index = unquote(text_of[++k])
    else break
  }
  if (k <= last && text_of[k] == "--") k++
  if (k == last && reader != "" && text_of[k] ~ /^(-|--stdin)$/) k++
  if (k < last || (k == last && text_of[k] ~ /^(-|--stdin)$/) || (k > last && command ~ /line$/)) {
    todo("compare with \"$output\", for example with assert_same")
    return ""
  }
  no = command ~ /^refute/ ? "not_" : ""
  if (at_index != "") text = "\"${lines[" at_index "]}\""
  if (k > last && reader == "") return (no ? "assert_empty " : "assert_not_empty ") text
  expected = k > last ? "\"$" expected_name "\"" : quoted(text_of[k])
  if (mode == "" && unquote(expected) == "") return (no ? "assert_not_empty " : "assert_empty ") text
  if (mode == "regexp" && command ~ /output$/) check_anchors(expected, text)
  if (mode == "regexp") return reader "assert_" no "matches " expected " " text
  if (mode == "partial") return reader "assert_" no "contains " expected " " text
  if (command ~ /line$/ && at_index == "")
    return "assert_" no "contains $'\\n'" expected "$'\\n' $'\\n'" text "$'\\n'"
  return reader "assert_" no "same " expected " " text
}

# Returns the bashunit version of the command in the words k to last, or "" to leave it.
function convert_command(k, last, in_chain, is_ignored,   result, i, n, list) {
  result = version_of(k, last, in_chain, is_ignored)
  n = split(result, list, BREAK)
  for (i = 1; i <= n; i++) if (match(list[i], /^assert_[a-z_]+/) && substr(list[i], 1, RLENGTH) in own) {
    if (text_of[k] !~ /^(\[|\[\[|test)$/) todo("the suite has its own " substr(list[i], 1, RLENGTH))
    return ""
  }
  return result
}

# In a chain another command reads the status, and is_ignored says that a failure has no effect.
function version_of(k, last, in_chain, is_ignored,   command, n, rest, text, i) {
  command = text_of[k]
  n = last - k
  rest = rest_from(k + 1, last)
  if (command in HOOKS && command in own) return HOOKS[command] (n ? " " rest : "")
  if (command in own) return ""
  if (command == "[" || command == "[[" || command == "test")
    return kind == "test" && !in_chain ? convert_condition(k, last, 0) : ""
  if (command == "run") return run_command(k, last)
  if (command ~ /^(load|source|\.|bats_load_library)$/) return convert_load(command, k, last)
  if (command == "bats_require_minimum_version" || command == "temp_del") return DROP
  if (command == "skip") return "bashunit::skip_if true" (n ? " " rest : "")
  if (command == "fail") return "bashunit::fail" (n ? " " rest : "")
  if (command !~ /^(assert|refute)(_|$)/) {
    if (command ~ /^(bats|batslib)_/) todo("bashunit has no " command)
    return ""
  }
  if (is_ignored) {
    todo("a failed assertion always fails the test, use a condition")
    return ""
  }
  for (i = k; i <= last; i++) if (type_of[i] == "redirect" && (text_of[i] == "<<<" || command !~ /_output$/)) {
    todo("a bashunit assertion does not read the standard input")
    return ""
  }
  if (command == "assert_success") return "assert_same 0 \"$status\""
  if (command == "assert_failure") return (n ? "assert_same " quoted(rest) : "assert_not_same 0") " \"$status\""
  if (command ~ /^(assert|refute)_(output|line)$/) return compare_output(command, k, last)
  if (command ~ /^(assert|refute)$/) {
    if (text_of[k + 1] == "[") return convert_condition(k + 1, last, command == "refute")
    return (command == "assert" ? "assert_true " : "assert_false ") rest
  }
  if (n == 2 && command in SWAPPED) {
    if (command ~ /_regex$/) check_anchors(text_of[last], text_of[last - 1])
    return SWAPPED[command] " " quoted(text_of[last]) " " quoted(text_of[last - 1])
  }
  sub(/exist$/, "exists", command)
  if (n == 1 && command in HOLDS) return "assert_true [ " HOLDS[command] " " rest " ]"
  if (n == 1 && command in FAILS) return "assert_false [ " FAILS[command] " " rest " ]"
  if (command in RENAMED) {
    # "a.c" also finds "abc" in bats. That hides nothing when the text has to be there.
    text = unquote(text_of[last])
    if (command ~ /_contains$/ && (text ~ /[]*^\\[]|\.[*+]|\$$/ || command ~ /_not_/ && text ~ /[.$]/))
      todo("bats-file reads this text as a regular expression, bashunit as plain text")
    return RENAMED[command] " " rest
  }
  todo("bashunit has no " command)
  return ""
}

# assert_matches looks at each line of the value, bats at the whole text.
function has_anchor(pattern) {
  gsub(/\[\^/, "", pattern)
  return pattern ~ /[$^]/
}

function is_one_line(value) {
  return value ~ /^"?\$\{lines\[[^]]*\]\}"?$/
}

function check_anchors(pattern, value) {
  if (has_anchor(pattern) && !is_one_line(value))
    todo("assert_matches looks at each line, so ^ and $ mean its start and its end")
}

# The assertion for the condition in the words k to last: [ a = b ], [[ a == b ]], test a = b.
# When none means the same, [[ ]] stays as it is, and the others become assert_true [ ... ].
function convert_condition(k, last, is_negated,   is_command, same, no, n, op, left, right, starts, ends, i) {
  is_command = text_of[k] != "[["
  same = is_command ? (is_negated ? "assert_false " : "assert_true ") rest_from(k, last) : ""
  no = is_negated ? "not_" : ""
  if (text_of[k] != "test") last--
  if (text_of[k + 1] == "!") { no = no ? "" : "not_"; k++ }
  n = last - k
  if (n < 1 || n > 3) return same
  op = n == 1 ? "-n" : text_of[last - 1]
  if (op ~ /^(!=|-ne)$/) no = no ? "" : "not_"
  for (i = k + 1; i <= last; i++) {
    if (type_of[i] != "word" || text_of[i] ~ /^(-a|-o|&&|\|\||\(|\))$/) return same
    # A command splits $x without quotes. An assertion would miss the error of two words, and
    # the test can need it for the blanks in $(wc -l <file).
    if (!is_command || parts_of(text_of[i]) !~ /\$/ || text_of[i] ~ ONE_WORD) continue
    if (no || op ~ /^-[nz]$/ || text_of[i] ~ /\$\(|`/) return same
  }
  right = text_of[last]
  if (n < 3) {
    right = argument(right)
    if (right == "") return same
    if (op ~ /^-[nz]$/) return "assert_" ((op == "-z") == (no != "") ? "not_" : "") "empty " right
    if (op == "-f") return "assert_file_" no "exists " right
    if (op == "-d") return "assert_directory_" no "exists " right
    if (op ~ /^-[hL]$/) return "assert_is_" no "symlink " right
    return op == "-x" && !no ? "assert_is_file_executable " right : same
  }
  left = argument(text_of[k + 1])
  if (left == "") return same
  if (op == "=~") {
    if (reads_match) return same
    if (right ~ /^("[^"]*"|'[^']*')$/) return "assert_" no "contains " right " " left
    if (right ~ /['"`]|\$[A-Za-z_{(]/ || !is_one_line(left) && (has_anchor(right) || right ~ / /)) return same
    gsub(/\\ /, " ", right)
    return "assert_" no "matches '" right "' " left
  }
  if (!is_command && op ~ /^(=|==|!=)$/) {
    starts = sub(/^\*/, "", right)
    ends = right !~ /\\\*$/ && sub(/\*$/, "", right)
    if (right == "" || parts_of(right) ~ /[$*]/) return same
  }
  right = argument(right)
  if (right == "") return same
  if (op ~ /^(=|==|!=)$/) {
    if (starts && ends) return "assert_" no "contains " right " " left
    if (starts || ends) return "assert_string_" no (starts ? "ends" : "starts") "_with " right " " left
  } else {
    # As a text, 3 is not the same as the "  3" that wc prints on macOS.
    if (!is_number(left) || !is_number(right) || no && (op != "-ne" || unquote(left) !~ ONE_WORD)) return same
    # Two empty values are the same text, but an error for -eq.
    if (left ~ /[$`]/ && right ~ /[$`]/ && unquote(left right) !~ /\$(status|\{status\}|\{#)/) return same
    if (op in COMPARISONS) return COMPARISONS[op] " " right " " left
    if (op !~ /^-(eq|ne)$/) return same
  }
  if (left !~ /[$`]/ && right ~ /[$`]/) return "assert_" no "same " left " " right
  return "assert_" no "same " right " " left
}

# In [[ ]], a name stands for the value of the variable.
function is_number(word) {
  return word ~ /[$`]/ || unquote(word) ~ /^-?[0-9]+$/
}

# ---- Writing the result ----

function one_line(text) {
  gsub(BREAK, "; ", text)
  return text
}

# Looks whether another command reads the status of the group that starts at token k, as in
# "{ ...; } || x". Then used_token or used_line is its end.
function check_group(k,   i) {
  i = end_of_group(k)
  if (i) {
    while (type_of[i + 1] ~ /^(word|redirect)$/) i++
    if (text_of[i + 1] ~ CHAIN && i > used_token) used_token = i
    return
  }
  for (i = at + 1; i <= inputs; i++) {
    if (first_word[i] !~ /^(\}|\)|fi|done|esac)$/ || indent_of(input[i]) != indent) continue
    if (is_used_end[i] && i > used_line) used_line = i
    return
  }
}

# Whether a command outside of functions does more than to set a value or to load a file.
function has_effect(k, last,   word, command) {
  if (!(text_of[k] in HARMLESS) && text_of[k] !~ /^([({]|[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?\+?=)/) return 1
  for (; k <= last; k++) {
    word = text_of[k]
    if (word ~ /\$\$|\$\{?(BASHPID|RANDOM|SRANDOM|SECONDS|EPOCH[A-Z]*|BATS_TEST_TMPDIR)/) return 1
    if (word !~ /\$\(|`/) continue
    while (match(word, /(\$\(|[`;|]|&&)[ \t]*[A-Za-z_][A-Za-z0-9_.-]*/)) {
      command = substr(word, RSTART, RLENGTH)
      word = substr(word, RSTART + RLENGTH)
      sub(/^[^A-Za-z_]*/, "", command)
      if (!(command in HARMLESS) && !(command in PURE)) return 1
    }
  }
  return 0
}

# Marks the commands of bats inside of $( ), because they stay as they are.
function check_inside(word,   p, end, in_quotes, c, text, command) {
  for (p = 1; p && p <= length(word); p = end) {
    c = substr(word, p, 1)
    end = p + 1
    if (c == "\"") in_quotes = !in_quotes
    if (c == "\\" || c == "'" && !in_quotes) end = skip_part(word, p, 0)
    if (c != "`" && substr(word, p, 2) != "$(") continue
    end = skip_part(word, p, 0)
    text = substr(word, p, end - p)
    # Not the text of a heredoc.
    if (text ~ /<</) gsub(/\n[^\n]*/, "", text)
    if (text ~ />&3([^0-9]|$)/ && !has_own_3 && line !~ OPENS_3) todo("bashunit has no file descriptor 3")
    if (text == "$(temp_make)") continue
    while (match(text, /[`;&|({\n][ \t]*(run|skip|fail|load|temp_make|(assert|refute)(_[a-z_]*)?)[ \t)`;]/)) {
      command = substr(text, RSTART, RLENGTH)
      text = substr(text, RSTART + RLENGTH - 1)
      gsub(/[^a-z_]/, "", command)
      if (!(command in own)) todo("bashunit has no " command)
    }
  }
}

# Converts each command of the global line.
function convert_line(   k, e, i, first, before, after, copied, out, result, in_chain, is_used, is_denied, alone, \
  outer, body, body_end) {
  # bats prints what goes to 3 at once.
  for (k = 1; k < tokens; k++) if (text_of[k] == ">&" && text_of[k + 1] == "3" && !has_own_3 && line !~ OPENS_3)
    line = substr(line, 1, from_of[k + 1] - 1) "2" substr(line, to_of[k + 1] + 1)
  used_token = 0
  copied = 1
  outer = kind
  for (k = 1; k <= tokens; k = e + 1) {
    e = k
    if (text_of[k] == "(" && type_of[k] == "separator") check_group(k)
    if (type_of[k] != "word") continue
    body = text_of[k] == "function" ? k + 2 : k + 1
    if (text_of[body] == "(" && text_of[body + 1] == ")") body += 2
    else if (body == k + 1) body = 0
    if (body && is_start(k)) body_end = text_of[body] ~ /^[{(]$/ ? end_of_group(body) : tokens
    kind = k <= body_end ? "function" : outer
    while (e < tokens && type_of[e + 1] !~ /^(separator|comment)$/) e++
    for (i = k - 1; type_of[i] == "comment"; i--) continue
    before = type_of[i] == "separator" ? text_of[i] : ""
    after = type_of[e + 1] == "separator" ? text_of[e + 1] : ""
    alone = before == "" && after == ""
    is_denied = 0
    for (first = k; first <= e && text_of[first] ~ /^(then|do|else|if|elif|while|until|!|\{)$/; first++) {
      alone = 0
      if (text_of[first] ~ /^(if|elif|while|until)$/) is_question = 1
      if (text_of[first] ~ /^(then|do|else)$/) is_question = 0
      if (text_of[first] == "!") is_denied = 1
      if (text_of[first] ~ /^(if|while|until|\{)$/) check_group(first)
    }
    if (first > e) continue
    if (text_of[first] ~ /^(for|case)$/) check_group(first)
    k = first
    run_prefix = ""
    while (first < e && text_of[first] ~ /^[A-Za-z_][A-Za-z0-9_]*=/) run_prefix = run_prefix text_of[first++] " "
    if (text_of[first] != "run") first = k
    for (i = k; i <= e; i++) check_inside(text_of[i])
    if (kind == "" && !top_level && has_effect(first, e)) {
      todo("bashunit runs this once per file, bats before each test; does it belong in set_up?")
      top_level = 1
    }
    if ((before ~ /^\|&?$/ || after ~ /^\|&?$/) && text_of[first] ~ /^(run|(assert|refute)(_.*)?)$/) {
      todo("a pipe hides the result of " text_of[first] ", write it into output=$(...)")
      continue
    }
    if (text_of[first] == "set" && rest_from(first + 1, e) ~ /^[+-]([a-z]*e|o errexit)/)
      ignores_failures = text_of[first + 1] ~ /^\+/
    in_chain = is_question || is_denied || before ~ /^(&&|\|\|)$/ || after ~ /^(&&?|\|\|)$/
    is_used = is_question || is_denied || k <= used_token || at <= used_line || ignores_failures
    result = convert_command(first, e, in_chain || is_used, \
      is_used || after == "||" && substr(line, from_of[e + 2]) !~ /(^|[ \t;{(])(false|fail|(return|exit)[ \t]+[1-9])/)
    if (result == "") continue
    if (!alone) result = result == DROP ? ":" : one_line(result)
    if (in_chain && text_of[first] == "run") result = "{ " result "; }"
    if (heredocs && match(result, BREAK)) {
      behind_heredoc = indent substr(result, RSTART + 1) "\n"
      gsub(BREAK, "\n" indent, behind_heredoc)
      result = substr(result, 1, RSTART - 1)
    }
    gsub(BREAK, "\n" indent, result)
    out = out substr(line, copied, from_of[k] - copied) result
    copied = to_of[e] + 1
  }
  kind = outer
  write(out substr(line, copied))
}

# Whether the test file sets the folder in any case. In a helper file, that cannot be known.
function is_set(word) {
  if (word ~ /DIRNAME/) return 1
  return is_test_file && !((word ~ /TEST/ ? "setup" : "setup_file") in is_doubtful)
}

# With ":?", a folder that nobody has set ends the test, instead of turning
# "$BATS_SUITE_TMPDIR/x" into "/x". It also guards the folders that a test deletes.
function rename_variables(text,   rest, word, removes) {
  gsub(/\$BATS_TMPDIR|\$\{BATS_TMPDIR\}/, "${TMPDIR:-/tmp}", text)
  if (!("temp_make" in own)) gsub(/\$\(temp_make\)/, "$(bashunit::temp_dir)", text)
  removes = text ~ /(^|[^A-Za-z0-9_.-])rm[ \t]/
  rest = text
  text = ""
  while (match(rest, /\$(BATS_[A-Z_]+|\{BATS_[A-Z_]+\})/)) {
    word = substr(rest, RSTART, RLENGTH)
    if (word ~ /(DIR|DIRNAME|FILENAME)\}?$/ && (removes || word !~ KNOWN_FOLDER || !is_set(word))) {
      gsub(/[${}]/, "", word)
      word = "${" word ":?}"
    }
    text = text substr(rest, 1, RSTART - 1) word
    rest = substr(rest, RSTART + RLENGTH)
  }
  text = text rest
  gsub(/BATS_TEST_DIRNAME/, "TEST_DIRNAME", text)
  gsub(/BATS_TEST_TMPDIR/, "TEST_TMPDIR", text)
  gsub(/BATS_FILE_TMPDIR/, "FILE_TMPDIR", text)
  return text
}

function write(text,   rest) {
  text = rename_variables(text)
  for (rest = text; match(rest, /BATS_[A-Z_]+/); rest = substr(rest, RSTART + RLENGTH))
    todo("bashunit does not set " substr(rest, RSTART, RLENGTH))
  if (first_command != "" && match(text, /^[ \t]*\{/))
    text = substr(text, 1, RLENGTH) with_first(substr(text, RLENGTH + 1))
  output = output todos header text "\n"
  todos = header = ""
}

# The command that a function needs first, and the rest of the line behind its "{".
function with_first(rest,   command) {
  if (first_command == "") return rest
  command = rest ~ /[^ \t]/ ? " " first_command ";" : "\n" body_indent(at) first_command
  first_command = ""
  return first_mark command MARK_END rest
}

function body_indent(i,   text) {
  while (++i <= inputs && input[i] ~ /^[ \t]*(\{[ \t]*)?$/) continue
  text = indent_of(input[i])
  return length(text) > length(indent) ? text : indent "  "
}

# Starts a function when the global line has its header. That of a test or a hook goes into the
# global header with its new name, and the line keeps the rest. Returns 1 when a test or a hook
# also ends in this line.
function convert_header(   k, new_name, is_closed, text) {
  k = read_header()
  if (!k) return 0
  is_closed = ends_in_line(k)
  if (is_test && text_of[1] != "@test") line = substr(line, 1, from_of[tokens] - 1)
  if (text_of[1] == "@test") new_name = name_of(title)
  else if (name in HOOKS) new_name = HOOKS[name]
  else if (is_test) new_name = name_of(name)
  else if (name ~ /^test_/ && kind == "") todo("bashunit runs this function as a test, give it another name")
  else if (name ~ /^bats::/) todo("bashunit has no " name)

  if (new_name == "") {
    # Counts an assertion of the project like one of bashunit.
    first_mark = ""
    first_command = name ~ /^(assert|refute)(_|$)/ ? "bashunit::assert_once" : ""
    if (text_of[k] ~ /^[{(]$/) line = substr(line, 1, to_of[k]) with_first(substr(line, to_of[k] + 1))
    if (is_closed) return 0
  }
  enter_function(k, is_test ? "test" : new_name != "" ? "hook" : "function")
  is_question = ignores_failures = top_level = 0
  if (new_name == "") return 0
  first_command = first_mark = ""
  if (new_name == "set_up") { first_command = TEST_TMP; first_mark = SET_UP }
  if (new_name == "set_up_before_script") { first_command = FILE_TMP; first_mark = SET_UP_FILE }
  header = indent "function " new_name "()"
  text = text_of[k]
  line = substr(line, to_of[k] + 1)
  sub(/[ \t]+$/, "", line)
  if (text ~ /^[{(]$/) {
    header = header " " text
    text = with_first(line)
    header = header substr(text, 1, length(text) - length(line))
  }
  return is_closed
}

# "# bats test_tags=a, b" and "# bats file_tags=a, b"
function convert_tags(text,   n, i, list, of_file) {
  of_file = text ~ /file_tags=/
  sub(/^.*_tags=/, "", text)
  gsub(/[ \t]/, "", text)
  n = split(text, list, ",")
  if (of_file && file_tags++) todo("bashunit adds these tags to every test of the file")
  output = output todos
  todos = ""
  if (of_file && n) {
    gsub(/,/, " ", text)
    output = output "# @tags " text "\n"
  } else for (i = 1; i <= n; i++) output = output indent "# @tag " list[i] "\n"
}

function convert_file(   i, last, closed) {
  for (i = 1; i <= inputs; i++) {
    at = i
    line = input[i]
    indent = indent_of(line)
    if (i == 1 && line ~ /^#!.*bats/) { output = "#!/usr/bin/env bash\n"; continue }
    if (line ~ /^[ \t]*#[ \t]*bats[ \t]+(test|file)_tags=/) { convert_tags(line); continue }
    if (line ~ /^[ \t]*(#.*)?$/) {
      sub(/shell=bats/, "shell=bash", line)
      output = output line "\n"
      continue
    }
    last = read_command(i)
    if (!last) {
      todo("the script cannot read the command that starts here")
      write(input[i])
      continue
    }
    if (text_of[1] == kind_closer && indent == kind_indent) leave_function()
    closed = convert_header()
    split_line()
    mark_patterns()
    convert_line()
    if (closed) leave_function()
    i = end_of_heredocs(last)
    while (++last <= i) output = output rename_variables(input[last]) "\n"
    output = output behind_heredoc
    behind_heredoc = ""
  }
}

# Removes the lines that are not needed any more, and a second blank line that they leave
# behind. A block needs a command: ":" takes the place of its only one, and a hook goes.
function without_dropped(text,   n, list, i, k, from, before, after, kept) {
  n = split(text, list, "\n") - 1
  for (i = 1; i <= n; i++) {
    if (list[i] !~ /^[ \t]*\001/) {
      if (list[i] !~ /^[ \t]*(#.*)?$/) before = i
      kept[i] = 1
      continue
    }
    for (after = i; after <= n && list[after] ~ /^[ \t]*(#.*|\001.*)?$/; after++) continue
    for (from = i; i < after; i++) kept[i] = list[i] !~ /^[ \t]*\001/
    i--
    if (list[before] ~ /(^|[ \t;])(if|elif|while|until|then|do|else|\{)[ \t]*(#.*)?$|[()][ \t]*(#.*)?$/ &&
      list[after] ~ /^[ \t]*(then|do|fi|else|elif|done|\}|\)|;;|esac)/) {
      for (k = before + 1; k < after && list[k] !~ /#/; k++) continue
      if (k == after && list[before] ~ /^function (set_up|tear_down)[a-z_]*\(\) \{$/) {
        for (k = before; k <= after; k++) kept[k] = 0
        i = after
        if (list[after + 1] == "") kept[++i] = 0
        before = 0
      } else {
        for (k = from; k < after; k++) if (list[k] ~ /^[ \t]*$/) kept[k] = 0
        list[from] = indent_of(list[from]) ":"
        kept[from] = 1
      }
    }
  }
  text = ""
  for (i = 1; i <= n; i++) {
    if (!kept[i]) { from = i; continue }
    # The blank line behind a removed one, when there is one before it or nothing.
    if (list[i] == "" && from == i - 1 && text ~ /(^|\n|\{)\n$/) continue
    text = text list[i] "\n"
  }
  return text
}

# Returns the comments at the top of the file, without the one of the first function.
function head_of(text,   n, list, i, head, last_blank) {
  n = split(text, list, "\n")
  for (i = 1; i <= n && list[i] ~ /^[ \t]*(#.*)?$/ && list[i] !~ /^# @tag/; i++) if (list[i] !~ /#/) last_blank = i
  if (!last_blank) return list[1] ~ /^#!/ ? list[1] "\n" : ""
  for (i = 1; i <= last_blank; i++) head = head list[i] "\n"
  return head
}

function hook(name, command) {
  return "function " name "() {\n" (output ~ /\n\t/ ? "\t" : "  ") command "\n}\n\n"
}

BEGIN {
  path = ENVIRON["BATS_FILE"]
  is_test_file = path ~ /\.bats$/
  folder = ENVIRON["BATS_FOLDER"]
  split(ENVIRON["BATS_NAMED"], named, "\n")
  ONE_WORD = "^\\$(status|\\{status\\}|\\{#[^}]*\\}|[#?])$"
  CHAIN = "^(&&?|\\|\\||\\|&?)$"
  OPENS_3 = "(^|[^0-9&])3[<>]"
  KNOWN_FOLDER = "BATS_(TEST_DIRNAME|TEST_TMPDIR|FILE_TMPDIR)"
  DROP = "\001"
  SET_UP = "\002"
  SET_UP_FILE = "\003"
  MARK_END = "\005"
  BREAK = "\004"
  n = split("export readonly declare typeset set shopt unset source . load bats_load_library " \
    "bats_require_minimum_version [ [[ test : true alias trap umask " \
    "if then elif else fi for while until do done case esac } ]", list, " ")
  for (i = 1; i <= n; i++) HARMLESS[list[i]] = 1
  n = split("cd pwd dirname basename realpath readlink uname cat echo printf git command which tr sed awk grep " \
    "cut head tail sort wc id whoami hostname tput", list, " ")
  for (i = 1; i <= n; i++) PURE[list[i]] = 1
  HOOKS["setup"] = "set_up"
  HOOKS["teardown"] = "tear_down"
  HOOKS["setup_file"] = "set_up_before_script"
  HOOKS["teardown_file"] = "tear_down_after_script"
  COMPARISONS["-lt"] = "assert_less_than"
  COMPARISONS["-le"] = "assert_less_or_equal_than"
  COMPARISONS["-gt"] = "assert_greater_than"
  COMPARISONS["-ge"] = "assert_greater_or_equal_than"
  SWAPPED["assert_equal"] = "assert_same"
  SWAPPED["assert_not_equal"] = "assert_not_same"
  SWAPPED["assert_regex"] = "assert_matches"
  SWAPPED["refute_regex"] = "assert_not_matches"
  # What bats-file checks with one operator of "[".
  n = split("-e exists -b block_exists -c character_exists -p fifo_exists -S socket_exists " \
    "-k sticky_bit -u file_user_id_set -g file_group_id_set -s size_not_zero", list, " ")
  for (i = 1; i < n; i += 2) HOLDS["assert_" list[i + 1]] = list[i]
  n = split("-e not_exists -b block_not_exists -c character_not_exists -p fifo_not_exists " \
    "-S socket_not_exists -k no_sticky_bit -u file_not_user_id_set -g file_not_group_id_set " \
    "-s size_zero -s file_empty -x file_not_executable", list, " ")
  for (i = 1; i < n; i += 2) FAILS["assert_" list[i + 1]] = list[i]
  RENAMED["assert_file_exists"] = "assert_file_exists"
  RENAMED["assert_file_not_exists"] = "assert_file_not_exists"
  RENAMED["assert_dir_exists"] = "assert_directory_exists"
  RENAMED["assert_dir_not_exists"] = "assert_directory_not_exists"
  RENAMED["assert_link_exists"] = "assert_is_symlink"
  RENAMED["assert_link_not_exists"] = "assert_is_not_symlink"
  RENAMED["assert_file_not_empty"] = "assert_is_file_not_empty"
  RENAMED["assert_file_executable"] = "assert_is_file_executable"
  RENAMED["assert_file_contains"] = "assert_file_contains"
  RENAMED["assert_file_not_contains"] = "assert_file_not_contains"
  RENAMED["assert_file_permission"] = "assert_file_permissions"
  RENAMED["assert_symlink_to"] = "assert_symlink_to"
  RENAMED["assert_files_equal"] = "assert_files_equals"
  RENAMED["assert_files_not_equal"] = "assert_files_not_equals"

  expected_name = "expected"
  scan(path)
  TEST_TMP = export "TEST_TMPDIR=\"$(bashunit::temp_dir)\""
  FILE_TMP = export "FILE_TMPDIR=\"$(bashunit::temp_dir)\""
  if (!is_test_file) {
    # Each test file that loads the helper can need the folders. The file can have made its own.
    needs_test_tmp = needs_file_tmp = 1
    FILE_TMP = "[ -d \"${FILE_TMPDIR:-}\" ] || " FILE_TMP
  } else if (needs_early_file_tmp) needs_file_tmp = 0
  read_file(path)
  convert_file()

  if (is_test_file) {
    # A failing command ends a test, as in bats.
    if (output !~ /^#!/) output = "#!/usr/bin/env bash\n\n" output
    sub(/\n/, "\n# bashunit: errexit\n", output)
  }
  if (!needs_test_tmp) sub(/\002[^\005]*\005/, "", output)
  if (!needs_file_tmp) sub(/\003[^\005]*\005/, "", output)
  gsub(/[\002\003\005]/, "", output)
  output = without_dropped(output)
  if (is_test_file) {
    head = head_of(output)
    output = substr(output, length(head) + 1)
    if (needs_folder) added = export "TEST_DIRNAME=\"$(cd \"$(bashunit::current_dir)\" && pwd)\"\n"
    if (needs_early_test_tmp) added = added TEST_TMP "\n"
    if (needs_early_file_tmp) added = added FILE_TMP "\n"
    if (needs_file_tmp && !("setup_file" in sets_folder)) hooks = hook("set_up_before_script", FILE_TMP)
    if (needs_test_tmp && !("setup" in sets_folder)) hooks = hooks hook("set_up", TEST_TMP)
    if (added != "" && (hooks != "" || output !~ /^source /)) added = added "\n"
    added = added hooks
    if (added != "" && head !~ /\n\n$/) head = head "\n"
  }
  printf "%s%s%s", head, added, output >ENVIRON["BATS_TARGET"]
}
AWK

WORK=""
FAILED=0
SOURCES=()
CONVERTED=()
NAMED=""

function complain() {
  printf 'Error: %s\n' "$1" >&2
  FAILED=1
}

# Prints the folder of a file with its slash, and nothing for the current folder.
function folder_of() {
  case "$1" in */*) printf '%s/\n' "${1%/*}" ;; esac
}

# A folder can have two names, as in test/../test/helper.bash. A link to a file is another file.
function was_seen() {
  local source folder
  folder=$(folder_of "$1")
  for source in ${SOURCES[@]+"${SOURCES[@]}"}; do
    [ "${source##*/}" != "${1##*/}" ] || [ ! "$(folder_of "$source")." -ef "$folder." ] || return 0
  done
  return 1
}

# Converts a file after the helper files that it loads, so that no test file is left without
# one of them. Arguments: $1 - the file, $2 - the folder that load starts from, with its slash
function convert() {
  local path=$1 folder=$2 target result helper
  target=$(target_of "$path")
  SOURCES[${#SOURCES[@]}]=$path
  result="$WORK/${#SOURCES[@]}"
  if [ ! -r "$path" ]; then
    complain "cannot read $path"
    return 1
  fi
  if ! BATS_FILE="$path" BATS_FOLDER="$folder" BATS_TARGET="$result" BATS_NAMED="$NAMED" \
    LC_ALL=C awk -f "$WORK/converter.awk" >"$result.helpers" </dev/null; then
    complain "cannot convert $path"
    return 1
  fi
  while IFS= read -r helper; do
    if ! was_seen "$helper" && ! convert "$helper" "$folder"; then return 1; fi
  done <"$result.helpers"

  if [ -e "$target" ] || [ -L "$target" ]; then
    # The same text is from an earlier run.
    if ! cmp -s "$result" "$target"; then
      complain "$target exists already"
      return 0
    fi
  elif ! (set -C && : >"$target") 2>/dev/null; then
    complain "cannot write $target"
    return 1
  elif ! cat "$result" >"$target"; then
    complain "cannot write $target"
    rm -f "$target"
    return 1
  fi
  CONVERTED[${#CONVERTED[@]}]=$target
  printf '%s -> %s\n' "$path" "$target"
}

# Whether the folder is one of the folders around it, through a link.
function is_loop() {
  local folder=$1
  while [ "$folder" != "${folder%/*}" ]; do
    folder=${folder%/*}
    [ ! "$1" -ef "${folder:-/}" ] || return 0
  done
  return 1
}

# Prints the bats files in a folder and its subfolders. "# folder: ..." is a note about a
# folder, for example about bats itself as a Git submodule, which is no part of the suite.
function files_in() {
  local entry found
  for entry in "$1"/* "$1"/.[!.]*; do
    if [ ! -d "$entry" ]; then
      case "$entry" in *.bats | */setup_suite.bash) printf '%s\n' "$entry" ;; esac
    elif [ "${entry##*/}" = .git ] || is_loop "$entry"; then
      continue
    elif [ -e "$entry/.git" ] || [ -e "$entry/bin/bats" ] || [ "${entry##*/}" = node_modules ] ||
      { [ -e "$entry/load.bash" ] && [ -d "$entry/src" ]; }; then
      printf '# %s: left out, it is another project\n' "$entry"
    else
      found=$(files_in "$entry")
      [ -z "$found" ] || printf '%s\n' "$found"
      [ -z "$found" ] || [ ! -L "$entry" ] ||
        printf '# %s: bashunit does not follow this link, name the folder when you run the tests\n' "$entry"
    fi
  done
}

function main() {
  local path files found notes=""
  files=()
  case "${1:-}" in
  -h | --help)
    usage
    return 0
    ;;
  '')
    usage >&2
    return 1
    ;;
  esac

  for path in "$@"; do
    if [ ! -d "$path" ]; then
      files[${#files[@]}]=$path
      continue
    fi
    found=$(files_in "${path%/}")
    case "$found" in *.bats*) ;; *) complain "no .bats file in $path" ;; esac
    while IFS= read -r path; do
      case "$path" in
      '') ;;
      '# '*) notes="$notes${path#??}"$'\n' ;;
      *.bats) files[${#files[@]}]=$path ;;
      *) notes="$notes$path: bashunit has no setup_suite, use a bootstrap file"$'\n' ;;
      esac
    done <<<"$found"
  done
  NAMED=$(printf '%s\n' ${files[@]+"${files[@]}"})

  WORK=$(mktemp -d "${TMPDIR:-/tmp}/bats-to-bashunit.XXXXXX")
  trap 'rm -rf "${WORK:?}"' EXIT
  printf '%s' "$CONVERTER" >"$WORK/converter.awk"
  for path in ${files[@]+"${files[@]}"}; do
    if [ ! -f "$path" ]; then
      complain "no such file: $path"
    elif ! target_of "$path" >/dev/null; then
      complain "not a .bats or .bash file: $path"
    elif ! was_seen "$path"; then
      convert "$path" "$(folder_of "$path")" || true
    fi
  done
  if [ "${#CONVERTED[@]}" -gt 0 ]; then
    grep -Hn 'TODO(bats)' -- "${CONVERTED[@]}" | sed 's/:[[:space:]]*# TODO(bats)//' || true
  fi
  printf '%s' "$notes"
  return "$FAILED"
}

main "$@"
