#!/usr/bin/env bash

# Echo the byte size or unknown for a source-failure diagnostic. wc -c forks,
# so keep this off hot paths. Size distinguishes truncation from a parsed
# file whose final command returned non-zero.
function bashunit::io::file_size() {
  local bytes
  bytes=$(bashunit::dependencies::run wc -c <"$1" 2>/dev/null | bashunit::dependencies::run tr -d ' ') || bytes=""
  if [ -z "$bytes" ]; then
    bytes="unknown"
  fi
  printf '%s' "$bytes"
}

function bashunit::io::clear_screen() {
  if bashunit::dependencies::has_tput; then
    local out
    out=$(tput clear 2>/dev/null)
    if [ -n "$out" ]; then
      printf '%s' "$out"
      return
    fi
  fi
  printf '\033[2J\033[H'
}

function bashunit::io::download_to() {
  local url="$1"
  local output="$2"
  if bashunit::dependencies::has_curl; then
    curl -fsSL -o "$output" "$url"
  elif bashunit::dependencies::has_wget; then
    wget -q -O "$output" "$url"
  else
    echo "no curl or wget available" >&2
    return 1
  fi
}
