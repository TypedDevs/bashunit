#!/usr/bin/env bash

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
}

function _comment_history_violations() {
  local root=$1 file
  set -o pipefail
  {
    printf '%s\0' "$root/bashunit"
    find "$root/src" -type f -name '*.sh' -print0
  } | LC_ALL=C xargs -0 awk '
    /#[0-9]/ || tolower($0) ~ /(pr|issue)[[:blank:]]+#/ {
      if (!seen[FILENAME]++) printf "%s%c", FILENAME, 0
    }
  ' | while IFS= read -r -d '' file; do
    shfmt -ln=bash --to-json <"$file" | jq -r --arg file "${file#"$root"/}" '
      [.. | objects | select(has("Hash") and has("Text"))
        | select(("#" + .Text) | test("#[0-9]{3,4}([^0-9]|$)|(^|[^[:alnum:]_])(pr|issue)[[:blank:]]+#"; "i"))]
      | sort_by(.Hash.Offset)[] | "\($file):\(.Hash.Line): #\(.Text)"
    ' || return 1
  done
}

function test_source_comments_do_not_reference_issues_or_pull_requests() {
  bashunit::skip_unless_command shfmt jq
  local output code=0
  output=$(_comment_history_violations "$ROOT_DIR") || code=$?

  assert_same 0 "$code"
  if [ -n "$output" ]; then
    bashunit::fail "${output%%$'\n'*}"
  fi
}

function test_issue_references_are_reported_with_the_file_and_line() {
  bashunit::skip_unless_command shfmt jq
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
  bashunit::skip_unless_command shfmt jq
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

function test_shell_comments_inside_commands_and_literal_hashes_are_distinguished() {
  bashunit::skip_unless_command shfmt jq
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/src"
  : >"$dir/bashunit"
  cat >"$dir/src/probe.sh" <<'PROBE'
value=${empty:- # See #123}
value="$(case x in x)
  : # See #456
;; esac)"
value=`
  : # See #789
`
cat <<\
END
# See #333 in the heredoc
END
#1234
printf %s abc\
#123
cat <<EOF \
; # See #222
text
EOF
PROBE

  assert_same 'src/probe.sh:3: # See #456
src/probe.sh:6: # See #789
src/probe.sh:12: #1234
src/probe.sh:16: # See #222' "$(_comment_history_violations "$dir")"
}
