#!/usr/bin/env bash
# shellcheck disable=SC2155

_BASHUNIT_SNAPSHOT_ACTUAL_OUT=""

# Removes all carriage returns and the newlines at the end, without a process.
function bashunit::snapshot::normalize_actual_to_slot() {
  bashunit::str::trim_newlines_to_slot "${1//$'\r'/}"
  _BASHUNIT_SNAPSHOT_ACTUAL_OUT=$_BASHUNIT_STR_TRIMMED_OUT
}

_BASHUNIT_SNAPSHOT_PLAIN_OUT=""

# Only starts sed for a text with an escape sequence. It removes `\x1B[...[mK]` and nothing
# else, or the snapshots that people have would not match any more.
function bashunit::snapshot::strip_colors_to_slot() {
  _BASHUNIT_SNAPSHOT_PLAIN_OUT=$1
  case "$1" in
  *$'\e'*)
    _BASHUNIT_SNAPSHOT_PLAIN_OUT=$(builtin printf '%s' "$1" | bashunit::str::edit_bytes $'s/\x1b\\[[0-9;]*[mK]//g')
    ;;
  esac
}

# The four assertions look up the test and the snapshot themselves: both lookups count the
# functions on the stack.

function assert_match_snapshot() {
  bashunit::helper::find_test_function_name_to_slot
  local test_fn=$_BASHUNIT_HELPER_TESTFN_OUT
  bashunit::snapshot::resolve_file "${2:-}" "$test_fn"

  bashunit::snapshot::assert "$1" "$_BASHUNIT_SNAPSHOT_FILE_OUT" "$test_fn"
}

function assert_match_named_snapshot() {
  bashunit::helper::find_test_function_name_to_slot
  local test_fn=$_BASHUNIT_HELPER_TESTFN_OUT
  bashunit::snapshot::resolve_file "" "$test_fn" "$1"

  bashunit::snapshot::assert "$2" "$_BASHUNIT_SNAPSHOT_FILE_OUT" "$test_fn"
}

function assert_match_snapshot_ignore_colors() {
  bashunit::helper::find_test_function_name_to_slot
  local test_fn=$_BASHUNIT_HELPER_TESTFN_OUT
  bashunit::snapshot::resolve_file "${2:-}" "$test_fn"

  bashunit::snapshot::strip_colors_to_slot "$1"
  bashunit::snapshot::assert "$_BASHUNIT_SNAPSHOT_PLAIN_OUT" "$_BASHUNIT_SNAPSHOT_FILE_OUT" "$test_fn"
}

function assert_match_named_snapshot_ignore_colors() {
  bashunit::helper::find_test_function_name_to_slot
  local test_fn=$_BASHUNIT_HELPER_TESTFN_OUT
  bashunit::snapshot::resolve_file "" "$test_fn" "$1"

  bashunit::snapshot::strip_colors_to_slot "$2"
  bashunit::snapshot::assert "$_BASHUNIT_SNAPSHOT_PLAIN_OUT" "$_BASHUNIT_SNAPSHOT_FILE_OUT" "$test_fn"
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
# --snapshot-report-unused and --snapshot-prune both use it, so the one lists what the
# other deletes.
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
    # The test file of a snapshot is one folder above. Looked up once per folder.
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
        # Its test file did not run. Without the file, no run can ever need the snapshot.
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
  # In a group, because the shell reports a failed redirect itself. With echo, because the
  # printf of Bash 3.0 returns 0 when it could not write.
  { builtin echo "$1" >>"$SNAPSHOT_USED_OUTPUT_PATH"; } 2>/dev/null ||
    bashunit::dependencies::run rm -f "$SNAPSHOT_USED_OUTPUT_PATH"
}

function bashunit::snapshot::is_used_list_complete() {
  local header=""
  { IFS= read -r header <"$SNAPSHOT_USED_OUTPUT_PATH"; } 2>/dev/null || return 1
  [ "$header" = "$_BASHUNIT_SNAPSHOT_USED_HEADER" ]
}

# Lists the snapshot files that no test resolved. It deletes none without --snapshot-prune: the
# next run would record a deleted one again and never fail.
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

# Deletes the snapshot files no test resolved, printing each path as it goes.
#
# Refuses on a run with failed, skipped or incomplete tests, because these may not have come to
# their snapshot. The parser refuses the options that leave tests out.
# Arguments: $@ - the test files of this run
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

# The shared tail of the snapshot assertions: record a first-time snapshot,
# rewrite it under --snapshot-update, or compare against it.
# Arguments: $1 - actual value, $2 - snapshot path, $3 - test function name
function bashunit::snapshot::assert() {
  bashunit::snapshot::normalize_actual_to_slot "$1"
  local actual=$_BASHUNIT_SNAPSHOT_ACTUAL_OUT
  local snapshot_file="$2"
  local test_fn="$3"

  # With both options, or --snapshot-prune would find no used snapshot and delete all of them.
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

  # awk, not grep: for grep, a pattern with several lines is several patterns, and one of them
  # could be `.*`. With RS set to a byte that is rare in a text, the value is one record, so the
  # anchors and the placeholder behave as they do under perl.
  # Compared in END, because an empty value is no record at all.
  printf '%s' "$actual" | REGEX="$regex" bashunit::dependencies::run env LC_ALL=C "$AWK" '
    BEGIN { RS = "\001"; re = ENVIRON["REGEX"] }
    { text = text (NR > 1 ? RS : "") $0 }
    END { exit !(text ~ re) }
  '
}

# Writes the resolved snapshot path into _BASHUNIT_SNAPSHOT_FILE_OUT.
_BASHUNIT_SNAPSHOT_FILE_OUT=""
function bashunit::snapshot::resolve_file() {
  local file_hint="$1"
  local func_name="$2"
  local snapshot_name="${3:-}"

  if [ -n "$file_hint" ]; then
    _BASHUNIT_SNAPSHOT_FILE_OUT=$file_hint
    return
  fi

  # The folder of a path without a slash is ".".
  #
  # $4 is for the tests. BASH_SOURCE[2] is the test file only behind an assertion.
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

  # An absolute folder must stay absolute, or the assertion would look for the snapshot below
  # the current folder, find none and record a new one.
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
# a recorded snapshot. Returns 1 when the caller has to compare them: without the option, or
# for a snapshot with a placeholder. The author put that there on purpose, and it would be lost.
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

  # `$(<file)` needs no process, and drops the newlines at the end.
  local snapshot
  snapshot=$(<"$snapshot_path")
  snapshot="${snapshot//$'\r'/}"

  # Without a placeholder, the comparison needs no process.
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
