## Problem

You need to communicate with hardware devices via serial ports (RS-232, USB-to-serial, etc.) and control parameters like baud rate, parity, and stop bits.

## Solution

### Serial Config

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_18.zig:serial_config}}
```

### Device Discovery

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_18.zig:device_discovery}}
```

### Usage Examples

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_18.zig:usage_examples}}
```

## Discussion

### Opening Serial Ports

Common serial port paths:

```zig
pub fn openSerialPort(io: std.Io, allocator: std.mem.Allocator, device: []const u8, baud_rate: u32) !SerialPort {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    _ = allocator;
    return SerialPort.open(io, device, baud_rate);
}

test "open serial port" {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) return error.SkipZigTest;

    // Common paths: /dev/ttyUSB0, /dev/ttyACM0, /dev/ttyS0
    // This would require actual hardware to test
}
```

### Configuring Baud Rate

Set communication speed:

```zig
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
```

### Setting Parity

Configure parity checking:

```zig
pub const Parity = enum {
    none,
    even,
    odd,
};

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
```

### Setting Stop Bits

Configure stop bits:

```zig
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
```

### Setting Data Bits

Configure data bits:

```zig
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
```

### Setting Flow Control

Configure hardware/software flow control:

```zig
pub const FlowControl = enum {
    none,
    software,
    hardware,
};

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
```

### Setting Timeouts

Control read/write timeouts:

```zig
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
```

### Flushing Buffers

Discard buffered data:

```zig
pub fn flushInput(file: std.Io.File) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    if (c.tcflush(file.handle, c.TCIFLUSH) != 0) return error.FlushFailed;
}

pub fn flushOutput(file: std.Io.File) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    if (c.tcflush(file.handle, c.TCOFLUSH) != 0) return error.FlushFailed;
}

pub fn flushBoth(file: std.Io.File) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    if (c.tcflush(file.handle, c.TCIOFLUSH) != 0) return error.FlushFailed;
}
```

### Reading Data

Read from serial port:

```zig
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

pub fn readExactly(io: std.Io, file: std.Io.File, buffer: []u8) !void {
    var pos: usize = 0;

    while (pos < buffer.len) {
        const n = try file.readStreaming(io, &.{buffer[pos..]});
        if (n == 0) return error.EndOfStream;
        pos += n;
    }
}
```

### Writing Data

Write to serial port:

```zig
pub fn writeLine(io: std.Io, file: std.Io.File, data: []const u8) !void {
    try file.writeStreamingAll(io, data);
    try file.writeStreamingAll(io, "\r\n");
}

pub fn writeCommand(io: std.Io, file: std.Io.File, command: []const u8) !void {
    try file.writeStreamingAll(io, command);
    try file.writeStreamingAll(io, "\r");
}
```

### Complete Serial Port Wrapper

Full-featured wrapper:

```zig
pub const SerialConfig = struct {
    baud_rate: u32 = 9600,
    data_bits: u8 = 8,
    stop_bits: u8 = 1,
    parity: Parity = .none,
    flow_control: FlowControl = .none,
    timeout_deciseconds: u8 = 10,
};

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
```

### AT Command Example

Communicating with modems:

```zig
pub fn sendATCommand(io: std.Io, port: *SerialPort, command: []const u8, response_buffer: []u8) ![]const u8 {
    try flushBoth(port.file);

    try writeCommand(io, port.file, command);

    const response = try readLine(io, port.file, response_buffer, '\n');

    return response;
}
```

### Best Practices

**Configuration:**
- Always set all parameters explicitly
- Use `.FLUSH` when applying settings to clear buffers
- Verify device paths exist before opening

**Error handling:**
```zig
var port = SerialPort.open(io, "/dev/ttyUSB0", 115200) catch |err| {
    std.log.err("Failed to open serial port: {}", .{err});
    return err;
};
defer port.close(io);
```

**Timeouts:**
- Set appropriate timeouts to avoid blocking forever
- `V.TIME` is in deciseconds (tenths of a second)
- `V.MIN = 0` for timeout-based reads

**Buffer management:**
- Flush buffers before important operations
- Use fixed-size buffers for embedded systems
- Handle partial reads in loops

**Platform support:**
- Unix/Linux: Full POSIX termios support
- macOS: Same as Unix/Linux
- Windows: Requires different API (not covered here)

### Related Functions

- `c.tcgetattr()` - Get terminal attributes through the translated termios header
- `c.tcsetattr()` - Set terminal attributes through the translated termios header
- `std.posix.tcflush()` - Flush terminal buffers
- `std.posix.tcdrain()` - Wait for output to drain
- `std.Io.File.readStreaming()` - Read data
- `std.Io.File.writeStreamingAll()` - Write data
- `std.Io.Dir.cwd().openFile()` - Open file/device
