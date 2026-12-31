#!/usr/bin/env bash
# shellcheck disable=SC2155

# Strips all carriage returns, then any trailing newlines, entirely in bash.
# Reproduces the previous `$(echo -n "$in" | tr -d '\r')` (command substitution
# drops trailing newlines) without the two forks. Result in _snapshot_normalized.
function bashunit::snapshot::normalize_actual() {
  local normalized="${1//$'\r'/}"
  while :; do
    case "$normalized" in
    *$'\n') normalized="${normalized%$'\n'}" ;;
    *) break ;;
    esac
  done
  _snapshot_normalized=$normalized
}

function assert_match_snapshot() {
  local _snapshot_normalized
  bashunit::snapshot::normalize_actual "$1"
  local actual=$_snapshot_normalized
  bashunit::helper::find_test_function_name_to_slot
  local test_fn=$_BASHUNIT_HELPER_TESTFN_OUT
  bashunit::snapshot::resolve_file "${2:-}" "$test_fn"
  local snapshot_file=$_BASHUNIT_SNAPSHOT_FILE_OUT

  bashunit::snapshot::assert "$actual" "$snapshot_file" "$test_fn"
}

function assert_match_named_snapshot() {
  local snapshot_name=$1
  local _snapshot_normalized
  bashunit::snapshot::normalize_actual "$2"
  local actual=$_snapshot_normalized
  bashunit::helper::find_test_function_name_to_slot
  local test_fn=$_BASHUNIT_HELPER_TESTFN_OUT
  bashunit::snapshot::resolve_file "" "$test_fn" "$snapshot_name"
  local snapshot_file=$_BASHUNIT_SNAPSHOT_FILE_OUT

  bashunit::snapshot::assert "$actual" "$snapshot_file" "$test_fn"
}

function assert_match_snapshot_ignore_colors() {
  # Only fork sed when the input actually carries an escape sequence; plain,
  # colorless output takes a pure-bash fast path. The sed pattern is kept
  # identical to the historic one (strip `\x1B[...[mK]` only) so on-disk
  # snapshots stay byte-compatible.
  local stripped=$1
  case "$stripped" in
  *$'\e'*) stripped=$(builtin printf '%s' "$stripped" | bashunit::str::edit_bytes $'s/\x1b\\[[0-9;]*[mK]//g') ;;
  esac
  local _snapshot_normalized
  bashunit::snapshot::normalize_actual "$stripped"
  local actual=$_snapshot_normalized
  bashunit::helper::find_test_function_name_to_slot
  local test_fn=$_BASHUNIT_HELPER_TESTFN_OUT
  bashunit::snapshot::resolve_file "${2:-}" "$test_fn"
  local snapshot_file=$_BASHUNIT_SNAPSHOT_FILE_OUT

  bashunit::snapshot::assert "$actual" "$snapshot_file" "$test_fn"
}

function assert_match_named_snapshot_ignore_colors() {
  local snapshot_name=$1
  # Keep this byte-compatible with assert_match_snapshot_ignore_colors: only
  # ANSI sequences ending in m/K are stripped, and only when ESC is present.
  local stripped=$2
  case "$stripped" in
  *$'\e'*) stripped=$(builtin printf '%s' "$stripped" | bashunit::str::edit_bytes $'s/\x1b\\[[0-9;]*[mK]//g') ;;
  esac
  local _snapshot_normalized
  bashunit::snapshot::normalize_actual "$stripped"
  local actual=$_snapshot_normalized
  bashunit::helper::find_test_function_name_to_slot
  local test_fn=$_BASHUNIT_HELPER_TESTFN_OUT
  bashunit::snapshot::resolve_file "" "$test_fn" "$snapshot_name"
  local snapshot_file=$_BASHUNIT_SNAPSHOT_FILE_OUT

  bashunit::snapshot::assert "$actual" "$snapshot_file" "$test_fn"
}

# Strips the `./` resolve_file prepends and squeezes doubled slashes, so a path
# recorded by an assertion and the same path as `find` prints it compare equal.
function bashunit::snapshot::normalize_path() {
  local path="$1"
  while [ "${path#./}" != "$path" ]; do
    path="${path#./}"
  done
  while [ "${path%%//*}" != "$path" ]; do
    path="${path%%//*}/${path#*//}"
  done
  builtin echo "$path"
}

_BASHUNIT_SNAPSHOT_UNUSED_OUT=""
_BASHUNIT_SNAPSHOT_UNUSED_COUNT_OUT=0

# Collects the snapshot files under $@ that no test resolved this run into
# _BASHUNIT_SNAPSHOT_UNUSED_OUT (one path per line) and their count into
# _BASHUNIT_SNAPSHOT_UNUSED_COUNT_OUT. Returns 1 when no search scope exists.
#
# Shared by --snapshot-report-unused and --snapshot-prune so the list one prints
# is exactly the list the other deletes; two implementations of "unused" is how
# a cleanup ends up removing a live snapshot.
function bashunit::snapshot::collect_unused() {
  local -a search_paths=()
  local path
  for path in "$@"; do
    if [ -d "$path" ]; then
      search_paths[${#search_paths[@]}]="$path"
    elif [ -f "$path" ]; then
      case "$path" in
      */*) search_paths[${#search_paths[@]}]="${path%/*}" ;;
      *) search_paths[${#search_paths[@]}]="." ;;
      esac
    fi
  done
  if [ "${#search_paths[@]}" -eq 0 ]; then
    _BASHUNIT_SNAPSHOT_UNUSED_OUT=""
    _BASHUNIT_SNAPSHOT_UNUSED_COUNT_OUT=0
    return 1
  fi

  # Snapshot names identify their normalized test file and function. Consider
  # selected files and snapshots whose owners were deleted or renamed. A live
  # owner outside this selection must keep its snapshots.
  local owners=""
  for path in "$@"; do
    [ -f "$path" ] || continue
    bashunit::helper::normalize_variable_name_to_slot "${path##*/}"
    owners="$owners$_BASHUNIT_HELPER_VARNAME_OUT
"
  done

  local used=""
  if [ -f "$SNAPSHOT_USED_OUTPUT_PATH" ]; then
    local used_path
    while IFS= read -r used_path; do
      [ -z "$used_path" ] && continue
      used="$used$(bashunit::snapshot::normalize_path "$used_path")
"
    done <"$SNAPSHOT_USED_OUTPUT_PATH"
  fi

  local unused=""
  local total=0
  local dir file normalized parent disk_owners candidate
  while IFS= read -r dir; do
    [ -z "$dir" ] && continue
    # resolve_file writes "<dir of test file>/snapshots/...", so an owner that
    # still exists is a regular file one level up. Collected once per directory,
    # with no fork: glob, parameter expansion and `case`.
    case "$dir" in
    */snapshots) parent="${dir%/snapshots}" ;;
    snapshots) parent="." ;;
    *) parent="$dir" ;;
    esac
    disk_owners=""
    for candidate in "$parent"/*; do
      [ -f "$candidate" ] || continue
      bashunit::helper::normalize_variable_name_to_slot "${candidate##*/}"
      disk_owners="$disk_owners$_BASHUNIT_HELPER_VARNAME_OUT
"
    done
    for file in "$dir"/*.snapshot; do
      [ -f "$file" ] || continue
      normalized="$(bashunit::snapshot::normalize_path "$file")"
      case "$used" in
      *"$normalized"$'\n'*) continue ;;
      esac
      local owner="${file##*/}"
      owner="${owner%%.*}"
      case "$owners" in
      *"$owner"$'\n'*) ;;
      *)
        # Not selected by this run. Keep it only while its owner is still on
        # disk; with no such file there is no run that could ever claim it.
        case "$disk_owners" in
        *"$owner"$'\n'*) continue ;;
        esac
        ;;
      esac
      total=$((total + 1))
      unused="$unused  $normalized
"
    done
  done < <(bashunit::dependencies::run find "${search_paths[@]}" -type d -name snapshots 2>/dev/null |
    bashunit::dependencies::run sort -u)

  _BASHUNIT_SNAPSHOT_UNUSED_OUT="$unused"
  _BASHUNIT_SNAPSHOT_UNUSED_COUNT_OUT="$total"
}

_BASHUNIT_SNAPSHOT_USED_HEADER="used snapshots:"

# Starts the list of used snapshots. A list without this first line got lost and began again.
function bashunit::snapshot::start_used_list() {
  if bashunit::env::is_snapshot_report_unused_enabled || bashunit::env::is_snapshot_prune_enabled; then
    printf '%s\n' "$_BASHUNIT_SNAPSHOT_USED_HEADER" >"$SNAPSHOT_USED_OUTPUT_PATH"
  fi
}

# Arguments: $1 - snapshot path
function bashunit::snapshot::note_used() {
  # In a group, because the shell reports a failed redirect itself.
  { printf '%s\n' "$1" >>"$SNAPSHOT_USED_OUTPUT_PATH"; } 2>/dev/null ||
    bashunit::dependencies::run rm -f "$SNAPSHOT_USED_OUTPUT_PATH"
}

function bashunit::snapshot::is_used_list_complete() {
  local header=""
  { IFS= read -r header <"$SNAPSHOT_USED_OUTPUT_PATH"; } 2>/dev/null || return 1
  [ "$header" = "$_BASHUNIT_SNAPSHOT_USED_HEADER" ]
}

# Lists the snapshot files that no test resolved this run, and says so.
# Reports only: a snapshot deleted by mistake is re-recorded on the next run and
# never fails again, so an unasked-for cleanup could quietly turn a real
# assertion into one that asserts nothing. --snapshot-prune is that cleanup,
# asked for.
function bashunit::snapshot::report_unused() {
  if ! bashunit::snapshot::is_used_list_complete; then
    printf "\n%sUnused snapshots are not known: the list of the used ones got lost during the run.%s\n" \
      "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
    return
  fi

  bashunit::snapshot::collect_unused "$@" || return 0

  if [ "$_BASHUNIT_SNAPSHOT_UNUSED_COUNT_OUT" -eq 0 ]; then
    printf "\n%sNo unused snapshots.%s\n" \
      "${_BASHUNIT_COLOR_FAINT}" "${_BASHUNIT_COLOR_DEFAULT}"
    return
  fi

  printf "\n%sUnused snapshots (%s), no test resolved them:%s\n%s" \
    "${_BASHUNIT_COLOR_SKIPPED}" "$_BASHUNIT_SNAPSHOT_UNUSED_COUNT_OUT" \
    "${_BASHUNIT_COLOR_DEFAULT}" "$_BASHUNIT_SNAPSHOT_UNUSED_OUT"
  printf "%sNothing was deleted. Run with --snapshot-prune to remove them.%s\n" \
    "${_BASHUNIT_COLOR_FAINT}" "${_BASHUNIT_COLOR_DEFAULT}"
}

##
# Deletes the snapshot files no test resolved, printing each path as it goes.
#
# Refuses on a run with failed, skipped or incomplete tests: a test that never
# reached its assertion did not resolve its snapshot either, so "unused" there
# means "not run". The full-run rule is enforced earlier, in the parser, so this is never reached for a
# --filter/--shard/--changed run.
#
# Only paths the collector produced are removed, one file at a time, each one
# printed first and each checked to be a regular *.snapshot file: no glob of
# this function's own making ever reaches rm.
# Arguments: $@ - the test files of this run
##
function bashunit::snapshot::prune_unused() {
  if [ "$_BASHUNIT_TESTS_FAILED" -gt 0 ]; then
    printf "\n%sSnapshots were not pruned: the run has failing tests, so a%s\n" \
      "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
    printf "%ssnapshot may be unresolved rather than unused.%s\n" \
      "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
    return
  fi

  if [ "$_BASHUNIT_TESTS_SKIPPED" -gt 0 ] || [ "$_BASHUNIT_TESTS_INCOMPLETE" -gt 0 ]; then
    printf "\n%sSnapshots were not pruned: the run has skipped or incomplete tests, so a%s\n" \
      "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
    printf "%ssnapshot may be unresolved rather than unused.%s\n" \
      "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
    return
  fi

  if ! bashunit::snapshot::is_used_list_complete; then
    printf "\n%sSnapshots were not pruned: the list of the used ones got lost during the run.%s\n" \
      "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
    return
  fi

  if ! bashunit::snapshot::collect_unused "$@"; then
    printf "\n%sNo tests ran, so no snapshots were pruned.%s\n" \
      "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
    return
  fi

  if [ "$_BASHUNIT_SNAPSHOT_UNUSED_COUNT_OUT" -eq 0 ]; then
    printf "\n%sNo unused snapshots.%s\n" \
      "${_BASHUNIT_COLOR_FAINT}" "${_BASHUNIT_COLOR_DEFAULT}"
    return
  fi

  printf "\n%sDeleted %s unused snapshot(s):%s\n" \
    "${_BASHUNIT_COLOR_SKIPPED}" "$_BASHUNIT_SNAPSHOT_UNUSED_COUNT_OUT" \
    "${_BASHUNIT_COLOR_DEFAULT}"

  local entry path
  while IFS= read -r entry; do
    # The collector indents its lines for the report; the path is what is left.
    path="${entry#"${entry%%[![:space:]]*}"}"
    [ -n "$path" ] || continue
    case "$path" in
    *.snapshot) ;;
    *) continue ;;
    esac
    [ -f "$path" ] || continue

    printf "  %s\n" "$path"
    bashunit::dependencies::run rm -f "$path"
  done <<EOF
$_BASHUNIT_SNAPSHOT_UNUSED_OUT
EOF
}

# The shared tail of both snapshot assertions: record a first-time snapshot,
# rewrite it under --snapshot-update, or compare against it.
# Arguments: $1 - actual value, $2 - snapshot path, $3 - test function name
function bashunit::snapshot::assert() {
  local actual="$1"
  local snapshot_file="$2"
  local test_fn="$3"

  # Recording the resolved snapshot is what both --snapshot-report-unused and
  # --snapshot-prune subtract from the files on disk. Pruning without it would
  # find every snapshot "unused" and delete the lot -- so the two flags must
  # gate this identically.
  if bashunit::env::is_snapshot_report_unused_enabled ||
    bashunit::env::is_snapshot_prune_enabled; then
    bashunit::snapshot::note_used "$snapshot_file"
  fi

  bashunit::assert::should_skip && return 0

  if [ ! -f "$snapshot_file" ]; then
    if ! bashunit::env::is_snapshot_create_enabled; then
      # The path is derived from the names of the file and the function, so a reader
      # cannot tell otherwise which file to commit.
      bashunit::assert::fail_with "" "$snapshot_file" \
        "to exist; record it with a run without" "--no-snapshot-create"
      return
    fi
    bashunit::snapshot::initialize "$snapshot_file" "$actual"
    return
  fi

  if bashunit::snapshot::update "$snapshot_file" "$actual"; then
    return
  fi

  bashunit::snapshot::compare "$actual" "$snapshot_file" "$test_fn"
}

function bashunit::snapshot::match_with_placeholder() {
  local actual="$1"
  local snapshot="$2"
  local placeholder="${BASHUNIT_SNAPSHOT_PLACEHOLDER:-::ignore::}"
  local token="__BASHUNIT_IGNORE__"

  local sanitized="${snapshot//$placeholder/$token}"
  local escaped=$(printf '%s' "$sanitized" | bashunit::str::edit_bytes 's/[.[\\^$*+?{}()|]/\\&/g')
  local regex="^${escaped//$token/(.|\\n)*}$"

  if bashunit::dependencies::has_perl; then
    printf '%s' "$actual" | REGEX="$regex" bashunit::dependencies::run perl -0 -e '
      my $r = $ENV{REGEX};
      my $input = join("", <STDIN>);
      exit($input =~ /$r/s ? 0 : 1);
    ' && return 0 || return 1
  fi

  # awk, not grep. grep applies the pattern per line, and a pattern that itself
  # contains newlines is read as several alternative patterns -- so a multi-line
  # snapshot whose placeholder sits on its own line contributed a bare `.*`,
  # which matches any line of any input. That made an unrelated value pass while
  # comparing nothing. Setting RS to a byte the input cannot contain gives awk
  # the whole value as one record, so the anchors and the placeholder behave as
  # they do under perl.
  if bashunit::dependencies::has_awk; then
    printf '%s' "$actual" | REGEX="$regex" bashunit::dependencies::run env LC_ALL=C "$AWK" '
      BEGIN { RS = "\001"; re = ENVIRON["REGEX"] }
      { exit !($0 ~ re) }
    ' && return 0 || return 1
  fi

  # Neither available: refuse rather than guess. A placeholder snapshot that
  # cannot be evaluated must not report success.
  printf '%sCannot match a snapshot placeholder: neither perl nor awk is available.%s\n' \
    "${_BASHUNIT_COLOR_FAILED:-}" "${_BASHUNIT_COLOR_DEFAULT:-}" >&2
  return 1
}

# Writes the resolved snapshot path into _BASHUNIT_SNAPSHOT_FILE_OUT (no fork).
# Derives the path from BASH_SOURCE[2] using parameter expansion instead of
# dirname/basename, keeping the exact string the previous version produced.
_BASHUNIT_SNAPSHOT_FILE_OUT=""
function bashunit::snapshot::resolve_file() {
  local file_hint="$1"
  local func_name="$2"
  local snapshot_name="${3:-}"

  if [ -n "$file_hint" ]; then
    _BASHUNIT_SNAPSHOT_FILE_OUT=$file_hint
    return
  fi

  # dirname via parameter expansion. `dirname "foo.sh"` (no slash) is ".", which
  # `${src%/*}` cannot yield, so special-case the slashless path.
  #
  # $4 exists for the tests: BASH_SOURCE[2] is the test file only when this is
  # reached through assert_match_snapshot, so a test calling it directly would
  # otherwise resolve against the runner's own source.
  local src="${4:-${BASH_SOURCE[2]}}"
  local dir_part
  case "$src" in
  */*) dir_part="${src%/*}" ;;
  *) dir_part="." ;;
  esac
  local base_part="${src##*/}"

  bashunit::helper::normalize_variable_name_to_slot "$base_part"
  local test_file=$_BASHUNIT_HELPER_VARNAME_OUT
  bashunit::helper::normalize_variable_name_to_slot "$func_name"
  local name=$_BASHUNIT_HELPER_VARNAME_OUT
  if [ -n "$snapshot_name" ]; then
    bashunit::helper::normalize_variable_name_to_slot "$snapshot_name"
    name="$name.$_BASHUNIT_HELPER_VARNAME_OUT"
  fi

  # An absolute directory must stay absolute. Prefixing "./" turned
  # "/abs/dir" into a path relative to the caller's cwd, so the real snapshot
  # was never read and a stray one was recorded elsewhere -- every snapshot
  # assertion in that run passed while comparing nothing.
  case "$dir_part" in
  /*) _BASHUNIT_SNAPSHOT_FILE_OUT="${dir_part}/snapshots/${test_file}.${name}.snapshot" ;;
  *) _BASHUNIT_SNAPSHOT_FILE_OUT="./${dir_part}/snapshots/${test_file}.${name}.snapshot" ;;
  esac
}

function bashunit::snapshot::initialize() {
  local path="$1"
  local content="$2"
  bashunit::dependencies::run mkdir -p "$(bashunit::dependencies::run dirname "$path")"
  printf '%s\n' "$content" >"$path"
  bashunit::state::add_assertions_snapshot
}

# Under --snapshot-update, rewrites $1 with the actual value $2 and counts it as
# a recorded snapshot. Returns 1 when the caller must fall back to a normal
# comparison: either the mode is off, or the snapshot carries a placeholder.
#
# A placeholder is deliberate: it marks a part of the output the author decided
# not to pin. Overwriting would silently replace it with whatever this run
# produced, turning a tolerant snapshot into a brittle one with no way back, so
# such a file is left alone and the run says so on stderr.
function bashunit::snapshot::update() {
  local path="$1"
  local actual="$2"

  bashunit::env::is_snapshot_update_enabled || return 1

  local placeholder="${BASHUNIT_SNAPSHOT_PLACEHOLDER:-::ignore::}"
  local snapshot
  snapshot=$(<"$path")
  case "$snapshot" in
  *"$placeholder"*)
    printf "%sNot updating %s: it contains the placeholder '%s'.%s\n" \
      "$_BASHUNIT_COLOR_SKIPPED" "$path" "$placeholder" "$_BASHUNIT_COLOR_DEFAULT" >&2
    return 1
    ;;
  esac

  printf '%s\n' "$actual" >"$path"
  bashunit::state::add_assertions_snapshot
  return 0
}

function bashunit::snapshot::compare() {
  local actual="$1"
  local snapshot_path="$2"
  local func_name="$3"

  # `$(<file)` reads without forking cat/tr; command substitution drops trailing
  # newlines exactly like the previous `$(tr -d '\r' <file)`. Strip the carriage
  # returns in bash afterwards.
  local snapshot
  snapshot=$(<"$snapshot_path")
  snapshot="${snapshot//$'\r'/}"

  # Literal snapshots need only a builtin string comparison. The placeholder
  # matcher shells out to sed and perl/grep, so reserve it for snapshots that
  # actually contain the configured marker.
  if [ "$actual" = "$snapshot" ]; then
    bashunit::state::add_assertions_passed
    return
  fi

  local placeholder="${BASHUNIT_SNAPSHOT_PLACEHOLDER:-::ignore::}"
  case "$snapshot" in
  *"$placeholder"*)
    if bashunit::snapshot::match_with_placeholder "$actual" "$snapshot"; then
      bashunit::state::add_assertions_passed
      return
    fi
    ;;
  esac

  local label=$(bashunit::helper::normalize_test_function_name "$func_name")
  # Not mark_failed: a bashunit::assert_once would replace the difference by its label.
  bashunit::state::add_assertions_failed
  bashunit::state::mark_assertion_failed_in_test
  bashunit::state::leave_compared_values "$snapshot" "$actual"
  bashunit::console_results::print_failed_snapshot_test "$label" "$snapshot_path" "$actual"
  return 1
}
