// Recipe 20.1: Concurrent TCP servers with std.Io (Zig 0.17.0)
const std = @import("std");
const testing = std.testing;
const net = std.Io.net;

// ANCHOR: basic_nonblocking
pub fn listen(io: std.Io, port: u16) !net.Server {
    const address: net.IpAddress = .{ .ip4 = .loopback(port) };
    // Port zero asks the OS for an available port. The selected Io backend
    // controls how waiting for socket readiness is implemented.
    return address.listen(io, .{ .reuse_address = true });
}

pub fn echo(io: std.Io, stream: net.Stream) !void {
    var read_buffer: [4096]u8 = undefined;
    var write_buffer: [4096]u8 = undefined;
    var reader = stream.reader(io, &read_buffer);
    var writer = stream.writer(io, &write_buffer);
    _ = try reader.interface.streamRemaining(&writer.interface);
    try writer.interface.flush();
}
// ANCHOR_END: basic_nonblocking

// ANCHOR: poll_based_server
/// A bounded batch of concurrent handlers replaces an application-owned poll loop.
/// This function owns accepted streams; the caller owns the listening server.
pub fn serveClients(io: std.Io, server: *net.Server, count: usize) !void {
    if (count > 16) return error.TooManyClients;
    var group: std.Io.Group = .init;
    defer group.cancel(io); // Join all handlers before their shared state goes away.
    var failed: std.atomic.Value(bool) = .init(false);
    for (0..count) |_| {
        const stream = try server.accept(io);
        group.concurrent(io, handleClient, .{ io, stream, &failed }) catch |err| {
            stream.close(io);
            return err;
        };
    }
    try group.await(io);
    if (failed.load(.acquire)) return error.ClientFailed;
}

fn handleClient(io: std.Io, stream: net.Stream, failed: *std.atomic.Value(bool)) std.Io.Cancelable!void {
    defer stream.close(io);
    echo(io, stream) catch |err| {
        failed.store(true, .release);
        if (err == error.Canceled) return error.Canceled;
    };
}
// ANCHOR_END: poll_based_server

// ANCHOR: connection_state
const ConnectionState = enum { reading, writing, closed };
pub const Connection = struct {
    state: ConnectionState = .reading,
    buffer: [4096]u8 = undefined,
    length: usize = 0,

    /// One bounded line per connection. The Reader handles short reads.
    pub fn readLine(self: *Connection, reader: *std.Io.Reader) !void {
        if (self.state != .reading) return error.InvalidState;
        const line = try reader.takeDelimiter('\n') orelse {
            self.state = .closed;
            return;
        };
        if (line.len >= self.buffer.len) return error.LineTooLong;
        @memcpy(self.buffer[0..line.len], line);
        self.buffer[line.len] = '\n';
        self.length = line.len + 1;
        self.state = .writing;
    }

    pub fn writeResponse(self: *Connection, writer: *std.Io.Writer) !void {
        if (self.state != .writing) return error.InvalidState;
        // writeAll retries short writes; flush delivers buffered bytes.
        try writer.writeAll(self.buffer[0..self.length]);
        try writer.flush();
        self.state = .closed;
    }
};
// ANCHOR_END: connection_state

// ANCHOR: stateful_server
pub fn serveLine(io: std.Io, server: *net.Server) !void {
    const stream = try server.accept(io);
    defer stream.close(io);
    var read_buffer: [4096]u8 = undefined;
    var write_buffer: [4096]u8 = undefined;
    var reader = stream.reader(io, &read_buffer);
    var writer = stream.writer(io, &write_buffer);
    var connection: Connection = .{};
    try connection.readLine(&reader.interface);
    if (connection.state == .writing) try connection.writeResponse(&writer.interface);
}
// ANCHOR_END: stateful_server

fn client(io: std.Io, address: net.IpAddress, message: []const u8) !void {
    const stream = try address.connect(io, .{ .mode = .stream });
    defer stream.close(io);
    var write_buffer: [128]u8 = undefined;
    var writer = stream.writer(io, &write_buffer);
    try writer.interface.writeAll(message);
    try writer.interface.flush();
    try stream.shutdown(io, .send);
    var read_buffer: [128]u8 = undefined;
    var reader = stream.reader(io, &read_buffer);
    var result: [128]u8 = undefined;
    try reader.interface.readSliceAll(result[0..message.len]);
    try testing.expectEqualStrings(message, result[0..message.len]);
}

test "concurrent TCP echo on ephemeral loopback port" {
    const io = testing.io;
    var server = try listen(io, 0);
    defer server.deinit(io);
    try testing.expect(server.socket.address.getPort() != 0);
    var first = try io.concurrent(client, .{ io, server.socket.address, "first\n" });
    defer first.cancel(io) catch {};
    var second = try io.concurrent(client, .{ io, server.socket.address, "second\n" });
    defer second.cancel(io) catch {};
    try serveClients(io, &server, 2);
    try first.await(io);
    try second.await(io);
}

test "connection state and response framing" {
    var connection: Connection = .{};
    var input = std.Io.Reader.fixed("hello\nignored\n");
    try connection.readLine(&input);
    try testing.expectEqual(.writing, connection.state);
    var buffer: [32]u8 = undefined;
    var output = std.Io.Writer.fixed(&buffer);
    try connection.writeResponse(&output);
    try testing.expectEqualStrings("hello\n", output.buffered());
    try testing.expectEqual(.closed, connection.state);
    try testing.expectError(error.InvalidState, connection.readLine(&input));
}

test "stateful TCP server" {
    const io = testing.io;
    var server = try listen(io, 0);
    defer server.deinit(io);
    var request = try io.concurrent(client, .{ io, server.socket.address, "one line\n" });
    defer request.cancel(io) catch {};
    try serveLine(io, &server);
    try request.await(io);
}
