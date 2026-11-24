const std = @import("std");
const c = @import("c");

/// Serial port wrapper
pub const SerialPort = struct {
    file: std.Io.File,

    pub fn open(io: std.Io, path: []const u8, baud_rate: u32) !SerialPort {
        const builtin = @import("builtin");
        if (builtin.os.tag == .windows) {
            return error.NotSupported;
        }

        const file = try std.Io.Dir.cwd().openFile(io, path, .{ .mode = .read_write });
        errdefer file.close(io);

        try configurePort(file, baud_rate);

        return SerialPort{ .file = file };
    }

    pub fn close(self: *SerialPort, io: std.Io) void {
        self.file.close(io);
    }

    pub fn write(self: *SerialPort, io: std.Io, data: []const u8) !void {
        return self.file.writeStreamingAll(io, data);
    }

    pub fn read(self: *SerialPort, io: std.Io, buffer: []u8) !usize {
        return self.file.readStreaming(io, &.{buffer});
    }
};

/// Configure serial port with termios
fn configurePort(file: std.Io.File, baud_rate: u32) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    var termios = try getAttributes(file.handle);

    // Set baud rate
    const speed = try baudToSpeed(baud_rate);
    if (c.cfsetispeed(&termios, speed) != 0 or c.cfsetospeed(&termios, speed) != 0) return error.InvalidBaudRate;

    // 8N1 mode (8 data bits, no parity, 1 stop bit)
    termios.c_cflag &= ~@as(u32, @intCast(c.PARENB)); // No parity
    termios.c_cflag &= ~@as(u32, @intCast(c.CSTOPB)); // 1 stop bit
    termios.c_cflag &= ~@as(u32, @intCast(c.CSIZE));
    termios.c_cflag |= @as(u32, @intCast(c.CS8)); // 8 data bits

    // Enable receiver, ignore modem control lines
    termios.c_cflag |= @as(u32, @intCast(c.CREAD | c.CLOCAL));

    // Raw mode (no canonical processing)
    termios.c_lflag &= ~@as(u32, @intCast(c.ICANON | c.ECHO | c.ECHOE | c.ISIG));

    // Disable software flow control
    termios.c_iflag &= ~@as(u32, @intCast(c.IXON | c.IXOFF | c.IXANY));

    // Raw output (no post-processing)
    termios.c_oflag &= ~@as(u32, @intCast(c.OPOST));

    // Set read timeout (1 second)
    termios.c_cc[c.VTIME] = 10; // Deciseconds
    termios.c_cc[c.VMIN] = 0;

    try setAttributes(file.handle, .FLUSH, termios);
}

/// Convert baud rate to termios speed constant
fn baudToSpeed(baud_rate: u32) !c.speed_t {
    // Use constants from the target's translated termios header.
    return switch (baud_rate) {
        9600 => c.B9600,
        19200 => c.B19200,
        38400 => c.B38400,
        57600 => c.B57600,
        115200 => c.B115200,
        else => return error.InvalidBaudRate,
    };
}

/// Parity options
pub const Parity = enum {
    none,
    even,
    odd,
};

/// Set parity
pub fn setParity(file: std.Io.File, parity: Parity) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    var termios = try getAttributes(file.handle);

    switch (parity) {
        .none => {
            termios.c_cflag &= ~@as(u32, @intCast(c.PARENB));
        },
        .even => {
            termios.c_cflag |= @as(u32, @intCast(c.PARENB));
            termios.c_cflag &= ~@as(u32, @intCast(c.PARODD));
        },
        .odd => {
            termios.c_cflag |= @as(u32, @intCast(c.PARENB | c.PARODD));
        },
    }

    try setAttributes(file.handle, .NOW, termios);
}

/// Set stop bits (1 or 2)
pub fn setStopBits(file: std.Io.File, stop_bits: u8) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    if (stop_bits != 1 and stop_bits != 2) {
        return error.InvalidStopBits;
    }

    var termios = try getAttributes(file.handle);

    if (stop_bits == 1) {
        termios.c_cflag &= ~@as(u32, @intCast(c.CSTOPB));
    } else {
        termios.c_cflag |= @as(u32, @intCast(c.CSTOPB));
    }

    try setAttributes(file.handle, .NOW, termios);
}

/// Set data bits (5, 6, 7, or 8)
pub fn setDataBits(file: std.Io.File, data_bits: u8) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    var termios = try getAttributes(file.handle);

    termios.c_cflag &= ~@as(u32, @intCast(c.CSIZE));

    const bits = switch (data_bits) {
        5 => c.CS5,
        6 => c.CS6,
        7 => c.CS7,
        8 => c.CS8,
        else => return error.InvalidDataBits,
    };

    termios.c_cflag |= @as(u32, @intCast(bits));

    try setAttributes(file.handle, .NOW, termios);
}

/// Set baud rate
pub fn setBaudRate(file: std.Io.File, baud_rate: u32) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    var termios = try getAttributes(file.handle);

    const speed = try baudToSpeed(baud_rate);
    if (c.cfsetispeed(&termios, speed) != 0 or c.cfsetospeed(&termios, speed) != 0) return error.InvalidBaudRate;

    try setAttributes(file.handle, .NOW, termios);
}

/// Flow control options
pub const FlowControl = enum {
    none,
    software,
    hardware,
};

/// Set flow control
pub fn setFlowControl(file: std.Io.File, flow: FlowControl) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    var termios = try getAttributes(file.handle);

    switch (flow) {
        .none => {
            termios.c_iflag &= ~@as(u32, @intCast(c.IXON | c.IXOFF | c.IXANY));
            termios.c_cflag &= ~@as(u32, @intCast(c.CRTSCTS));
        },
        .software => {
            termios.c_iflag |= @as(u32, @intCast(c.IXON | c.IXOFF));
            termios.c_cflag &= ~@as(u32, @intCast(c.CRTSCTS));
        },
        .hardware => {
            termios.c_iflag &= ~@as(u32, @intCast(c.IXON | c.IXOFF | c.IXANY));
            termios.c_cflag |= @as(u32, @intCast(c.CRTSCTS));
        },
    }

    try setAttributes(file.handle, .NOW, termios);
}

/// Set read timeout in deciseconds (tenths of a second)
pub fn setTimeout(file: std.Io.File, timeout_deciseconds: u8) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    var termios = try getAttributes(file.handle);

    termios.c_cc[c.VTIME] = timeout_deciseconds;
    termios.c_cc[c.VMIN] = 0;

    try setAttributes(file.handle, .NOW, termios);
}

/// Flush input buffer
pub fn flushInput(file: std.Io.File) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    if (c.tcflush(file.handle, c.TCIFLUSH) != 0) return error.FlushFailed;
}

/// Flush output buffer
pub fn flushOutput(file: std.Io.File) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    if (c.tcflush(file.handle, c.TCOFLUSH) != 0) return error.FlushFailed;
}

/// Flush both input and output buffers
pub fn flushBoth(file: std.Io.File) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    if (c.tcflush(file.handle, c.TCIOFLUSH) != 0) return error.FlushFailed;
}

/// Read line until delimiter
pub fn readLine(io: std.Io, file: std.Io.File, buffer: []u8, delimiter: u8) ![]const u8 {
    var pos: usize = 0;

    while (pos < buffer.len) {
        const n = try file.readStreaming(io, &.{buffer[pos .. pos + 1]});
        if (n == 0) break;

        if (buffer[pos] == delimiter) {
            return buffer[0..pos];
        }

        pos += 1;
    }

    return buffer[0..pos];
}

/// Read exact number of bytes
pub fn readExactly(io: std.Io, file: std.Io.File, buffer: []u8) !void {
    var pos: usize = 0;

    while (pos < buffer.len) {
        const n = try file.readStreaming(io, &.{buffer[pos..]});
        if (n == 0) return error.EndOfStream;
        pos += n;
    }
}

/// Write line with CRLF
pub fn writeLine(io: std.Io, file: std.Io.File, data: []const u8) !void {
    try file.writeStreamingAll(io, data);
    try file.writeStreamingAll(io, "\r\n");
}

/// Write command with CR
pub fn writeCommand(io: std.Io, file: std.Io.File, command: []const u8) !void {
    try file.writeStreamingAll(io, command);
    try file.writeStreamingAll(io, "\r");
}

/// Serial configuration struct
pub const SerialConfig = struct {
    baud_rate: u32 = 9600,
    data_bits: u8 = 8,
    stop_bits: u8 = 1,
    parity: Parity = .none,
    flow_control: FlowControl = .none,
    timeout_deciseconds: u8 = 10,
};

/// Open serial port with custom configuration
pub fn openConfigured(io: std.Io, path: []const u8, config: SerialConfig) !SerialPort {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    var port = try SerialPort.open(io, path, config.baud_rate);
    errdefer port.close(io);

    try setDataBits(port.file, config.data_bits);
    try setStopBits(port.file, config.stop_bits);
    try setParity(port.file, config.parity);
    try setFlowControl(port.file, config.flow_control);
    try setTimeout(port.file, config.timeout_deciseconds);

    return port;
}

/// Send AT command and read response
pub fn sendATCommand(io: std.Io, port: *SerialPort, command: []const u8, response_buffer: []u8) ![]const u8 {
    try flushBoth(port.file);

    try writeCommand(io, port.file, command);

    const response = try readLine(io, port.file, response_buffer, '\n');

    return response;
}

/// Get common serial device paths
pub fn getCommonDevices(io: std.Io, allocator: std.mem.Allocator) ![][]const u8 {
    var devices = std.ArrayList([]const u8).empty;
    errdefer {
        for (devices.items) |item| {
            allocator.free(item);
        }
        devices.deinit(allocator);
    }

    // Common USB serial adapters
    const patterns = [_][]const u8{
        "/dev/ttyUSB0",
        "/dev/ttyUSB1",
        "/dev/ttyACM0",
        "/dev/ttyACM1",
        "/dev/ttyS0",
        "/dev/ttyS1",
    };

    for (patterns) |pattern| {
        std.Io.Dir.cwd().access(io, pattern, .{}) catch continue;
        const device = try allocator.dupe(u8, pattern);
        try devices.append(allocator, device);
    }

    return devices.toOwnedSlice(allocator);
}

// Tests

// ANCHOR: serial_config
test "baud rate conversion" {
    const speed_9600: c.speed_t = c.B9600;
    const speed_115200: c.speed_t = c.B115200;
    const speed_57600: c.speed_t = c.B57600;

    try std.testing.expectEqual(speed_9600, try baudToSpeed(9600));
    try std.testing.expectEqual(speed_115200, try baudToSpeed(115200));
    try std.testing.expectEqual(speed_57600, try baudToSpeed(57600));
}

test "serial config defaults" {
    const config = SerialConfig{};

    try std.testing.expectEqual(@as(u32, 9600), config.baud_rate);
    try std.testing.expectEqual(@as(u8, 8), config.data_bits);
    try std.testing.expectEqual(@as(u8, 1), config.stop_bits);
    try std.testing.expectEqual(Parity.none, config.parity);
    try std.testing.expectEqual(FlowControl.none, config.flow_control);
    try std.testing.expectEqual(@as(u8, 10), config.timeout_deciseconds);
}

test "serial config custom" {
    const config = SerialConfig{
        .baud_rate = 115200,
        .data_bits = 7,
        .stop_bits = 2,
        .parity = .even,
        .flow_control = .hardware,
        .timeout_deciseconds = 20,
    };

    try std.testing.expectEqual(@as(u32, 115200), config.baud_rate);
    try std.testing.expectEqual(@as(u8, 7), config.data_bits);
    try std.testing.expectEqual(@as(u8, 2), config.stop_bits);
    try std.testing.expectEqual(Parity.even, config.parity);
    try std.testing.expectEqual(FlowControl.hardware, config.flow_control);
    try std.testing.expectEqual(@as(u8, 20), config.timeout_deciseconds);
}

test "parity enum" {
    const none = Parity.none;
    const even = Parity.even;
    const odd = Parity.odd;

    try std.testing.expect(none != even);
    try std.testing.expect(even != odd);
    try std.testing.expect(odd != none);
}

test "flow control enum" {
    const none = FlowControl.none;
    const software = FlowControl.software;
    const hardware = FlowControl.hardware;

    try std.testing.expect(none != software);
    try std.testing.expect(software != hardware);
    try std.testing.expect(hardware != none);
}
// ANCHOR_END: serial_config

// ANCHOR: device_discovery
test "get common devices" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;

    const devices = try getCommonDevices(io, allocator);
    defer {
        for (devices) |device| {
            allocator.free(device);
        }
        allocator.free(devices);
    }

    // Just verify we can call it
    // Actual devices depend on hardware
}

test "windows not supported" {
    const io = std.testing.io;
    const builtin = @import("builtin");
    if (builtin.os.tag != .windows) return error.SkipZigTest;

    const result = SerialPort.open(io, "/dev/ttyUSB0", 9600);
    try std.testing.expectError(error.NotSupported, result);
}
// ANCHOR_END: device_discovery

// The following tests require actual serial hardware

// ANCHOR: usage_examples
test "serial port API" {
    // This test documents the API without requiring hardware
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) return error.SkipZigTest;

    // Example usage (would fail without hardware):
    // var port = try SerialPort.open("/dev/ttyUSB0", 115200);
    // defer port.close();
    //
    // try port.write("Hello\r\n");
    //
    // var buffer: [100]u8 = undefined;
    // const n = try port.read(&buffer);
}

test "configured open API" {
    // This test documents the configured API without requiring hardware
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) return error.SkipZigTest;

    // Example usage (would fail without hardware):
    // const config = SerialConfig{
    //     .baud_rate = 115200,
    //     .parity = .even,
    //     .flow_control = .hardware,
    // };
    //
    // var port = try openConfigured("/dev/ttyUSB0", config);
    // defer port.close();
}

test "read line simulation" {
    // Simulate reading with a fixed buffer
    var buffer: [100]u8 = undefined;
    @memcpy(buffer[0.."Hello\n".len], "Hello\n");

    // In real use, this would read from a file
    // const line = try readLine(file, &buffer, '\n');
}

test "write commands simulation" {
    // Documents the write command API
    // In real use:
    // try writeCommand(file, "AT");
    // try writeLine(file, "Hello World");
}

test "AT command simulation" {
    // Documents AT command pattern
    // In real use with modem:
    // var response_buffer: [256]u8 = undefined;
    // const response = try sendATCommand(&port, "AT", &response_buffer);
    // Expected response: "OK"
}

test "buffer flush simulation" {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) return error.SkipZigTest;

    // Documents flush API
    // In real use:
    // try flushInput(file);
    // try flushOutput(file);
    // try flushBoth(file);
}

test "timeout configuration" {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) return error.SkipZigTest;

    // Documents timeout API
    // In real use:
    // try setTimeout(file, 20); // 2 seconds
}

test "parameter configuration" {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) return error.SkipZigTest;

    // Documents parameter setting API
    // In real use:
    // try setBaudRate(file, 115200);
    // try setDataBits(file, 8);
    // try setStopBits(file, 1);
    // try setParity(file, .none);
    // try setFlowControl(file, .none);
}
// ANCHOR_END: usage_examples

// POSIX terminal attributes use the platform's C layout and baud constants.
fn getAttributes(fd: c_int) !c.struct_termios {
    var attributes: c.struct_termios = undefined;
    if (c.tcgetattr(fd, &attributes) != 0) return error.TerminalAttributesFailed;
    return attributes;
}
fn setAttributes(fd: c_int, action: enum { NOW, FLUSH }, attributes: c.struct_termios) !void {
    const when = switch (action) {
        .NOW => c.TCSANOW,
        .FLUSH => c.TCSAFLUSH,
    };
    if (c.tcsetattr(fd, when, &attributes) != 0) return error.TerminalAttributesFailed;
}
