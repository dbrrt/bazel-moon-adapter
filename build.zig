const std = @import("std");
const zon = @import("build.zig.zon");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const strip = b.option(bool, "strip", "Omit debug information");

    const options = b.addOptions();
    options.addOption([]const u8, "version", zon.version);

    const mod = b.addModule("bazel_moon_adapter", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const exe = b.addExecutable(.{
        .name = "bazel-moon-adapter",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .strip = strip,
        }),
    });
    exe.root_module.addOptions("build_options", options);
    b.installArtifact(exe);

    const tests = b.addTest(.{ .root_module = mod });
    const run_tests = b.addRunArtifact(tests);
    const exe_tests = b.addTest(.{ .root_module = exe.root_module });
    const run_exe_tests = b.addRunArtifact(exe_tests);
    const test_step = b.step("test", "Run adapter unit tests");
    test_step.dependOn(&run_tests.step);
    test_step.dependOn(&run_exe_tests.step);

    const wasm_target = b.resolveTargetQuery(.{
        .cpu_arch = .wasm32,
        .os_tag = .wasi,
    });
    const pdk = b.createModule(.{
        .root_source_file = b.path("src/extism/main.zig"),
        .target = wasm_target,
        .optimize = .ReleaseSmall,
    });
    const plugin_mod = b.createModule(.{
        .root_source_file = b.path("src/plugin.zig"),
        .target = wasm_target,
        .optimize = .ReleaseSmall,
    });
    plugin_mod.addImport("extism-pdk", pdk);
    const plugin = b.addExecutable(.{
        .name = "bazel_toolchain",
        .root_module = plugin_mod,
    });
    plugin.rdynamic = true;
    plugin.entry = .disabled;
    b.installArtifact(plugin);

    const plugin_step = b.step("plugin", "Build the moon Bazel toolchain WASM plugin");
    plugin_step.dependOn(&b.addInstallArtifact(plugin, .{}).step);
}
