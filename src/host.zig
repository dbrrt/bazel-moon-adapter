const std = @import("std");
const pdk = @import("extism-pdk");
const Plugin = pdk.Plugin;

extern "extism:host/user" fn exec_command(u64) u64;

pub const ExecOutput = struct {
    command: []const u8 = "",
    exit_code: i32 = 0,
    stderr: []const u8 = "",
    stdout: []const u8 = "",
    streamed: bool = false,
};

pub fn execCapture(
    allocator: std.mem.Allocator,
    command: []const u8,
    args: []const []const u8,
    cwd: ?[]const u8,
) !std.json.Parsed(ExecOutput) {
    var payload: std.ArrayList(u8) = .empty;
    defer payload.deinit(allocator);

    try payload.appendSlice(allocator, "{\"command\":");
    try appendJsonString(&payload, allocator, command);
    try payload.appendSlice(allocator, ",\"args\":[");
    for (args, 0..) |arg, i| {
        if (i != 0) try payload.append(allocator, ',');
        try appendJsonString(&payload, allocator, arg);
    }
    try payload.appendSlice(allocator, "],\"stream\":false");
    if (cwd) |dir| {
        try payload.appendSlice(allocator, ",\"cwd\":");
        try appendJsonString(&payload, allocator, dir);
    }
    try payload.append(allocator, '}');

    const plugin = Plugin.init(allocator);
    const input_mem = plugin.allocateBytes(payload.items);
    const output_ptr = exec_command(input_mem.offset);
    const output_mem = plugin.findMemory(output_ptr);
    const output_bytes = try output_mem.loadAlloc(allocator);
    defer allocator.free(output_bytes);

    return std.json.parseFromSlice(ExecOutput, allocator, output_bytes, .{
        .allocate = .alloc_always,
        .ignore_unknown_fields = true,
    });
}

fn appendJsonString(list: *std.ArrayList(u8), allocator: std.mem.Allocator, value: []const u8) !void {
    try list.append(allocator, '"');
    for (value) |c| {
        switch (c) {
            '"' => try list.appendSlice(allocator, "\\\""),
            '\\' => try list.appendSlice(allocator, "\\\\"),
            '\n' => try list.appendSlice(allocator, "\\n"),
            '\r' => try list.appendSlice(allocator, "\\r"),
            '\t' => try list.appendSlice(allocator, "\\t"),
            else => try list.append(allocator, c),
        }
    }
    try list.append(allocator, '"');
}
