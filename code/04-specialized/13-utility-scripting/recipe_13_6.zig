const std = @import("std");
const testing = std.testing;

// ANCHOR: copy_file
/// Copy a file from source to destination
fn copyFile(io: std.Io, src_path: []const u8, dest_path: []const u8) !void {
    const src_file = try std.Io.Dir.cwd().openFile(io, src_path, .{});
    defer src_file.close(io);

    const dest_file = try std.Io.Dir.cwd().createFile(io, dest_path, .{});
    defer dest_file.close(io);

    const stat_info = try src_file.stat(io);
    const permissions = stat_info.permissions;
    try dest_file.setPermissions(io, permissions);

    var buffer: [4096]u8 = undefined;
    while (true) {
        const bytes_read = src_file.readStreaming(io, &.{&buffer}) catch |err| switch (err) {
            error.EndOfStream => break,
            else => return err,
        };
        if (bytes_read == 0) break;
        try dest_file.writeStreamingAll(io, buffer[0..bytes_read]);
    }
}

test "copy file operation" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_copy";
    std.Io.Dir.cwd().createDir(io, test_dir, .default_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    const src = ".zig-cache/test_copy/source.txt";
    const dest = ".zig-cache/test_copy/dest.txt";

    // Create source file
    {
        const file = try std.Io.Dir.cwd().createFile(io, src, .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "test content");
    }

    // Copy it
    try copyFile(io, src, dest);

    // Verify
    const content = try std.Io.Dir.cwd().readFileAlloc(io, dest, testing.allocator, .limited(1024));
    defer testing.allocator.free(content);
    try testing.expectEqualStrings("test content", content);
}
// ANCHOR_END: copy_file

// ANCHOR: move_file
/// Move a file from source to destination
fn moveFile(io: std.Io, src_path: []const u8, dest_path: []const u8) !void {
    // Try rename first (fast if on same filesystem)
    std.Io.Dir.cwd().rename(src_path, .cwd(), dest_path, io) catch {
        // Fall back to copy + delete if rename fails
        try copyFile(io, src_path, dest_path);
        try std.Io.Dir.cwd().deleteFile(io, src_path);
    };
}

test "move file operation" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_move";
    std.Io.Dir.cwd().createDir(io, test_dir, .default_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    const src = ".zig-cache/test_move/source.txt";
    const dest = ".zig-cache/test_move/dest.txt";

    // Create source
    {
        const file = try std.Io.Dir.cwd().createFile(io, src, .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "move test");
    }

    // Move it
    try moveFile(io, src, dest);

    // Verify source is gone
    const src_exists = std.Io.Dir.cwd().access(io, src, .{}) catch |err| {
        try testing.expectEqual(error.FileNotFound, err);
        return;
    };
    _ = src_exists;
    try testing.expect(false); // Should not reach here
}
// ANCHOR_END: move_file

// ANCHOR: copy_directory
/// Copy a directory recursively
fn copyDirectory(io: std.Io, allocator: std.mem.Allocator, src_path: []const u8, dest_path: []const u8) !void {
    // Create destination directory
    try std.Io.Dir.cwd().createDirPath(io, dest_path);

    var src_dir = try std.Io.Dir.cwd().openDir(io, src_path, .{ .iterate = true });
    defer src_dir.close(io);

    var iter = src_dir.iterate();
    while (try iter.next(io)) |entry| {
        const src_sub = try std.fs.path.join(allocator, &.{ src_path, entry.name });
        defer allocator.free(src_sub);

        const dest_sub = try std.fs.path.join(allocator, &.{ dest_path, entry.name });
        defer allocator.free(dest_sub);

        switch (entry.kind) {
            .file => try copyFile(io, src_sub, dest_sub),
            .directory => try copyDirectory(io, allocator, src_sub, dest_sub),
            else => {}, // Skip symlinks, etc.
        }
    }
}

test "copy directory recursively" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_copy_dir";
    std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    // Create source structure
    try std.Io.Dir.cwd().createDirPath(io, ".zig-cache/test_copy_dir/src/sub");
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_copy_dir/src/file1.txt", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "content1");
    }
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_copy_dir/src/sub/file2.txt", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "content2");
    }

    // Copy directory
    try copyDirectory(io, testing.allocator, ".zig-cache/test_copy_dir/src", ".zig-cache/test_copy_dir/dest");

    // Verify
    const content = try std.Io.Dir.cwd().readFileAlloc(io, ".zig-cache/test_copy_dir/dest/sub/file2.txt", testing.allocator, .limited(1024));
    defer testing.allocator.free(content);
    try testing.expectEqualStrings("content2", content);
}
// ANCHOR_END: copy_directory

// ANCHOR: move_directory
/// Move a directory
fn moveDirectory(io: std.Io, allocator: std.mem.Allocator, src_path: []const u8, dest_path: []const u8) !void {
    std.Io.Dir.cwd().rename(src_path, .cwd(), dest_path, io) catch {
        try copyDirectory(io, allocator, src_path, dest_path);
        try std.Io.Dir.cwd().deleteTree(io, src_path);
    };
}

test "move directory" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_move_dir";
    std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    // Create source
    try std.Io.Dir.cwd().createDirPath(io, ".zig-cache/test_move_dir/src");
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_move_dir/src/file.txt", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "test");
    }

    // Move
    try moveDirectory(io, testing.allocator, ".zig-cache/test_move_dir/src", ".zig-cache/test_move_dir/dest");

    // Verify
    const stat = std.Io.Dir.cwd().statFile(io, ".zig-cache/test_move_dir/dest/file.txt", .{}) catch |err| {
        try testing.expect(false);
        return err;
    };
    try testing.expect(stat.kind == .file);
}
// ANCHOR_END: move_directory

// ANCHOR: copy_with_progress
/// Copy with progress callback
pub const CopyProgress = struct {
    bytes_copied: usize = 0,
    total_bytes: usize,
    callback: ?*const fn (current: usize, total: usize) void = null,
};

fn copyFileWithProgress(
    io: std.Io,
    src_path: []const u8,
    dest_path: []const u8,
    progress: *CopyProgress,
) !void {
    const src_file = try std.Io.Dir.cwd().openFile(io, src_path, .{});
    defer src_file.close(io);

    const dest_file = try std.Io.Dir.cwd().createFile(io, dest_path, .{});
    defer dest_file.close(io);

    const stat_info = try src_file.stat(io);
    progress.total_bytes = stat_info.size;

    var buffer: [4096]u8 = undefined;
    while (true) {
        const bytes_read = src_file.readStreaming(io, &.{&buffer}) catch |err| switch (err) {
            error.EndOfStream => break,
            else => return err,
        };
        if (bytes_read == 0) break;

        try dest_file.writeStreamingAll(io, buffer[0..bytes_read]);
        progress.bytes_copied += bytes_read;

        if (progress.callback) |cb| {
            cb(progress.bytes_copied, progress.total_bytes);
        }
    }
}

fn progressCallback(current: usize, total: usize) void {
    const percent = if (total > 0) (current * 100) / total else 0;
    std.debug.print("\rProgress: {}%", .{percent});
}

test "copy with progress tracking" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_progress";
    std.Io.Dir.cwd().createDir(io, test_dir, .default_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    const src = ".zig-cache/test_progress/source.txt";
    const dest = ".zig-cache/test_progress/dest.txt";

    // Create source
    {
        const file = try std.Io.Dir.cwd().createFile(io, src, .{});
        defer file.close(io);
        try file.writeStreamingAll(io, &repeat(u8, "A", 1000));
    }

    var progress = CopyProgress{ .total_bytes = 0 };
    try copyFileWithProgress(io, src, dest, &progress);

    try testing.expectEqual(1000, progress.bytes_copied);
    _ = progressCallback;
}
// ANCHOR_END: copy_with_progress

// ANCHOR: safe_overwrite
/// Copy with safe overwrite (atomic replacement)
fn copyFileSafe(io: std.Io, src_path: []const u8, dest_path: []const u8, allocator: std.mem.Allocator) !void {
    // Create temporary file
    const temp_path = try std.fmt.allocPrint(allocator, "{s}.tmp", .{dest_path});
    defer allocator.free(temp_path);

    // Copy to temporary location
    try copyFile(io, src_path, temp_path);

    // Atomic rename
    try std.Io.Dir.cwd().rename(temp_path, .cwd(), dest_path, io);
}

test "safe copy with atomic rename" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_safe";
    std.Io.Dir.cwd().createDir(io, test_dir, .default_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    const src = ".zig-cache/test_safe/source.txt";
    const dest = ".zig-cache/test_safe/dest.txt";

    // Create source
    {
        const file = try std.Io.Dir.cwd().createFile(io, src, .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "safe copy");
    }

    try copyFileSafe(io, src, dest, testing.allocator);

    // Verify
    const content = try std.Io.Dir.cwd().readFileAlloc(io, dest, testing.allocator, .limited(1024));
    defer testing.allocator.free(content);
    try testing.expectEqualStrings("safe copy", content);
}
// ANCHOR_END: safe_overwrite

// ANCHOR: copy_preserve_metadata
/// Copy file preserving all metadata
fn copyFilePreserveAll(io: std.Io, src_path: []const u8, dest_path: []const u8) !void {
    const src_file = try std.Io.Dir.cwd().openFile(io, src_path, .{});
    defer src_file.close(io);

    const dest_file = try std.Io.Dir.cwd().createFile(io, dest_path, .{});
    defer dest_file.close(io);

    // Preserve permissions
    const stat_info = try src_file.stat(io);
    const permissions = stat_info.permissions;
    try dest_file.setPermissions(io, permissions);

    // Copy content
    var buffer: [4096]u8 = undefined;
    while (true) {
        const bytes_read = src_file.readStreaming(io, &.{&buffer}) catch |err| switch (err) {
            error.EndOfStream => break,
            else => return err,
        };
        if (bytes_read == 0) break;
        try dest_file.writeStreamingAll(io, buffer[0..bytes_read]);
    }

    // Note: Preserving timestamps requires platform-specific code
}

test "copy preserving metadata" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_metadata";
    std.Io.Dir.cwd().createDir(io, test_dir, .default_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    const src = ".zig-cache/test_metadata/source.txt";
    const dest = ".zig-cache/test_metadata/dest.txt";

    // Create source
    {
        const file = try std.Io.Dir.cwd().createFile(io, src, .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "metadata test");
    }

    try copyFilePreserveAll(io, src, dest);

    // Verify content
    const content = try std.Io.Dir.cwd().readFileAlloc(io, dest, testing.allocator, .limited(1024));
    defer testing.allocator.free(content);
    try testing.expectEqualStrings("metadata test", content);
}
// ANCHOR_END: copy_preserve_metadata

// ANCHOR: batch_operations
/// Batch copy operations
pub const FileCopyOp = struct {
    src: []const u8,
    dest: []const u8,
};

fn batchCopy(io: std.Io, allocator: std.mem.Allocator, operations: []const FileCopyOp) !void {
    for (operations) |op| {
        copyFile(io, op.src, op.dest) catch |err| {
            std.debug.print("Failed to copy {s} to {s}: {}\n", .{ op.src, op.dest, err });
            return err;
        };
    }
    _ = allocator;
}

test "batch copy operations" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_batch";
    std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};
    try std.Io.Dir.cwd().createDirPath(io, test_dir);

    // Create sources
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_batch/file1.txt", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "content1");
    }
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_batch/file2.txt", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "content2");
    }

    const ops = [_]FileCopyOp{
        .{ .src = ".zig-cache/test_batch/file1.txt", .dest = ".zig-cache/test_batch/copy1.txt" },
        .{ .src = ".zig-cache/test_batch/file2.txt", .dest = ".zig-cache/test_batch/copy2.txt" },
    };

    try batchCopy(io, testing.allocator, &ops);

    // Verify
    const content1 = try std.Io.Dir.cwd().readFileAlloc(io, ".zig-cache/test_batch/copy1.txt", testing.allocator, .limited(1024));
    defer testing.allocator.free(content1);
    try testing.expectEqualStrings("content1", content1);
}
// ANCHOR_END: batch_operations

// ANCHOR: filter_copy
/// Copy directory with file filter
fn copyDirectoryFiltered(
    io: std.Io,
    allocator: std.mem.Allocator,
    src_path: []const u8,
    dest_path: []const u8,
    filter: *const fn (name: []const u8) bool,
) !void {
    try std.Io.Dir.cwd().createDirPath(io, dest_path);

    var src_dir = try std.Io.Dir.cwd().openDir(io, src_path, .{ .iterate = true });
    defer src_dir.close(io);

    var iter = src_dir.iterate();
    while (try iter.next(io)) |entry| {
        if (!filter(entry.name)) continue;

        const src_sub = try std.fs.path.join(allocator, &.{ src_path, entry.name });
        defer allocator.free(src_sub);

        const dest_sub = try std.fs.path.join(allocator, &.{ dest_path, entry.name });
        defer allocator.free(dest_sub);

        switch (entry.kind) {
            .file => try copyFile(io, src_sub, dest_sub),
            .directory => try copyDirectoryFiltered(io, allocator, src_sub, dest_sub, filter),
            else => {},
        }
    }
}

fn isTextFile(name: []const u8) bool {
    return std.mem.endsWith(u8, name, ".txt") or std.mem.endsWith(u8, name, ".md");
}

test "filtered directory copy" {
    const io = std.testing.io;
    const test_dir = ".zig-cache/test_filter";
    std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};
    defer std.Io.Dir.cwd().deleteTree(io, test_dir) catch {};

    // Create source with mixed files
    try std.Io.Dir.cwd().createDirPath(io, ".zig-cache/test_filter/src");
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_filter/src/keep.txt", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "keep");
    }
    {
        const file = try std.Io.Dir.cwd().createFile(io, ".zig-cache/test_filter/src/skip.bin", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "skip");
    }

    try copyDirectoryFiltered(io, testing.allocator, ".zig-cache/test_filter/src", ".zig-cache/test_filter/dest", &isTextFile);

    // Verify only .txt file was copied
    const stat = std.Io.Dir.cwd().statFile(io, ".zig-cache/test_filter/dest/keep.txt", .{}) catch |err| {
        try testing.expect(false);
        return err;
    };
    try testing.expect(stat.kind == .file);

    // Binary file should not exist
    _ = std.Io.Dir.cwd().statFile(io, ".zig-cache/test_filter/dest/skip.bin", .{}) catch |err| {
        try testing.expectEqual(error.FileNotFound, err);
        return;
    };
    try testing.expect(false);
}
// ANCHOR_END: filter_copy

// Construct a repeated array at compile time.
fn repeat(comptime T: type, comptime pattern: []const T, comptime count: usize) [pattern.len * count]T {
    var result: [pattern.len * count]T = undefined;
    for (0..count) |i| @memcpy(result[i * pattern.len ..][0..pattern.len], pattern);
    return result;
}
