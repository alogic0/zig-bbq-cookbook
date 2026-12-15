// Recipe 5.21: File positions and buffering in Zig 0.17.1
const std = @import("std");
const testing = std.testing;

// ANCHOR: write_then_read_wrong
/// Streaming operations share the operating system's file offset.
pub fn streamingWriteThenRead(io: std.Io, file: std.Io.File, buffer: []u8) !usize {
    try file.writeStreamingAll(io, "Hello, Zig!");
    // The write advanced the shared offset to EOF, so this reports EndOfStream.
    return file.readStreaming(io, &.{buffer});
}

/// A positional read starts at the supplied offset, independently of streaming I/O.
pub fn readFromBeginning(io: std.Io, file: std.Io.File, buffer: []u8) !usize {
    return file.readPositionalAll(io, buffer, 0);
}
// ANCHOR_END: write_then_read_wrong

// ANCHOR: missing_read_permission
/// Request read access when creating a file that will also be read.
pub fn createReadable(io: std.Io, dir: std.Io.Dir, path: []const u8) !std.Io.File {
    return dir.createFile(io, path, .{ .read = true });
}
// ANCHOR_END: missing_read_permission

// ANCHOR: buffering_gotchas
pub fn writeBuffered(io: std.Io, file: std.Io.File) !void {
    var buffer: [4096]u8 = undefined;
    var file_writer = file.writer(io, &buffer);
    try file_writer.interface.writeAll("Important data\n");
    // Closing File does not flush a separate Writer's buffer.
    try file_writer.interface.flush();
}

pub fn firstLine(io: std.Io, file: std.Io.File, output: []u8) ![]u8 {
    var buffer: [4096]u8 = undefined;
    var file_reader = file.reader(io, &buffer);
    // File.reader starts at offset zero. Its buffer owns the returned line.
    const line = try file_reader.interface.takeDelimiter('\n') orelse return output[0..0];
    if (line.len > output.len) return error.NoSpaceLeft;
    @memcpy(output[0..line.len], line);
    return output[0..line.len];
}
// ANCHOR_END: buffering_gotchas

// ANCHOR: position_tracking
/// Keep a logical position when mixing reads and writes on a regular file.
pub const PositionTracker = struct {
    file: std.Io.File,
    position: u64 = 0,

    pub fn write(self: *PositionTracker, io: std.Io, bytes: []const u8) !void {
        try self.file.writePositionalAll(io, bytes, self.position);
        self.position += bytes.len;
    }

    pub fn read(self: *PositionTracker, io: std.Io, buffer: []u8) !usize {
        const n = try self.file.readPositionalAll(io, buffer, self.position);
        self.position += n;
        return n;
    }

    pub fn seekTo(self: *PositionTracker, offset: u64) void {
        self.position = offset;
    }
};
// ANCHOR_END: position_tracking

// ANCHOR: append_gotcha
/// For a file owned by one writer, append at its current size.
/// A stat followed by a write is not atomic with respect to other writers.
pub fn appendAndRead(io: std.Io, file: std.Io.File, buffer: []u8) !usize {
    const end = (try file.stat(io)).size;
    try file.writePositionalAll(io, "\nNew line", end);
    return file.readPositionalAll(io, buffer, 0);
}
// ANCHOR_END: append_gotcha

// ANCHOR: partial_read_gotcha
/// readStreaming may return fewer bytes than requested without reaching EOF.
/// A Reader can collect an entire fixed-size header, reporting EndOfStream if short.
pub fn readHeader(reader: *std.Io.Reader) ![4]u8 {
    var header: [4]u8 = undefined;
    try reader.readSliceAll(&header);
    return header;
}
// ANCHOR_END: partial_read_gotcha

test "streaming offset and positional reads are independent" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try createReadable(io, tmp.dir, "data");
    defer file.close(io);
    var buf: [64]u8 = undefined;
    try testing.expectError(error.EndOfStream, streamingWriteThenRead(io, file, &buf));
    const n = try readFromBeginning(io, file, &buf);
    try testing.expectEqualStrings("Hello, Zig!", buf[0..n]);
    try testing.expectError(error.EndOfStream, file.readStreaming(io, &.{&buf}));
}

test "flush a writer before reading its output" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try createReadable(io, tmp.dir, "data");
    defer file.close(io);
    try writeBuffered(io, file);
    var buf: [64]u8 = undefined;
    try testing.expectEqualStrings("Important data", try firstLine(io, file, &buf));
}

test "unflushed bytes remain in the writer" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try createReadable(io, tmp.dir, "data");
    defer file.close(io);
    var buf: [64]u8 = undefined;
    var writer = file.writer(io, &buf);
    try writer.interface.writeAll("pending");
    try testing.expectEqual(0, (try file.stat(io)).size);
    try writer.interface.flush();
    try testing.expectEqual(7, (try file.stat(io)).size);
}

test "logical position supports overwrites and append" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try createReadable(io, tmp.dir, "data");
    defer file.close(io);
    var cursor: PositionTracker = .{ .file = file };
    try cursor.write(io, "Start");
    try testing.expectEqual(5, cursor.position);
    cursor.seekTo(0);
    try cursor.write(io, "Begin");
    try cursor.write(io, "End");
    cursor.seekTo(0);
    var buf: [32]u8 = undefined;
    const n = try cursor.read(io, &buf);
    try testing.expectEqualStrings("BeginEnd", buf[0..n]);
    try testing.expectEqual(n, cursor.position);
}

test "truncation leaves logical positions unchanged" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try createReadable(io, tmp.dir, "data");
    defer file.close(io);
    var cursor: PositionTracker = .{ .file = file };
    try cursor.write(io, "Hello, World!");
    try file.setLength(io, 5);
    try testing.expectEqual(13, cursor.position);
    var buf: [32]u8 = undefined;
    try testing.expectEqual(0, try cursor.read(io, &buf));
    cursor.seekTo(0);
    const n = try cursor.read(io, &buf);
    try testing.expectEqualStrings("Hello", buf[0..n]);
}

test "read after append starts at an explicit offset" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try createReadable(io, tmp.dir, "data");
    defer file.close(io);
    try file.writeStreamingAll(io, "Original");
    var buf: [64]u8 = undefined;
    const n = try appendAndRead(io, file, &buf);
    try testing.expectEqualStrings("Original\nNew line", buf[0..n]);
}

test "exact header read rejects truncated input" {
    var complete = std.Io.Reader.fixed("HEADmore");
    try testing.expectEqualStrings("HEAD", &(try readHeader(&complete)));
    var partial = std.Io.Reader.fixed("HE");
    try testing.expectError(error.EndOfStream, readHeader(&partial));
}
