// Recipe 5.20: Using Directory Handles for Testable File Operations
// Target Zig Version: 0.17.1
//
// This recipe demonstrates Zig's directory-handle-based filesystem API,
// showing how to write testable file operations using Dir handles instead
// of absolute paths, and when to use openFileAbsolute.

const std = @import("std");
const testing = std.testing;

// ANCHOR: dir_vs_absolute
/// BAD: Function takes absolute path, hard to test
pub fn saveDataBad(io: std.Io, path: []const u8, data: []const u8) !void {
    const file = try std.Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);
    try file.writeStreamingAll(io, data);
}

/// GOOD: Function takes directory handle and relative path
pub fn saveDataGood(io: std.Io, dir: std.Io.Dir, filename: []const u8, data: []const u8) !void {
    const file = try dir.createFile(io, filename, .{});
    defer file.close(io);
    try file.writeStreamingAll(io, data);
}

/// When to use openFileAbsolute: user-provided absolute paths
pub fn loadConfig(io: std.Io, absolute_path: []const u8) ![]u8 {
    // Assert path is absolute for safety
    std.debug.assert(std.fs.path.isAbsolute(absolute_path));

    const file = try std.Io.Dir.openFileAbsolute(io, absolute_path, .{});
    defer file.close(io);

    const allocator = std.heap.page_allocator; // For example
    return try (read_bytes: {
        var raw_reader = file.readerStreaming(io, &.{});
        break :read_bytes raw_reader.interface.allocRemaining(allocator, .limited(1024 * 1024));
    });
}
// ANCHOR_END: dir_vs_absolute

// ANCHOR: testable_pattern
/// Processor that works with any directory
pub const FileProcessor = struct {
    directory: std.Io.Dir,

    pub fn init(dir: std.Io.Dir) FileProcessor {
        return .{ .directory = dir };
    }

    /// Process a file in the configured directory
    pub fn processFile(self: *FileProcessor, io: std.Io, filename: []const u8) !usize {
        const file = try self.directory.openFile(io, filename, .{});
        defer file.close(io);

        const stat = try file.stat(io);
        return stat.size;
    }

    /// Save processed results
    pub fn saveResults(self: *FileProcessor, io: std.Io, filename: []const u8, data: []const u8) !void {
        const file = try self.directory.createFile(io, filename, .{});
        defer file.close(io);
        try file.writeStreamingAll(io, data);
    }
};

/// Data manager with directory injection
pub const DataManager = struct {
    data_dir: std.Io.Dir,

    pub fn init(data_dir: std.Io.Dir) DataManager {
        return .{ .data_dir = data_dir };
    }

    pub fn saveItem(self: *DataManager, io: std.Io, id: u32, content: []const u8) !void {
        var buf: [64]u8 = undefined;
        const filename = try std.fmt.bufPrint(&buf, "item_{}.dat", .{id});

        const file = try self.data_dir.createFile(io, filename, .{});
        defer file.close(io);
        try file.writeStreamingAll(io, content);
    }

    pub fn loadItem(self: *DataManager, io: std.Io, allocator: std.mem.Allocator, id: u32) ![]u8 {
        var buf: [64]u8 = undefined;
        const filename = try std.fmt.bufPrint(&buf, "item_{}.dat", .{id});

        const file = try self.data_dir.openFile(io, filename, .{});
        defer file.close(io);

        return try (read_bytes: {
            var raw_reader = file.readerStreaming(io, &.{});
            break :read_bytes raw_reader.interface.allocRemaining(allocator, .limited(1024 * 1024));
        });
    }

    pub fn itemExists(self: *DataManager, io: std.Io, id: u32) bool {
        var buf: [64]u8 = undefined;
        const filename = std.fmt.bufPrint(&buf, "item_{}.dat", .{id}) catch return false;

        self.data_dir.access(io, filename, .{}) catch return false;
        return true;
    }
};
// ANCHOR_END: testable_pattern

// ANCHOR: directory_scoping
/// Work with a subdirectory safely
pub fn processSubdirectory(io: std.Io, parent: std.Io.Dir, subdir_name: []const u8) !void {
    // Open subdirectory - operations are scoped to this directory
    var subdir = try parent.openDir(io, subdir_name, .{});
    defer subdir.close(io);

    // All operations relative to subdir
    const file = try subdir.createFile(io, "output.txt", .{});
    defer file.close(io);
    try file.writeStreamingAll(io, "Data in subdirectory");
}

/// Create nested directory structure
pub fn createNestedDirs(io: std.Io, base: std.Io.Dir) !void {
    // makePath creates all parent directories
    try base.createDirPath(io, "data/cache/temp");

    // Now we can open the nested directory
    var temp_dir = try base.openDir(io, "data/cache/temp", .{});
    defer temp_dir.close(io);

    const file = try temp_dir.createFile(io, "cached.dat", .{});
    defer file.close(io);
    try file.writeStreamingAll(io, "Cached data");
}
// ANCHOR_END: directory_scoping

// ANCHOR: cross_platform_paths
/// Handle paths correctly across platforms
pub fn crossPlatformOpen(io: std.Io, dir: std.Io.Dir, components: []const []const u8, allocator: std.mem.Allocator) !std.Io.File {
    // Use std.fs.path.join for cross-platform path handling
    const path = try std.fs.path.join(allocator, components);
    defer allocator.free(path);

    // Forward slashes work on all platforms with Dir API
    return try dir.openFile(io, path, .{});
}

/// DON'T: Mix absolute paths with Dir API
pub fn badCrossPlatformOpen(io: std.Io, dir: std.Io.Dir) !std.Io.File {
    // This might fail on Windows or with different mount points
    return try dir.openFile(io, "/tmp/file.txt", .{});
}

/// DO: Use directory handles with relative paths
pub fn goodCrossPlatformOpen(io: std.Io, dir: std.Io.Dir) !std.Io.File {
    // Relative paths work consistently
    return try dir.openFile(io, "file.txt", .{});
}
// ANCHOR_END: cross_platform_paths

// Tests

test "dir vs absolute path comparison" {
    const io = std.testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();

    // Good pattern: testable with tmp.dir
    try saveDataGood(io, tmp.dir, "test.txt", "Hello, Zig!");

    const content = try tmp.dir.readFileAlloc(io, "test.txt", testing.allocator, .limited(1024));
    defer testing.allocator.free(content);

    try testing.expectEqualStrings("Hello, Zig!", content);
}

test "file processor with dir injection" {
    const io = std.testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();

    // Create test file
    {
        const file = try tmp.dir.createFile(io, "input.txt", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "Test data");
    }

    // Create processor with test directory
    var processor = FileProcessor.init(tmp.dir);

    // Process file
    const size = try processor.processFile(io, "input.txt");
    try testing.expectEqual(@as(usize, 9), size);

    // Save results
    try processor.saveResults(io, "output.txt", "Processed");

    // Verify
    const result = try tmp.dir.readFileAlloc(io, "output.txt", testing.allocator, .limited(1024));
    defer testing.allocator.free(result);
    try testing.expectEqualStrings("Processed", result);
}

test "data manager with directory injection" {
    const io = std.testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();

    var manager = DataManager.init(tmp.dir);

    // Save items
    try manager.saveItem(io, 1, "First item");
    try manager.saveItem(io, 2, "Second item");

    // Check existence
    try testing.expect(manager.itemExists(io, 1));
    try testing.expect(manager.itemExists(io, 2));
    try testing.expect(!manager.itemExists(io, 3));

    // Load items
    const item1 = try manager.loadItem(io, testing.allocator, 1);
    defer testing.allocator.free(item1);
    try testing.expectEqualStrings("First item", item1);

    const item2 = try manager.loadItem(io, testing.allocator, 2);
    defer testing.allocator.free(item2);
    try testing.expectEqualStrings("Second item", item2);
}

test "subdirectory scoping" {
    const io = std.testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();

    // Create subdirectory
    try tmp.dir.createDir(io, "subdir", .default_dir);

    // Process subdirectory
    try processSubdirectory(io, tmp.dir, "subdir");

    // Verify file exists in subdirectory
    var subdir = try tmp.dir.openDir(io, "subdir", .{});
    defer subdir.close(io);

    const content = try subdir.readFileAlloc(io, "output.txt", testing.allocator, .limited(1024));
    defer testing.allocator.free(content);

    try testing.expectEqualStrings("Data in subdirectory", content);
}

test "nested directory creation" {
    const io = std.testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();

    try createNestedDirs(io, tmp.dir);

    // Verify nested structure exists
    var data_dir = try tmp.dir.openDir(io, "data", .{});
    defer data_dir.close(io);

    var cache_dir = try data_dir.openDir(io, "cache", .{});
    defer cache_dir.close(io);

    var temp_dir = try cache_dir.openDir(io, "temp", .{});
    defer temp_dir.close(io);

    // Verify file exists
    const file = try temp_dir.openFile(io, "cached.dat", .{});
    defer file.close(io);

    var buf: [20]u8 = undefined;
    const n = try file.readStreaming(io, &.{&buf});
    try testing.expectEqualStrings("Cached data", buf[0..n]);
}

test "cross-platform path joining" {
    const io = std.testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();

    // Create nested structure
    try tmp.dir.createDirPath(io, "data/items");

    // Create file in nested directory
    {
        var nested_dir = try tmp.dir.openDir(io, "data/items", .{});
        defer nested_dir.close(io);

        const file = try nested_dir.createFile(io, "file.txt", .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "nested");
    }

    // Open using path components
    const components = [_][]const u8{ "data", "items", "file.txt" };
    const file = try crossPlatformOpen(io, tmp.dir, &components, testing.allocator);
    defer file.close(io);

    var buf: [10]u8 = undefined;
    const n = try file.readStreaming(io, &.{&buf});
    try testing.expectEqualStrings("nested", buf[0..n]);
}

test "production vs test directory pattern" {
    const io = std.testing.io;
    // In production code
    {
        // Would use cwd() or specific directory
        const prod_dir = std.Io.Dir.cwd();
        const manager = DataManager.init(prod_dir);
        _ = manager;
    }

    // In test code
    {
        var tmp = testing.tmpDir(.{});
        defer tmp.cleanup();

        // Same code, different directory!
        var manager = DataManager.init(tmp.dir);
        try manager.saveItem(io, 1, "test");
        try testing.expect(manager.itemExists(io, 1));
    }
}

test "openFileAbsolute works with absolute paths" {
    const io = std.testing.io;
    const test_path = "/tmp/test_absolute.txt";
    defer std.Io.Dir.cwd().deleteFile(io, test_path) catch {};

    // Create test file using cwd
    {
        const file = try std.Io.Dir.cwd().createFile(io, test_path, .{});
        defer file.close(io);
        try file.writeStreamingAll(io, "absolute path test");
    }

    // openFileAbsolute works with absolute path
    const file = try std.Io.Dir.openFileAbsolute(io, test_path, .{});
    defer file.close(io);

    var buf: [30]u8 = undefined;
    const n = try file.readStreaming(io, &.{&buf});
    try testing.expectEqualStrings("absolute path test", buf[0..n]);
}

test "directory iteration with Dir handle" {
    const io = std.testing.io;
    var tmp = testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();

    // Create several files
    {
        const f1 = try tmp.dir.createFile(io, "file1.txt", .{});
        defer f1.close(io);
        const f2 = try tmp.dir.createFile(io, "file2.txt", .{});
        defer f2.close(io);
        const f3 = try tmp.dir.createFile(io, "file3.txt", .{});
        defer f3.close(io);
    }

    // Iterate using Dir handle
    var count: usize = 0;
    var iter = tmp.dir.iterate();
    while (try iter.next(io)) |entry| {
        try testing.expect(entry.kind == .file);
        count += 1;
    }

    try testing.expectEqual(@as(usize, 3), count);
}

test "benefit: parallel testing with different directories" {
    const io = std.testing.io;
    // Each test gets its own tmp directory
    var tmp1 = testing.tmpDir(.{});
    defer tmp1.cleanup();

    var tmp2 = testing.tmpDir(.{});
    defer tmp2.cleanup();

    // Tests can run in parallel without conflicts
    var manager1 = DataManager.init(tmp1.dir);
    var manager2 = DataManager.init(tmp2.dir);

    try manager1.saveItem(io, 1, "test1");
    try manager2.saveItem(io, 1, "test2");

    const item1 = try manager1.loadItem(io, testing.allocator, 1);
    defer testing.allocator.free(item1);

    const item2 = try manager2.loadItem(io, testing.allocator, 1);
    defer testing.allocator.free(item2);

    // Different data, no collision
    try testing.expectEqualStrings("test1", item1);
    try testing.expectEqualStrings("test2", item2);
}
