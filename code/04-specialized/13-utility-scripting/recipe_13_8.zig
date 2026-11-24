const std = @import("std");
const testing = std.testing;

// ANCHOR: find_by_name
/// Find files by exact name match using iterative Walker
/// This prevents file descriptor exhaustion in deeply nested directories
fn findFilesByName(
    io: std.Io,
    allocator: std.mem.Allocator,
    dir_path: []const u8,
    target_name: []const u8,
) ![][]const u8 {
    var results = std.ArrayList([]const u8).empty;
    errdefer {
        for (results.items) |item| allocator.free(item);
        results.deinit(allocator);
    }

    var dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true });
    defer dir.close(io);

    var walker = try dir.walk(allocator);
    defer walker.deinit();

    while (try walker.next(io)) |entry| {
        const basename = std.fs.path.basename(entry.path);
        if (std.mem.eql(u8, basename, target_name)) {
            const full_path = try std.fs.path.join(allocator, &.{ dir_path, entry.path });
            try results.append(allocator, full_path);
        }
    }

    return results.toOwnedSlice(allocator);
}

test "find files by name" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_find";
    std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    // Create test structure
    try std.Io.Dir.cwd().createDirPath(io, ".zig-cache/test_find/a");
    try std.Io.Dir.cwd().createDirPath(io, ".zig-cache/test_find/b");

    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_find/target.txt", .{});
        file.close(io);
    }
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_find/a/target.txt", .{});
        file.close(io);
    }

    const results = try findFilesByName(io, testing.allocator, test_dir, "target.txt");
    defer {
        for (results) |path| testing.allocator.free(path);
        testing.allocator.free(results);
    }

    try testing.expectEqual(2, results.len);
}
// ANCHOR_END: find_by_name

// ANCHOR: find_by_pattern
/// Find files matching a pattern (simple glob-like)
fn findFilesByPattern(
    io: std.Io,
    allocator: std.mem.Allocator,
    dir_path: []const u8,
    pattern: []const u8,
) ![][]const u8 {
    var results = std.ArrayList([]const u8).empty;
    errdefer {
        for (results.items) |item| allocator.free(item);
        results.deinit(allocator);
    }

    var dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true });
    defer dir.close(io);

    var walker = try dir.walk(allocator);
    defer walker.deinit();

    while (try walker.next(io)) |entry| {
        const basename = std.fs.path.basename(entry.path);
        if (matchesPattern(basename, pattern)) {
            const full_path = try std.fs.path.join(allocator, &.{ dir_path, entry.path });
            try results.append(allocator, full_path);
        }
    }

    return results.toOwnedSlice(allocator);
}

fn matchesPattern(name: []const u8, pattern: []const u8) bool {
    // Simple pattern matching: * matches anything
    if (std.mem.indexOf(u8, pattern, "*")) |star_pos| {
        const prefix = pattern[0..star_pos];
        const suffix = pattern[star_pos + 1 ..];

        if (!std.mem.startsWith(u8, name, prefix)) return false;
        if (!std.mem.endsWith(u8, name, suffix)) return false;

        return true;
    }

    return std.mem.eql(u8, name, pattern);
}

test "pattern matching" {
    try testing.expect(matchesPattern("test.txt", "*.txt"));
    try testing.expect(matchesPattern("file.log", "*.log"));
    try testing.expect(matchesPattern("README.md", "README.*"));
    try testing.expect(!matchesPattern("test.txt", "*.log"));
}

test "find files by pattern" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_pattern";
    std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    try std.Io.Dir.cwd().createDirPath(io, test_dir);
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_pattern/file1.txt", .{});
        file.close(io);
    }
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_pattern/file2.log", .{});
        file.close(io);
    }

    const results = try findFilesByPattern(io, testing.allocator, test_dir, "*.txt");
    defer {
        for (results) |path| testing.allocator.free(path);
        testing.allocator.free(results);
    }

    try testing.expectEqual(1, results.len);
}
// ANCHOR_END: find_by_pattern

// ANCHOR: find_by_extension
/// Find files by extension
fn findFilesByExtension(
    io: std.Io,
    allocator: std.mem.Allocator,
    dir_path: []const u8,
    extension: []const u8,
) ![][]const u8 {
    var results = std.ArrayList([]const u8).empty;
    errdefer {
        for (results.items) |item| allocator.free(item);
        results.deinit(allocator);
    }

    var dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true });
    defer dir.close(io);

    var walker = try dir.walk(allocator);
    defer walker.deinit();

    while (try walker.next(io)) |entry| {
        if (entry.kind == .file) {
            const basename = std.fs.path.basename(entry.path);
            if (std.mem.endsWith(u8, basename, extension)) {
                const full_path = try std.fs.path.join(allocator, &.{ dir_path, entry.path });
                try results.append(allocator, full_path);
            }
        }
    }

    return results.toOwnedSlice(allocator);
}

test "find files by extension" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_ext";
    std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    try std.Io.Dir.cwd().createDirPath(io, test_dir);
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_ext/file.zig", .{});
        file.close(io);
    }
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_ext/other.txt", .{});
        file.close(io);
    }

    const results = try findFilesByExtension(io, testing.allocator, test_dir, ".zig");
    defer {
        for (results) |path| testing.allocator.free(path);
        testing.allocator.free(results);
    }

    try testing.expectEqual(1, results.len);
}
// ANCHOR_END: find_by_extension

// ANCHOR: find_by_size
/// Find files larger than a given size
fn findFilesLargerThan(
    io: std.Io,
    allocator: std.mem.Allocator,
    dir_path: []const u8,
    min_size: u64,
) ![][]const u8 {
    var results = std.ArrayList([]const u8).empty;
    errdefer {
        for (results.items) |item| allocator.free(item);
        results.deinit(allocator);
    }

    var dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true });
    defer dir.close(io);

    var walker = try dir.walk(allocator);
    defer walker.deinit();

    while (try walker.next(io)) |entry| {
        if (entry.kind == .file) {
            const entry_path = try std.fs.path.join(allocator, &.{ dir_path, entry.path });
            defer allocator.free(entry_path);

            const file = try std.Io.Dir.cwd().openFile(io, entry_path, .{});
            defer file.close(io);

            const stat = try file.stat(io);
            if (stat.size >= min_size) {
                const full_path = try std.fs.path.join(allocator, &.{ dir_path, entry.path });
                try results.append(allocator, full_path);
            }
        }
    }

    return results.toOwnedSlice(allocator);
}

test "find files by size" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_size";
    std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    try std.Io.Dir.cwd().createDirPath(io, test_dir);
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_size/small.txt", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "tiny");
    }
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_size/large.txt", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, &repeat(u8, "A", 1000));
    }

    const results = try findFilesLargerThan(io, testing.allocator, test_dir, 100);
    defer {
        for (results) |path| testing.allocator.free(path);
        testing.allocator.free(results);
    }

    try testing.expectEqual(1, results.len);
}
// ANCHOR_END: find_by_size

// ANCHOR: find_predicate
/// Find files matching a custom predicate
fn findFilesMatching(
    io: std.Io,
    allocator: std.mem.Allocator,
    dir_path: []const u8,
    predicate: *const fn (entry: std.Io.Dir.Entry) bool,
) ![][]const u8 {
    var results = std.ArrayList([]const u8).empty;
    errdefer {
        for (results.items) |item| allocator.free(item);
        results.deinit(allocator);
    }

    var dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true });
    defer dir.close(io);

    var walker = try dir.walk(allocator);
    defer walker.deinit();

    while (try walker.next(io)) |entry| {
        // Convert Walker.Entry to Dir.Entry for predicate
        const dir_entry = std.Io.Dir.Entry{
            .name = std.fs.path.basename(entry.path),
            .inode = (try entry.dir.statFile(io, entry.basename, .{})).inode,
            .kind = entry.kind,
        };

        if (predicate(dir_entry)) {
            const full_path = try std.fs.path.join(allocator, &.{ dir_path, entry.path });
            try results.append(allocator, full_path);
        }
    }

    return results.toOwnedSlice(allocator);
}

fn isZigFile(entry: std.Io.Dir.Entry) bool {
    return entry.kind == .file and std.mem.endsWith(u8, entry.name, ".zig");
}

test "find files with predicate" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_predicate";
    std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    try std.Io.Dir.cwd().createDirPath(io, test_dir);
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_predicate/main.zig", .{});
        file.close(io);
    }
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_predicate/readme.txt", .{});
        file.close(io);
    }

    const results = try findFilesMatching(io, testing.allocator, test_dir, &isZigFile);
    defer {
        for (results) |path| testing.allocator.free(path);
        testing.allocator.free(results);
    }

    try testing.expectEqual(1, results.len);
}
// ANCHOR_END: find_predicate

// ANCHOR: find_empty_files
/// Find empty files
fn findEmptyFiles(io: std.Io, allocator: std.mem.Allocator, dir_path: []const u8) ![][]const u8 {
    var results = std.ArrayList([]const u8).empty;
    errdefer {
        for (results.items) |item| allocator.free(item);
        results.deinit(allocator);
    }

    var dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true });
    defer dir.close(io);

    var walker = try dir.walk(allocator);
    defer walker.deinit();

    while (try walker.next(io)) |entry| {
        if (entry.kind == .file) {
            const entry_path = try std.fs.path.join(allocator, &.{ dir_path, entry.path });
            defer allocator.free(entry_path);

            const file = try std.Io.Dir.cwd().openFile(io, entry_path, .{});
            defer file.close(io);

            const stat = try file.stat(io);
            if (stat.size == 0) {
                const full_path = try std.fs.path.join(allocator, &.{ dir_path, entry.path });
                try results.append(allocator, full_path);
            }
        }
    }

    return results.toOwnedSlice(allocator);
}

test "find empty files" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_empty";
    std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    try std.Io.Dir.cwd().createDirPath(io, test_dir);
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_empty/empty.txt", .{});
        file.close(io);
    }
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_empty/full.txt", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "content");
    }

    const results = try findEmptyFiles(io, testing.allocator, test_dir);
    defer {
        for (results) |path| testing.allocator.free(path);
        testing.allocator.free(results);
    }

    try testing.expectEqual(1, results.len);
}
// ANCHOR_END: find_empty_files

// Construct a repeated array at compile time.
fn repeat(comptime T: type, comptime pattern: []const T, comptime count: usize) [pattern.len * count]T {
    var result: [pattern.len * count]T = undefined;
    for (0..count) |i| @memcpy(result[i * pattern.len ..][0..pattern.len], pattern);
    return result;
}
