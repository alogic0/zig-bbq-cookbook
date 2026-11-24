const std = @import("std");

/// Create a temporary file with unique name
pub fn createTempFile(io: std.Io, allocator: std.mem.Allocator, prefix: []const u8) !struct {
    file: std.Io.File,
    path: []const u8,
} {
    var buf: [64]u8 = undefined;
    const name = try std.fmt.bufPrint(&buf, "{s}_{d}", .{ prefix, std.Io.Clock.real.now(io).toMilliseconds() });

    const path = try std.fs.path.join(allocator, &[_][]const u8{ "/tmp", name });
    errdefer allocator.free(path);

    const file = try std.Io.Dir.cwd().createFile(io, path, .{ .read = true });

    return .{ .file = file, .path = path };
}

/// Generate unique temporary path
pub fn makeTempPath(io: std.Io, allocator: std.mem.Allocator, dir: []const u8, prefix: []const u8) ![]u8 {
    var prng = std.Random.DefaultPrng.init(@intCast(std.Io.Clock.real.now(io).toMilliseconds()));
    const random = prng.random();

    var buf: [32]u8 = undefined;
    const random_part = std.fmt.bufPrint(&buf, "{x}", .{random.int(u64)}) catch unreachable;

    return std.fmt.allocPrint(allocator, "{s}/{s}_{s}", .{ dir, prefix, random_part });
}

/// Create temporary directory
pub fn createTempDir(io: std.Io, allocator: std.mem.Allocator, prefix: []const u8) ![]u8 {
    const path = try makeTempPath(io, allocator, "/tmp", prefix);
    errdefer allocator.free(path);

    try std.Io.Dir.cwd().createDir(io, path, .default_dir);

    return path;
}

/// Remove temporary directory and contents
pub fn removeTempDir(io: std.Io, path: []const u8) !void {
    try std.Io.Dir.cwd().deleteTree(io, path);
}

/// Self-deleting temporary file
pub const SelfDeletingFile = struct {
    file: std.Io.File,
    path: []const u8,
    allocator: std.mem.Allocator,

    pub fn create(io: std.Io, allocator: std.mem.Allocator, prefix: []const u8) !SelfDeletingFile {
        const temp = try createTempFile(io, allocator, prefix);
        return .{
            .file = temp.file,
            .path = temp.path,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *SelfDeletingFile, io: std.Io) void {
        self.file.close(io);
        std.Io.Dir.cwd().deleteFile(io, self.path) catch {};
        self.allocator.free(self.path);
    }

    pub fn writeAll(self: *SelfDeletingFile, io: std.Io, bytes: []const u8) !void {
        return self.file.writeStreamingAll(io, bytes);
    }

    pub fn read(self: *SelfDeletingFile, io: std.Io, buffer: []u8) !usize {
        return self.file.readStreaming(io, &.{buffer});
    }
};

/// Create temp file with initial content
pub fn createTempFileWithContent(
    io: std.Io,
    allocator: std.mem.Allocator,
    prefix: []const u8,
    content: []const u8,
) !struct {
    file: std.Io.File,
    path: []const u8,
} {
    const temp = try createTempFile(io, allocator, prefix);
    errdefer {
        temp.file.close(io);
        std.Io.Dir.cwd().deleteFile(io, temp.path) catch {};
        allocator.free(temp.path);
    }

    try temp.file.writePositionalAll(io, content, 0);

    return .{ .file = temp.file, .path = temp.path };
}

/// Create named temporary file with extension
pub fn createNamedTempFile(
    io: std.Io,
    allocator: std.mem.Allocator,
    name: []const u8,
    extension: []const u8,
) !struct {
    file: std.Io.File,
    path: []const u8,
} {
    var prng = std.Random.DefaultPrng.init(@intCast(std.Io.Clock.real.now(io).toMilliseconds()));
    const random = prng.random();

    const path = try std.fmt.allocPrint(
        allocator,
        "/tmp/{s}_{x}.{s}",
        .{ name, random.int(u32), extension },
    );
    errdefer allocator.free(path);

    const file = try std.Io.Dir.cwd().createFile(io, path, .{ .read = true });

    return .{ .file = file, .path = path };
}

/// Create unique temp file atomically
pub fn createUniqueTempFile(
    io: std.Io,
    allocator: std.mem.Allocator,
    prefix: []const u8,
    max_attempts: usize,
) !struct {
    file: std.Io.File,
    path: []const u8,
} {
    var attempts: usize = 0;
    while (attempts < max_attempts) : (attempts += 1) {
        const path = try makeTempPath(io, allocator, "/tmp", prefix);
        errdefer allocator.free(path);

        const file = std.Io.Dir.cwd().createFile(io, path, .{
            .read = true,
            .exclusive = true,
        }) catch |err| switch (err) {
            error.PathAlreadyExists => {
                allocator.free(path);
                continue;
            },
            else => return err,
        };

        return .{ .file = file, .path = path };
    }

    return error.TooManyAttempts;
}

/// Clean up temporary file
pub fn cleanupTempFile(io: std.Io, path: []const u8, allocator: std.mem.Allocator) void {
    std.Io.Dir.cwd().deleteFile(io, path) catch {};
    allocator.free(path);
}

/// Clean up temporary directory
pub fn cleanupTempDir(io: std.Io, path: []const u8, allocator: std.mem.Allocator) void {
    std.Io.Dir.cwd().deleteTree(io, path) catch {};
    allocator.free(path);
}

/// Get platform-specific temp directory
pub fn getTempDir(environ: std.process.Environ, allocator: std.mem.Allocator) ![]u8 {
    const builtin = @import("builtin");

    if (builtin.os.tag == .windows) {
        return environ.getAlloc(allocator, "TEMP") catch |err| switch (err) {
            error.EnvironmentVariableMissing => try allocator.dupe(u8, "C:\\Temp"),
            else => return err,
        };
    } else {
        return environ.getAlloc(allocator, "TMPDIR") catch |err| switch (err) {
            error.EnvironmentVariableMissing => try allocator.dupe(u8, "/tmp"),
            else => return err,
        };
    }
}

/// Create memory-backed temporary file (Linux only)
pub fn createMemoryTempFile() !std.Io.File {
    const builtin = @import("builtin");
    if (builtin.os.tag == .linux) {
        const fd = try std.posix.memfd_create("memtemp", 0);
        return std.Io.File{ .handle = fd, .flags = .{ .nonblocking = false } };
    } else {
        return error.NotSupported;
    }
}

// Tests

// ANCHOR: basic_temp_files
test "create temp file" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const temp = try createTempFile(io, allocator, "test");
    defer temp.file.close(io);
    defer allocator.free(temp.path);
    defer std.Io.Dir.cwd().deleteFile(io, temp.path) catch {};

    try temp.file.writeStreamingAll(io, "Temporary data");

    var buffer: [20]u8 = undefined;
    const n = try temp.file.readPositionalAll(io, &buffer, 0);

    try std.testing.expectEqualStrings("Temporary data", buffer[0..n]);
}

test "temp dir for testing" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const file = try tmp.dir.createFile(io, "test.txt", .{});
    defer file.close(io);

    try file.writeStreamingAll(io, "Test data");

    const content = try tmp.dir.readFileAlloc(io, "test.txt", std.testing.allocator, .limited(1024));
    defer std.testing.allocator.free(content);

    try std.testing.expectEqualStrings("Test data", content);
}
// ANCHOR_END: basic_temp_files

test "unique temp paths" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const path1 = try makeTempPath(io, allocator, "/tmp", "test");
    defer allocator.free(path1);

    // Small delay to ensure different timestamp
    io.sleep(.fromNanoseconds(@intCast(1 * std.time.ns_per_ms)), .awake) catch {};

    const path2 = try makeTempPath(io, allocator, "/tmp", "test");
    defer allocator.free(path2);

    try std.testing.expect(!std.mem.eql(u8, path1, path2));
}

test "temp directory" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const dir_path = try createTempDir(io, allocator, "testdir");
    defer allocator.free(dir_path);
    defer removeTempDir(io, dir_path) catch {};

    var dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{});
    defer dir.close(io);

    const file = try dir.createFile(io, "test.txt", .{});
    defer file.close(io);

    try file.writeStreamingAll(io, "In temp dir");
}

// ANCHOR: self_deleting
test "self-deleting file" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    var temp = try SelfDeletingFile.create(io, allocator, "self_delete");
    defer temp.deinit(io);

    try temp.writeAll(io, "Auto-deleted");

    const stat = try std.Io.Dir.cwd().statFile(io, temp.path, .{});
    try std.testing.expect(stat.kind == .file);
}

test "temp file with content" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const temp = try createTempFileWithContent(io, allocator, "content", "Initial content");
    defer temp.file.close(io);
    defer allocator.free(temp.path);
    defer std.Io.Dir.cwd().deleteFile(io, temp.path) catch {};

    var buffer: [20]u8 = undefined;
    const n = try temp.file.readPositionalAll(io, &buffer, 0);

    try std.testing.expectEqualStrings("Initial content", buffer[0..n]);
}

test "named temp file" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const temp = try createNamedTempFile(io, allocator, "myfile", "txt");
    defer temp.file.close(io);
    defer allocator.free(temp.path);
    defer std.Io.Dir.cwd().deleteFile(io, temp.path) catch {};

    try std.testing.expect(std.mem.endsWith(u8, temp.path, ".txt"));
}
// ANCHOR_END: self_deleting

test "unique temp file" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const temp = try createUniqueTempFile(io, allocator, "unique", 10);
    defer temp.file.close(io);
    defer allocator.free(temp.path);
    defer std.Io.Dir.cwd().deleteFile(io, temp.path) catch {};

    try temp.file.writeStreamingAll(io, "Unique file");
}

// ANCHOR: cleanup_helpers
test "iterate temp dir" {
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();

    // Create some files
    {
        const file1 = try tmp.dir.createFile(io, "file1.txt", .{});
        defer file1.close(io);
        const file2 = try tmp.dir.createFile(io, "file2.txt", .{});
        defer file2.close(io);
    }

    var count: usize = 0;
    var iter = tmp.dir.iterate();
    while (try iter.next(io)) |_| {
        count += 1;
    }

    try std.testing.expectEqual(@as(usize, 2), count);
}

test "get temp dir" {
    const allocator = std.testing.allocator;

    const temp_dir = try getTempDir(.empty, allocator);
    defer allocator.free(temp_dir);

    try std.testing.expect(temp_dir.len > 0);
}

test "memory temp file" {
    const io = std.testing.io;
    const builtin = @import("builtin");
    if (builtin.os.tag != .linux) return error.SkipZigTest;

    const file = try createMemoryTempFile();
    defer file.close(io);

    try file.writeStreamingAll(io, "In memory");

    var buffer: [20]u8 = undefined;
    const n = try file.readPositionalAll(io, &buffer, 0);

    try std.testing.expectEqualStrings("In memory", buffer[0..n]);
}

test "cleanup helpers" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    // Create temp file
    const temp = try createTempFile(io, allocator, "cleanup");
    try temp.file.writeStreamingAll(io, "test");
    temp.file.close(io);

    // Verify exists
    const stat = try std.Io.Dir.cwd().statFile(io, temp.path, .{});
    try std.testing.expect(stat.kind == .file);

    // Make a copy of path for later check
    const path_copy = try allocator.dupe(u8, temp.path);
    defer allocator.free(path_copy);

    // Cleanup (frees temp.path)
    cleanupTempFile(io, temp.path, allocator);

    // Should not exist (use path_copy)
    const result = std.Io.Dir.cwd().statFile(io, path_copy, .{});
    try std.testing.expectError(error.FileNotFound, result);
}

test "temp dir cleanup" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const dir_path = try createTempDir(io, allocator, "cleanup_dir");

    // Create file in it
    var dir = try std.Io.Dir.cwd().openDir(io, dir_path, .{});
    const file = try dir.createFile(io, "file.txt", .{});
    file.close(io);
    dir.close(io);

    // Verify exists
    const stat = try std.Io.Dir.cwd().statFile(io, dir_path, .{});
    try std.testing.expect(stat.kind == .directory);

    // Make a copy of path for later check
    const path_copy = try allocator.dupe(u8, dir_path);
    defer allocator.free(path_copy);

    // Cleanup (frees dir_path)
    cleanupTempDir(io, dir_path, allocator);

    // Should not exist (use path_copy)
    const result = std.Io.Dir.cwd().statFile(io, path_copy, .{});
    try std.testing.expectError(error.FileNotFound, result);
}

test "multiple temp files" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const temp1 = try createTempFile(io, allocator, "multi");
    defer temp1.file.close(io);
    defer allocator.free(temp1.path);
    defer std.Io.Dir.cwd().deleteFile(io, temp1.path) catch {};

    io.sleep(.fromNanoseconds(@intCast(2 * std.time.ns_per_ms)), .awake) catch {};

    const temp2 = try createTempFile(io, allocator, "multi");
    defer temp2.file.close(io);
    defer allocator.free(temp2.path);
    defer std.Io.Dir.cwd().deleteFile(io, temp2.path) catch {};

    // Paths should be different
    try std.testing.expect(!std.mem.eql(u8, temp1.path, temp2.path));
}
// ANCHOR_END: cleanup_helpers
