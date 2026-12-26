#!/usr/bin/env bash
set -euo pipefail

if [[ -n "${RUNFILES_DIR:-}" ]]; then
  for path in \
    "$RUNFILES_DIR/_main/app/greet.txt" \
    "$RUNFILES_DIR/hello/app/greet.txt" \
    "$RUNFILES_DIR/app/greet.txt"
  do
    if [[ -f "$path" ]]; then
      grep -q hello "$path"
      exit 0
    fi
  done
fi

for path in greet.txt app/greet.txt ../app/greet.txt; do
  if [[ -f "$path" ]]; then
    grep -q hello "$path"
    exit 0
  fi
done

echo "greet.txt not found in runfiles" >&2
find "${RUNFILES_DIR:-.}" -name 'greet.txt' 2>/dev/null | head >&2
exit 1
