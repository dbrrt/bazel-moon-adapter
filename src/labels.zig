const std = @import("std");

/// Bazel target that builds or tests every rule in a package.
/// Root packages use `//:all`. Nested packages use `//pkg/path:all`.
pub fn allTarget(allocator: std.mem.Allocator, source: []const u8) ![]u8 {
    const pkg = packagePath(source);
    if (pkg.len == 0) {
        return allocator.dupe(u8, "//:all");
    }
    return std.fmt.allocPrint(allocator, "//{s}:all", .{pkg});
}

/// Workspace-relative package path. `.` and empty strings are the root package.
pub fn packagePath(source: []const u8) []const u8 {
    if (source.len == 0 or std.mem.eql(u8, source, ".")) return "";
    return std.mem.trim(u8, source, "/");
}

/// Local package that owns a Bazel label. External repos (`@...`) return null.
pub fn packageFromLabel(label: []const u8) ?[]const u8 {
    var rest = std.mem.trim(u8, label, " \t\r");
    if (rest.len == 0) return null;
    if (rest[0] == '@') return null;
    if (std.mem.startsWith(u8, rest, "//")) {
        rest = rest[2..];
    } else if (rest[0] == ':') {
        return "";
    }
    if (std.mem.indexOfScalar(u8, rest, ':')) |colon| {
        return rest[0..colon];
    }
    return rest;
}

pub fn isExternalLabel(label: []const u8) bool {
    const trimmed = std.mem.trim(u8, label, " \t\r");
    return trimmed.len > 0 and trimmed[0] == '@';
}

test "root and nested all targets" {
    const allocator = std.testing.allocator;

    const root = try allTarget(allocator, ".");
    defer allocator.free(root);
    try std.testing.expectEqualStrings("//:all", root);

    const empty = try allTarget(allocator, "");
    defer allocator.free(empty);
    try std.testing.expectEqualStrings("//:all", empty);

    const nested = try allTarget(allocator, "lib/hello");
    defer allocator.free(nested);
    try std.testing.expectEqualStrings("//lib/hello:all", nested);
}

test "package from local and external labels" {
    try std.testing.expectEqualStrings("lib/hello", packageFromLabel("//lib/hello:hello").?);
    try std.testing.expectEqualStrings("", packageFromLabel("//:root").?);
    try std.testing.expectEqualStrings("app", packageFromLabel("//app").?);
    try std.testing.expect(packageFromLabel("@rules_cc//cc:defs.bzl") == null);
    try std.testing.expect(isExternalLabel("@bazel_tools//tools:foo"));
    try std.testing.expect(!isExternalLabel("//lib/hello:hello"));
}
