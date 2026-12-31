#!/usr/bin/env bash

# LCOV coverage report.

function bashunit::coverage::report_lcov() {
  local output_file="${1:-$BASHUNIT_COVERAGE_REPORT}"

  if [ -z "$output_file" ]; then
    return 0
  fi

  mkdir -p "$(dirname "$output_file")" || return 1
  bashunit::coverage::write_batch_manifest "lcov-manifest" || return 1
  if [ -z "$_BASHUNIT_COVERAGE_MANIFEST_OUT" ]; then
    echo "TN:" >"$output_file"
    return
  fi
  bashunit::coverage::awk_lcov_report "$_BASHUNIT_COVERAGE_MANIFEST_OUT" >"$output_file"
}
