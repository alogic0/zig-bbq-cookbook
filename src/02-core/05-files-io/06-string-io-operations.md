## Problem

You want to use I/O operations (readers and writers) on in-memory string data instead of files, useful for testing, parsing, or building formatted output.

## Solution

### String Buffer I/O

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_6.zig:string_buffer_io}}
```

### Binary Buffers

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_6.zig:binary_buffers}}
```

## Original Solution

Use `std.Io.Reader.fixed` and `std.Io.Writer.fixed` to create an I/O interface over a byte buffer.

## Discussion

### Fixed Buffer Streams

A fixed writer stores bytes in a supplied buffer. Create a separate fixed reader over the initialized bytes when you want to read them:

```zig
var buffer: [256]u8 = undefined;
var writer = std.Io.Writer.fixed(&buffer);
try writer.writeAll("hello");
var reader = std.Io.Reader.fixed(writer.buffered());
const first = try reader.takeByte(); // 'h'

```

The stream maintains a position that advances as you read or write:

```zig
var buf: [50]u8 = undefined;
var fbs = std.Io.Writer.fixed(&buf);
const writer = &fbs;

try writer.writeAll("First");
try writer.writeAll(" Second");

const written = fbs.buffered();
// written is "First Second"

```

### Reading from String Buffers

You can treat existing string data as a readable stream:

```zig
pub fn parseFromString(data: []const u8) !u32 {
    var fbs = std.Io.Reader.fixed(data);
    const reader = &fbs;

    // Read line by line
    const line = (try reader.takeDelimiter('\n')) orelse return error.EndOfStream;

    return try std.fmt.parseInt(u32, line, 10);
}

test "parse from string" {
    const data = "42\nmore data";
    const value = try parseFromString(data);
    try std.testing.expectEqual(@as(u32, 42), value);
}
```

### Writing to String Buffers

Build formatted strings using writer operations:

```zig
pub fn formatMessage(io: std.Io, allocator: std.mem.Allocator, level: []const u8, text: []const u8) ![]u8 {
    var buffer: [512]u8 = undefined;
    var fbs = std.Io.Writer.fixed(&buffer);
    const writer = &fbs;

    const timestamp = std.Io.Clock.real.now(io).toSeconds();
    try writer.print("[{d}] {s}: {s}", .{ timestamp, level, text });

    return try allocator.dupe(u8, fbs.buffered());
}
```

### Seeking Within Buffers

You can manipulate the stream position for random access:

```zig
test "seeking in buffer" {
    var buffer: [100]u8 = undefined;
    var fbs = std.Io.Writer.fixed(&buffer);
    const writer = &fbs;

    // Write data
    try writer.writeAll("0123456789");

    // Seek to position 5
    fbs.end = 5;

    // Overwrite from position 5
    try writer.writeAll("ABCDE");

    const written = fbs.buffered();
    try std.testing.expectEqualStrings("01234ABCDE", written);
}
```

Reset to read what was written:

```zig
test "write then read" {
    var buffer: [100]u8 = undefined;
    var fbs = std.Io.Writer.fixed(&buffer);

    // Write data
    const writer = &fbs;
    try writer.writeAll("test data");

    // Get what was written
    const written = fbs.buffered();

    // Create new stream over written data for reading
    var read_fbs = std.Io.Reader.fixed(written);
    const reader = &read_fbs;
    var read_buf: [10]u8 = undefined;
    const bytes_read = try reader.readSliceShort(&read_buf);

    try std.testing.expectEqualStrings("test data", read_buf[0..bytes_read]);
}
```

### Practical Use Cases

**Building Complex Strings:**

```zig
pub fn buildReport(allocator: std.mem.Allocator, items: []const Item) ![]u8 {
    var buffer: [4096]u8 = undefined;
    var fbs = std.Io.Writer.fixed(&buffer);
    const writer = &fbs;

    try writer.writeAll("REPORT\n");
    try writer.writeAll("======\n\n");

    for (items, 0..) |item, i| {
        try writer.print("{d}. {s}: ${d:.2}\n", .{ i + 1, item.name, item.price });
    }

    try writer.writeAll("\n");

    return try allocator.dupe(u8, fbs.buffered());
}
```

**Testing I/O Code:**

```zig
fn writeData(writer: anytype, value: u32) !void {
    try writer.print("Value: {d}\n", .{value});
}

test "writeData output" {
    var buffer: [100]u8 = undefined;
    var fbs = std.Io.Writer.fixed(&buffer);

    try writeData(&fbs, 42);

    try std.testing.expectEqualStrings("Value: 42\n", fbs.buffered());
}
```

**Parsing Binary Data from Memory:**

```zig
pub fn parseHeader(data: []const u8) !struct { magic: u32, version: u16 } {
    var fbs = std.Io.Reader.fixed(data);
    const reader = &fbs;

    var buf: [4]u8 = undefined;
    _ = try reader.readSliceShort(&buf);
    const magic = std.mem.readInt(u32, &buf, .little);

    var buf2: [2]u8 = undefined;
    _ = try reader.readSliceShort(&buf2);
    const version = std.mem.readInt(u16, &buf2, .little);

    return .{ .magic = magic, .version = version };
}
```

**Building Binary Data in Memory:**

```zig
pub fn buildPacket(allocator: std.mem.Allocator, msg_type: u8, payload: []const u8) ![]u8 {
    var buffer: [1024]u8 = undefined;
    var fbs = std.Io.Writer.fixed(&buffer);
    const writer = &fbs;

    // Write header
    try writer.writeByte(msg_type);

    var len_buf: [2]u8 = undefined;
    std.mem.writeInt(u16, &len_buf, @intCast(payload.len), .little);
    try writer.writeAll(&len_buf);

    // Write payload
    try writer.writeAll(payload);

    return try allocator.dupe(u8, fbs.buffered());
}
```

### Dynamic vs Fixed Buffers

For dynamic growth, use `std.ArrayList(u8)`:

```zig
test "dynamic string building" {
    const allocator = std.testing.allocator;
    var list: std.ArrayList(u8) = .empty;
    defer list.deinit(allocator);

    var i: u32 = 0;
    while (i < 10) : (i += 1) {
        try list.print(allocator, "{d} ", .{i});
    }

    const result = try list.toOwnedSlice(allocator);
    defer allocator.free(result);

    try std.testing.expectEqualStrings("0 1 2 3 4 5 6 7 8 9 ", result);
}
```

Fixed buffers are stack-allocated and faster but have size limits. Dynamic buffers grow as needed but require an allocator.

### Error Handling

Fixed buffer streams can fail if you exceed capacity:

```zig
test "buffer overflow" {
    var buffer: [10]u8 = undefined;
    var fbs = std.Io.Writer.fixed(&buffer);
    const writer = &fbs;

    const result = writer.writeAll("This is too long");
    try std.testing.expectError(error.WriteFailed, result);
}
```

### Comparison with Other Approaches

**Fixed Buffer Stream:**
- Stack-allocated, fast
- Fixed capacity
- Supports seek operations
- Best for bounded output

**ArrayList Writer:**
- Heap-allocated, slower
- Dynamic growth
- No seek support
- Best for unbounded output

**Direct Buffer Manipulation:**
```zig
// Manual approach
var buffer: [100]u8 = undefined;
var pos: usize = 0;

const text = "Hello";
@memcpy(buffer[pos..][0..text.len], text);
pos += text.len;
```

Using streams is more idiomatic and composable with generic writer code.

### Related Functions

- `std.Io.Reader.fixed()` or `std.Io.Writer.fixed()` - Create stream over fixed buffer
- `std.Io.Writer.Allocating` - Dynamic buffer writer
- `std.Io.Writer.Discarding` - Count output without retaining it
- `std.Io.Reader.stream()` - Transfer with an explicit byte limit
