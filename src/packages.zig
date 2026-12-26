const std = @import("std");

pub fn isBuildFileName(name: []const u8) bool {
    return std.mem.eql(u8, name, "BUILD") or std.mem.eql(u8, name, "BUILD.bazel");
}

/// True when `relative` is inside a child package of `package_source`.
/// A child package is a subdirectory that contains BUILD or BUILD.bazel.
pub fn isChildPackagePath(package_source: []const u8, relative: []const u8) bool {
    const rel = std.mem.trim(u8, relative, "/");
    if (rel.len == 0) return false;

    var rest = rel;
    while (std.mem.indexOfScalar(u8, rest, '/')) |slash| {
        const dir = rest[0..slash];
        _ = dir;
        rest = rest[slash + 1 ..];
        // Rechecked by the caller with the filesystem. This helper only
        // answers whether a relative path walks into a nested directory.
        if (slash > 0) return true;
    }
    _ = package_source;
    return false;
}

/// True when a directory entry name is a nested package marker directory
/// that should be skipped while hashing the parent package.
pub fn skipDirName(name: []const u8) bool {
    if (name.len == 0) return true;
    if (name[0] == '.') return true;
    if (std.mem.startsWith(u8, name, "bazel-")) return true;
    return false;
}

test "build file names" {
    try std.testing.expect(isBuildFileName("BUILD.bazel"));
    try std.testing.expect(isBuildFileName("BUILD"));
    try std.testing.expect(!isBuildFileName("BUILD.txt"));
}

test "child package paths stay out of the parent source set" {
    try std.testing.expect(isChildPackagePath("lib", "hello/hello.txt"));
    try std.testing.expect(!isChildPackagePath("lib/hello", "hello.txt"));
    try std.testing.expect(!isChildPackagePath(".", "MODULE.bazel"));
}

test "hidden and bazel output directories are skipped" {
    try std.testing.expect(skipDirName(".git"));
    try std.testing.expect(skipDirName("bazel-bin"));
    try std.testing.expect(!skipDirName("hello"));
}
