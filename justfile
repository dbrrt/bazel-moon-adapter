# Common commands. `just` with no target lists them.

[private]
default:
    @just --list

# Build zig-out/bin/bazel-moon-adapter and the WASM plugin
build:
    zig build
    zig build plugin

# Run the unit tests
test:
    zig build test --summary all

# Build the moon Bazel toolchain WASM plugin
plugin:
    zig build plugin

# Discover and run testdata/hello through moon
fixture: plugin
    bash scripts/run-fixture.sh

# Cross-compile static Linux commands and copy the WASM plugin
linux:
    #!/usr/bin/env bash
    set -euo pipefail
    zig build plugin
    for arch in x86_64 aarch64; do
        prefix="zig-out/linux/${arch}"
        zig build -Doptimize=ReleaseSafe -Dstrip=true -Dtarget="${arch}-linux-musl" --prefix "$prefix"
        mkdir -p "$prefix/bin"
        cp zig-out/bin/bazel_toolchain.wasm "$prefix/bin/bazel_toolchain.wasm"
        file "$prefix/bin/bazel-moon-adapter"
    done

# Format Zig sources in place
fmt:
    zig fmt build.zig src

# Check formatting without modifying files
fmt-check:
    zig fmt --check build.zig src

# Remove build outputs
clean:
    rm -rf zig-out .zig-cache
