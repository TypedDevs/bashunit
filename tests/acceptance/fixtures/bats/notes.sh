#!/usr/bin/env bash
set -euo pipefail

# Keeps notes, one per line, in $NOTES_FILE.

case "${1:-}" in
add)
  if [ "$#" -lt 2 ]; then
    echo "usage: notes.sh add <text>" >&2
    exit 2
  fi
  echo "$2" >>"$NOTES_FILE"
  echo "Saved: $2"
  ;;
list)
  if [ ! -s "$NOTES_FILE" ]; then
    echo "No notes yet" >&2
    exit 1
  fi
  cat "$NOTES_FILE"
  ;;
*)
  cat <<'EOF'
usage: notes.sh <command>

  add <text>  save a note
  list        print the notes
EOF
  ;;
esac
