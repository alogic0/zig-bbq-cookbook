## Problem

You need to read text from a file or write text to a file efficiently, handling line-by-line processing or bulk data operations.

## Solution

### Writing and Reading Text

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_1.zig:write_read_text}}
```

### Line Processing

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_1.zig:line_processing}}
```

### Stream Transform

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_1.zig:stream_transform}}
```

## Original Solution

Use Zig's `std.Io.Dir` module to open files, and wrap file handles with buffered readers and writers for efficient I/O operations.

### Writing Text to a File

```zig
const std = @import("std");

pub fn writeTextFile(io: std.Io, path: []const u8, content: []const u8) !void {
    const file = try std.Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);

    var write_buf: [4096]u8 = undefined;
    var file_writer = file.writer(io, &write_buf);
    const writer = &file_writer.interface;

    try writer.writeAll(content);
    try writer.flush();
}

// Usage
try writeTextFile(io, "output.txt", "Hello, Zig!\nThis is a test.\n");
```

### Reading Text from a File

```zig
pub fn readTextFile(
    io: std.Io,
    allocator: std.mem.Allocator,
    path: []const u8,
) ![]u8 {
    const file = try std.Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);

    const file_size = (try file.stat(io)).size;
    const buffer = try allocator.alloc(u8, file_size);

    const bytes_read = try (read_bytes: {
        var raw_reader = file.readerStreaming(io, &.{});
        break :read_bytes raw_reader.interface.readSliceShort(buffer);
    });
    return buffer[0..bytes_read];
}

// Usage
const content = try readTextFile(io, allocator, "input.txt");
defer allocator.free(content);
std.debug.print("File content:\n{s}\n", .{content});
```

### Reading Line by Line

```zig
pub fn readLines(
    io: std.Io,
    allocator: std.mem.Allocator,
    path: []const u8,
) !void {
    const file = try std.Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);

    var read_buf: [4096]u8 = undefined;
    var file_reader = file.reader(io, &read_buf);
    const reader = &file_reader.interface;

    var line_writer = std.Io.Writer.Allocating.init(allocator);
    defer line_writer.deinit();

    var line_num: usize = 1;

    while (true) {
        _ = reader.streamDelimiter(&line_writer.writer, '\n') catch |err| {
            if (err == error.EndOfStream) break else return err;
        };
        _ = reader.toss(1); // Skip newline

        std.debug.print("Line {}: {s}\n", .{ line_num, line_writer.written() });
        line_num += 1;
        line_writer.clearRetainingCapacity();
    }
}
```

### Writing Line by Line with Formatting

```zig
pub fn writeFormattedLines(
    io: std.Io,
    path: []const u8,
    data: []const i32,
) !void {
    const file = try std.Io.Dir.cwd().createFile(io, path, .{});
    defer file.close(io);

    var write_buf: [4096]u8 = undefined;
    var file_writer = file.writer(io, &write_buf);
    const writer = &file_writer.interface;

    for (data, 0..) |value, i| {
        try writer.print("Item {}: {}\n", .{ i, value });
    }

    try writer.flush();
}
```

### Reading and Processing Large Files

```zig
pub fn processLargeFile(
    io: std.Io,
    allocator: std.mem.Allocator,
    input_path: []const u8,
    output_path: []const u8,
) !usize {
    const input = try std.Io.Dir.cwd().openFile(io, input_path, .{});
    defer input.close(io);

    const output = try std.Io.Dir.cwd().createFile(io, output_path, .{});
    defer output.close(io);

    var read_buf: [4096]u8 = undefined;
    var write_buf: [4096]u8 = undefined;

    var input_reader = input.reader(io, &read_buf);
    var output_writer = output.writer(io, &write_buf);

    const reader = &input_reader.interface;
    const writer = &output_writer.interface;

    var line_count: usize = 0;
    var line_writer = std.Io.Writer.Allocating.init(allocator);
    defer line_writer.deinit();

    while (true) {
        _ = reader.streamDelimiter(&line_writer.writer, '\n') catch |err| {
            if (err == error.EndOfStream) break else return err;
        };
        _ = reader.toss(1); // Skip newline

        line_count += 1;

        // Transform: convert to uppercase
        const line = line_writer.written();
        for (line) |c| {
            const upper = if (c >= 'a' and c <= 'z') c - 32 else c;
            try writer.writeByte(upper);
        }
        try writer.writeByte('\n');
        line_writer.clearRetainingCapacity();
    }

    // Handle last line if no trailing newline
    if (line_writer.written().len > 0) {
        line_count += 1;
        const line = line_writer.written();
        for (line) |c| {
            const upper = if (c >= 'a' and c <= 'z') c - 32 else c;
            try writer.writeByte(upper);
        }
        try writer.writeByte('\n');
    }

    try writer.flush();
    return line_count;
}
```

## Discussion

### Zig 0.17.1 I/O API

The examples use Zig 0.17.1's explicit I/O interfaces:

- **Explicit I/O and buffers**: Pass `io` and a buffer to `file.reader(io, &buffer)` and `file.writer(io, &buffer)`
- **Access via interface**: Get the reader/writer interface with `&file_reader.interface`
- **Manual flushing**: Always call `.flush()` on writers to ensure data is written
- **Line reading**: `reader.takeDelimiter('\n')` consumes the delimiter and returns a borrowed slice. Copy it before the next operation if it must remain valid.
- **Containers**: Initialize `std.ArrayList(T)` with `.empty` and pass the allocator to operations that allocate or release storage.

Keep the reader or writer and its buffer alive while using the interface. A file reader uses positional reads by default; use `readerStreaming` for pipes and other streams.

### Buffered I/O Benefits

Buffered readers and writers significantly improve performance by reducing the number of system calls. Instead of reading or writing one byte at a time, they work with larger chunks of data.

**Without buffering:**
- Each `readByte()` or `writeByte()` call triggers a system call
- Extremely slow for large files
- High overhead

**With buffering:**
- Data is read/written in blocks (typically 4KB)
- Dramatically reduces system calls
- Much better performance

### Buffer Sizes

The caller supplies the buffer and chooses its size. For example, this reader uses 8 KiB:

```zig
var buffer: [8192]u8 = undefined;
var file_reader = file.reader(io, &buffer);
const reader = &file_reader.interface;
```

### Error Handling

File operations can fail for many reasons:

- File doesn't exist (`error.FileNotFound`)
- Permission denied (`error.AccessDenied`)
- Disk full (`error.NoSpaceLeft`)
- I/O errors (`error.InputOutput`)

Always handle errors explicitly with `try`, `catch`, or proper error propagation:

```zig
const file = std.Io.Dir.cwd().openFile(io, path, .{}) catch |err| {
    std.debug.print("Failed to open {s}: {}\n", .{ path, err });
    return err;
};
```

### Memory Management

When reading entire files into memory:

1. Always free allocated memory with `defer allocator.free(content)`
2. Be aware of file sizes before allocating
3. Consider streaming for very large files
4. Use `ArenaAllocator` for batch processing

```zig
var arena = std.heap.ArenaAllocator.init(allocator);
defer arena.deinit();
const arena_alloc = arena.allocator();

// All allocations cleaned up together
const content1 = try readTextFile(io, arena_alloc, "file1.txt");
const content2 = try readTextFile(io, arena_alloc, "file2.txt");
// No individual frees needed

```

### Line Endings

Zig treats `\n` as the line delimiter. For cross-platform text files:

- Unix/Linux/macOS: `\n` (LF)
- Windows: `\r\n` (CRLF)
- Old Mac: `\r` (CR)

To handle Windows-style line endings:

```zig
const trimmed = std.mem.trimEnd(u8, line, "\r");
```

### File Modes

When creating files, specify the mode:

```zig
// Truncate existing file (default)
const file = try std.Io.Dir.cwd().createFile(io, path, .{});

// Append to existing file
const file = try std.Io.Dir.cwd().openFile(io, path, .{
    .mode = .write_only,
});
try file.seekFromEnd(0);

// Create only if doesn't exist
const file = try std.Io.Dir.cwd().createFile(io, path, .{
    .exclusive = true,
});
```

### Reading Strategies

Choose the right strategy based on your needs:

**Full file read** - Good for small to medium files:
```zig
var file_reader = file.reader(io, &.{});
const content = try file_reader.interface.allocRemaining(allocator, .limited(max_size));
```

**Line by line** - Best for large files or when processing sequentially:
```zig
while (try reader.takeDelimiter('\n')) |line| {
    // Process line
}
```

**Fixed chunks** - For binary data or custom processing:
```zig
const bytes_read = try reader.readSliceShort(buffer);
```

### Performance Considerations

`std.Io.Reader` works with buffered input and can search for delimiters within that buffer. Choose a buffer large enough for expected lines, copy borrowed slices only when their lifetime must extend, and measure on representative data before changing the read strategy. `readSliceShort` fills the requested slice or stops at EOF; use its returned count to select initialized bytes.

### Comparison with Other Languages

**Python:**
```python
# Read entire file
with open('file.txt', 'r') as f:
    content = f.read()

# Line by line
with open('file.txt', 'r') as f:
    for line in f:
        print(line)
```

**Zig's approach** makes resource management explicit with `defer file.close(io)`, propagates errors, and lets the caller choose buffers and allocation limits.

## See Also

- [`code/02-core/05-files-io/recipe_5_1.zig`](../../../code/02-core/05-files-io/recipe_5_1.zig) - Full implementations and tests
- [Recipe 5.2: Printing to a file](02-printing-to-file.md)
- [Recipe 5.4: Reading and writing binary data](04-binary-data.md)
- [Recipe 5.6: Performing I/O operations on a string](06-string-io-operations.md)
