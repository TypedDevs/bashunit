#!/usr/bin/env bash

# Smoke test of the standalone file that users install, with the Bash that runs this
# script. The tests of the source tree cannot notice a wrong loading order of the bundled
# modules, or syntax of the build that an old Bash does not know.
#
# Usage: <bash> tools/smoke_standalone.sh <standalone file> <checkout>

set -eu

if [ $# -ne 2 ]; then
  echo "Usage: <bash> $0 <standalone file> <checkout>" >&2
  exit 2
fi
standalone=$1
checkout=$2

function fail() {
  echo "Smoke test failed: $1" >&2
  exit 1
}

# Arguments: $@ - options of the run
function run_both_tests() {
  local output status=0
  rm -f one.started two.started
  output=$("$BASH" "$standalone" --skip-env-file --no-color "$@" tests 2>&1) || status=$?
  printf '%s\n' "$output"
  if [ "$status" -ne 0 ]; then
    fail "exit status $status with $*"
  fi
  case "$output" in
  *"Tests:      2 passed, 2 total"*) ;;
  *) fail "not two passed tests with $*" ;;
  esac
}

echo "Interpreter: $BASH, version $BASH_VERSION"
"$BASH" -n "$standalone" || fail "syntax error in the standalone file"

# Not in the checkout, where the file could load a module from src/.
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
cd "$folder"

# With stderr, where a module complains that comes before the one it needs.
"$BASH" "$standalone" test --help >standalone.txt 2>&1 || fail "test --help of the standalone file"
"$BASH" "$checkout/bashunit" test --help >checkout.txt 2>&1 || fail "test --help of the checkout"
if ! cmp standalone.txt checkout.txt; then
  diff standalone.txt checkout.txt | head -n 10 >&2
  fail "test --help is not the one of the checkout"
fi

mkdir tests
for names in "one two" "two one"; do
  # In the parallel run each test waits for the other one, so both fail in a run that is
  # sequential after all.
  cat >"tests/${names% *}_test.sh" <<EOF
function test_${names% *}() {
  local ticks=0
  : >${names% *}.started
  while [ "\${NEEDS_PARALLEL:-}" = true ] && [ ! -f ${names#* }.started ] && [ "\$ticks" -lt 300 ]; do
    sleep 0.1
    ticks=\$((ticks + 1))
  done
  assert_less_than 300 "\$ticks"
}
EOF
done

run_both_tests --no-parallel
NEEDS_PARALLEL=true run_both_tests --parallel --jobs 2 --simple --strict
echo "Smoke test passed"
