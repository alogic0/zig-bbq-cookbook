const std = @import("std");

/// Check if a path exists
pub fn pathExists(io: std.Io, path: []const u8) bool {
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}

/// Check if path is a file
pub fn isFile(io: std.Io, path: []const u8) bool {
    const stat = std.Io.Dir.cwd().statFile(io, path, .{}) catch return false;
    return stat.kind == .file;
}

/// Check if path is a directory
pub fn isDirectory(io: std.Io, path: []const u8) bool {
    const stat = std.Io.Dir.cwd().statFile(io, path, .{}) catch return false;
    return stat.kind == .directory;
}

/// Check if file can be read
pub fn canRead(io: std.Io, path: []const u8) bool {
    std.Io.Dir.cwd().access(io, path, .{ .read = true }) catch return false;
    return true;
}

/// Check if file can be written
pub fn canWrite(io: std.Io, path: []const u8) bool {
    const file = std.Io.Dir.cwd().openFile(io, path, .{ .mode = .write_only }) catch return false;
    file.close(io);
    return true;
}

/// File type enumeration
pub const FileType = enum {
    file,
    directory,
    symlink,
    block_device,
    character_device,
    named_pipe,
    unix_domain_socket,
    unknown,
};

/// Get the type of filesystem object
pub fn getFileType(io: std.Io, path: []const u8) !FileType {
    const stat = try std.Io.Dir.cwd().statFile(io, path, .{});

    return switch (stat.kind) {
        .file => .file,
        .directory => .directory,
        .sym_link => .symlink,
        .block_device => .block_device,
        .character_device => .character_device,
        .named_pipe => .named_pipe,
        .unix_domain_socket => .unix_domain_socket,
        else => .unknown,
    };
}

/// Check if path1 is newer than path2
pub fn isNewerThan(io: std.Io, path1: []const u8, path2: []const u8) !bool {
    const stat1 = try std.Io.Dir.cwd().statFile(io, path1, .{});
    const stat2 = try std.Io.Dir.cwd().statFile(io, path2, .{});

    return stat1.mtime.toNanoseconds() > stat2.mtime.toNanoseconds();
}

/// Check if file is older than specified seconds
pub fn isOlderThan(io: std.Io, path: []const u8, seconds: i128) !bool {
    const stat = try std.Io.Dir.cwd().statFile(io, path, .{});
    const now = std.Io.Clock.real.now(io).toNanoseconds();
    const age = now - stat.mtime.toNanoseconds();

    return age > (seconds * std.time.ns_per_s);
}

/// Wait for a file to be created with timeout
pub fn waitForFile(io: std.Io, path: []const u8, timeout_ms: u64) !void {
    const start = std.Io.Clock.real.now(io).toMilliseconds();

    while (true) {
        if (pathExists(io, path)) {
            return;
        }

        const elapsed = std.Io.Clock.real.now(io).toMilliseconds() - start;
        if (elapsed > timeout_ms) {
            return error.Timeout;
        }

        io.sleep(.fromNanoseconds(@intCast(100 * std.time.ns_per_ms)), .awake) catch {};
    }
}

/// Safe existence check with explicit error handling
pub fn safeExists(io: std.Io, path: []const u8) !bool {
    std.Io.Dir.cwd().access(io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        error.AccessDenied => return error.PermissionDenied,
        else => return err,
    };
    return true;
}

/// Check if all paths exist
pub fn allExist(io: std.Io, paths: []const []const u8) bool {
    for (paths) |path| {
        if (!pathExists(io, path)) {
            return false;
        }
    }
    return true;
}

/// Check if any path exists
pub fn anyExists(io: std.Io, paths: []const []const u8) bool {
    for (paths) |path| {
        if (pathExists(io, path)) {
            return true;
        }
    }
    return false;
}

/// Find first existing file from list
pub fn findFirstExisting(io: std.Io, paths: []const []const u8) ?[]const u8 {
    for (paths) |path| {
        if (pathExists(io, path)) {
            return path;
        }
    }
    return null;
}

/// Check if parent directory exists
pub fn parentDirExists(io: std.Io, path: []const u8) bool {
    const dir = std.fs.path.dirname(path) orelse return true;
    return isDirectory(io, dir);
}

/// Ensure parent directory exists, creating if necessary
pub fn ensureParentDir(io: std.Io, path: []const u8) !void {
    const dir = std.fs.path.dirname(path) orelse return;

    std.Io.Dir.cwd().createDirPath(io, dir) catch |err| switch (err) {
        error.PathAlreadyExists => return,
        else => return err,
    };
}

// Tests

// ANCHOR: basic_existence
test "file exists" {
    const io = std.testing.io;
    const path = "/tmp/test_exists.txt";
    defer std.Io.Dir.cwd().deleteFile(io, path) catch {};

    // File doesn't exist yet
    try std.testing.expect(!pathExists(io, path));

    // Create file
    {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        defer file.close(io);
    }

    // File exists now
    try std.testing.expect(pathExists(io, path));
}

test "file does not exist" {
    const io = std.testing.io;
    try std.testing.expect(!pathExists(io, "/tmp/does_not_exist_12345.txt"));
}

test "is file" {
    const io = std.testing.io;
    const path = "/tmp/test_is_file.txt";
    defer std.Io.Dir.cwd().deleteFile(io, path) catch {};

    {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        defer file.close(io);
    }

    try std.testing.expect(isFile(io, path));
    try std.testing.expect(!isDirectory(io, path));
}

test "is directory" {
    const io = std.testing.io;
    const path = "/tmp/test_is_dir";
    try std.Io.Dir.cwd().createDir(io, path, .default_dir);
    defer std.Io.Dir.cwd().deleteDir(io, path) catch {};

    try std.testing.expect(isDirectory(io, path));
    try std.testing.expect(!isFile(io, path));
}
// ANCHOR_END: basic_existence

test "can read" {
    const io = std.testing.io;
    const path = "/tmp/test_can_read.txt";
    defer std.Io.Dir.cwd().deleteFile(io, path) catch {};

    {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        defer file.close(io);
    }

    try std.testing.expect(canRead(io, path));
}

test "can write" {
    const io = std.testing.io;
    const path = "/tmp/test_can_write.txt";
    defer std.Io.Dir.cwd().deleteFile(io, path) catch {};

    {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        defer file.close(io);
    }

    try std.testing.expect(canWrite(io, path));
}

test "get file type" {
    const io = std.testing.io;
    const file_path = "/tmp/test_type_file.txt";
    const dir_path = "/tmp/test_type_dir";

    defer std.Io.Dir.cwd().deleteFile(io, file_path) catch {};
    defer std.Io.Dir.cwd().deleteDir(io, dir_path) catch {};

    // Create file
    {
        const file = try std.Io.Dir.cwd().createFile(io, file_path, .{});
        defer file.close(io);
    }

    // Create directory
    try std.Io.Dir.cwd().createDir(io, dir_path, .default_dir);

    // Check types
    try std.testing.expectEqual(FileType.file, try getFileType(io, file_path));
    try std.testing.expectEqual(FileType.directory, try getFileType(io, dir_path));
}

// ANCHOR: file_metadata
test "file age comparison" {
    const io = std.testing.io;
    const path1 = "/tmp/test_age1.txt";
    const path2 = "/tmp/test_age2.txt";

    defer std.Io.Dir.cwd().deleteFile(io, path1) catch {};
    defer std.Io.Dir.cwd().deleteFile(io, path2) catch {};

    // Create first file
    {
        const file = try std.Io.Dir.cwd().createFile(io, path1, .{});
        defer file.close(io);
    }

    // Wait a bit
    io.sleep(.fromNanoseconds(@intCast(10 * std.time.ns_per_ms)), .awake) catch {};

    // Create second file
    {
        const file = try std.Io.Dir.cwd().createFile(io, path2, .{});
        defer file.close(io);
    }

    // path2 is newer than path1
    try std.testing.expect(try isNewerThan(io, path2, path1));
}

test "is older than" {
    const io = std.testing.io;
    const path = "/tmp/test_older.txt";
    defer std.Io.Dir.cwd().deleteFile(io, path) catch {};

    {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        defer file.close(io);
    }

    // File is not older than 1 second (just created)
    try std.testing.expect(!try isOlderThan(io, path, 1));
}

test "wait for file creation" {
    const io = std.testing.io;
    const path = "/tmp/test_wait.txt";
    defer std.Io.Dir.cwd().deleteFile(io, path) catch {};

    // Start background thread to create file
    const thread = try std.Thread.spawn(.{}, struct {
        fn create(worker_io: std.Io, file_path: []const u8) void {
            worker_io.sleep(.fromMilliseconds(200), .awake) catch return;
            const file = std.Io.Dir.cwd().createFile(worker_io, file_path, .{}) catch return;
            file.close(worker_io);
        }
    }.create, .{ io, path });
    defer thread.join();

    // Wait for file
    try waitForFile(io, path, 5000);
    try std.testing.expect(pathExists(io, path));
}

test "wait for file timeout" {
    const io = std.testing.io;
    const path = "/tmp/test_wait_timeout.txt";

    // File is never created, should timeout
    const result = waitForFile(io, path, 100);
    try std.testing.expectError(error.Timeout, result);
}
// ANCHOR_END: file_metadata

test "safe exists" {
    const io = std.testing.io;
    const path = "/tmp/test_safe_exists.txt";
    defer std.Io.Dir.cwd().deleteFile(io, path) catch {};

    // Doesn't exist
    try std.testing.expect(!try safeExists(io, path));

    // Create file
    {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        defer file.close(io);
    }

    // Exists
    try std.testing.expect(try safeExists(io, path));
}

// ANCHOR: multiple_paths
test "all exist" {
    const io = std.testing.io;
    const path1 = "/tmp/test_all1.txt";
    const path2 = "/tmp/test_all2.txt";

    defer std.Io.Dir.cwd().deleteFile(io, path1) catch {};
    defer std.Io.Dir.cwd().deleteFile(io, path2) catch {};

    // Create one file
    {
        const file = try std.Io.Dir.cwd().createFile(io, path1, .{});
        defer file.close(io);
    }

    const paths = [_][]const u8{ path1, path2 };

    // Not all exist
    try std.testing.expect(!allExist(io, &paths));

    // Create second file
    {
        const file = try std.Io.Dir.cwd().createFile(io, path2, .{});
        defer file.close(io);
    }

    // All exist now
    try std.testing.expect(allExist(io, &paths));
}

test "any exists" {
    const io = std.testing.io;
    const path1 = "/tmp/does_not_exist1.txt";
    const path2 = "/tmp/test_any.txt";

    defer std.Io.Dir.cwd().deleteFile(io, path2) catch {};

    // Create one file
    {
        const file = try std.Io.Dir.cwd().createFile(io, path2, .{});
        defer file.close(io);
    }

    const paths = [_][]const u8{ path1, path2 };

    // At least one exists
    try std.testing.expect(anyExists(io, &paths));
}

test "any exists none" {
    const io = std.testing.io;
    const paths = [_][]const u8{
        "/tmp/does_not_exist1.txt",
        "/tmp/does_not_exist2.txt",
    };

    try std.testing.expect(!anyExists(io, &paths));
}

test "find first existing" {
    const io = std.testing.io;
    const path1 = "/tmp/does_not_exist1.txt";
    const path2 = "/tmp/test_first.txt";
    const path3 = "/tmp/does_not_exist2.txt";

    defer std.Io.Dir.cwd().deleteFile(io, path2) catch {};

    // Create middle file
    {
        const file = try std.Io.Dir.cwd().createFile(io, path2, .{});
        defer file.close(io);
    }

    const paths = [_][]const u8{ path1, path2, path3 };
    const found = findFirstExisting(io, &paths);

    try std.testing.expect(found != null);
    try std.testing.expectEqualStrings(path2, found.?);
}

test "find first existing none" {
    const io = std.testing.io;
    const paths = [_][]const u8{
        "/tmp/does_not_exist1.txt",
        "/tmp/does_not_exist2.txt",
    };

    const found = findFirstExisting(io, &paths);
    try std.testing.expect(found == null);
}
// ANCHOR_END: multiple_paths

test "parent dir exists" {
    const io = std.testing.io;
    // /tmp exists, so parent dir check should pass
    try std.testing.expect(parentDirExists(io, "/tmp/some_file.txt"));

    // Root has no parent but returns true
    try std.testing.expect(parentDirExists(io, "/"));
}

test "ensure parent dir" {
    const io = std.testing.io;
    const nested_path = "/tmp/test_parent/nested/file.txt";
    const dir_path = "/tmp/test_parent/nested";

    defer std.Io.Dir.cwd().deleteTree(io, "/tmp/test_parent") catch {};

    // Create parent directories
    try ensureParentDir(io, nested_path);

    // Parent should exist
    try std.testing.expect(isDirectory(io, dir_path));
}

test "ensure parent dir idempotent" {
    const io = std.testing.io;
    const path = "/tmp/test_idem/file.txt";
    defer std.Io.Dir.cwd().deleteTree(io, "/tmp/test_idem") catch {};

    // Create once
    try ensureParentDir(io, path);

    // Create again (should not error)
    try ensureParentDir(io, path);

    try std.testing.expect(isDirectory(io, "/tmp/test_idem"));
}

test "empty path" {
    const io = std.testing.io;
    // Empty path should not exist
    try std.testing.expect(!pathExists(io, ""));
}

test "root directory exists" {
    const io = std.testing.io;
    // Root should always exist
    try std.testing.expect(pathExists(io, "/"));
    try std.testing.expect(isDirectory(io, "/"));
}
