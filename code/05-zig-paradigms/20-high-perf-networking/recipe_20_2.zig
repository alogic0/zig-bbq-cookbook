// Recipe 20.2: File transfers with Zig 0.17.1
const std = @import("std");
const testing = std.testing;

// ANCHOR: sendfile_basic
/// The writer selects a native sendfile operation when its backend supports it.
/// sendFileAll also handles partial transfers and falls back to buffered reads.
pub fn sendFile(io: std.Io, writer: *std.Io.Writer, file: std.Io.File, offset: u64, count: usize) !usize {
    var buffer: [8192]u8 = undefined;
    var reader = file.reader(io, &buffer);
    try reader.seekTo(offset);
    const sent = try writer.sendFileAll(&reader, .limited(count));
    try writer.flush();
    return sent;
}
// ANCHOR_END: sendfile_basic

// ANCHOR: static_file_server
pub const StaticFileServer = struct {
    root: std.Io.Dir,

    pub fn init(io: std.Io, root_path: []const u8) !StaticFileServer {
        return .{ .root = try std.Io.Dir.cwd().openDir(io, root_path, .{}) };
    }
    pub fn deinit(self: *StaticFileServer, io: std.Io) void {
        self.root.close(io);
    }

    /// The caller supplies a trusted path relative to root, not a raw HTTP URL.
    pub fn serveFile(self: *StaticFileServer, io: std.Io, stream: std.Io.net.Stream, path: []const u8) !void {
        const file = try self.root.openFile(io, path, .{});
        defer file.close(io);
        const size = (try file.stat(io)).size;
        var buffer: [8192]u8 = undefined;
        var writer = stream.writer(io, &buffer);
        try writer.interface.print("HTTP/1.1 200 OK\r\nContent-Length: {d}\r\nConnection: close\r\n\r\n", .{size});
        const sent = try sendFile(io, &writer.interface, file, 0, @intCast(size));
        if (sent != size) return error.FileChanged;
    }
};
// ANCHOR_END: static_file_server

// ANCHOR: splice_pipes
// Linux-specific libc binding. Compile this recipe with libc linked.
extern "c" fn splice(c_int, ?*i64, c_int, ?*i64, usize, c_uint) isize;

pub fn spliceSockets(in_fd: std.posix.fd_t, out_fd: std.posix.fd_t, length: usize) !usize {
    if (@import("builtin").os.tag != .linux) return error.UnsupportedPlatform;
    var pipe: [2]std.posix.fd_t = undefined;
    if (std.c.pipe(&pipe) < 0) return error.PipeFailed;
    defer _ = std.c.close(pipe[0]);
    defer _ = std.c.close(pipe[1]);
    var total: usize = 0;
    while (total < length) {
        const count = splice(in_fd, null, pipe[1], null, length - total, 0);
        if (count < 0) {
            if (std.c.errno(count) == .INTR) continue;
            return error.SpliceFailed;
        }
        if (count == 0) break;
        var pending: usize = @intCast(count);
        while (pending > 0) {
            const written = splice(pipe[0], null, out_fd, null, pending, 0);
            if (written < 0) {
                if (std.c.errno(written) == .INTR) continue;
                return error.SpliceFailed;
            }
            if (written == 0) return error.NoProgress;
            pending -= @intCast(written);
            total += @intCast(written);
        }
    }
    return total;
}
// ANCHOR_END: splice_pipes

// ANCHOR: chunked_transfer
pub const ChunkedFileTransfer = struct {
    file: std.Io.File,
    chunk_size: usize,
    total_size: usize,
    bytes_sent: usize = 0,

    pub fn init(io: std.Io, file: std.Io.File, chunk_size: usize) !ChunkedFileTransfer {
        if (chunk_size == 0) return error.InvalidChunkSize;
        return .{ .file = file, .chunk_size = chunk_size, .total_size = @intCast((try file.stat(io)).size) };
    }
    pub fn sendChunk(self: *ChunkedFileTransfer, io: std.Io, writer: *std.Io.Writer) !bool {
        if (self.bytes_sent == self.total_size) return false;
        const count = @min(self.chunk_size, self.total_size - self.bytes_sent);
        const sent = try sendFile(io, writer, self.file, self.bytes_sent, count);
        if (sent == 0) return error.FileChanged;
        self.bytes_sent += sent;
        return self.bytes_sent < self.total_size;
    }
    pub fn progress(self: ChunkedFileTransfer) f32 {
        if (self.total_size == 0) return 1;
        return @as(f32, @floatFromInt(self.bytes_sent)) / @as(f32, @floatFromInt(self.total_size));
    }
};
// ANCHOR_END: chunked_transfer

// ANCHOR: mmap_send
/// Mapping avoids a separate read buffer, but writing mapped bytes to a socket
/// does not itself guarantee a zero-copy transfer.
pub fn mmapSend(io: std.Io, writer: *std.Io.Writer, file: std.Io.File) !void {
    const size: usize = @intCast((try file.stat(io)).size);
    if (size == 0) return;
    var mapping = try std.Io.File.MemoryMap.create(io, file, .{ .len = size, .protection = .{ .read = true } });
    defer mapping.destroy(io);
    try writer.writeAll(mapping.memory);
    try writer.flush();
}
// ANCHOR_END: mmap_send

test "file transfer offset, length, and EOF" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try tmp.dir.createFile(io, "file", .{ .read = true });
    defer file.close(io);
    try file.writeStreamingAll(io, "0123456789");
    var buffer: [32]u8 = undefined;
    var writer = std.Io.Writer.fixed(&buffer);
    try testing.expectEqual(4, try sendFile(io, &writer, file, 3, 4));
    try testing.expectEqualStrings("3456", writer.buffered());
    writer.end = 0;
    try testing.expectEqual(2, try sendFile(io, &writer, file, 8, 100));
    try testing.expectEqualStrings("89", writer.buffered());
}

test "chunked transfer and mapping preserve file bytes" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try tmp.dir.createFile(io, "file", .{ .read = true });
    defer file.close(io);
    try file.writeStreamingAll(io, "Hello, sendfile!");
    var buffer: [64]u8 = undefined;
    var writer = std.Io.Writer.fixed(&buffer);
    var transfer = try ChunkedFileTransfer.init(io, file, 3);
    while (try transfer.sendChunk(io, &writer)) {}
    try testing.expectEqualStrings("Hello, sendfile!", writer.buffered());
    try testing.expectEqual(1, transfer.progress());
    try testing.expectError(error.InvalidChunkSize, ChunkedFileTransfer.init(io, file, 0));
    writer.end = 0;
    try mmapSend(io, &writer, file);
    try testing.expectEqualStrings("Hello, sendfile!", writer.buffered());
}

test "Linux splice transfers bytes through a pipe" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const input = try tmp.dir.createFile(io, "in", .{ .read = true });
    defer input.close(io);
    const output = try tmp.dir.createFile(io, "out", .{ .read = true });
    defer output.close(io);
    try input.writePositionalAll(io, "splice data", 0);
    try testing.expectEqual(11, try spliceSockets(input.handle, output.handle, 100));
    var buffer: [32]u8 = undefined;
    const n = try output.readPositionalAll(io, &buffer, 0);
    try testing.expectEqualStrings("splice data", buffer[0..n]);
}

test "static file response over TCP" {
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "index.html", .data = "hello" });
    var files: StaticFileServer = .{ .root = tmp.dir };
    const address: std.Io.net.IpAddress = .{ .ip4 = .loopback(0) };
    var listener = try address.listen(io, .{});
    defer listener.deinit(io);
    const client = try listener.socket.address.connect(io, .{ .mode = .stream });
    defer client.close(io);
    const accepted = try listener.accept(io);
    defer accepted.close(io);
    try files.serveFile(io, accepted, "index.html");
    try accepted.shutdown(io, .send);
    var buffer: [256]u8 = undefined;
    var reader = client.reader(io, &buffer);
    const response = try reader.interface.allocRemaining(testing.allocator, .limited(1024));
    defer testing.allocator.free(response);
    try testing.expect(std.mem.endsWith(u8, response, "\r\n\r\nhello"));
    try testing.expect(std.mem.indexOf(u8, response, "Content-Length: 5") != null);
}
