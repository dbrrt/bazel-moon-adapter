<h1 align="center">bazel-moon-adapter</h1>

<p align="center">
<b>Moon toolchain that runs Bazel packages as moon projects.</b>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="https://img.shields.io/badge/License-Apache--2.0-blue.svg" /></a>
  <a href="https://ziglang.org/download/"><img alt="Zig 0.16.0" src="https://img.shields.io/badge/zig-0.16.0-f7a41d.svg" /></a>
  <a href="https://github.com/dbrrt/bazel-moon-adapter/actions/workflows/ci.yml"><img alt="tests" src="https://img.shields.io/github/actions/workflow/status/dbrrt/bazel-moon-adapter/ci.yml?branch=main&label=tests" /></a>
  <a href="https://github.com/dbrrt/bazel-moon-adapter/releases"><img alt="release" src="https://img.shields.io/github/v/release/dbrrt/bazel-moon-adapter?label=release" /></a>
</p>

<p align="center">
<a href="#install">Install</a> ·
<a href="#features">Features</a> ·
<a href="#quick-start">Quick start</a> ·
<a href="#usage">Usage</a> ·
<a href="#build-from-source">Build from source</a> ·
<a href="#license">License</a>
</p>

```yaml
# .moon/workspace.yml
projects:
  globFormat: source-path
  globs:
    - "**/BUILD.bazel"
    - "**/BUILD"

# .moon/toolchains.yml
bazel:
  plugin: "file://path/to/bazel_toolchain.wasm"
  version: "9.4.0"
```

## Install

Download the macOS, Linux, or Windows archive from the [GitHub releases page](https://github.com/dbrrt/bazel-moon-adapter/releases). Linux binaries are statically linked. The same release publishes `bazel-moon-adapter-<version>-plugin.wasm`.

Zig 0.16.0 builds the plugin. Moon 2.6.8 loads it. Bazel 9.4.0 runs the tasks.

```bash
zig fetch --save git+https://github.com/dbrrt/bazel-moon-adapter.git
```

A checkout can use `.bazel_moon_adapter = .{ .path = "../bazel-moon-adapter" }` instead of a fetch. Consumers load `zig-out/bin/bazel_toolchain.wasm` from a plugin build, not the Zig module.

## Features

- Each directory with `BUILD` or `BUILD.bazel` is a moon project.
- `build` runs `bazel build //package:all`. The root package uses `//:all`.
- `test` is inferred when `bazel query` finds test rules in that package.
- Local Bazel deps become moon project dependencies. External repos stay with Bazel.

## Quick start

Build the plugin, point moon at the WASM file, then run a package.

```bash
zig build plugin
moon run lib/hello:build
moon run app:test
```

## Usage

`globFormat: source-path` names a project by its workspace-relative path, so two packages named `lib` do not collide.

A root `BUILD.bazel` does not create a root project. Map that package with `projects.sources` or a root `moon.yml`.

Set `inferTasks: false` on the toolchain to skip inferred `build` and `test` tasks.

## Build from source

This checkout pins moon 2.6.8, Zig 0.16.0, and Bazel 9.4.0. Run moon from the repo directory. `just linux` writes static Linux commands and the WASM plugin under `zig-out/linux/`.

| Task | Description |
| --- | --- |
| `moon run bazel-moon-adapter:test` | Label mapping and package source tests |
| `moon run bazel-moon-adapter:plugin` | WASM plugin at `zig-out/bin/bazel_toolchain.wasm` |
| `moon run bazel-moon-adapter:cli` | Command at `zig-out/bin/bazel-moon-adapter` |
| `moon run bazel-moon-adapter:fixture` | Discover and run `testdata/hello` through moon |
| `just linux` | Static `x86_64` and `aarch64` Linux commands plus the plugin |

## License

[Apache-2.0](LICENSE). Contributions submitted for inclusion in bazel-moon-adapter are licensed as Apache-2.0, with no additional terms.
