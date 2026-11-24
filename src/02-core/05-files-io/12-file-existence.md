## Problem

You need to check if a file or directory exists before performing operations on it.

## Solution

### Basic Existence

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_12.zig:basic_existence}}
```

### File Metadata

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_12.zig:file_metadata}}
```

### Multiple Paths

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_12.zig:multiple_paths}}
```

## Discussion

### Basic Existence Check

The simplest way to check if a path exists:

```zig
pub fn pathExists(io: std.Io, path: []const u8) bool {
    std.Io.Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}
```

This works for both files and directories. It only checks if the path exists, not whether you have permission to read or write it.

### Checking File vs Directory

Distinguish between files and directories:

```zig
pub fn isFile(io: std.Io, path: []const u8) bool {
    const stat = std.Io.Dir.cwd().statFile(io, path, .{}) catch return false;
    return stat.kind == .file;
}

pub fn isDirectory(io: std.Io, path: []const u8) bool {
    const stat = std.Io.Dir.cwd().statFile(io, path, .{}) catch return false;
    return stat.kind == .directory;
}

test "file vs directory" {
    const io = std.testing.io;
    // File check
    {
        const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_file.txt", .{});
        defer file.close(io);
    }
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_file.txt") catch {};

    try std.testing.expect(isFile(io, "/tmp/test_file.txt"));
    try std.testing.expect(!isDirectory(io, "/tmp/test_file.txt"));

    // Directory check
    try std.Io.Dir.cwd().createDir(io, "/tmp/test_dir", .default_dir);
    defer std.Io.Dir.cwd().deleteDir(io, "/tmp/test_dir") catch {};

    try std.testing.expect(isDirectory(io, "/tmp/test_dir"));
    try std.testing.expect(!isFile(io, "/tmp/test_dir"));
}
```

### Checking with Permissions

Verify you can actually access the file:

```zig
pub fn canRead(io: std.Io, path: []const u8) bool {
    std.Io.Dir.cwd().access(io, path, .{ .read = true }) catch return false;
    return true;
}

pub fn canWrite(io: std.Io, path: []const u8) bool {
    const file = std.Io.Dir.cwd().openFile(io, path, .{ .mode = .write_only }) catch return false;
    file.close(io);
    return true;
}

pub fn canExecute(io: std.Io, path: []const u8) bool {
    // Platform-specific executable check
    const stat = std.Io.Dir.cwd().statFile(io, path, .{}) catch return false;

    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        // On Windows, check extension
        const ext = std.Io.Dir.path.extension(path);
        return std.mem.eql(u8, ext, ".exe") or
            std.mem.eql(u8, ext, ".bat") or
            std.mem.eql(u8, ext, ".cmd");
    } else {
        // On Unix, check file mode
        return std.Io.File.Permissions.has_executable_bit and (stat.permissions.toMode() & 0o111) != 0;
    }
}
```

### Getting File Type

Determine the type of filesystem object:

```zig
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
```

### Checking File Age

Check when a file was last modified:

```zig
pub fn isNewerThan(io: std.Io, path1: []const u8, path2: []const u8) !bool {
    const stat1 = try std.Io.Dir.cwd().statFile(io, path1, .{});
    const stat2 = try std.Io.Dir.cwd().statFile(io, path2, .{});

    return stat1.mtime.toNanoseconds() > stat2.mtime.toNanoseconds();
}

pub fn isOlderThan(io: std.Io, path: []const u8, seconds: i128) !bool {
    const stat = try std.Io.Dir.cwd().statFile(io, path, .{});
    const now = std.Io.Clock.real.now(io).toNanoseconds();
    const age = now - stat.mtime.toNanoseconds();

    return age > (seconds * std.time.ns_per_s);
}

test "file age" {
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
    try io.sleep(.fromNanoseconds(@intCast(10 * std.time.ns_per_ms)), .awake);

    // Create second file
    {
        const file = try std.Io.Dir.cwd().createFile(io, path2, .{});
        defer file.close(io);
    }

    // path2 is newer than path1
    try std.testing.expect(try isNewerThan(io, path2, path1));
}
```

### Waiting for File Creation

Wait for a file to be created:

```zig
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

test "wait for file" {
    const io = std.testing.io;
    const path = "/tmp/test_wait.txt";
    defer std.Io.Dir.cwd().deleteFile(io, path) catch {};

    // Start a background task to create the file
    const thread = try std.Thread.spawn(.{}, struct {
        fn create(io: std.Io, file_path: []const u8) void {
            try io.sleep(.fromNanoseconds(@intCast(200 * std.time.ns_per_ms)), .awake);
            const file = std.Io.Dir.cwd().createFile(io, file_path, .{}) catch return;
            file.close(io);
        }
    }.create, .{path});
    thread.detach();

    // Wait for file creation
    try waitForFile(io, path, 5000);
    try std.testing.expect(pathExists(io, path));
}
```

### Checking Symlinks

Work with symbolic links:

```zig
pub fn isSymlink(io: std.Io, path: []const u8) bool {
    const stat = std.Io.Dir.cwd().statFile(io, path, .{ .follow_symlinks = false }) catch return false;
    return stat.kind == .sym_link;
}

pub fn symlinkTarget(io: std.Io, allocator: std.mem.Allocator, path: []const u8) ![]u8 {
    var buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const len = try std.Io.Dir.cwd().readLink(io, path, &buffer);
    return try allocator.dupe(u8, buffer[0..len]);
}
```

### Safe Existence Check

Handle all error cases explicitly:

```zig
pub fn safeExists(io: std.Io, path: []const u8) !bool {
    std.Io.Dir.cwd().access(io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        error.AccessDenied => return error.PermissionDenied,
        else => return err,
    };
    return true;
}
```

### Checking Multiple Files

Check if multiple files exist:

```zig
pub fn allExist(io: std.Io, paths: []const []const u8) bool {
    for (paths) |path| {
        if (!pathExists(io, path)) {
            return false;
        }
    }
    return true;
}

pub fn anyExists(io: std.Io, paths: []const []const u8) bool {
    for (paths) |path| {
        if (pathExists(io, path)) {
            return true;
        }
    }
    return false;
}

test "multiple files" {
    const io = std.testing.io;
    const path1 = "/tmp/test_multi1.txt";
    const path2 = "/tmp/test_multi2.txt";

    defer std.Io.Dir.cwd().deleteFile(io, path1) catch {};
    defer std.Io.Dir.cwd().deleteFile(io, path2) catch {};

    // Create one file
    {
        const file = try std.Io.Dir.cwd().createFile(io, path1, .{});
        defer file.close(io);
    }

    const paths = [_][]const u8{ path1, path2 };

    try std.testing.expect(!allExist(io, &paths));
    try std.testing.expect(anyExists(io, &paths));
}
```

### Finding First Existing File

Find the first file that exists from a list:

```zig
pub fn findFirstExisting(io: std.Io, paths: []const []const u8) ?[]const u8 {
    for (paths) |path| {
        if (pathExists(io, path)) {
            return path;
        }
    }
    return null;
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
```

### Checking Parent Directory

Verify parent directory exists before creating file:

```zig
pub fn parentDirExists(io: std.Io, path: []const u8) bool {
    const dir = std.fs.path.dirname(path) orelse return true;
    return isDirectory(io, dir);
}

pub fn ensureParentDir(io: std.Io, path: []const u8) !void {
    const dir = std.fs.path.dirname(path) orelse return;

    std.Io.Dir.cwd().createDirPath(io, dir) catch |err| switch (err) {
        error.PathAlreadyExists => return,
        else => return err,
    };
}
```

### Performance Considerations

**Existence checks:**
- `access()` is fastest (doesn't return file info)
- `statFile()` slower but gives file metadata
- Cache results if checking repeatedly

**Best practices:**
```zig
// Good: Check then open
if (fileExists(path)) {
    const file = try std.Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);
    // ...
}

// Better: Just try to open (EAFP style)
const file = std.Io.Dir.cwd().openFile(io, path, .{}) catch |err| switch (err) {
    error.FileNotFound => {
        // Handle missing file
        return;
    },
    else => return err,
};
defer file.close(io);
// File definitely exists here

```

**EAFP (Easier to Ask for Forgiveness than Permission):**
- More efficient (one system call instead of two)
- Handles race conditions better
- Preferred in Zig

### Platform Differences

**Windows:**
- Case-insensitive filesystem (usually)
- Different path separators
- Different file permissions model

**Unix/Linux:**
- Case-sensitive filesystem
- POSIX permissions (rwx)
- Special files (devices, sockets, pipes)

**Cross-platform code:**
```zig
pub fn exists(io: std.Io, path: []const u8) bool {
    const builtin = @import("builtin");

    if (builtin.os.tag == .windows) {
        // Windows-specific checks if needed
        return pathExists(io, path);
    } else {
        // Unix checks
        return pathExists(io, path);
    }
}
```

### Related Functions

- `std.Io.Dir.access()` - Check if path exists
- `std.Io.Dir.statFile()` - Get file metadata
- `std.Io.Dir.openFile()` - Open file (fails if doesn't exist)
- `std.Io.Dir.createDir()` - Create directory
- `std.Io.Dir.deleteFile()` - Delete file
- `std.Io.Dir.readLink()` - Read symlink target
- `std.Io.Dir.path.dirname()` - Get parent directory
