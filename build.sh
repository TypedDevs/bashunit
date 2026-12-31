#!/usr/bin/env bash
set -eu
# Bash 3.0 reports a failing command as a success while pipefail is on.
case "${BASH_VERSION:-}" in
3.0*) set +o pipefail ;;
*) set -o pipefail ;;
esac

source src/system/check_os.sh

BASHUNIT_ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export BASHUNIT_ROOT_DIR

# The files that are already in the build, or a file with two readers would be in it twice.
_BUILD_EMBEDDED_FILES=""

function build() {
  local out=$1

  build::generate_bin "$out"
  build::generate_checksum "$out"

  echo "⚡️ Build completed ⚡️"
}

function build::verify() {
  local out=$1
  local out_dir
  out_dir="$(dirname "$out")"

  echo "Verifying build ⏱️"

  if ! BASHUNIT_BUILD_DIR="$out_dir" "$out" tests \
    --simple \
    --parallel \
    --log-junit "$out_dir/log-junit.xml" \
    --report-html "$out_dir/report.html" \
    --stop-on-failure; then
    echo "❌ Build verification failed" >&2
    exit 1
  fi

  echo "✅ Build verified ✅"
}

function build::generate_bin() {
  local out=$1
  local temp
  temp="$(dirname "$out")/temp.$$.sh"

  echo "Generating bashunit in the '$(dirname "$out")' folder..."

  # Loading the modules depends on the shell options and the flags that the
  # entrypoint handles above its first `source` line.
  sed -n '/^source /q;p' bashunit >"$temp"

  local file
  for file in $(build::dependencies); do
    build::process_file "$file" "$temp"
  done

  sed -n '/^source /,$p' bashunit >>"$temp"
  grep -v '^source ' "$temp" >"$out"
  rm "$temp"
  chmod u+x "$out"

  build::embed_docs "$out"

  # Only a parser can tell the comments, because the file has heredocs with lines that start
  # with `#`. The build tests leave this out, so they need no shfmt and jq.
  if [[ ${_BASHUNIT_BUILD_SKIP_COMMENT_STRIP:-false} != true ]]; then
    build::strip_comments "$out"
  fi

  build::assert_valid_syntax "$out"
}

# Adds a file and then the files that it sources.
function build::process_file() {
  local file=$1
  local temp=$2

  # The path from the root of the repo: `$file` can be an absolute path, and two modules can
  # have a file with the same name.
  local marker="${file#"$BASHUNIT_ROOT_DIR"/}"

  case " $_BUILD_EMBEDDED_FILES " in
  *" $marker "*) return ;;
  esac
  _BUILD_EMBEDDED_FILES="$_BUILD_EMBEDDED_FILES $marker"

  {
    echo "# $marker"
    tail -n +2 "$file"
    echo ""
  } >>"$temp"

  # No pipe, because _BUILD_EMBEDDED_FILES has to change in this shell.
  local line
  while read -r line; do
    local sourced_file
    sourced_file=$(echo "$line" | awk '{print $2}' | sed 's/^"//;s/"$//') # Remove any quotes

    sourced_file="${sourced_file/\$BASHUNIT_ROOT_DIR/$BASHUNIT_ROOT_DIR}"

    # Without the `./`, or one file could have two paths.
    local _absolute_path_pattern='^/'
    if [[ ! "$sourced_file" =~ $_absolute_path_pattern ]]; then
      sourced_file="$(dirname "$file")/${sourced_file#./}"
    fi

    if [[ ! -f "$sourced_file" ]]; then
      echo "❌ $marker sources a file that does not exist: $sourced_file" >&2
      exit 1
    fi
    build::process_file "$sourced_file" "$temp"
  done < <(grep '^source ' "$file")
}

# From the entry point, so the build and the repo load the same files.
function build::dependencies() {
  grep '^source ' bashunit \
    | sed -e 's|^source "\$BASHUNIT_ROOT_DIR/||' -e 's|"$||' \
    | grep -v '^src/dev/'
}

function build::embed_docs() {
  local file=$1
  local docs_file="docs/assertions.md"
  local temp_file="${file}.tmp"

  local start_line
  start_line=$(grep -n "# __BASHUNIT_EMBEDDED_DOCS_START__" "$file" | cut -d: -f1 | head -n 1) || true
  if [[ -z "$start_line" ]]; then
    echo "❌ Embed marker __BASHUNIT_EMBEDDED_DOCS_START__ not found in $file" >&2
    exit 1
  fi
  if ! grep -q "# __BASHUNIT_EMBEDDED_DOCS_END__" "$file"; then
    echo "❌ Embed marker __BASHUNIT_EMBEDDED_DOCS_END__ not found in $file" >&2
    exit 1
  fi

  {
    head -n "$((start_line - 1))" "$file"

    echo "  cat <<'__BASHUNIT_DOCS_EOF__'"
    cat "$docs_file"
    echo "__BASHUNIT_DOCS_EOF__"

    sed -n '/# __BASHUNIT_EMBEDDED_DOCS_END__/,$p' "$file" | tail -n +2
  } >"$temp_file"

  mv "$temp_file" "$file"
  chmod u+x "$file"
}

function build::strip_comments() {
  local file=$1
  local temp_file="${file}.tmp"

  local dependency
  for dependency in shfmt jq; do
    if ! command -v "$dependency" >/dev/null 2>&1; then
      echo "❌ $dependency is required to build the standalone binary" >&2
      return 1
    fi
  done

  # Keeps the shebang and the lines with the name of a file, which the build tests read. With
  # `..`, because `walk` is much slower for a file of this size.
  # The second part is for the comments in awk programs, which are strings here, in
  # variables with _AWK in their name. Behind a backslash, such a line is no comment.
  local jq_filter='(.. | objects | select(has("Comments")) | .Comments) |= map(select(
        ((.Text // "") | startswith("!")) or
        ((.Text // "") | test("^ src/.*\\.sh$"))
      ))
    | (.Stmts[].Cmd.Assigns[]? | select(.Name.Value | test("_AWK(_|$)")) |
        .Value.Parts[]? | select(.Type == "SglQuoted").Value) |= gsub("(?<!\\\\)\n[ \t]*#[^\n]*"; "")'
  # With tabs for the indentation, the file is 26 KB smaller.
  if ! shfmt -ln=bash --to-json <"$file" \
    | jq -c "$jq_filter" \
    | shfmt -i 0 --from-json >"$temp_file"; then
    rm -f "$temp_file"
    echo "❌ Failed to strip comments from $file" >&2
    return 1
  fi

  mv "$temp_file" "$file"
  chmod u+x "$file"
}

function build::assert_valid_syntax() {
  local file=$1

  if ! bash -n "$file"; then
    echo "❌ Generated artifact failed bash -n syntax check: $file" >&2
    exit 1
  fi
}

function build::generate_checksum() {
  local out=$1

  if [[ "$_BASHUNIT_OS" == "Windows" ]]; then
    return
  fi

  if command -v shasum &>/dev/null; then
    checksum=$(shasum -a 256 "$out")
  else
    checksum=$(sha256sum "$out")
  fi

  echo "$checksum" >"$(dirname "$out")/checksum"
  echo "$checksum"
}

# Not when a test sources this file.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  DIR="bin"
  SHOULD_VERIFY_BUILD=false
  SHOULD_CLEANUP=false

  for arg in "$@"; do
    case $arg in
    -v | --verify)
      SHOULD_VERIFY_BUILD=true
      ;;
    -c | --cleanup)
      SHOULD_CLEANUP=true
      ;;
    *)
      DIR=$arg
      ;;
    esac
  done

  mkdir -p "$DIR"
  OUT="$DIR/bashunit"

  build "$OUT"

  if [[ $SHOULD_VERIFY_BUILD == true ]]; then
    build::verify "$OUT"
  fi

  if [[ $SHOULD_CLEANUP == true ]]; then
    echo "🧹 Cleaning up build directory: $DIR"
    rm -rf "$DIR"
  fi
fi
