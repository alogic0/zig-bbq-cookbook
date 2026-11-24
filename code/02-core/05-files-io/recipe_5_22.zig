// Recipe 5.22: Common File I/O Errors and Solutions
// Target Zig Version: 0.17.0
//
// This recipe demonstrates common file I/O errors and how to handle them properly.
// Understanding these errors helps write robust file handling code.

const std = @import("std");
const testing = std.testing;

// ANCHOR: file_not_found
/// Handle FileNotFound gracefully
pub fn openOrCreate(io: std.Io, path: []const u8) !std.Io.File {
    // Try to open existing file
    const file = std.Io.Dir.cwd().openFile(io, path, .{ .mode = .read_write }) catch |err| switch (err) {
        error.FileNotFound => {
            // File doesn't exist, create it
            std.debug.print("File not found, creating: {s}\n", .{path});
            return try std.Io.Dir.cwd().createFile(io, path, .{ .read = true });
        },
        else => return err,
    };

    return file;
}

/// Fallback to default file if primary doesn't exist
pub fn openWithFallback(
    io: std.Io,
    allocator: std.mem.Allocator,
    primary_path: []const u8,
    fallback_path: []const u8,
) ![]u8 {
    const file = std.Io.Dir.cwd().openFile(io, primary_path, .{}) catch |err| switch (err) {
        error.FileNotFound => {
            std.debug.print("Primary not found, trying fallback: {s}\n", .{fallback_path});
            return std.Io.Dir.cwd().readFileAlloc(io, fallback_path, allocator, .limited(1024 * 1024));
        },
        else => return err,
    };
    defer file.close(io);

    return try (read_bytes: {
        var raw_reader = file.readerStreaming(io, &.{});
        break :read_bytes raw_reader.interface.allocRemaining(allocator, .limited(1024 * 1024));
    });
}
// ANCHOR_END: file_not_found

// ANCHOR: path_already_exists
/// Handle PathAlreadyExists when creating directories
pub fn ensureDirectory(io: std.Io, path: []const u8) !void {
    std.Io.Dir.cwd().createDir(io, path, .default_dir) catch |err| switch (err) {
        error.PathAlreadyExists => {
            // Directory already exists, that's fine
            std.debug.print("Directory already exists: {s}\n", .{path});
            return;
        },
        else => return err,
    };
}

/// Create nested directories safely
pub fn ensureNestedDirectory(io: std.Io, path: []const u8) !void {
    // makePath creates all parent directories and succeeds if already exists
    try std.Io.Dir.cwd().createDirPath(io, path);
}

/// Exclusive file creation (fail if exists)
pub fn createExclusive(io: std.Io, path: []const u8) !std.Io.File {
    // Using .exclusive = true fails if file already exists
    const file = std.Io.Dir.cwd().createFile(io, path, .{
        .exclusive = true,
    }) catch |err| switch (err) {
        error.PathAlreadyExists => {
            std.debug.print("File already exists: {s}\n", .{path});
            return err;
        },
        else => return err,
    };

    return file;
}
// ANCHOR_END: path_already_exists

// ANCHOR: is_dir_not_dir
/// Handle IsDir error (trying to open directory as file)
pub fn safeOpenFile(io: std.Io, path: []const u8) !std.Io.File {
    // First check if it's a directory
    const stat = std.Io.Dir.cwd().statFile(io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => {
            std.debug.print("File not found: {s}\n", .{path});
            return error.FileNotFound;
        },
        else => return err,
    };

    if (stat.kind == .directory) {
        std.debug.print("Path is a directory, not a file: {s}\n", .{path});
        return error.IsDir;
    }

    return try std.Io.Dir.cwd().openFile(io, path, .{});
}

/// Detect if path is file or directory
pub fn openFileOrDir(io: std.Io, path: []const u8) !union(enum) {
    file: std.Io.File,
    dir: std.Io.Dir,
} {
    // Check what kind of object it is
    const stat = try std.Io.Dir.cwd().statFile(io, path, .{});

    if (stat.kind == .directory) {
        const dir = try std.Io.Dir.cwd().openDir(io, path, .{});
        return .{ .dir = dir };
    } else {
        const file = try std.Io.Dir.cwd().openFile(io, path, .{});
        return .{ .file = file };
    }
}
// ANCHOR_END: is_dir_not_dir

// ANCHOR: access_denied
/// Handle permission errors
pub fn readWithPermissionCheck(io: std.Io, path: []const u8, allocator: std.mem.Allocator) ![]u8 {
    const file = std.Io.Dir.cwd().openFile(io, path, .{}) catch |err| switch (err) {
        error.AccessDenied => {
            std.debug.print("Permission denied: {s}\n", .{path});
            std.debug.print("Check file permissions\n", .{});
            return error.AccessDenied;
        },
        error.FileNotFound => {
            std.debug.print("File not found: {s}\n", .{path});
            return error.FileNotFound;
        },
        else => return err,
    };
    defer file.close(io);

    return try (read_bytes: {
        var raw_reader = file.readerStreaming(io, &.{});
        break :read_bytes raw_reader.interface.allocRemaining(allocator, .limited(1024 * 1024));
    });
}

/// Check if file is readable before opening
pub fn canRead(io: std.Io, path: []const u8) bool {
    std.Io.Dir.cwd().access(io, path, .{ .read = true }) catch return false;
    return true;
}

/// Check if file is writable
pub fn canWrite(io: std.Io, path: []const u8) bool {
    const file = std.Io.Dir.cwd().openFile(io, path, .{ .mode = .write_only }) catch return false;
    file.close(io);
    return true;
}
// ANCHOR_END: access_denied

// ANCHOR: comprehensive_error_handling
/// Comprehensive error handling for file operations
pub const FileError = error{
    NotFound,
    PermissionDenied,
    IsDirectory,
    DiskFull,
    NameTooLong,
    Unknown,
};

pub fn robustFileOperation(io: std.Io, path: []const u8, data: []const u8) FileError!void {
    const file = std.Io.Dir.cwd().createFile(io, path, .{}) catch |err| {
        return switch (err) {
            error.FileNotFound => FileError.NotFound,
            error.AccessDenied => FileError.PermissionDenied,
            error.IsDir => FileError.IsDirectory,
            error.NoSpaceLeft => FileError.DiskFull,
            error.NameTooLong => FileError.NameTooLong,
            else => {
                std.debug.print("Unexpected error: {}\n", .{err});
                return FileError.Unknown;
            },
        };
    };
    defer file.close(io);

    file.writeStreamingAll(io, data) catch |err| {
        return switch (err) {
            error.NoSpaceLeft => FileError.DiskFull,
            error.AccessDenied => FileError.PermissionDenied,
            else => FileError.Unknown,
        };
    };
}

/// Error context for better debugging
pub const FileErrorContext = struct {
    path: []const u8,
    operation: []const u8,
    error_code: anyerror,

    pub fn format(
        self: FileErrorContext,
        writer: *std.Io.Writer,
    ) std.Io.Writer.Error!void {
        try writer.print("Error during {s} on {s}: {any}", .{
            self.operation,
            self.path,
            self.error_code,
        });
    }
};

pub fn operationWithContext(io: std.Io, path: []const u8) !void {
    const file = std.Io.Dir.cwd().openFile(io, path, .{}) catch |err| {
        const ctx = FileErrorContext{
            .path = path,
            .operation = "open",
            .error_code = err,
        };
        std.debug.print("{}\n", .{ctx});
        return err;
    };
    defer file.close(io);

    // Continue with operation
}
// ANCHOR_END: comprehensive_error_handling

// ANCHOR: retry_logic
/// Retry file operation with backoff
pub fn retryOperation(
    io: std.Io,
    path: []const u8,
    max_attempts: usize,
    comptime operation: fn ([]const u8) anyerror!void,
) !void {
    var attempts: usize = 0;
    while (attempts < max_attempts) : (attempts += 1) {
        operation(path) catch |err| {
            switch (err) {
                error.DeviceBusy, error.FileBusy => {
                    // Transient error, retry after delay
                    std.debug.print("Device busy, retrying ({}/{})\n", .{ attempts + 1, max_attempts });
                    io.sleep(.fromNanoseconds(@intCast(100 * std.time.ns_per_ms * (attempts + 1))), .awake) catch {};
                    continue;
                },
                else => return err, // Non-transient error, fail immediately
            }
        };

        // Success
        return;
    }

    return error.MaxRetriesExceeded;
}
// ANCHOR_END: retry_logic

// ANCHOR: cleanup_on_error
/// Ensure cleanup even on errors
///
/// Cross-platform atomicity notes:
/// - POSIX: rename() is atomic and replaces existing files
/// - Windows: Zig uses FILE_RENAME_POSIX_SEMANTICS (requires Windows 10+ and NTFS)
/// - Network shares and FAT filesystems may have limitations
///
/// For production code, consider using std.fs.AtomicFile instead, which handles
/// all platform-specific edge cases and provides additional safety guarantees.
pub fn writeWithCleanup(io: std.Io, path: []const u8, temp_path: []const u8, data: []const u8) !void {
    // Write to temporary file first
    const temp_file = try std.Io.Dir.cwd().createFile(io, temp_path, .{});
    errdefer {
        temp_file.close(io);
        std.Io.Dir.cwd().deleteFile(io, temp_path) catch {};
    }

    try temp_file.writeStreamingAll(io, data);
    temp_file.close(io);

    // Atomically rename to final location (overwrites if exists)
    try std.Io.Dir.cwd().rename(temp_path, .cwd(), path, io);
}

/// Resource cleanup with defer and errdefer
pub fn multipleFilesWithCleanup(io: std.Io, path1: []const u8, path2: []const u8, data: []const u8) !void {
    const file1 = try std.Io.Dir.cwd().createFile(io, path1, .{});
    defer file1.close(io);
    errdefer std.Io.Dir.cwd().deleteFile(io, path1) catch {};

    try file1.writeStreamingAll(io, data);

    const file2 = try std.Io.Dir.cwd().createFile(io, path2, .{});
    defer file2.close(io);
    errdefer std.Io.Dir.cwd().deleteFile(io, path2) catch {};

    try file2.writeStreamingAll(io, data);

    // If we reach here, both files written successfully
}

/// Production-ready atomic file writing using std.fs.AtomicFile
///
/// std.fs.AtomicFile provides:
/// - Automatic temp file generation
/// - Platform-specific atomic rename
/// - Proper cleanup on error
/// - Handles all edge cases (Windows races, network shares, etc.)
pub fn atomicFileWrite(io: std.Io, path: []const u8, data: []const u8) !void {
    var atomic_file = try std.Io.Dir.cwd().createFileAtomic(io, path, .{ .replace = true });
    defer atomic_file.deinit(io);
    try atomic_file.file.writeStreamingAll(io, data);
    try atomic_file.replace(io);
}
// ANCHOR_END: cleanup_on_error

// Tests

test "open or create file" {
    const io = std.testing.io;
    const test_path = "/tmp/test_open_or_create.txt";
    defer std.Io.Dir.cwd().deleteFile(io, test_path) catch {};

    // First call creates file
    const file1 = try openOrCreate(io, test_path);
    defer file1.close(io);

    // Second call opens existing file
    const file2 = try openOrCreate(io, test_path);
    defer file2.close(io);
}

test "ensure directory idempotent" {
    const io = std.testing.io;
    const test_dir = "/tmp/test_ensure_dir";
    defer std.Io.Dir.cwd().deleteDir(io, test_dir) catch {};

    // First call creates
    try ensureDirectory(io, test_dir);

    // Second call succeeds even though exists
    try ensureDirectory(io, test_dir);
}

test "ensure nested directory" {
    const io = std.testing.io;
    const test_dir = "/tmp/test_nested/a/b/c";
    defer std.Io.Dir.cwd().deleteTree(io, "/tmp/test_nested") catch {};

    try ensureNestedDirectory(io, test_dir);

    // Verify it exists
    var dir = try std.Io.Dir.cwd().openDir(io, test_dir, .{});
    defer dir.close(io);
}

test "exclusive file creation" {
    const io = std.testing.io;
    const test_path = "/tmp/test_exclusive.txt";
    defer std.Io.Dir.cwd().deleteFile(io, test_path) catch {};

    // First creation succeeds
    const file1 = try createExclusive(io, test_path);
    defer file1.close(io);

    // Second creation fails
    const result = createExclusive(io, test_path);
    try testing.expectError(error.PathAlreadyExists, result);
}

test "safe open file detects directory" {
    const io = std.testing.io;
    const test_dir = "/tmp/test_safe_open";
    try std.Io.Dir.cwd().createDir(io, test_dir, .default_dir);
    defer std.Io.Dir.cwd().deleteDir(io, test_dir) catch {};

    const result = safeOpenFile(io, test_dir);
    try testing.expectError(error.IsDir, result);
}

test "open file or dir" {
    const io = std.testing.io;
    const file_path = "/tmp/test_file_or_dir_file.txt";
    const dir_path = "/tmp/test_file_or_dir_dir";

    defer std.Io.Dir.cwd().deleteFile(io, file_path) catch {};
    defer std.Io.Dir.cwd().deleteDir(io, dir_path) catch {};

    // Create file
    {
        const file = try std.Io.Dir.cwd().createFile(io, file_path, .{});
        defer file.close(io);
    }

    // Create directory
    try std.Io.Dir.cwd().createDir(io, dir_path, .default_dir);

    // Open file
    const file_result = try openFileOrDir(io, file_path);
    switch (file_result) {
        .file => |f| f.close(io),
        .dir => return error.ExpectedFile,
    }

    // Open directory
    var dir_result = try openFileOrDir(io, dir_path);
    switch (dir_result) {
        .file => return error.ExpectedDirectory,
        .dir => |*d| d.close(io),
    }
}

test "can read and write checks" {
    const io = std.testing.io;
    const test_path = "/tmp/test_can_access.txt";
    defer std.Io.Dir.cwd().deleteFile(io, test_path) catch {};

    // File doesn't exist yet
    try testing.expect(!canRead(io, test_path));

    // Create file
    {
        const file = try std.Io.Dir.cwd().createFile(io, test_path, .{});
        defer file.close(io);
    }

    // Now should be readable and writable
    try testing.expect(canRead(io, test_path));
    try testing.expect(canWrite(io, test_path));
}

test "robust file operation with error handling" {
    const io = std.testing.io;
    const test_path = "/tmp/test_robust.txt";
    defer std.Io.Dir.cwd().deleteFile(io, test_path) catch {};

    try robustFileOperation(io, test_path, "Test data");

    // Verify file was created
    const file = try std.Io.Dir.cwd().openFile(io, test_path, .{});
    defer file.close(io);

    var buf: [20]u8 = undefined;
    const n = try file.readStreaming(io, &.{&buf});
    try testing.expectEqualStrings("Test data", buf[0..n]);
}

test "write with cleanup on success" {
    const io = std.testing.io;
    const final_path = "/tmp/test_cleanup_final.txt";
    const temp_path = "/tmp/test_cleanup_temp.txt";

    defer std.Io.Dir.cwd().deleteFile(io, final_path) catch {};
    defer std.Io.Dir.cwd().deleteFile(io, temp_path) catch {};

    try writeWithCleanup(io, final_path, temp_path, "Data");

    // Final file should exist
    const file = try std.Io.Dir.cwd().openFile(io, final_path, .{});
    defer file.close(io);

    // Temp file should not exist
    const temp_result = std.Io.Dir.cwd().openFile(io, temp_path, .{});
    try testing.expectError(error.FileNotFound, temp_result);
}

test "multiple files with cleanup on error" {
    const io = std.testing.io;
    const path1 = "/tmp/test_multi1.txt";
    const path2 = "/tmp/test_multi2.txt";

    defer std.Io.Dir.cwd().deleteFile(io, path1) catch {};
    defer std.Io.Dir.cwd().deleteFile(io, path2) catch {};

    try multipleFilesWithCleanup(io, path1, path2, "Data");

    // Both files should exist
    {
        const file1 = try std.Io.Dir.cwd().openFile(io, path1, .{});
        defer file1.close(io);

        const file2 = try std.Io.Dir.cwd().openFile(io, path2, .{});
        defer file2.close(io);
    }
}

test "error context creation" {
    const ctx = FileErrorContext{
        .path = "/tmp/test.txt",
        .operation = "open",
        .error_code = error.FileNotFound,
    };

    // Verify struct fields
    try testing.expectEqualStrings("/tmp/test.txt", ctx.path);
    try testing.expectEqualStrings("open", ctx.operation);
    try testing.expectEqual(error.FileNotFound, ctx.error_code);
}

test "comprehensive error scenarios" {
    const io = std.testing.io;
    // Test various error conditions
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();

    // FileNotFound
    {
        const result = std.Io.Dir.cwd().openFile(io, "/tmp/does_not_exist_12345.txt", .{});
        try testing.expectError(error.FileNotFound, result);
    }

    // PathAlreadyExists
    {
        const test_path = "/tmp/test_already_exists.txt";
        defer std.Io.Dir.cwd().deleteFile(io, test_path) catch {};

        const file1 = try std.Io.Dir.cwd().createFile(io, test_path, .{});
        defer file1.close(io);

        const result = std.Io.Dir.cwd().createFile(io, test_path, .{ .exclusive = true });
        try testing.expectError(error.PathAlreadyExists, result);
    }
}

test "atomic file write with std.fs.AtomicFile" {
    const io = std.testing.io;
    const test_path = "/tmp/test_atomic_write.txt";
    defer std.Io.Dir.cwd().deleteFile(io, test_path) catch {};

    // Write using AtomicFile
    try atomicFileWrite(io, test_path, "Atomic data");

    // Verify file was created with correct content
    const file = try std.Io.Dir.cwd().openFile(io, test_path, .{});
    defer file.close(io);

    var buf: [20]u8 = undefined;
    const n = try file.readStreaming(io, &.{&buf});
    try testing.expectEqualStrings("Atomic data", buf[0..n]);

    // Overwrite with new data
    try atomicFileWrite(io, test_path, "New atomic data");

    // Verify overwrite succeeded
    const file2 = try std.Io.Dir.cwd().openFile(io, test_path, .{});
    defer file2.close(io);

    var buf2: [30]u8 = undefined;
    const n2 = try file2.readStreaming(io, &.{&buf2});
    try testing.expectEqualStrings("New atomic data", buf2[0..n2]);
}
