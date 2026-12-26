#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
fixture="$root/testdata/hello"

if [[ ! -f "$root/zig-out/bin/bazel_toolchain.wasm" ]]; then
  echo "missing zig-out/bin/bazel_toolchain.wasm; run zig build plugin" >&2
  exit 1
fi

cd "$fixture"

# A parent `moon run` exports workspace variables. Drop them so this
# nested moon process loads testdata/hello rather than the adapter root.
while IFS= read -r name; do
  unset "$name"
done < <(env | awk -F= '/^MOON_/ { print $1 }')

projects="$(moon query projects)"
echo "$projects"

echo "$projects" | grep -q '"id": "lib/hello"'
echo "$projects" | grep -q '"id": "app"'

moon run "lib/hello:build"
moon run "app:build"
moon run "app:test"
