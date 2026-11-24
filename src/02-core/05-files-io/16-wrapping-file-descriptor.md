## Problem

You have a raw file descriptor from C code, a network socket, or system call, and want to use it with Zig's file operations.

## Solution

### Wrap File Descriptor

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_16.zig:wrap_fd}}
```

### IPC Descriptors

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_16.zig:ipc_descriptors}}
```

### Ownership Tracking

```zig
{{#include ../../../code/02-core/05-files-io/recipe_5_16.zig:ownership_tracking}}
```

## Discussion

### Understanding File Descriptors

File descriptors are small integers representing open files:

```zig
pub fn getFd(file: std.Io.File) std.posix.fd_t {
    return file.handle;
}

pub fn isValidFd(fd: std.posix.fd_t) bool {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return fd != std.os.windows.INVALID_HANDLE_VALUE;
    } else {
        return fd >= 0;
    }
}

test "check file descriptor validity" {
    const io = std.testing.io;
    const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_fd_valid.txt", .{});
    defer file.close(io);
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_fd_valid.txt") catch {};

    const fd = getFd(file);
    try std.testing.expect(isValidFd(fd));

    // Invalid FD
    try std.testing.expect(!isValidFd(-1));
}
```

### Standard File Descriptors

Wrap stdin, stdout, stderr:

```zig
pub fn getStdin() std.Io.File {
    return std.Io.File.stdin();
}

pub fn getStdout() std.Io.File {
    return std.Io.File.stdout();
}

pub fn getStderr() std.Io.File {
    return std.Io.File.stderr();
}

pub fn wrapStdFd(fd_num: u8) !std.Io.File {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    return switch (fd_num) {
        0 => std.Io.File{ .flags = .{ .nonblocking = false }, .handle = std.posix.STDIN_FILENO },
        1 => std.Io.File{ .flags = .{ .nonblocking = false }, .handle = std.posix.STDOUT_FILENO },
        2 => std.Io.File{ .flags = .{ .nonblocking = false }, .handle = std.posix.STDERR_FILENO },
        else => error.InvalidStdFd,
    };
}

test "wrap standard file descriptors" {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) return error.SkipZigTest;

    const stdin = try wrapStdFd(0);
    const stdout = try wrapStdFd(1);
    const stderr = try wrapStdFd(2);

    try std.testing.expect(isValidFd(stdin.handle));
    try std.testing.expect(isValidFd(stdout.handle));
    try std.testing.expect(isValidFd(stderr.handle));
}
```

### Duplicating File Descriptors

Create independent copies:

```zig
pub fn duplicateFd(file: std.Io.File) !std.Io.File {
    const fd = std.c.dup(file.handle);
    if (fd < 0) return error.DuplicateFailed;
    return .{ .handle = fd, .flags = file.flags };
}

test "duplicate file descriptor" {
    const io = std.testing.io;
    const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_dup.txt", .{ .read = true });
    defer file.close(io);
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_dup.txt") catch {};

    try file.writeStreamingAll(io, "Original");

    const dup = try duplicateFd(file);
    defer dup.close(io);

    try dup.writeStreamingAll(io, " Duplicate");

    var buffer: [100]u8 = undefined;
    const n = try file.readPositionalAll(io, &buffer, 0);

    try std.testing.expect(std.mem.indexOf(u8, buffer[0..n], "Original Duplicate") != null);
}
```

### Setting File Descriptor Flags

Control FD behavior:

```zig
pub fn setNonBlocking(file: *std.Io.File) !void {
    const flags = std.c.fcntl(file.handle, std.posix.F.GETFL, @as(c_int, 0));
    if (flags < 0) return error.GetFlagsFailed;
    const nonblock: u32 = @bitCast(std.posix.O{ .NONBLOCK = true });
    if (std.c.fcntl(file.handle, std.posix.F.SETFL, flags | @as(c_int, @intCast(nonblock))) < 0)
        return error.SetFlagsFailed;
    file.flags.nonblocking = true;
}

pub fn setCloseOnExec(file: std.Io.File) !void {
    const flags = std.c.fcntl(file.handle, std.posix.F.GETFD, @as(c_int, 0));
    if (flags < 0) return error.GetFlagsFailed;
    if (std.c.fcntl(file.handle, std.posix.F.SETFD, flags | @as(c_int, std.posix.FD_CLOEXEC)) < 0)
        return error.SetFlagsFailed;
}
```

### From Network Socket

Wrap socket as file:

```zig
pub fn wrapSocket(socket: std.posix.socket_t) std.Io.File {
    return std.Io.File{ .flags = .{ .nonblocking = false }, .handle = socket };
}

pub fn createSocketPair() ![2]std.Io.File {
    var fds: [2]std.posix.fd_t = undefined;
    if (std.c.socketpair(std.posix.AF.UNIX, std.posix.SOCK.STREAM, 0, &fds) < 0)
        return error.SocketPairFailed;
    return .{ wrapFileDescriptor(fds[0]), wrapFileDescriptor(fds[1]) };
}

test "socket pair" {
    const io = std.testing.io;
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) return error.SkipZigTest;

    const pair = try createSocketPair();
    defer pair[0].close(io);
    defer pair[1].close(io);

    try pair[0].writeStreamingAll(io, "ping");
    var received: [4]u8 = undefined;
    const count = try pair[1].readStreaming(io, &.{&received});
    try std.testing.expectEqualStrings("ping", received[0..count]);

    // Verify both descriptors are valid
    try std.testing.expect(isValidFd(pair[0].handle));
    try std.testing.expect(isValidFd(pair[1].handle));
}
```

### From Pipe

Wrap pipe file descriptors:

```zig
pub fn createPipe() ![2]std.Io.File {
    var fds: [2]std.posix.fd_t = undefined;
    if (std.c.pipe(&fds) < 0) return error.PipeFailed;
    return .{ wrapFileDescriptor(fds[0]), wrapFileDescriptor(fds[1]) };
}

test "pipe communication" {
    const io = std.testing.io;
    const pipe = try createPipe();
    defer pipe[0].close(io);
    defer pipe[1].close(io);

    try pipe[1].writeStreamingAll(io, "Pipe data");

    var buffer: [20]u8 = undefined;
    const n = try pipe[0].readStreaming(io, &.{&buffer});

    try std.testing.expectEqualStrings("Pipe data", buffer[0..n]);
}
```

### From C Code

Interop with C file descriptors:

```zig
pub fn fromCInt(c_fd: c_int) std.Io.File {
    const builtin = @import("builtin");
    const fd: std.posix.fd_t = if (builtin.os.tag == .windows)
        @ptrFromInt(@as(usize, @intCast(c_fd)))
    else
        c_fd;

    return std.Io.File{ .flags = .{ .nonblocking = false }, .handle = fd };
}

pub fn toCInt(file: std.Io.File) c_int {
    const builtin = @import("builtin");
    return if (builtin.os.tag == .windows)
        @intCast(@intFromPtr(file.handle))
    else
        file.handle;
}
```

### Ownership and Closing

Control when FD is closed:

```zig
pub const OwnedFile = struct {
    file: std.Io.File,
    owned: bool,

    pub fn init(fd: std.posix.fd_t, owned: bool) OwnedFile {
        return .{
            .file = std.Io.File{ .flags = .{ .nonblocking = false }, .handle = fd },
            .owned = owned,
        };
    }

    pub fn deinit(self: *OwnedFile, io: std.Io) void {
        if (self.owned) {
            self.file.close(io);
        }
    }

    pub fn writeAll(self: *OwnedFile, io: std.Io, bytes: []const u8) !void {
        return self.file.writeStreamingAll(io, bytes);
    }

    pub fn readAll(self: *OwnedFile, io: std.Io, buffer: []u8) !usize {
        return (read_bytes: {
            var raw_reader = self.file.readerStreaming(io, &.{});
            break :read_bytes raw_reader.interface.readSliceShort(buffer);
        });
    }
};

test "owned file" {
    const io = std.testing.io;
    const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_owned.txt", .{});
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_owned.txt") catch {};

    const fd = file.handle;

    var owned = OwnedFile.init(fd, true);
    defer owned.deinit(io);

    try owned.writeAll(io, "Owned file");
}
```

### Temporary File from FD

Create temp file from descriptor:

```zig
pub fn makeTempFromFd(fd: std.posix.fd_t) std.Io.File {
    return std.Io.File{ .handle = fd, .flags = .{ .nonblocking = false } };
}

pub fn createAnonymousFile(io: std.Io) !std.Io.File {
    const builtin = @import("builtin");
    if (builtin.os.tag == .linux) {
        const name = "anonymous";
        const fd = try std.posix.memfd_create(name, 0);
        return std.Io.File{ .flags = .{ .nonblocking = false }, .handle = fd };
    } else {
        const file = try std.Io.Dir.cwd().createFile(io, "/tmp/anon_temp", .{
            .read = true,
            .truncate = true,
        });
        try std.Io.Dir.cwd().deleteFile(io, "/tmp/anon_temp");
        return file;
    }
}

test "anonymous file" {
    const io = std.testing.io;
    const file = try createAnonymousFile(io);
    defer file.close(io);

    try file.writeStreamingAll(io, "Anonymous data");

    var buffer: [20]u8 = undefined;
    const n = try file.readPositionalAll(io, &buffer, 0);

    try std.testing.expectEqualStrings("Anonymous data", buffer[0..n]);
}
```

### Error Handling

Safe wrapping with validation:

```zig
pub fn safeWrapFd(fd: std.posix.fd_t) !std.Io.File {
    if (!isValidFd(fd)) return error.InvalidFileDescriptor;
    if (std.c.fcntl(fd, std.posix.F.GETFL, @as(c_int, 0)) < 0)
        return error.ClosedFileDescriptor;
    return wrapFileDescriptor(fd);
}

test "safe wrap - invalid fd" {
    const result = safeWrapFd(-1);
    try std.testing.expectError(error.InvalidFileDescriptor, result);
}
```

### Redirecting Standard Streams

Replace stdin/stdout/stderr:

```zig
pub fn redirectStdout(target_file: std.Io.File) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    try std.posix.dup2(target_file.handle, std.posix.STDOUT_FILENO);
}

pub fn redirectStderr(target_file: std.Io.File) !void {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return error.NotSupported;
    }

    try std.posix.dup2(target_file.handle, std.posix.STDERR_FILENO);
}
```

### Buffered I/O

A file writer borrows its caller-owned buffer. Keep both alive until the last flush; returning a writer that points into a local stack buffer would be invalid.

```zig
var buffer: [4096]u8 = undefined;
var file_writer = file.writer(io, &buffer);
try file_writer.interface.writeAll("buffered output\n");
try file_writer.interface.flush();
```

### Platform Differences

**Unix/Linux:**
- File descriptors are small integers (0, 1, 2, ...)
- `fcntl()` for flags and properties
- Pipes, sockets work naturally
- `dup()`, `dup2()` for duplication

**Windows:**
- HANDLEs instead of integers
- Different API (`GetHandleInformation`, etc.)
- Socket handles separate from file handles

**Cross-platform wrapper:**
```zig
pub fn wrapFdCrossPlatform(fd: std.posix.fd_t) !std.Io.File {
    const builtin = @import("builtin");

    if (builtin.os.tag == .windows) {
        if (fd == std.os.windows.INVALID_HANDLE_VALUE) {
            return error.InvalidHandle;
        }
    } else {
        if (fd < 0) {
            return error.InvalidFileDescriptor;
        }
    }

    return std.Io.File{ .flags = .{ .nonblocking = false }, .handle = fd };
}
```

### Best Practices

**Ownership:**
- Always clarify who owns the FD
- Use `defer file.close(io)` for owned FDs
- Don't close FDs you don't own

**Error handling:**
```zig
pub fn wrapAndUse(io: std.Io, fd: std.posix.fd_t) !void {
    const file = try safeWrapFd(fd);
    // Don't close - we don't own it

    try file.writeStreamingAll(io, "Data");
}
```

**Validation:**
- Check validity before wrapping
- Verify FD is open
- Handle platform differences

### Related Functions

- `std.Io.File{ .handle = fd, .flags = .{ .nonblocking = false } }` - Wrap file descriptor
- `std.posix.dup()` - Duplicate file descriptor
- `std.posix.dup2()` - Duplicate to specific FD number
- `std.c.fcntl()` - C file control operations (link libc and check the return value)
- `std.c.pipe()` - Create a pipe through libc
- `std.c.socketpair()` - Create a socket pair through libc
- `std.Io.File.stdin()` - Get stdin file
- `std.Io.File.stdout()` - Get stdout file
- `std.Io.File.stderr()` - Get stderr file
