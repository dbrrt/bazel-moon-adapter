const std = @import("std");
const pdk = @import("extism-pdk");
const Plugin = pdk.Plugin;
const labels = @import("labels.zig");
const packages = @import("packages.zig");
const host = @import("host.zig");

const allocator = std.heap.wasm_allocator;
const plugin_version = "0.1.0";

var threaded: std.Io.Threaded = .init_single_threaded;

fn io() std.Io {
    return threaded.io();
}

const MoonContext = struct {
    working_dir: []const u8 = "",
    workspace_root: []const u8 = "/workspace",
};

const RegisterInput = struct {
    id: []const u8 = "bazel",
    toolchain_config: std.json.Value = .null,
};

const ParseVersionInput = struct {
    content: []const u8 = "",
    file: []const u8 = "",
    path: std.json.Value = .null,
};

fn pathSlice(value: std.json.Value) []const u8 {
    return switch (value) {
        .string => |s| s,
        .object => |obj| if (obj.get("path")) |p| switch (p) {
            .string => |s| s,
            else => "",
        } else "",
        else => "",
    };
}

const GraphInput = struct {
    context: MoonContext = .{},
    project_sources: std.json.Value = .null,
    projectSources: std.json.Value = .null,
    toolchain_config: std.json.Value = .null,
    toolchainConfig: std.json.Value = .null,
};

const HashInput = struct {
    context: MoonContext = .{},
    project: ProjectFragment = .{},
    task: TaskFragment = .{},
    toolchain_config: std.json.Value = .null,
};

const ProjectFragment = struct {
    id: []const u8 = "",
    source: []const u8 = "",
};

const TaskFragment = struct {
    id: []const u8 = "",
};

const LocateRootInput = struct {
    context: MoonContext = .{},
    starting_dir: std.json.Value = .null,
    toolchain_config: std.json.Value = .null,
};

const ExtendTaskInput = struct {
    command: []const u8 = "",
};

fn fail(plugin: Plugin, err: anyerror) i32 {
    plugin.setError(@errorName(err));
    return 1;
}

fn failMsg(plugin: Plugin, msg: []const u8) i32 {
    plugin.setError(msg);
    return 1;
}

fn outputJson(plugin: Plugin, value: anytype) !void {
    const bytes = try std.json.Stringify.valueAlloc(allocator, value, .{});
    defer allocator.free(bytes);
    plugin.output(bytes);
}

fn inferTasksEnabled(config: std.json.Value) bool {
    if (config != .object) return true;
    if (config.object.get("inferTasks")) |v| {
        if (v == .bool) return v.bool;
    }
    if (config.object.get("infer_tasks")) |v| {
        if (v == .bool) return v.bool;
    }
    return true;
}

fn graphConfig(input: GraphInput) std.json.Value {
    if (input.toolchain_config != .null) return input.toolchain_config;
    return input.toolchainConfig;
}

fn configVersion(config: std.json.Value) ?[]const u8 {
    if (config != .object) return null;
    if (config.object.get("version")) |v| {
        if (v == .string) return v.string;
    }
    return null;
}

fn joinPath(a: []const u8, b: []const u8) ![]u8 {
    if (b.len == 0 or std.mem.eql(u8, b, ".")) return allocator.dupe(u8, a);
    if (std.mem.endsWith(u8, a, "/")) {
        return std.fmt.allocPrint(allocator, "{s}{s}", .{ a, b });
    }
    return std.fmt.allocPrint(allocator, "{s}/{s}", .{ a, b });
}

fn guestPath(path: []const u8) []const u8 {
    if (std.mem.eql(u8, path, "/workspace")) return ".";
    if (std.mem.startsWith(u8, path, "/workspace/")) return path["/workspace/".len..];
    return path;
}

fn fileExists(path: []const u8) bool {
    const rel = guestPath(path);
    const file = std.Io.Dir.cwd().openFile(io(), rel, .{}) catch return false;
    file.close(io());
    return true;
}

fn hasBuildFile(dir_path: []const u8) bool {
    const bazel = joinPath(dir_path, "BUILD.bazel") catch return false;
    defer allocator.free(bazel);
    if (fileExists(bazel)) return true;
    const build = joinPath(dir_path, "BUILD") catch return false;
    defer allocator.free(build);
    return fileExists(build);
}

fn readFile(path: []const u8) ![]u8 {
    const file = try std.Io.Dir.cwd().openFile(io(), guestPath(path), .{});
    defer file.close(io());
    var buf: [4096]u8 = undefined;
    var reader = file.reader(io(), &buf);
    return reader.interface.allocRemaining(allocator, .limited(8 * 1024 * 1024));
}

fn pluginFailQuery(stderr: []const u8) void {
    const plugin = Plugin.init(allocator);
    plugin.setError(stderr);
}

fn bazelQuery(workspace_root: []const u8, query: []const u8) ![]u8 {
    var parsed = try host.execCapture(allocator, "bazel", &.{
        "query",
        "--noshow_progress",
        query,
    }, workspace_root);
    defer parsed.deinit();
    if (parsed.value.exit_code != 0) {
        const msg = try std.fmt.allocPrint(
            allocator,
            "bazel query exit {d}: {s} {s}",
            .{ parsed.value.exit_code, parsed.value.stderr, parsed.value.stdout },
        );
        pluginFailQuery(msg);
        return error.BazelQueryFailed;
    }
    return allocator.dupe(u8, parsed.value.stdout);
}

fn packageHasTests(workspace_root: []const u8, source: []const u8) !bool {
    const target = try labels.allTarget(allocator, source);
    defer allocator.free(target);
    const query = try std.fmt.allocPrint(allocator, "kind(.*_test, {s})", .{target});
    defer allocator.free(query);
    const out = try bazelQuery(workspace_root, query);
    defer allocator.free(out);
    const trimmed = std.mem.trim(u8, out, " \t\r\n");
    return trimmed.len > 0;
}

const SourceMap = struct {
    ids: std.ArrayList([]const u8) = .empty,
    sources: std.ArrayList([]const u8) = .empty,

    fn deinit(self: *SourceMap) void {
        self.ids.deinit(allocator);
        self.sources.deinit(allocator);
    }

    fn idForPackage(self: *const SourceMap, pkg: []const u8) ?[]const u8 {
        for (self.sources.items, 0..) |source, i| {
            if (std.mem.eql(u8, labels.packagePath(source), pkg)) return self.ids.items[i];
        }
        return null;
    }
};

fn collectSources(input: GraphInput) !SourceMap {
    var map: SourceMap = .{};
    const sources = if (input.project_sources == .object)
        input.project_sources
    else
        input.projectSources;
    if (sources != .object) return map;
    var it = sources.object.iterator();
    while (it.next()) |entry| {
        if (entry.value_ptr.* != .string) continue;
        try map.ids.append(allocator, entry.key_ptr.*);
        try map.sources.append(allocator, entry.value_ptr.string);
    }
    return map;
}

fn projectRoot(context: MoonContext, source: []const u8) ![]u8 {
    return joinPath(context.workspace_root, labels.packagePath(source));
}

export fn register_toolchain() i32 {
    const plugin = Plugin.init(allocator);
    const output =
        \\{"name":"Bazel","description":"Runs Bazel packages as moon projects.","plugin_version":"0.1.0","config_file_globs":["BUILD","BUILD.bazel",".bazelrc",".bazelversion"],"exe_names":["bazel","bazelisk"],"lock_file_names":["MODULE.bazel.lock"],"manifest_file_names":["MODULE.bazel","WORKSPACE","WORKSPACE.bazel"]}
    ;
    plugin.output(output);
    _ = plugin_version;
    return 0;
}

export fn parse_version_file() i32 {
    const plugin = Plugin.init(allocator);
    const input = plugin.getJson(ParseVersionInput) catch |err| return fail(plugin, err);
    const version = std.mem.trim(u8, input.content, " \t\r\n");
    if (version.len == 0) {
        plugin.output("{\"version\":null,\"stop\":false}");
        return 0;
    }
    var payload: std.ArrayList(u8) = .empty;
    defer payload.deinit(allocator);
    payload.appendSlice(allocator, "{\"version\":") catch |err| return fail(plugin, err);
    appendQuoted(&payload, version) catch |err| return fail(plugin, err);
    payload.appendSlice(allocator, ",\"stop\":true}") catch |err| return fail(plugin, err);
    plugin.output(payload.items);
    return 0;
}

fn appendQuoted(list: *std.ArrayList(u8), value: []const u8) !void {
    try list.append(allocator, '"');
    try list.appendSlice(allocator, value);
    try list.append(allocator, '"');
}

export fn extend_project_graph() i32 {
    const plugin = Plugin.init(allocator);
    extendGraph(plugin) catch |err| {
        if (err == error.BazelQueryFailed) return 1;
        return fail(plugin, err);
    };
    return 0;
}

fn extendGraph(plugin: Plugin) !void {
    const raw = try plugin.getInput();
    defer allocator.free(raw);
    var parsed = try std.json.parseFromSlice(GraphInput, allocator, raw, .{
        .allocate = .alloc_always,
        .ignore_unknown_fields = true,
    });
    defer parsed.deinit();
    const input = parsed.value;

    var sources = try collectSources(input);
    defer sources.deinit();

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);
    try out.appendSlice(allocator, "{\"extended_projects\":{");

    var first_project = true;
    const infer = inferTasksEnabled(graphConfig(input));

    for (sources.ids.items, sources.sources.items) |id, source| {
        // Moon already discovered this project from BUILD / BUILD.bazel.

        if (!first_project) try out.append(allocator, ',');
        first_project = false;

        try out.append(allocator, '"');
        try out.appendSlice(allocator, id);
        try out.appendSlice(allocator, "\":{\"dependencies\":[");

        const target = try labels.allTarget(allocator, source);
        defer allocator.free(target);
        const dep_query = try std.fmt.allocPrint(allocator, "deps({s})", .{target});
        defer allocator.free(dep_query);
        const dep_out = bazelQuery(input.context.workspace_root, dep_query) catch |err| {
            return err;
        };
        defer allocator.free(dep_out);

        var seen = std.StringHashMap(void).init(allocator);
        defer seen.deinit();
        var first_dep = true;
        var lines = std.mem.splitScalar(u8, dep_out, '\n');
        while (lines.next()) |line| {
            const pkg = labels.packageFromLabel(line) orelse continue;
            if (std.mem.eql(u8, pkg, labels.packagePath(source))) continue;
            const dep_id = sources.idForPackage(pkg) orelse continue;
            if (seen.contains(dep_id)) continue;
            try seen.put(dep_id, {});
            if (!first_dep) try out.append(allocator, ',');
            first_dep = false;
            try out.appendSlice(allocator, "{\"id\":\"");
            try out.appendSlice(allocator, dep_id);
            try out.appendSlice(allocator, "\",\"scope\":\"production\",\"via\":\"bazel ");
            try out.appendSlice(allocator, target);
            try out.appendSlice(allocator, "\"}");
        }

        try out.appendSlice(allocator, "],\"tasks\":{");
        if (infer) {
            try out.appendSlice(allocator, "\"build\":{\"command\":[\"bazel\",\"build\",\"");
            try out.appendSlice(allocator, target);
            try out.appendSlice(allocator, "\"],\"inputs\":[\"**/*\"],\"options\":{\"outputStyle\":\"stream\"}}");

            if (try packageHasTests(input.context.workspace_root, source)) {
                try out.appendSlice(allocator, ",\"test\":{\"command\":[\"bazel\",\"test\",\"");
                try out.appendSlice(allocator, target);
                try out.appendSlice(allocator, "\"],\"inputs\":[\"**/*\"],\"options\":{\"outputStyle\":\"stream\"}}");
            }
        }
        try out.appendSlice(allocator, "}}");
    }

    try out.appendSlice(allocator, "},\"input_files\":[]}");
    plugin.output(out.items);
}

export fn hash_task_contents() i32 {
    const plugin = Plugin.init(allocator);
    hashTask(plugin) catch |err| return fail(plugin, err);
    return 0;
}

fn hashTask(plugin: Plugin) !void {
    const raw = try plugin.getInput();
    defer allocator.free(raw);
    var parsed = try std.json.parseFromSlice(HashInput, allocator, raw, .{
        .allocate = .alloc_always,
        .ignore_unknown_fields = true,
    });
    defer parsed.deinit();
    const input = parsed.value;

    var contents: std.ArrayList(u8) = .empty;
    defer contents.deinit(allocator);
    try contents.appendSlice(allocator, "{\"contents\":[");

    var first = true;
    const root = try projectRoot(input.context, input.project.source);
    defer allocator.free(root);

    try appendPackageHashes(&contents, &first, root, input.project.source);

    const workspace_files = [_][]const u8{
        "MODULE.bazel",
        "MODULE.bazel.lock",
        "WORKSPACE",
        "WORKSPACE.bazel",
        ".bazelrc",
        ".bazelversion",
    };
    for (workspace_files) |name| {
        const path = try joinPath(input.context.workspace_root, name);
        defer allocator.free(path);
        if (!fileExists(path)) continue;
        const bytes = try readFile(path);
        defer allocator.free(bytes);
        try appendContent(&contents, &first, name, bytes);
    }

    if (configVersion(input.toolchain_config)) |version| {
        try appendContent(&contents, &first, "bazel-version", version);
    }

    try contents.appendSlice(allocator, "]}");
    plugin.output(contents.items);
}

fn appendContent(list: *std.ArrayList(u8), first: *bool, name: []const u8, bytes: []const u8) !void {
    if (!first.*) try list.append(allocator, ',');
    first.* = false;
    try list.appendSlice(allocator, "{\"path\":");
    try appendJsonString(list, name);
    try list.appendSlice(allocator, ",\"body\":");
    try appendJsonString(list, bytes);
    try list.append(allocator, '}');
}

fn appendJsonString(list: *std.ArrayList(u8), value: []const u8) !void {
    try list.append(allocator, '"');
    for (value) |c| {
        switch (c) {
            '"' => try list.appendSlice(allocator, "\\\""),
            '\\' => try list.appendSlice(allocator, "\\\\"),
            '\n' => try list.appendSlice(allocator, "\\n"),
            '\r' => try list.appendSlice(allocator, "\\r"),
            '\t' => try list.appendSlice(allocator, "\\t"),
            else => {
                if (c < 0x20) {
                    var buf: [6]u8 = undefined;
                    const hex = try std.fmt.bufPrint(&buf, "\\u{x:0>4}", .{c});
                    try list.appendSlice(allocator, hex);
                } else {
                    try list.append(allocator, c);
                }
            },
        }
    }
    try list.append(allocator, '"');
}

fn appendPackageHashes(
    list: *std.ArrayList(u8),
    first: *bool,
    dir_path: []const u8,
    package_source: []const u8,
) !void {
    var dir = std.Io.Dir.cwd().openDir(io(), guestPath(dir_path), .{ .iterate = true }) catch return;
    defer dir.close(io());
    var walker = dir.iterate();
    while (try walker.next(io())) |entry| {
        if (packages.skipDirName(entry.name)) continue;
        const child = try joinPath(dir_path, entry.name);
        defer allocator.free(child);
        switch (entry.kind) {
            .directory => {
                if (hasBuildFile(child)) continue;
                try appendPackageHashes(list, first, child, package_source);
            },
            .file => {
                const bytes = try readFile(child);
                defer allocator.free(bytes);
                const rel = if (labels.packagePath(package_source).len == 0)
                    try allocator.dupe(u8, entry.name)
                else
                    try std.fmt.allocPrint(allocator, "{s}/{s}", .{ labels.packagePath(package_source), entry.name });
                defer allocator.free(rel);
                try appendContent(list, first, rel, bytes);
            },
            else => {},
        }
    }
}

export fn extend_task_command() i32 {
    const plugin = Plugin.init(allocator);
    plugin.output("{}");
    return 0;
}

export fn locate_dependencies_root() i32 {
    const plugin = Plugin.init(allocator);
    locateRoot(plugin) catch |err| return fail(plugin, err);
    return 0;
}

fn locateRoot(plugin: Plugin) !void {
    const raw = try plugin.getInput();
    defer allocator.free(raw);
    var parsed = try std.json.parseFromSlice(LocateRootInput, allocator, raw, .{
        .allocate = .alloc_always,
        .ignore_unknown_fields = true,
    });
    defer parsed.deinit();

    var current = try allocator.dupe(u8, guestPath(pathSlice(parsed.value.starting_dir)));
    defer allocator.free(current);

    while (true) {
        const module = try joinPath(current, "MODULE.bazel");
        defer allocator.free(module);
        const workspace = try joinPath(current, "WORKSPACE");
        defer allocator.free(workspace);
        const workspace_bazel = try joinPath(current, "WORKSPACE.bazel");
        defer allocator.free(workspace_bazel);
        if (fileExists(module) or fileExists(workspace) or fileExists(workspace_bazel)) {
            var out: std.ArrayList(u8) = .empty;
            defer out.deinit(allocator);
            try out.appendSlice(allocator, "{\"root\":");
            try appendJsonString(&out, current);
            try out.append(allocator, '}');
            plugin.output(out.items);
            return;
        }
        if (std.mem.eql(u8, current, parsed.value.context.workspace_root) or
            std.mem.eql(u8, current, "/") or
            current.len == 0)
        {
            plugin.output("{}");
            return;
        }
        const parent = std.Io.Dir.path.dirname(current) orelse {
            plugin.output("{}");
            return;
        };
        const next = try allocator.dupe(u8, parent);
        allocator.free(current);
        current = next;
    }
}

export fn detect_version_files() i32 {
    const plugin = Plugin.init(allocator);
    plugin.output("{\"files\":[\".bazelversion\"]}");
    return 0;
}
