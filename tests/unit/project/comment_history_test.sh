#!/usr/bin/env bash

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
}

function _comment_history_violations() {
  local root=$1
  {
    printf '%s\0' "$root/bashunit"
    find "$root/src" -type f -name '*.sh' -print0
  } | LC_ALL=C xargs -0 awk -v root="$root" '
    BEGIN { single = sprintf("%c", 39); backtick = sprintf("%c", 96) }

    function heredoc(line, at,   j, char, delim_quote, word, strip_tabs) {
      j = at + 2
      strip_tabs = (substr(line, j, 1) == "-")
      if (strip_tabs) j++
      while (substr(line, j, 1) ~ /[[:blank:]]/) j++
      for (; j <= length(line); j++) {
        char = substr(line, j, 1)
        if (delim_quote != "") {
          if (char == delim_quote) delim_quote = ""
          else word = word char
        } else if (char == single || char == "\"") delim_quote = char
        else if (char == "\\") word = word substr(line, ++j, 1)
        else if (char ~ /[[:blank:];&|()<>]/) break
        else word = word char
      }
      if (word != "") {
        pending++
        delimiter[pending] = word
        strip[pending] = strip_tabs
      }
      return j - 1
    }

    FNR == 1 { quote = ""; pending = 0; body = 1; arithmetic_depth = 0; command_depth = 0 }
    {
      line = $0
      sub(/\r$/, "", line)
      if (body <= pending) {
        if (strip[body]) sub(/^\t+/, "", line)
        if (line == delimiter[body]) body++
        next
      }

      at_word_start = 1
      for (i = 1; i <= length(line); i++) {
        char = substr(line, i, 1)
        if ((quote == "" || quote == "\"") && !arithmetic_depth &&
            substr(line, i, 2) == "$(" && substr(line, i + 2, 1) != "(") {
          command_depth++
          outer_quote[command_depth] = quote
          outer_escapes[command_depth] = quote_escapes
          parens[command_depth] = 1
          quote = ""
          at_word_start = 1
          i++
          continue
        }
        if (quote != "") {
          if (char == "\\" && quote_escapes) { i++; continue }
          if (char == quote) quote = ""
          continue
        }
        if (char == "\\") { i++; at_word_start = 0; continue }
        if (char == single || char == "\"" || char == backtick) {
          quote = char
          quote_escapes = (char != single || (i > 1 && substr(line, i - 1, 1) == "$"))
          at_word_start = 0
          continue
        }
        if (arithmetic_depth) {
          if (char == "(") arithmetic_depth++
          else if (char == ")") arithmetic_depth--
          continue
        }
        if (char == "(" && substr(line, i + 1, 1) == "(") {
          arithmetic_depth = 2
          i++
          continue
        }
        if (command_depth && char == "(") parens[command_depth]++
        if (command_depth && char == ")" && --parens[command_depth] == 0) {
          quote = outer_quote[command_depth]
          quote_escapes = outer_escapes[command_depth]
          command_depth--
          at_word_start = 0
          continue
        }
        if (char == "#" && at_word_start) {
          comment = substr(line, i + 1)
          if (comment ~ /#[0-9][0-9][0-9][0-9]?([^0-9]|$)/ ||
              tolower(comment) ~ /(^|[^[:alnum:]_])(pr|issue)[[:blank:]]+#/) {
            printf "%s:%d: #%s\n", substr(FILENAME, length(root) + 2), FNR, comment
          }
          break
        }
        if (char == "<" && substr(line, i + 1, 1) == "<") {
          if (substr(line, i + 2, 1) == "<") i += 2
          else i = heredoc(line, i)
        }
        at_word_start = (char ~ /[[:blank:];&|()<>]/)
      }
    }
  '
}

function test_source_comments_do_not_reference_issues_or_pull_requests() {
  local output code=0
  output=$(_comment_history_violations "$ROOT_DIR") || code=$?

  assert_same 0 "$code"
  if [ -n "$output" ]; then
    bashunit::fail "${output%%$'\n'*}"
  fi
}

function test_issue_references_are_reported_with_the_file_and_line() {
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/src"
  printf '%s\n' '# See #123.' 'printf x # See PR #12.' "cat <<'END HERE'" \
    '# A heredoc issue #1234' 'END HERE' 'echo $((5 << 1)) # See #456.' \
    'value="$(' '  : # See #789.' ')"' >"$dir/src/probe.sh"
  printf '%s\n' '# See issue #9.' >"$dir/bashunit"

  assert_same 'bashunit:1: # See issue #9.
src/probe.sh:1: # See #123.
src/probe.sh:2: # See PR #12.
src/probe.sh:6: # See #456.
src/probe.sh:8: # See #789.' "$(_comment_history_violations "$dir")"
}

function test_reference_like_text_in_shell_data_is_ignored() {
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/src"
  : >"$dir/bashunit"
  cat >"$dir/src/probe.sh" <<'PROBE'
printf '%s\n' "# issue #1234, #333"
printf '%s\n' 'A multiline string
# A multiline issue #1234
'
echo keeps\ #1234
cat <<'EOF' <<SECOND
# An issue #1234 in a quoted heredoc
EOF
# A PR #1234 in a second heredoc
SECOND
read -r value <<<"# Another #1234"
PROBE

  assert_empty "$(_comment_history_violations "$dir")"
}
