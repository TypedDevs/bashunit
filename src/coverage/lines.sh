#!/usr/bin/env bash

# Static line classification and reading recorded hit data.


# Whether a line only declares a function, with at most the start of the body and a comment
# behind it. The awk rules have the same as bu_declared.
# Arguments: $1 - the line, without blanks around it
function bashunit::coverage::is_declaration() {
  local body=$1 has_keyword=false
  case "$body" in
  function[[:space:]]*)
    has_keyword=true
    body=${body#function}
    body=${body#"${body%%[![:space:]]*}"}
    ;;
  esac
  local name=${body%%[[:space:]()\{\}\#;\&|<>=\$\`\"\'\\]*}
  [ -n "$name" ] || return 1
  body=${body#"$name"}
  body=${body#"${body%%[![:space:]]*}"}
  case "$body" in
  '()'*) body=${body#'()'} ;;
  *) [ "$has_keyword" = true ] || return 1 ;;
  esac
  body=${body#"${body%%[![:space:]]*}"}
  case "$body" in
  '{'[[:space:]]* | '('[[:space:]]*)
    body=${body#?}
    case "${body#"${body%%[![:space:]]*}"}" in '#'*) return 0 ;; esac
    return 1
    ;;
  '' | '{' | '(' | '#'*) return 0 ;;
  esac
  return 1
}

# Classify executable lines without forking on the report's per-line path.
# The rules match the awk classifier, including the documented edge cases.
# Exclude comments, shebangs, brace-only lines, bare continuations, control-flow
# keywords, redirected loop terminators, function declarations and case patterns.
# The text does not tell a pattern `(a)` from a subshell, so load_case_patterns has to come
# first. Without it, such a line counts.
# Arguments are line content and line number. Return 0 when executable, 1 otherwise.
function bashunit::coverage::is_executable_line() {
  local line="$1"
  local lineno="$2"

  [ -z "${line// /}" ] && return 1

  local stripped="${line#"${line%%[![:space:]]*}"}"
  local _trail="${stripped##*[![:space:]]}"
  local trimmed="${stripped%"$_trail"}"

  case "$trimmed" in
  '#'*) return 1 ;;             # Comments (including shebang)
  '{' | '}' | [\\]) return 1 ;; # Braces only, or a bare line continuation
  esac

  # A keyword may butt straight up against a trailing comment (`done#note`),
  # so end the token at a `#` as well as at whitespace.
  local first="${trimmed%%[[:space:]]*}"
  first="${first%%'#'*}"
  case "$first" in
  'then' | 'else' | 'fi' | 'do' | 'done' | 'esac' | 'in' | ';;' | ';;&' | ';&' | ')')
    local rest="${trimmed#"$first"}"
    local _rl="${rest%%[![:space:]]*}"
    rest="${rest#"$_rl"}"
    case "$rest" in '' | '#'*) return 1 ;; esac
    # A loop terminator still terminates a loop when a redirection or a pipe
    # follows it: `done < file`, `done | sort`. Reaching here means `done` was
    # followed by whitespace and something that is not a comment.
    if [ "$first" = 'done' ]; then
      return 1
    fi
    ;;
  esac

  case "$trimmed" in
  function[[:space:]]* | *'()'*) ! bashunit::coverage::is_declaration "$trimmed" || return 1 ;;
  esac

  # A case arm ends with ) followed by whitespace or a comment. Its decision is
  # counted by branch coverage. An earlier ( means ) closes a statement instead,
  # as in x=$(foo), ((i++)) or cmd <(sub). Backslashes must not affect that choice.
  case "$line" in
  *')'*)
    local cp_before="${line%%')'*}"
    case "$cp_before" in
    '' | *'('*) : ;;
    *)
      local cp_after="${line#*')'}"
      cp_after="${cp_after#"${cp_after%%[![:space:]]*}"}"
      case "$cp_after" in '' | '#'*) return 1 ;; esac
      ;;
    esac
    ;;
  esac

  case "$_BASHUNIT_COVERAGE_CASE_PATTERNS" in *",$lineno,"*) return 1 ;; esac

  return 0
}

# The lines of the loaded file that only have a case pattern, although their text looks like a
# command, as ",3,7,".
_BASHUNIT_COVERAGE_CASE_PATTERNS=","

# Loads them for is_executable_line. The statistics have them from their pass over all files.
# Arguments: $1 - source file
function bashunit::coverage::load_case_patterns() {
  _BASHUNIT_COVERAGE_CASE_PATTERNS=","
  if bashunit::coverage::lookup_get "_BASHUNIT_COVLOOKUP_STATS_" "$1"; then
    _BASHUNIT_COVERAGE_CASE_PATTERNS=${_BASHUNIT_COVERAGE_STATS_PATTERNS[_BASHUNIT_COVERAGE_LOOKUP_OUT]}
    return 0
  fi
  [ -f "$1" ] || return 0

  local line lineno=0 found=","
  bashunit::coverage::scan_reset
  while IFS= read -r line || [ -n "$line" ]; do
    ((++lineno))
    if bashunit::coverage::scan_case_pattern "$line" &&
      bashunit::coverage::is_executable_line "$line" "$lineno"; then
      found="$found$lineno,"
    fi
  done <"$1"
  _BASHUNIT_COVERAGE_CASE_PATTERNS=$found
}

function bashunit::coverage::get_executable_lines() {
  local file="$1"
  local count=0
  local lineno=0
  local line

  bashunit::coverage::load_case_patterns "$file"
  while IFS= read -r line || [ -n "$line" ]; do
    ((++lineno))
    bashunit::coverage::is_executable_line "$line" "$lineno" && ((++count))
  done <"$file"

  echo "$count"
}

function bashunit::coverage::get_hit_lines() {
  local file="$1"

  if [ ! -f "$_BASHUNIT_COVERAGE_DATA_FILE" ]; then
    echo "0"
    return
  fi

  local hit_lines
  hit_lines=$( (grep "^${file}:" "$_BASHUNIT_COVERAGE_DATA_FILE" 2>/dev/null || true) |
    cut -d: -f2 | sort -u)

  if [ -z "$hit_lines" ]; then
    echo "0"
    return
  fi

  # The DEBUG trap also fires on lines that are not executable. Counting those would
  # give more than 100%.

  local -a file_lines=()
  local _idx=0 _fl
  while IFS= read -r _fl || [ -n "$_fl" ]; do
    file_lines[_idx]="$_fl"
    ((++_idx))
  done <"$file"

  bashunit::coverage::load_case_patterns "$file"
  local count=0
  local line_num
  for line_num in $hit_lines; do
    local line_content="${file_lines[$((line_num - 1))]:-}"
    [ -z "$line_content" ] && continue
    if bashunit::coverage::is_executable_line "$line_content" "$line_num"; then
      ((++count))
    fi
  done

  echo "$count"
}

# Compute executable + hit counts for a file in a single source-file pass.
# Reuses get_all_line_hits to avoid scanning the coverage data per line.
# Output format: "executable:hit"
function bashunit::coverage::compute_file_coverage() {
  local file="$1"

  bashunit::coverage::load_hits_by_line "$file"

  local executable=0 hit=0 lineno=0 line line_hits
  local -a cv_lines=()
  local _cli=0 _cl
  while IFS= read -r _cl || [ -n "$_cl" ]; do
    cv_lines[_cli]="$_cl"
    ((++_cli))
  done <"$file"

  for line in "${cv_lines[@]}"; do
    ((++lineno))
    bashunit::coverage::is_executable_line "$line" "$lineno" || continue
    ((++executable))
    line_hits=${_BASHUNIT_COVERAGE_HITS_BY_LINE[lineno]:-0}
    [ "$line_hits" -gt 0 ] && ((++hit))
  done

  echo "${executable}:${hit}"
}

# Group physical lines belonging to one statement. Bash 3.2 reports an array
# literal at its closing ), while Bash 5 reports its opening line. Either hit
# must cover the entire span. The lexer carries quote and heredoc state across
# lines to find those spans.
#
# The state is a stack of open contexts, innermost last, one character each:
#
#   S  a single-quoted string      D  a double-quoted string
#   E  a string in $'..', where a backslash escapes the quote
#   A  an array literal `name=(`   C  a command/process substitution
#   R  an arithmetic parenthesis  P  any other parenthesis
#   Q  a case awaiting its subject H  a case header after its subject
#   K  a case expecting a pattern B  a case arm body
#
# plus a pending heredoc delimiter. A line is *open* -- the statement continues
# onto the next line -- when the stack holds an S, E, D or A, when a heredoc is
# pending, or when it ends with a backslash continuation.
#
# C, R and P deliberately do NOT open a span. The lines inside a multi-line `$( )`
# are real commands that get their own DEBUG hits, so crediting them from the
# line that opened the substitution would report lines that never ran. They are
# still tracked, because their parentheses have to balance for the ones that do.
_BASHUNIT_COVERAGE_SCAN_STACK=""
_BASHUNIT_COVERAGE_SCAN_HEREDOC=""
_BASHUNIT_COVERAGE_SCAN_HEREDOC_TAB=0
_BASHUNIT_COVERAGE_SCAN_CONTINUES=0
_BASHUNIT_COVERAGE_SCAN_CONTINUATION_DEPTHS=""
_BASHUNIT_COVERAGE_SCAN_COMMAND_START=1

##
# Clears the scanner state. Call once before the first line of a file.
##
function bashunit::coverage::scan_reset() {
  _BASHUNIT_COVERAGE_SCAN_STACK=""
  _BASHUNIT_COVERAGE_SCAN_HEREDOC=""
  _BASHUNIT_COVERAGE_SCAN_HEREDOC_TAB=0
  _BASHUNIT_COVERAGE_SCAN_CONTINUES=0
  _BASHUNIT_COVERAGE_SCAN_CONTINUATION_DEPTHS=""
  _BASHUNIT_COVERAGE_SCAN_COMMAND_START=1
}

# Records the delimiter of a heredoc from the text that follows `<<`. The
# quoting of a delimiter only decides whether the body expands, so it is
# stripped: `<<'EOF'`, `<<"EOF"`, `<<\EOF` and `<<EOF` all end at `EOF`.
# Arguments: $1 - the rest of the line after `<<`
function bashunit::coverage::_scan_heredoc_start() {
  local rest="$1"

  _BASHUNIT_COVERAGE_SCAN_HEREDOC_TAB=0
  case "$rest" in
  '-'*)
    _BASHUNIT_COVERAGE_SCAN_HEREDOC_TAB=1
    rest="${rest#-}"
    ;;
  esac
  rest="${rest#"${rest%%[![:space:]]*}"}"

  local word="${rest%%[[:space:];&|<>)]*}"
  word="${word//\\/}"
  word="${word//\'/}"
  word="${word//\"/}"
  _BASHUNIT_COVERAGE_SCAN_HEREDOC="$word"
}

# Keeps a backslash-continuation span at the command-substitution depth where
# it started. Deeper child commands suspend it; returning to its depth closes
# it unless that boundary line continues again.
function bashunit::coverage::_scan_update_continuation_span() { # $1 = stack, $2 = command-start flag
  local stack="$1" command_start="$2"
  local commands depth kept="" item
  commands="${stack//[^C]/}"
  depth=${#commands}
  for item in $_BASHUNIT_COVERAGE_SCAN_CONTINUATION_DEPTHS; do
    if [ "$item" -lt "$depth" ]; then
      kept="${kept:+$kept }$item"
    fi
  done
  if [ "$_BASHUNIT_COVERAGE_SCAN_CONTINUES" -eq 1 ]; then
    kept="${kept:+$kept }$depth"
    _BASHUNIT_COVERAGE_SCAN_COMMAND_START=$command_start
  else
    _BASHUNIT_COVERAGE_SCAN_COMMAND_START=1
  fi
  _BASHUNIT_COVERAGE_SCAN_CONTINUATION_DEPTHS="$kept"
}

##
# Advances the scanner over one source line.
#
# Only the characters that can change the state are visited: the line is cut to
# the next one of them with a single parameter expansion, so the loop runs once
# per quote, paren, backslash, `#` or `<` rather than once per character.
# Arguments: $1 - the source line
##
function bashunit::coverage::scan_line() {
  local line="$1"

  _BASHUNIT_COVERAGE_SCAN_CONTINUES=0

  # A heredoc body is data, not shell text: nothing in it changes the state, and
  # its terminator is the last line of the span.
  if [ -n "$_BASHUNIT_COVERAGE_SCAN_HEREDOC" ]; then
    local body="$line"
    if [ "$_BASHUNIT_COVERAGE_SCAN_HEREDOC_TAB" -eq 1 ]; then
      body="${body#"${body%%[!	]*}"}"
    fi
    if [ "$body" = "$_BASHUNIT_COVERAGE_SCAN_HEREDOC" ]; then
      _BASHUNIT_COVERAGE_SCAN_HEREDOC=""
    fi
    bashunit::coverage::_scan_update_continuation_span \
      "$_BASHUNIT_COVERAGE_SCAN_STACK" 1
    return 0
  fi

  local stack="$_BASHUNIT_COVERAGE_SCAN_STACK"
  local lead="${line#"${line%%[![:space:]]*}"}"
  local keyword="${lead%%[[:space:];&|)]*}"
  local command_start=$_BASHUNIT_COVERAGE_SCAN_COMMAND_START

  # With nothing open, a line holding no quote, backslash, `(` or `<` cannot
  # change the state unless it starts with a reserved word that introduces a
  # command. One glob test skips the walk for most lines, while a continued
  # command must still consume its word.
  if [ -z "$stack" ] && [ -z "$_BASHUNIT_COVERAGE_SCAN_CONTINUATION_DEPTHS" ] &&
    [ "$command_start" -eq 1 ]; then
    case "$keyword" in
    case | if | while | until | then | do | else | elif | '{' | '!') : ;;
    *)
      case "$line" in
      *[\'\"\\\(\<\;\&\|]*) : ;;
      *)
        _BASHUNIT_COVERAGE_SCAN_STACK="$stack"
        _BASHUNIT_COVERAGE_SCAN_COMMAND_START=1
        return 0
        ;;
      esac
      ;;
    esac
  fi

  local rest="$line" prev="" head tail char top words token
  while [ -n "$rest" ]; do
    top="${stack#"${stack%?}"}"
    case "$top" in
    'S') head="${rest%%[\']*}" ;;
    'E') head="${rest%%[\'\\]*}" ;;
    'D') head="${rest%%[\"\\$]*}" ;;
    *) head="${rest%%[\'\"\\#()<;&|]*}" ;;
    esac

    # `prev` is the character on the left: the last one of the skipped text, or
    # the one where the previous iteration stopped.
    [ -n "$head" ] && prev="${head#"${head%?}"}"

    # Reserved words only have meaning at a shell command boundary. Consume
    # just enough ordinary text to find case/in/esac in source order; quoted
    # words and comments never reach this branch. Keeping case phases on the
    # syntax stack prevents an arm delimiter from closing a C below it.
    if [ "$command_start" -eq 1 ] && [ "$top" != 'S' ] && [ "$top" != 'E' ] &&
      [ "$top" != 'D' ] && [ "$top" != 'A' ] && [ "$top" != 'R' ]; then
      words="$head"
      while [ "$command_start" -eq 1 ] && [ -n "$words" ]; do
        words="${words#"${words%%[![:space:]]*}"}"
        [ -z "$words" ] && break
        token="${words%%[[:space:]]*}"
        words="${words#"$token"}"
        top="${stack#"${stack%?}"}"
        case "$top:$token" in
        'Q:'*)
          # A case subject may itself be the word `in`.
          stack="${stack%?}H"
          command_start=1
          ;;
        'H:in')
          stack="${stack%?}K"
          command_start=1
          ;;
        'H:'*)
          # Subject words continue until the unquoted `in` keyword.
          command_start=1
          ;;
        'K:esac' | 'B:esac')
          stack="${stack%?}"
          command_start=0
          ;;
        'K:'*)
          # At this point `case` is a pattern word, not a nested command.
          command_start=0
          ;;
        *':case')
          stack="${stack}Q"
          command_start=1
          ;;
        *':if' | *':while' | *':until' | *':then' | *':do' | *':else' | *':elif' | *':{' | *':!')
          command_start=1
          ;;
        *) command_start=0 ;;
        esac
      done
    fi

    [ "$head" = "$rest" ] && break
    tail="${rest#"$head"}"
    char="${tail%"${tail#?}"}"
    rest="${tail#?}"
    top="${stack#"${stack%?}"}"

    # Inside `'..'` only the closing quote is reported, inside `$'..'` also an escape.
    if [ "$top" = 'E' ] && [ "$char" != "'" ]; then rest="${rest#?}" && continue; fi
    if [ "$top" = 'S' ] || [ "$top" = 'E' ]; then
      stack="${stack%?}"
      case "${stack#"${stack%?}"}" in
      'Q') stack="${stack%?}H"; command_start=1 ;;
      'H') command_start=1 ;;
      esac
      prev="$char"
      continue
    fi

    # A backslash makes the next character an ordinary one: `\$'` opens a plain string.
    case "$char" in
    [\\])
      [ -z "$rest" ] && _BASHUNIT_COVERAGE_SCAN_CONTINUES=1
      [ -n "$rest" ] && command_start=0
      prev="$char"
      rest="${rest#?}"
      continue
      ;;
    esac

    if [ "$top" = 'D' ]; then
      case "$char" in
      '"')
        stack="${stack%?}"
        case "${stack#"${stack%?}"}" in
        'Q') stack="${stack%?}H"; command_start=1 ;;
        'H') command_start=1 ;;
        esac
        ;;
      '$')
        # `"$(cmd 'a"b')"`: a command substitution reopens an unquoted context,
        # so the quotes inside it are not the outer string's.
        case "$rest" in
        '(('*)
          stack="${stack}RR"
          command_start=0
          rest="${rest#??}"
          prev='('
          continue
          ;;
        '('*)
          stack="${stack}C"
          command_start=1
          rest="${rest#?}"
          prev='('
          continue
          ;;
        esac
        ;;
      esac
      prev="$char"
      continue
    fi

    case "$char" in
    "'")
      head="${head##*[!\$]}"
      if [ $((${#head} % 2)) -eq 1 ]; then stack="${stack}E"; else stack="${stack}S"; fi
      case "$top" in A | Q | H) : ;; *) command_start=0 ;; esac
      ;;
    '"')
      stack="${stack}D"
      case "$top" in A | Q | H) : ;; *) command_start=0 ;; esac
      ;;
    '#')
      # `#` only opens a comment at the start of a word, so `${x#y}` and
      # `${#arr[@]}` are not comments. The rest of the line is not shell text.
      case "$prev" in
      '' | ' ' | '	' | ';' | '&' | '|') break ;;
      esac
      ;;
    '(')
      # An optional `(` before a case pattern is not a grouping context.
      if [ "$top" = 'K' ] && [ "$command_start" -eq 1 ]; then
        command_start=0
        prev="$char"
        continue
      fi
      case "$rest" in
      '('*)
        stack="${stack}RR"
        rest="${rest#?}"
        prev='('
        continue
        ;;
      esac
      # An array literal is the one parenthesis whose contents are words of a
      # single statement, and it is the one that opens right after a `=`.
      case "$prev:$top" in
      '$:'*) stack="${stack}C"; command_start=1 ;;
      *:R) stack="${stack}R" ;;
      '<:'* | '>:'*) stack="${stack}C"; command_start=1 ;;
      '=:'*) stack="${stack}A" ;;
      *) stack="${stack}P" ;;
      esac
      ;;
    ')')
      # Popping an empty stack is a no-op.
      if [ "$top" = 'K' ]; then
        : "${_BASHUNIT_COVERAGE_SCAN_BEHIND_PATTERN=$rest}"
        stack="${stack%?}B"
        command_start=1
      else
        stack="${stack%?}"
        case "${stack#"${stack%?}"}" in
        'Q') stack="${stack%?}H"; command_start=1 ;;
        'H') command_start=1 ;;
        *) command_start=0 ;;
        esac
      fi
      ;;
    ';')
      # `;;`, `;&` and `;;&` finish an arm and make the next word a pattern.
      if [ "$top" = 'B' ]; then
        case "$rest" in
        ';'* | '&'*) stack="${stack%?}K" ;;
        esac
      fi
      command_start=1
      ;;
    '&') command_start=1 ;;
    '|')
      # Pattern alternatives remain pattern words, even when named `esac`.
      if [ "$top" = 'K' ]; then command_start=0; else command_start=1; fi
      ;;
    '<')
      # In arithmetic, `<<` is a bit shift, not a heredoc redirection.
      if [ "$top" = 'R' ]; then
        prev="$char"
        continue
      fi
      case "$rest" in
      '<<'*)
        # A here-string has no body.
        rest="${rest#??}"
        prev='<'
        continue
        ;;
      '<'*)
        rest="${rest#?}"
        bashunit::coverage::_scan_heredoc_start "$rest"
        prev='<'
        continue
        ;;
      esac
      ;;
    esac
    prev="$char"
  done

  bashunit::coverage::_scan_update_continuation_span "$stack" "$command_start"
  _BASHUNIT_COVERAGE_SCAN_STACK="$stack"

  return 0
}

##
# Advances the scanner over one source line.
# Returns 0 when the line has a case pattern and no command. An empty line or a comment can be one.
# Arguments: $1 - the source line
##
function bashunit::coverage::scan_case_pattern() {
  local line=$1 heredoc=$_BASHUNIT_COVERAGE_SCAN_HEREDOC
  # A pattern can begin in a text that a line before has left open.
  local before=${_BASHUNIT_COVERAGE_SCAN_STACK%[SED]}

  # The first pattern that ends on the line sets it to what follows.
  unset _BASHUNIT_COVERAGE_SCAN_BEHIND_PATTERN
  bashunit::coverage::scan_line "$line"

  [ -z "$heredoc" ] || return 1
  case "$before" in
  *K) ;;
  *B) case "${line#"${line%%[![:space:]]*}"}" in ';;'* | ';&'*) ;; *) return 1 ;; esac ;;
  *) return 1 ;;
  esac

  local behind=""
  if [ -n "${_BASHUNIT_COVERAGE_SCAN_BEHIND_PATTERN+set}" ]; then
    behind=$_BASHUNIT_COVERAGE_SCAN_BEHIND_PATTERN
    local after="${behind#"${behind%%[![:space:]]*}"}"
    # The end of an empty arm.
    case "$after" in ';;&'*) after=${after#???} ;; ';;'* | ';&'*) after=${after#??} ;; esac
    case "${after#"${after%%[![:space:]]*}"}" in '' | '#'*) ;; *) return 1 ;; esac
  else
    # Only a backslash or an open quote takes it to the next line.
    case "$_BASHUNIT_COVERAGE_SCAN_CONTINUES:$_BASHUNIT_COVERAGE_SCAN_STACK" in
    "1:${before%?}K" | "0:${before%?}K"[SED]) ;;
    *) return 1 ;;
    esac
  fi

  # A command inside of the pattern runs.
  case "${line%"$behind"}" in *'$('* | *'<('* | *'>('* | *'`'*) return 1 ;; esac
}

##
# Whether the statement on the last scanned line continues onto the next one.
# Returns: 0 when the line is open, 1 when the statement ended with it
##
function bashunit::coverage::scan_is_open() {
  [ "$_BASHUNIT_COVERAGE_SCAN_CONTINUES" -eq 1 ] && return 0
  [ -n "$_BASHUNIT_COVERAGE_SCAN_HEREDOC" ] && return 0
  # A substitution starts a new command context even inside a quote or array.
  # Only literals opened INSIDE the innermost substitution may propagate hits.
  case "${_BASHUNIT_COVERAGE_SCAN_STACK##*C}" in
  *[SEDA]*) return 0 ;;
  esac
  return 1
}

# Describes the spans held by a scanner stack. A command substitution starts a
# new command depth; it and the S, E, D and A contexts belong to the depth at which
# they opened. A parent statement can therefore stay alive while child commands
# at a deeper depth remain outside its line membership.
_BASHUNIT_COVERAGE_SCAN_COMMAND_DEPTH=0
_BASHUNIT_COVERAGE_SCAN_SPAN_DEPTHS=""

function bashunit::coverage::_scan_span_state() { # $1 = stack, $2 = continuation depths
  local stack="$1" continuations="$2" char depth=0 spans="" item
  while [ -n "$stack" ]; do
    char="${stack%"${stack#?}"}"
    stack="${stack#?}"
    case "$char" in
    C | S | E | D | A)
      case " $spans " in
      *" $depth "*) : ;;
      *) spans="${spans:+$spans }$depth" ;;
      esac
      [ "$char" != C ] || depth=$((depth + 1))
      ;;
    esac
  done
  for item in $continuations; do
    case " $spans " in
    *" $item "*) : ;;
    *) spans="${spans:+$spans }$item" ;;
    esac
  done
  _BASHUNIT_COVERAGE_SCAN_COMMAND_DEPTH=$depth
  _BASHUNIT_COVERAGE_SCAN_SPAN_DEPTHS="$spans"
}

# Aggregate execution-event records once per run into file/line hit blocks.
# Reports read each file's block without rescanning the whole capture.
_BASHUNIT_COVERAGE_HITS_AGGREGATED=false
_BASHUNIT_COVERAGE_HITS_FILE_OUT=""

##
# The path of the aggregated block for a source file, into
# _BASHUNIT_COVERAGE_HITS_FILE_OUT (empty when coverage has no data dir).
#
# The name is the source path with everything but [a-zA-Z0-9] collapsed, the
# same rule the lookup keys use; two sources can therefore share a block name,
# so each block records the path it belongs to on its first line.
# Arguments: $1 - source file
##
function bashunit::coverage::hits_file_for() {
  _BASHUNIT_COVERAGE_HITS_FILE_OUT=""
  [ -n "$_BASHUNIT_COVERAGE_DATA_FILE" ] || return 0

  local dir="${_BASHUNIT_COVERAGE_DATA_FILE%/*}/hits"
  local name="${1//[^a-zA-Z0-9]/_}"
  _BASHUNIT_COVERAGE_HITS_FILE_OUT="$dir/$name"
}

# The same for a pass over one file: aggregates the hits first, when nobody has, and names
# /dev/null for a file without any.
# Arguments: $1 - source file
function bashunit::coverage::readable_hits_file_to_slot() {
  bashunit::coverage::ensure_hits_aggregated
  bashunit::coverage::hits_file_for "$1"
  [ -f "$_BASHUNIT_COVERAGE_HITS_FILE_OUT" ] || _BASHUNIT_COVERAGE_HITS_FILE_OUT=/dev/null
}

# The path of the manifest written by write_batch_manifest, empty when there is
# nothing to report on.
_BASHUNIT_COVERAGE_MANIFEST_OUT=""

# Write <hits block>	<source> pairs for batch coverage passes under the data
# directory. Put source last so tabs in its path remain intact.
# Set _BASHUNIT_COVERAGE_MANIFEST_OUT to the path, or empty for no files.
# Return 1 when unwritable.
# Argument is the manifest filename.
function bashunit::coverage::write_batch_manifest() {
  _BASHUNIT_COVERAGE_MANIFEST_OUT=""

  local data_dir="${_BASHUNIT_COVERAGE_DATA_FILE%/*}"
  { [ -n "$_BASHUNIT_COVERAGE_DATA_FILE" ] && [ -d "$data_dir" ]; } || return 1

  bashunit::coverage::ensure_hits_aggregated

  local manifest="$data_dir/$1"
  local tracked=0 file
  {
    while IFS= read -r file; do
      { [ -z "$file" ] || [ ! -f "$file" ]; } && continue
      tracked=$((tracked + 1))
      bashunit::coverage::hits_file_for "$file"
      printf '%s\t%s\n' "$_BASHUNIT_COVERAGE_HITS_FILE_OUT" "$file"
    done < <(bashunit::coverage::get_tracked_files)
  } >"$manifest" 2>/dev/null || return 1

  if [ "$tracked" -gt 0 ]; then
    _BASHUNIT_COVERAGE_MANIFEST_OUT="$manifest"
  fi
  return 0
}

##
# Invalidates the aggregation. Called wherever the data file grows, so a report
# never reads counts that predate the records it is reporting on.
##
function bashunit::coverage::invalidate_hits_aggregation() {
  _BASHUNIT_COVERAGE_HITS_AGGREGATED=false
  # The loaded array came from the old aggregation, so it is stale too.
  _BASHUNIT_COVERAGE_HITS_BY_LINE_FILE=""
}

##
# Groups the coverage data file by file and line, once per run.
##
function bashunit::coverage::ensure_hits_aggregated() {
  if [ "$_BASHUNIT_COVERAGE_HITS_AGGREGATED" = true ]; then
    return 0
  fi
  _BASHUNIT_COVERAGE_HITS_AGGREGATED=true

  [ -n "$_BASHUNIT_COVERAGE_DATA_FILE" ] || return 0
  [ -f "$_BASHUNIT_COVERAGE_DATA_FILE" ] || return 0

  local dir="${_BASHUNIT_COVERAGE_DATA_FILE%/*}/hits"
  rm -rf "$dir"
  mkdir -p "$dir" || return 0

  # The record is "<path>:<line>", and a path may itself contain a colon, so the
  # split is on the LAST one. Each block is written sorted by line number, which
  # is the order the reader wants and awk can produce here because the counts
  # are only known at END.
  env LC_ALL=C awk -v dir="$dir" '
    {
      i = length($0)
      while (i > 0 && substr($0, i, 1) != ":") { i-- }
      if (i == 0) { next }
      path = substr($0, 1, i - 1)
      line = substr($0, i + 1)
      if (line !~ /^[0-9]+$/) { next }
      key = path SUBSEP line
      if (!(key in counts)) { order[++n] = key }
      counts[key]++
    }
    END {
      for (j = 1; j <= n; j++) {
        split(order[j], parts, SUBSEP)
        name = parts[1]
        gsub(/[^a-zA-Z0-9]/, "_", name)
        print parts[2], counts[order[j]] > (dir "/" name)
      }
      for (j = 1; j <= n; j++) {
        split(order[j], parts, SUBSEP)
        name = parts[1]
        gsub(/[^a-zA-Z0-9]/, "_", name)
        close(dir "/" name)
      }
    }
  ' "$_BASHUNIT_COVERAGE_DATA_FILE" || true
}

# Prints one "<line>:<count>" for each hit line of a file. Bash reports a statement
# with several lines on only one of them, so each line of it gets the highest count.
function bashunit::coverage::get_all_line_hits() {
  local file="$1"

  if [ ! -f "$_BASHUNIT_COVERAGE_DATA_FILE" ]; then
    return
  fi

  local -a counts=()
  local count lineno maxln=0
  bashunit::coverage::readable_hits_file_to_slot "$file"
  while read -r lineno count; do
    if [ -n "$count" ]; then
      counts[lineno]=$count
      [ "$lineno" -gt "$maxln" ] && maxln=$lineno
    fi
  done <"$_BASHUNIT_COVERAGE_HITS_FILE_OUT"

  if [ "$maxln" -eq 0 ]; then
    return
  fi

  # Read the source so continuation lines can be detected.
  local -a src=()
  local _i=0 _l
  while IFS= read -r _l || [ -n "$_l" ]; do
    src[_i]="$_l"
    ((++_i))
  done <"$file"

  local total=$_i
  [ "$maxln" -gt "$total" ] && total=$maxln

  # Give every statement-span line its maximum hit count. Bash 3.2 can attribute
  # array literals to the closing line. Backslash chains carry the opening hit.
  local idx start=1 max=0 fill h is_open
  local before_stack before_continuations before_depth before_spans after_depth after_spans
  local depth seen was_active is_active member current
  local -a span_lines=()
  local -a span_max=()
  bashunit::coverage::scan_reset
  for ((idx = 1; idx <= total; idx++)); do
    h=${counts[idx]:-0}
    [ "$h" -gt "$max" ] && max=$h

    before_stack="$_BASHUNIT_COVERAGE_SCAN_STACK"
    before_continuations=$_BASHUNIT_COVERAGE_SCAN_CONTINUATION_DEPTHS
    bashunit::coverage::_scan_span_state "$before_stack" "$before_continuations"
    before_depth=$_BASHUNIT_COVERAGE_SCAN_COMMAND_DEPTH
    before_spans=$_BASHUNIT_COVERAGE_SCAN_SPAN_DEPTHS

    bashunit::coverage::scan_line "${src[idx - 1]:-}"
    bashunit::coverage::_scan_span_state \
      "$_BASHUNIT_COVERAGE_SCAN_STACK" "$_BASHUNIT_COVERAGE_SCAN_CONTINUATION_DEPTHS"
    after_depth=$_BASHUNIT_COVERAGE_SCAN_COMMAND_DEPTH
    after_spans=$_BASHUNIT_COVERAGE_SCAN_SPAN_DEPTHS

    is_open=0
    bashunit::coverage::scan_is_open && is_open=1
    if [ "$is_open" -eq 0 ]; then
      if [ "$max" -gt 0 ] && [ "$start" -lt "$idx" ]; then
        for ((fill = start; fill <= idx; fill++)); do
          counts[fill]=$max
        done
      fi
      start=$((idx + 1))
      max=0
    fi

    # A literal around a substitution is one statement with discontiguous line
    # membership. Its opening and closing boundary lines belong to the parent;
    # lines wholly inside the child command do not. Keep the member list until
    # the literal at that command depth closes, then apply its highest hit.
    seen=""
    for depth in $before_spans $after_spans; do
      case " $seen " in *" $depth "*) continue ;; esac
      seen="${seen:+$seen }$depth"

      was_active=0
      is_active=0
      case " $before_spans " in *" $depth "*) was_active=1 ;; esac
      case " $after_spans " in *" $depth "*) is_active=1 ;; esac

      member=0
      if { [ "$was_active" -eq 1 ] && [ "$before_depth" -eq "$depth" ]; } ||
        { [ "$is_active" -eq 1 ] && [ "$after_depth" -eq "$depth" ]; } ||
        [ "$was_active" -ne "$is_active" ]; then
        member=1
      fi
      if [ "$member" -eq 1 ]; then
        span_lines[depth]="${span_lines[depth]:-} $idx"
        [ "$h" -gt "${span_max[depth]:-0}" ] && span_max[depth]=$h
      fi

      if [ "$was_active" -eq 1 ] && [ "$is_active" -eq 0 ]; then
        if [ "${span_max[depth]:-0}" -gt 0 ]; then
          for fill in ${span_lines[depth]:-}; do
            current=${counts[fill]:-0}
            [ "${span_max[depth]}" -gt "$current" ] && counts[fill]=${span_max[depth]}
          done
        fi
        span_lines[depth]=""
        span_max[depth]=0
      fi
    done
  done

  local ln
  for ((ln = 1; ln <= total; ln++)); do
    [ "${counts[ln]:-0}" -gt 0 ] && echo "${ln}:${counts[ln]}"
  done

  # The for loop's exit status leaks the last `[ -gt ]` test, which is 1 when the
  # final line has no hits; return 0 explicitly so callers under `set -e` (strict
  # mode) don't treat a successful run as a failure.
  return 0
}


# Load sparse line-number counts into _BASHUNIT_COVERAGE_HITS_BY_LINE.
# Bash 3.0 cannot return an array or pass it by reference, and copying with
# local -a x=("${src[@]}") renumbers sparse keys. Callers must consume this
# shared slot before the next load.
declare -a _BASHUNIT_COVERAGE_HITS_BY_LINE
# Cache the loaded file so report sections and branch counts can share it.
_BASHUNIT_COVERAGE_HITS_BY_LINE_FILE=""

function bashunit::coverage::load_hits_by_line() {
  local file="$1"

  if [ -n "$file" ] && [ "$file" = "$_BASHUNIT_COVERAGE_HITS_BY_LINE_FILE" ]; then
    return 0
  fi

  # Here and not in get_all_line_hits, which runs in a process substitution: the flag
  # would be lost there, and each file would aggregate the hits again.
  bashunit::coverage::ensure_hits_aggregated

  bashunit::coverage::load_case_patterns "$file"

  _BASHUNIT_COVERAGE_HITS_BY_LINE=()
  _BASHUNIT_COVERAGE_HITS_BY_LINE_FILE="$file"
  local hl_lineno hl_count
  while IFS=: read -r hl_lineno hl_count; do
    [ -n "$hl_lineno" ] && _BASHUNIT_COVERAGE_HITS_BY_LINE[hl_lineno]=$hl_count
  done < <(bashunit::coverage::get_all_line_hits "$file")
}

# Prints "<line>|<test_file>:<test_function>" for each hit, so a pair can repeat.
function bashunit::coverage::get_all_line_tests() {
  local file="$1"

  if [ ! -f "$_BASHUNIT_COVERAGE_TEST_HITS_FILE" ]; then
    return
  fi

  # The file has "<source_file>:<line>|<test_file>:<test_function>".
  grep "^${file}:" "$_BASHUNIT_COVERAGE_TEST_HITS_FILE" 2>/dev/null |
    sed "s|^${file}:||" | sort -u
}
