// Recipe 20.5: IPv4 multicast with Zig 0.17.1 (Linux)
const std = @import("std");
const testing = std.testing;
const net = std.Io.net;

fn setOption(socket: net.Socket, name: u32, bytes: []const u8) !void {
    if (@import("builtin").os.tag != .linux) return error.UnsupportedPlatform;
    if (std.c.setsockopt(socket.handle, std.posix.IPPROTO.IP, name, bytes.ptr, @intCast(bytes.len)) < 0)
        return error.SocketOptionFailed;
}

fn multicastAddress(group: []const u8, port: u16) !net.IpAddress {
    const address = try net.IpAddress.parseIp4(group, port);
    if (address.ip4.bytes[0] < 224 or address.ip4.bytes[0] > 239) return error.NotMulticast;
    return address;
}

// ANCHOR: multicast_sender
pub const MulticastSender = struct {
    socket: net.Socket,
    destination: net.IpAddress,

    pub fn init(io: std.Io, group: []const u8, port: u16) !MulticastSender {
        if (@import("builtin").os.tag != .linux) return error.UnsupportedPlatform;
        const destination = try multicastAddress(group, port);
        const local: net.IpAddress = .{ .ip4 = .unspecified(0) };
        return .{ .socket = try local.bind(io, .{ .mode = .dgram, .protocol = .udp }), .destination = destination };
    }
    pub fn deinit(self: *MulticastSender, io: std.Io) void {
        self.socket.close(io);
    }
    pub fn setInterface(self: *MulticastSender, address: [4]u8) !void {
        try setOption(self.socket, std.posix.IP.MULTICAST_IF, &address);
    }
    pub fn send(self: *MulticastSender, io: std.Io, bytes: []const u8) !void {
        try self.socket.send(io, &self.destination, bytes);
    }
};
// ANCHOR_END: multicast_sender

// ANCHOR: multicast_receiver
pub const MulticastReceiver = struct {
    socket: net.Socket,

    /// Binding alone does not subscribe to a multicast group. IP_ADD_MEMBERSHIP
    /// selects both the group and the local interface receiving its packets.
    pub fn init(io: std.Io, group: []const u8, port: u16, interface: [4]u8) !MulticastReceiver {
        if (@import("builtin").os.tag != .linux) return error.UnsupportedPlatform;
        const destination = try multicastAddress(group, port);
        const local: net.IpAddress = .{ .ip4 = .unspecified(port) };
        const socket = try local.bind(io, .{ .mode = .dgram, .protocol = .udp });
        errdefer socket.close(io);
        // Linux ip_mreq: two IPv4 addresses, both in network byte order.
        const membership = extern struct { group: [4]u8, interface: [4]u8 }{
            .group = destination.ip4.bytes,
            .interface = interface,
        };
        try setOption(socket, std.posix.IP.ADD_MEMBERSHIP, std.mem.asBytes(&membership));
        return .{ .socket = socket };
    }
    pub fn deinit(self: *MulticastReceiver, io: std.Io) void {
        self.socket.close(io);
    }
    pub fn receive(self: *MulticastReceiver, io: std.Io, buffer: []u8, timeout: std.Io.Timeout) ![]u8 {
        const message = try self.socket.receiveTimeout(io, buffer, timeout);
        if (message.flags.trunc) return error.TruncatedDatagram;
        return message.data;
    }
};
// ANCHOR_END: multicast_receiver

// ANCHOR: multicast_config
pub const MulticastConfig = struct {
    ttl: u8 = 1,
    loop: bool = true,

    pub fn apply(self: MulticastConfig, socket: net.Socket) !void {
        try setOption(socket, std.posix.IP.MULTICAST_TTL, &.{self.ttl});
        try setOption(socket, std.posix.IP.MULTICAST_LOOP, &.{@intFromBool(self.loop)});
    }
};
// ANCHOR_END: multicast_config

test "multicast validates the group address" {
    try testing.expectError(error.NotMulticast, multicastAddress("127.0.0.1", 1234));
    const address = try multicastAddress("239.255.0.1", 1234);
    try testing.expectEqual(1234, address.getPort());
}

test "multicast joins and receives on loopback with a deadline" {
    if (@import("builtin").os.tag != .linux) return error.SkipZigTest;
    const io = testing.io;
    const loopback: [4]u8 = .{ 127, 0, 0, 1 };
    var receiver = try MulticastReceiver.init(io, "239.255.0.1", 0, loopback);
    defer receiver.deinit(io);
    var sender = try MulticastSender.init(io, "239.255.0.1", receiver.socket.address.getPort());
    defer sender.deinit(io);
    try sender.setInterface(loopback);
    try (MulticastConfig{}).apply(sender.socket);
    try sender.send(io, "multicast on loopback");
    var buffer: [128]u8 = undefined;
    const data = try receiver.receive(io, &buffer, .{ .duration = .{ .raw = .fromSeconds(2), .clock = .awake } });
    try testing.expectEqualStrings("multicast on loopback", data);
}
