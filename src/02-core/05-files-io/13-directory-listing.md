## Problem

You need to list files and directories, optionally filtering by type or pattern, and sometimes recursively traversing subdirectories.

## Solution

### Basic Listing

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_13.zig:basic_listing}}
```

### Filtered Listing

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_13.zig:filtered_listing}}
```

### Advanced Listing

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_13.zig:advanced_listing}}
```

## Discussion

### Basic Directory Iteration

The simplest way to list directory contents:

```zig
pub fn printDirectory(io: std.Io, path: []const u8) !void {
    var dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
    defer dir.close(io);

    var iter = dir.iterate();
    while (try iter.next()) |entry| {
        std.debug.print("{s}\n", .{entry.name});
    }
}
```

### Filtering by File Type

Separate files from directories:

```zig
pub const DirContents = struct {
    files: [][]const u8,
    directories: [][]const u8,

    /// Frees all allocated memory
    /// The slices were created by toOwnedSlice(), which transfers ownership of
    /// the internal ArrayList buffer to the caller. We must:
    /// 1. Free each individual string (allocated via dupe)
    /// 2. Free the slice itself (allocated by toOwnedSlice)
    pub fn deinit(self: *DirContents, allocator: std.mem.Allocator) void {
        // Free each file path string
        for (self.files) |file| {
            allocator.free(file);
        }
        // Free the files slice itself
        allocator.free(self.files);

        // Free each directory path string
        for (self.directories) |dir| {
            allocator.free(dir);
        }
        // Free the directories slice itself
        allocator.free(self.directories);
    }
};

pub fn listByType(io: std.Io, allocator: std.mem.Allocator, path: []const u8) !DirContents {
    var dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
    defer dir.close(io);

    var files = std.ArrayList([]const u8).empty;
    errdefer {
        for (files.items) |item| {
            allocator.free(item);
        }
        files.deinit(allocator);
    }

    var directories = std.ArrayList([]const u8).empty;
    errdefer {
        for (directories.items) |item| {
            allocator.free(item);
        }
        directories.deinit(allocator);
    }

    var iter = dir.iterate();
    while (try iter.next(io)) |entry| {
        const name = try allocator.dupe(u8, entry.name);
        errdefer allocator.free(name);

        switch (entry.kind) {
            .file => try files.append(allocator, name),
            .directory => try directories.append(allocator, name),
            else => allocator.free(name),
        }
    }

    return DirContents{
        .files = try files.toOwnedSlice(allocator),
        .directories = try directories.toOwnedSlice(allocator),
    };
}
```

### Filtering by Extension

List only files with specific extension:

```zig
pub fn listByExtension(
    io: std.Io,
    allocator: std.mem.Allocator,
    path: []const u8,
    ext: []const u8,
) ![][]const u8 {
    var dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
    defer dir.close(io);

    var entries = std.ArrayList([]const u8).empty;
    errdefer {
        for (entries.items) |item| {
            allocator.free(item);
        }
        entries.deinit(allocator);
    }

    var iter = dir.iterate();
    while (try iter.next(io)) |entry| {
        if (entry.kind != .file) continue;

        const file_ext = std.fs.path.extension(entry.name);
        if (std.mem.eql(u8, file_ext, ext)) {
            const name = try allocator.dupe(u8, entry.name);
            try entries.append(allocator, name);
        }
    }

    return entries.toOwnedSlice(allocator);
}
```

### Recursive Directory Walking

Walk entire directory tree:

```zig
pub fn walkDirectory(
    io: std.Io,
    allocator: std.mem.Allocator,
    path: []const u8,
    results: *std.ArrayList([]const u8),
) !void {
    var dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
    defer dir.close(io);

    var iter = dir.iterate();
    while (try iter.next(io)) |entry| {
        const full_path = try std.fs.path.join(allocator, &[_][]const u8{ path, entry.name });
        errdefer allocator.free(full_path);

        try results.append(allocator, full_path);

        if (entry.kind == .directory) {
            try walkDirectory(io, allocator, full_path, results);
        }
    }
}

pub fn listRecursive(io: std.Io, allocator: std.mem.Allocator, path: []const u8) ![][]const u8 {
    var results = std.ArrayList([]const u8).empty;
    errdefer {
        for (results.items) |item| {
            allocator.free(item);
        }
        results.deinit(allocator);
    }

    try walkDirectory(io, allocator, path, &results);

    return results.toOwnedSlice(allocator);
}
```

### Sorting Directory Entries

Sort entries alphabetically:

```zig
pub fn listSorted(io: std.Io, allocator: std.mem.Allocator, path: []const u8) ![][]const u8 {
    const entries = try listDirectory(io, allocator, path);
    errdefer {
        for (entries) |entry| {
            allocator.free(entry);
        }
        allocator.free(entries);
    }

    std.mem.sort([]const u8, entries, {}, struct {
        fn lessThan(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.lessThan);

    return entries;
}
```

### Getting File Information

Include size and modification time:

```zig
pub const FileInfo = struct {
    name: []const u8,
    size: u64,
    is_dir: bool,
    mtime: i128,

    /// Frees the allocated name string
    pub fn deinit(self: *FileInfo, allocator: std.mem.Allocator) void {
        allocator.free(self.name);
    }
};

pub fn listWithInfo(io: std.Io, allocator: std.mem.Allocator, path: []const u8) ![]FileInfo {
    var dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
    defer dir.close(io);

    var entries = std.ArrayList(FileInfo).empty;
    errdefer {
        for (entries.items) |*item| {
            allocator.free(item.name);
        }
        entries.deinit(allocator);
    }

    var iter = dir.iterate();
    while (try iter.next(io)) |entry| {
        const stat = dir.statFile(io, entry.name, .{}) catch continue;

        const name = try allocator.dupe(u8, entry.name);
        errdefer allocator.free(name);

        try entries.append(allocator, .{
            .name = name,
            .size = stat.size,
            .is_dir = entry.kind == .directory,
            .mtime = stat.mtime.toNanoseconds(),
        });
    }

    return entries.toOwnedSlice(allocator);
}
```

### Pattern Matching

Filter using wildcard patterns:

```zig
pub fn matchesPattern(name: []const u8, pattern: []const u8) bool {
    if (std.mem.indexOf(u8, pattern, "*")) |star_pos| {
        const prefix = pattern[0..star_pos];
        const suffix = pattern[star_pos + 1 ..];

        if (!std.mem.startsWith(u8, name, prefix)) return false;
        if (!std.mem.endsWith(u8, name, suffix)) return false;

        return true;
    }

    return std.mem.eql(u8, name, pattern);
}

pub fn listByPattern(
    io: std.Io,
    allocator: std.mem.Allocator,
    path: []const u8,
    pattern: []const u8,
) ![][]const u8 {
    var dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
    defer dir.close(io);

    var entries = std.ArrayList([]const u8).empty;
    errdefer {
        for (entries.items) |item| {
            allocator.free(item);
        }
        entries.deinit(allocator);
    }

    var iter = dir.iterate();
    while (try iter.next(io)) |entry| {
        if (matchesPattern(entry.name, pattern)) {
            const name = try allocator.dupe(u8, entry.name);
            try entries.append(allocator, name);
        }
    }

    return entries.toOwnedSlice(allocator);
}
```

### Hidden Files

Handle hidden files (Unix-style):

```zig
pub fn isHidden(name: []const u8) bool {
    return name.len > 0 and name[0] == '.';
}

pub fn listVisible(io: std.Io, allocator: std.mem.Allocator, path: []const u8) ![][]const u8 {
    var dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
    defer dir.close(io);

    var entries = std.ArrayList([]const u8).empty;
    errdefer {
        for (entries.items) |item| {
            allocator.free(item);
        }
        entries.deinit(allocator);
    }

    var iter = dir.iterate();
    while (try iter.next(io)) |entry| {
        if (!isHidden(entry.name)) {
            const name = try allocator.dupe(u8, entry.name);
            try entries.append(allocator, name);
        }
    }

    return entries.toOwnedSlice(allocator);
}
```

### Limiting Results

Limit number of entries returned:

```zig
pub fn listN(io: std.Io, allocator: std.mem.Allocator, path: []const u8, max_count: usize) ![][]const u8 {
    var dir = try std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true });
    defer dir.close(io);

    var entries = std.ArrayList([]const u8).empty;
    errdefer {
        for (entries.items) |item| {
            allocator.free(item);
        }
        entries.deinit(allocator);
    }

    var iter = dir.iterate();
    var count: usize = 0;
    while (try iter.next(io)) |entry| {
        if (count >= max_count) break;

        const name = try allocator.dupe(u8, entry.name);
        try entries.append(allocator, name);
        count += 1;
    }

    return entries.toOwnedSlice(allocator);
}
```

### Error Handling

Handle common directory errors:

```zig
pub fn safeListing(io: std.Io, allocator: std.mem.Allocator, path: []const u8) ![][]const u8 {
    var dir = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch |err| switch (err) {
        error.FileNotFound => return error.DirectoryNotFound,
        error.NotDir => return error.NotADirectory,
        error.AccessDenied => return error.PermissionDenied,
        else => return err,
    };
    defer dir.close(io);

    var entries = std.ArrayList([]const u8).empty;
    errdefer {
        for (entries.items) |item| {
            allocator.free(item);
        }
        entries.deinit(allocator);
    }

    var iter = dir.iterate();
    while (try iter.next(io)) |entry| {
        const name = try allocator.dupe(u8, entry.name);
        try entries.append(allocator, name);
    }

    return entries.toOwnedSlice(allocator);
}
```

### Performance Considerations

**Iterator vs. Reading All:**
- `iterate()` is memory-efficient for large directories
- Process entries one at a time
- Can stop early if needed

**Caching:**
```zig
// Cache directory listing
var cached_entries: ?[][]const u8 = null;

pub fn getCachedListing(io: std.Io, allocator: std.mem.Allocator, path: []const u8) ![][]const u8 {
    if (cached_entries) |entries| {
        return entries;
    }

    cached_entries = try listDirectory(io, allocator, path);
    return cached_entries.?;
}
```

### Platform Differences

**Entry ordering:**
- Order is filesystem-dependent
- Not guaranteed to be alphabetical
- Sort explicitly if order matters

**Hidden files:**
- Unix: Start with `.`
- Windows: Have hidden attribute
- Use platform-specific checks for full support

### Related Functions

- `std.Io.Dir.iterate()` - Iterate directory entries
- `std.Io.Dir.walk()` - Recursive directory walker
- `std.Io.Dir.statFile()` - Get file metadata
- `std.Io.Dir.path.extension()` - Get file extension
- `std.Io.Dir.path.basename()` - Get filename without path
- `std.mem.sort()` - Sort entries
