const std = @import("std");
const build_options = @import("build_options");

pub const version_line = "bazel-moon-adapter " ++ build_options.version ++ "\n";

pub const help_text =
    \\bazel-moon-adapter [--help] [--version]
    \\
    \\  --help       show this help and exit
    \\  --version    print the version and exit
    \\
;

pub fn main(init: std.process.Init) void {
    const args = init.minimal.args.toSlice(init.arena.allocator()) catch std.process.exit(1);
    var out_buf: [512]u8 = undefined;
    var err_buf: [256]u8 = undefined;
    var stdout_file = std.Io.File.stdout().writerStreaming(init.io, &out_buf);
    var stderr_file = std.Io.File.stderr().writerStreaming(init.io, &err_buf);
    const code = execute(args, &stdout_file.interface, &stderr_file.interface);
    stdout_file.interface.flush() catch {};
    stderr_file.interface.flush() catch {};
    std.process.exit(code);
}

pub fn execute(args: []const []const u8, stdout: *std.Io.Writer, stderr: *std.Io.Writer) u8 {
    if (args.len <= 1) {
        stdout.writeAll(help_text) catch return 1;
        stdout.flush() catch return 1;
        return 0;
    }
    const arg = args[1];
    if (std.mem.eql(u8, arg, "--help") or std.mem.eql(u8, arg, "-h")) {
        stdout.writeAll(help_text) catch return 1;
        stdout.flush() catch return 1;
        return 0;
    }
    if (std.mem.eql(u8, arg, "--version")) {
        stdout.writeAll(version_line) catch return 1;
        stdout.flush() catch return 1;
        return 0;
    }
    stderr.writeAll("bazel-moon-adapter: unknown argument\n") catch return 2;
    stderr.flush() catch return 2;
    return 2;
}

test "version line matches the package version" {
    try std.testing.expectEqualStrings("bazel-moon-adapter " ++ build_options.version ++ "\n", version_line);
}
