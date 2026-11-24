const std = @import("std");

/// Wrap a raw file descriptor as a File object
pub fn wrapFileDescriptor(fd: std.posix.fd_t) std.Io.File {
    return std.Io.File{ .flags = .{ .nonblocking = false }, .handle = fd };
}

/// Get file descriptor from File
pub fn getFd(file: std.Io.File) std.posix.fd_t {
    return file.handle;
}

/// Check if file descriptor is valid
pub fn isValidFd(fd: std.posix.fd_t) bool {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) {
        return fd != std.os.windows.INVALID_HANDLE_VALUE;
    } else {
        return fd >= 0;
    }
}

/// Wrap standard file descriptor by number (0=stdin, 1=stdout, 2=stderr)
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

/// Duplicate a file descriptor
pub fn duplicateFd(file: std.Io.File) !std.Io.File {
    const fd = std.c.dup(file.handle);
    if (fd < 0) return error.DuplicateFailed;
    return .{ .handle = fd, .flags = file.flags };
}

/// Set file descriptor to non-blocking mode
pub fn setNonBlocking(file: *std.Io.File) !void {
    const flags = std.c.fcntl(file.handle, std.posix.F.GETFL, @as(c_int, 0));
    if (flags < 0) return error.GetFlagsFailed;
    const nonblock: u32 = @bitCast(std.posix.O{ .NONBLOCK = true });
    if (std.c.fcntl(file.handle, std.posix.F.SETFL, flags | @as(c_int, @intCast(nonblock))) < 0)
        return error.SetFlagsFailed;
    file.flags.nonblocking = true;
}

/// Set close-on-exec flag
pub fn setCloseOnExec(file: std.Io.File) !void {
    const flags = std.c.fcntl(file.handle, std.posix.F.GETFD, @as(c_int, 0));
    if (flags < 0) return error.GetFlagsFailed;
    if (std.c.fcntl(file.handle, std.posix.F.SETFD, flags | @as(c_int, std.posix.FD_CLOEXEC)) < 0)
        return error.SetFlagsFailed;
}

/// Wrap a socket as a File
pub fn wrapSocket(socket: std.posix.socket_t) std.Io.File {
    return std.Io.File{ .flags = .{ .nonblocking = false }, .handle = socket };
}

/// Create a pair of connected sockets (Unix domain sockets)
pub fn createSocketPair() ![2]std.Io.File {
    var fds: [2]std.posix.fd_t = undefined;
    if (std.c.socketpair(std.posix.AF.UNIX, std.posix.SOCK.STREAM, 0, &fds) < 0)
        return error.SocketPairFailed;
    return .{ wrapFileDescriptor(fds[0]), wrapFileDescriptor(fds[1]) };
}

/// Create a pipe pair
pub fn createPipe() ![2]std.Io.File {
    var fds: [2]std.posix.fd_t = undefined;
    if (std.c.pipe(&fds) < 0) return error.PipeFailed;
    return .{ wrapFileDescriptor(fds[0]), wrapFileDescriptor(fds[1]) };
}

/// Convert C int file descriptor to Zig File
pub fn fromCInt(c_fd: c_int) std.Io.File {
    const builtin = @import("builtin");
    const fd: std.posix.fd_t = if (builtin.os.tag == .windows)
        @ptrFromInt(@as(usize, @intCast(c_fd)))
    else
        c_fd;

    return std.Io.File{ .flags = .{ .nonblocking = false }, .handle = fd };
}

/// Convert Zig File to C int file descriptor
pub fn toCInt(file: std.Io.File) c_int {
    const builtin = @import("builtin");
    return if (builtin.os.tag == .windows)
        @intCast(@intFromPtr(file.handle))
    else
        file.handle;
}

/// File wrapper with ownership tracking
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

/// Create anonymous/temporary file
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

/// Safely wrap file descriptor with validation
pub fn safeWrapFd(fd: std.posix.fd_t) !std.Io.File {
    if (!isValidFd(fd)) return error.InvalidFileDescriptor;
    if (std.c.fcntl(fd, std.posix.F.GETFL, @as(c_int, 0)) < 0)
        return error.ClosedFileDescriptor;
    return wrapFileDescriptor(fd);
}

/// Wrap file descriptor with cross-platform handling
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

// Tests

// ANCHOR: wrap_fd
test "wrap file descriptor" {
    const io = std.testing.io;
    const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_wrap.txt", .{ .read = true });
    defer file.close(io);
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_wrap.txt") catch {};

    const fd = file.handle;

    const wrapped = wrapFileDescriptor(fd);

    try wrapped.writeStreamingAll(io, "Hello from wrapped FD");

    var buffer: [100]u8 = undefined;
    const n = try wrapped.readPositionalAll(io, &buffer, 0);

    try std.testing.expectEqualStrings("Hello from wrapped FD", buffer[0..n]);
}

test "get file descriptor" {
    const io = std.testing.io;
    const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_getfd.txt", .{});
    defer file.close(io);
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_getfd.txt") catch {};

    const fd = getFd(file);
    try std.testing.expect(isValidFd(fd));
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

test "wrap std fd by number" {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) return error.SkipZigTest;

    const stdin = try wrapStdFd(0);
    const stdout = try wrapStdFd(1);
    const stderr = try wrapStdFd(2);

    try std.testing.expect(isValidFd(stdin.handle));
    try std.testing.expect(isValidFd(stdout.handle));
    try std.testing.expect(isValidFd(stderr.handle));
}

test "wrap std fd invalid" {
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) return error.SkipZigTest;

    const result = wrapStdFd(99);
    try std.testing.expectError(error.InvalidStdFd, result);
}
// ANCHOR_END: wrap_fd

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

// ANCHOR: ipc_descriptors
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

test "from C int" {
    const io = std.testing.io;
    const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_cint.txt", .{ .read = true });
    defer file.close(io);
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_cint.txt") catch {};

    const c_fd = toCInt(file);
    const back = fromCInt(c_fd);

    try back.writeStreamingAll(io, "C interop");

    var buffer: [20]u8 = undefined;
    const n = try file.readPositionalAll(io, &buffer, 0);

    try std.testing.expectEqualStrings("C interop", buffer[0..n]);
}
// ANCHOR_END: ipc_descriptors

test "owned file" {
    const io = std.testing.io;
    const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_owned.txt", .{});
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_owned.txt") catch {};

    const fd = file.handle;

    var owned = OwnedFile.init(fd, true);
    defer owned.deinit(io);

    try owned.writeAll(io, "Owned file");
}

// ANCHOR: ownership_tracking
test "owned file - not owned" {
    const io = std.testing.io;
    const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_not_owned.txt", .{});
    defer file.close(io);
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_not_owned.txt") catch {};

    const fd = file.handle;

    var owned = OwnedFile.init(fd, false);
    defer owned.deinit(io); // Won't close

    try owned.writeAll(io, "Not owned");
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

test "safe wrap - invalid fd" {
    const result = safeWrapFd(-1);
    try std.testing.expectError(error.InvalidFileDescriptor, result);
}

test "safe wrap - valid fd" {
    const io = std.testing.io;
    const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_safe_wrap.txt", .{});
    defer file.close(io);
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_safe_wrap.txt") catch {};

    const wrapped = try safeWrapFd(file.handle);
    try wrapped.writeStreamingAll(io, "Safe wrap");
}

test "cross platform wrap" {
    const io = std.testing.io;
    const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_xplat.txt", .{});
    defer file.close(io);
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_xplat.txt") catch {};

    const wrapped = try wrapFdCrossPlatform(file.handle);
    try wrapped.writeStreamingAll(io, "Cross-platform");
}

test "cross platform wrap - invalid" {
    const result = wrapFdCrossPlatform(-1);
    try std.testing.expectError(error.InvalidFileDescriptor, result);
}

test "set close on exec" {
    const io = std.testing.io;
    const builtin = @import("builtin");
    if (builtin.os.tag == .windows) return error.SkipZigTest;

    const file = try std.Io.Dir.cwd().createFile(io, "/tmp/test_cloexec.txt", .{});
    defer file.close(io);
    defer std.Io.Dir.cwd().deleteFile(io, "/tmp/test_cloexec.txt") catch {};

    try setCloseOnExec(file);

    // Verify flag is set
    const flags = std.c.fcntl(file.handle, std.posix.F.GETFD, @as(c_int, 0));
    try std.testing.expect((flags & @as(u32, @intCast(std.posix.FD_CLOEXEC))) != 0);
}
// ANCHOR_END: ownership_tracking
