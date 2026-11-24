## Problem

You need to create temporary files or directories for testing or temporary storage that are automatically cleaned up and have unique names to avoid conflicts.

## Solution

### Basic Temp Files

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_17.zig:basic_temp_files}}
```

### Self Deleting

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_17.zig:self_deleting}}
```

### Cleanup Helpers

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_17.zig:cleanup_helpers}}
```

## Discussion

### Using Testing Temporary Directory

For unit tests, use `std.testing.tmpDir`:

```zig
pub fn createTestTempDir() !std.testing.TmpDir {
    return std.testing.tmpDir(.{});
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
```

### Creating Unique Temp Files

Generate unique filenames:

```zig
pub fn makeTempPath(io: std.Io, allocator: std.mem.Allocator, dir: []const u8, prefix: []const u8) ![]u8 {
    var prng = std.Random.DefaultPrng.init(@intCast(std.Io.Clock.real.now(io).toMilliseconds()));
    const random = prng.random();

    var buf: [32]u8 = undefined;
    const random_part = std.fmt.bufPrint(&buf, "{x}", .{random.int(u64)}) catch unreachable;

    return std.fmt.allocPrint(allocator, "{s}/{s}_{s}", .{ dir, prefix, random_part });
}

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
```

### Temporary Directories

Create temp directories:

```zig
pub fn createTempDir(io: std.Io, allocator: std.mem.Allocator, prefix: []const u8) ![]u8 {
    const path = try makeTempPath(io, allocator, "/tmp", prefix);
    errdefer allocator.free(path);

    try std.Io.Dir.cwd().createDir(io, path, .default_dir);

    return path;
}

pub fn removeTempDir(io: std.Io, path: []const u8) !void {
    try std.Io.Dir.cwd().deleteTree(io, path);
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
```

### Self-Deleting Temp File

File that deletes itself on close:

```zig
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

test "self-deleting file" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    var temp = try SelfDeletingFile.create(io, allocator, "self_delete");
    defer temp.deinit(io);

    try temp.writeAll(io, "Auto-deleted");

    const stat = try std.Io.Dir.cwd().statFile(io, temp.path, .{});
    try std.testing.expect(stat.kind == .file);
}
```

### Temporary File with Content

Create temp file with initial content:

```zig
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
```

### Named Temporary File

Create temp file that preserves extension:

```zig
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

test "named temp file" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const temp = try createNamedTempFile(io, allocator, "myfile", "txt");
    defer temp.file.close(io);
    defer allocator.free(temp.path);
    defer std.Io.Dir.cwd().deleteFile(io, temp.path) catch {};

    try std.testing.expect(std.mem.endsWith(u8, temp.path, ".txt"));
}
```

### Atomic Temp File Creation

Safely create temp file that doesn't already exist:

```zig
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

test "unique temp file" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const temp = try createUniqueTempFile(io, allocator, "unique", 10);
    defer temp.file.close(io);
    defer allocator.free(temp.path);
    defer std.Io.Dir.cwd().deleteFile(io, temp.path) catch {};

    try temp.file.writeStreamingAll(io, "Unique file");
}
```

### Temporary Directory Iterator

Iterate over temp dir contents:

```zig
pub fn iterateTempDir(tmp: *std.testing.TmpDir) !void {
    var iter = tmp.dir.iterate();
    while (try iter.next()) |entry| {
        std.debug.print("Entry: {s}\n", .{entry.name});
    }
}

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
```

### Cleanup Helpers

Safe cleanup of temp resources:

```zig
pub fn cleanupTempFile(io: std.Io, path: []const u8, allocator: std.mem.Allocator) void {
    std.Io.Dir.cwd().deleteFile(io, path) catch {};
    allocator.free(path);
}

pub fn cleanupTempDir(io: std.Io, path: []const u8, allocator: std.mem.Allocator) void {
    std.Io.Dir.cwd().deleteTree(io, path) catch {};
    allocator.free(path);
}
```

### Platform-Specific Temp Directories

Get platform temp directory:

```zig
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

test "get temp dir" {
    const allocator = std.testing.allocator;

    const temp_dir = try getTempDir(.empty, allocator);
    defer allocator.free(temp_dir);

    try std.testing.expect(temp_dir.len > 0);
}
```

### Memory-Based Temporary Files

Use memory instead of disk (Linux):

```zig
pub fn createMemoryTempFile() !std.Io.File {
    const builtin = @import("builtin");
    if (builtin.os.tag == .linux) {
        const fd = try std.posix.memfd_create("memtemp", 0);
        return std.Io.File{ .handle = fd, .flags = .{ .nonblocking = false } };
    } else {
        return error.NotSupported;
    }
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
```

### Best Practices

**Temp file naming:**
- Include timestamp or random component
- Use descriptive prefixes
- Preserve extensions when needed
- Check for conflicts with `exclusive` flag

**Cleanup:**
```zig
// Always cleanup temp resources
var tmp = try std.testing.tmpDir(.{});
defer tmp.cleanup(); // Automatically removes directory and contents

// For manual temp files
const temp = try createTempFile(io, allocator, "prefix");
defer temp.file.close(io);
defer allocator.free(temp.path);
defer std.Io.Dir.cwd().deleteFile(io, temp.path) catch {}; // Ignore errors

```

**Security:**
- Use `exclusive` flag to prevent race conditions
- Set appropriate permissions
- Clean up on all error paths with `errdefer`
- Don't use predictable names

**Testing:**
- Use `std.testing.tmpDir` for tests
- Clean up in `defer` blocks
- Test cleanup failure paths

### Related Functions

- `std.testing.tmpDir()` - Create temporary test directory
- `std.testing.TmpDir.cleanup()` - Clean up temp directory
- `std.Io.Dir.cwd().createFile()` - Create file
- `std.Io.Dir.cwd().createDir()` - Create directory
- `std.Io.Dir.cwd().deleteFile()` - Delete file
- `std.Io.Dir.cwd().deleteTree()` - Delete directory recursively
- `std.posix.memfd_create()` - Create memory-backed file (Linux)
- `std.process.Environ.getAlloc()` - Get environment variable
- `std.Random` - Generate random values
- `std.Io.Clock.real.now(io).toMilliseconds()` - Get current timestamp
