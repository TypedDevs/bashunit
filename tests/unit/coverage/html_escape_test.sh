#!/usr/bin/env bash

# The report escapes the source in awk, because Bash cannot do it in all versions: from 5.2 on,
# a bare `&` in a replacement is the matched text, and `\&` leaves a backslash on 3.2.

function fixture_with() { # $@ = lines
  local file
  file="$(bashunit::temp_file html_escape).txt"
  printf '%s\n' "$@" >"$file"
  echo "$file"
}

function escaped_lines() { # $1 = source file
  bashunit::coverage::html_code_rows "$1" /dev/null |
    sed -n 's|^ *<td class="code">\(.*\)</td>$|\1|p'
}

function test_every_line_of_a_file_is_escaped() {
  local file
  file="$(fixture_with \
    'a & b' \
    '<div class="x">' \
    'x > y && z' \
    'if [ "$a" -lt "$b" ]; then' \
    'printf "%s\n" "<tag>"' \
    '&amp; already escaped' \
    'back\slash <tag>' \
    'no specials here')"

  assert_same 'a &amp; b
&lt;div class="x"&gt;
x &gt; y &amp;&amp; z
if [ "$a" -lt "$b" ]; then
printf "%s\n" "&lt;tag&gt;"
&amp;amp; already escaped
back\slash &lt;tag&gt;
no specials here' "$(escaped_lines "$file")"
}

function test_the_ampersand_is_not_a_backreference() {
  local file
  file="$(fixture_with '<a href="x">A & B</a>' 'x > y')"

  assert_same '&lt;a href="x"&gt;A &amp; B&lt;/a&gt;
x &gt; y' "$(escaped_lines "$file")"
}

# The `&` first, or the one of `&lt;` would be escaped again.
function test_the_ampersand_is_replaced_before_the_angle_brackets() {
  local file
  file="$(fixture_with '<x>')"

  assert_same '&lt;x&gt;' "$(escaped_lines "$file")"
}

function test_an_empty_line_stays_an_empty_line() {
  local file
  file="$(fixture_with 'a' '' 'b')"

  assert_same 'a

b' "$(escaped_lines "$file")"
}
