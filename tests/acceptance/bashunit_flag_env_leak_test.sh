#!/usr/bin/env bash
set -euo pipefail

# A bashunit that a test starts must not inherit the flags of the outer run, or it writes
# over its reports and changes its mode. Each flag here needs a name in the list of
# leak_probe.sh, and the other way round.
function test_run_mode_flags_do_not_leak_into_nested_runs() {
  local dir
  dir=$(bashunit::temp_dir)

  local output
  local exit_code=0
  output=$(./bashunit --no-parallel --simple --strict --skip-env-file \
    --stop-on-failure \
    --retry 1 \
    --test-timeout 60 \
    --random-order --seed 7 \
    --no-progress \
    --fail-on-risky \
    --log-junit "$dir/log-junit.xml" \
    --report-html "$dir/report.html" \
    --report-tap "$dir/report.tap" \
    --report-json "$dir/report.json" \
    tests/acceptance/fixtures/flag_env_leak/leak_probe.sh 2>&1) || exit_code=$?

  assert_equals 0 "$exit_code"
  assert_contains "1 passed" "$output"
}
