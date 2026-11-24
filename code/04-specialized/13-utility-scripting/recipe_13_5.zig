const std = @import("std");
const testing = std.testing;

// ANCHOR: basic_exec
/// run drains stdout and stderr concurrently, avoiding full-pipe deadlocks.
fn executeCommand(io: std.Io, allocator: std.mem.Allocator, argv: []const []const u8) ![]u8 {
    const result = try std.process.run(allocator, io, .{
        .argv = argv,
        .stdout_limit = .limited(1024 * 1024),
        .stderr_limit = .limited(1024 * 1024),
    });
    allocator.free(result.stderr);
    return result.stdout; // Caller owns the returned allocation.
}
// ANCHOR_END: basic_exec

// ANCHOR: exec_with_status
pub const CommandResult = struct {
    stdout: []u8,
    stderr: []u8,
    term: std.process.Child.Term,

    pub fn deinit(self: *CommandResult, allocator: std.mem.Allocator) void {
        allocator.free(self.stdout);
        allocator.free(self.stderr);
    }

    fn fromRun(result: std.process.RunResult) CommandResult {
        return .{ .stdout = result.stdout, .stderr = result.stderr, .term = result.term };
    }
};

fn executeWithStatus(io: std.Io, allocator: std.mem.Allocator, argv: []const []const u8) !CommandResult {
    return .fromRun(try std.process.run(allocator, io, .{ .argv = argv }));
}
// ANCHOR_END: exec_with_status

// ANCHOR: exec_with_input
fn writeInput(io: std.Io, pipe: std.Io.File, input: []const u8) !void {
    defer pipe.close(io);
    try pipe.writeStreamingAll(io, input);
}

fn executeWithInput(io: std.Io, allocator: std.mem.Allocator, argv: []const []const u8, input: []const u8) ![]u8 {
    var child = try std.process.spawn(io, .{
        .argv = argv,
        .stdin = .pipe,
        .stdout = .pipe,
        .stderr = .inherit,
    });
    defer child.kill(io);
    // Writing and reading must progress concurrently for inputs larger than a pipe.
    var sending = try io.concurrent(writeInput, .{ io, child.stdin.?, input });
    child.stdin = null; // writeInput now owns this descriptor.
    defer sending.cancel(io) catch {};
    var buffer: [4096]u8 = undefined;
    var reader = child.stdout.?.readerStreaming(io, &buffer);
    const output = try reader.interface.allocRemaining(allocator, .limited(1024 * 1024));
    errdefer allocator.free(output);
    try sending.await(io);
    _ = try child.wait(io);
    return output;
}
// ANCHOR_END: exec_with_input

// ANCHOR: exec_with_timeout
/// Set a deadline for collecting the child's output. run kills and reaps the
/// child when collection times out. The final wait after both streams close has
/// no timeout; use a supervised task if that case must also have a deadline.
fn executeWithTimeout(io: std.Io, allocator: std.mem.Allocator, argv: []const []const u8, timeout_ms: u64) !CommandResult {
    const timeout: std.Io.Timeout = .{
        .duration = .{ .raw = .fromMilliseconds(@intCast(timeout_ms)), .clock = .awake },
    };
    return .fromRun(try std.process.run(allocator, io, .{
        .argv = argv,
        .timeout = timeout.toDeadline(io),
        .stdout_limit = .limited(1024 * 1024),
        .stderr_limit = .limited(1024 * 1024),
    }));
}
// ANCHOR_END: exec_with_timeout

// ANCHOR: exec_with_env
fn executeWithEnv(io: std.Io, allocator: std.mem.Allocator, argv: []const []const u8, env: *const std.process.Environ.Map) ![]u8 {
    const result = try std.process.run(allocator, io, .{ .argv = argv, .environ_map = env });
    allocator.free(result.stderr);
    return result.stdout;
}
// ANCHOR_END: exec_with_env

// ANCHOR: exec_in_directory
fn executeInDirectory(io: std.Io, allocator: std.mem.Allocator, argv: []const []const u8, cwd: []const u8) ![]u8 {
    const result = try std.process.run(allocator, io, .{ .argv = argv, .cwd = .{ .path = cwd } });
    allocator.free(result.stderr);
    return result.stdout;
}
// ANCHOR_END: exec_in_directory

// ANCHOR: exec_pipeline
/// A bounded, in-memory pipeline. For unbounded data, connect child pipes directly.
fn executePipeline(io: std.Io, allocator: std.mem.Allocator, first: []const []const u8, second: []const []const u8) ![]u8 {
    const intermediate = try executeCommand(io, allocator, first);
    defer allocator.free(intermediate);
    return executeWithInput(io, allocator, second, intermediate);
}
// ANCHOR_END: exec_pipeline

// ANCHOR: exec_streaming
/// Each line must fit the reader's buffer. The callback's slice is borrowed.
fn executeStreaming(io: std.Io, argv: []const []const u8, callback: *const fn ([]const u8) void) !void {
    var child = try std.process.spawn(io, .{ .argv = argv, .stdout = .pipe, .stderr = .inherit });
    defer child.kill(io);
    var buffer: [4096]u8 = undefined;
    var reader = child.stdout.?.readerStreaming(io, &buffer);
    while (try reader.interface.takeDelimiter('\n')) |line| callback(line);
    const term = try child.wait(io);
    if (!term.success()) return error.CommandFailed;
}
// ANCHOR_END: exec_streaming

// ANCHOR: exec_shell
/// Only pass trusted shell programs here. Pass untrusted values as argv entries
/// to executeCommand so the shell cannot interpret them as syntax.
fn executeShell(io: std.Io, allocator: std.mem.Allocator, command: []const u8) ![]u8 {
    if (@import("builtin").os.tag == .windows)
        return executeCommand(io, allocator, &.{ "cmd.exe", "/C", command });
    return executeCommand(io, allocator, &.{ "/bin/sh", "-c", command });
}
// ANCHOR_END: exec_shell

// ANCHOR: exec_safe
pub const CommandBuilder = struct {
    allocator: std.mem.Allocator,
    argv: std.ArrayList([]const u8) = .empty,
    environ_map: ?*const std.process.Environ.Map = null,
    cwd: std.process.Child.Cwd = .inherit,
    timeout_ms: ?u64 = null,

    pub fn init(allocator: std.mem.Allocator, program: []const u8) !CommandBuilder {
        var self: CommandBuilder = .{ .allocator = allocator };
        try self.argv.append(allocator, program);
        return self;
    }
    pub fn deinit(self: *CommandBuilder) void {
        self.argv.deinit(self.allocator);
    }
    pub fn arg(self: *CommandBuilder, value: []const u8) !*CommandBuilder {
        try self.argv.append(self.allocator, value);
        return self;
    }
    pub fn args(self: *CommandBuilder, values: []const []const u8) !*CommandBuilder {
        try self.argv.appendSlice(self.allocator, values);
        return self;
    }
    pub fn env(self: *CommandBuilder, value: *const std.process.Environ.Map) *CommandBuilder {
        self.environ_map = value;
        return self;
    }
    pub fn workDir(self: *CommandBuilder, path: []const u8) *CommandBuilder {
        self.cwd = .{ .path = path };
        return self;
    }
    pub fn timeout(self: *CommandBuilder, milliseconds: u64) *CommandBuilder {
        self.timeout_ms = milliseconds;
        return self;
    }
    pub fn execute(self: *CommandBuilder, io: std.Io) !CommandResult {
        const limit: std.Io.Timeout = if (self.timeout_ms) |ms|
            .{ .duration = .{ .raw = .fromMilliseconds(@intCast(ms)), .clock = .awake } }
        else
            .none;
        return .fromRun(try std.process.run(self.allocator, io, .{
            .argv = self.argv.items,
            .environ_map = self.environ_map,
            .cwd = self.cwd,
            .timeout = limit.toDeadline(io),
            .stdout_limit = .limited(1024 * 1024),
            .stderr_limit = .limited(1024 * 1024),
        }));
    }
};
// ANCHOR_END: exec_safe

fn requirePosix() !void {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
}

test "capture output, errors, and status" {
    try requirePosix();
    var result = try executeWithStatus(testing.io, testing.allocator, &.{ "/bin/sh", "-c", "printf out; printf err >&2; exit 7" });
    defer result.deinit(testing.allocator);
    try testing.expectEqualStrings("out", result.stdout);
    try testing.expectEqualStrings("err", result.stderr);
    try testing.expectEqual(7, result.term.exited);
}
test "large stdin is drained concurrently with stdout" {
    try requirePosix();
    const input = try testing.allocator.alloc(u8, 256 * 1024);
    defer testing.allocator.free(input);
    @memset(input, 'x');
    const out = try executeWithInput(testing.io, testing.allocator, &.{"cat"}, input);
    defer testing.allocator.free(out);
    try testing.expectEqualStrings(input, out);
}
test "collection deadline kills and reaps a sleeping child" {
    try requirePosix();
    try testing.expectError(error.Timeout, executeWithTimeout(testing.io, testing.allocator, &.{ "sleep", "2" }, 10));
}
test "custom environment and working directory" {
    try requirePosix();
    var env: std.process.Environ.Map = .init(testing.allocator);
    defer env.deinit();
    try env.put("MY_VAR", "test_value");
    const out = try executeWithEnv(testing.io, testing.allocator, &.{ "/bin/sh", "-c", "printf '%s' \"$MY_VAR\"" }, &env);
    defer testing.allocator.free(out);
    try testing.expectEqualStrings("test_value", out);
    const cwd = try executeInDirectory(testing.io, testing.allocator, &.{"pwd"}, "/");
    defer testing.allocator.free(cwd);
    try testing.expectEqualStrings("/\n", cwd);
}
test "pipeline and shell" {
    try requirePosix();
    const out = try executePipeline(testing.io, testing.allocator, &.{ "printf", "hello" }, &.{ "tr", "a-z", "A-Z" });
    defer testing.allocator.free(out);
    try testing.expectEqualStrings("HELLO", out);
    const shell = try executeShell(testing.io, testing.allocator, "printf trusted");
    defer testing.allocator.free(shell);
    try testing.expectEqualStrings("trusted", shell);
}
test "stream callback sees complete lines" {
    try requirePosix();
    const Sink = struct {
        var count: usize = 0;
        fn line(bytes: []const u8) void {
            if (bytes.len != 0) count += 1;
        }
    };
    Sink.count = 0;
    try executeStreaming(testing.io, &.{ "printf", "one\ntwo\n" }, Sink.line);
    try testing.expectEqual(2, Sink.count);
}
test "builder passes arguments without shell expansion" {
    try requirePosix();
    var builder = try CommandBuilder.init(testing.allocator, "printf");
    defer builder.deinit();
    _ = try builder.args(&.{ "%s", "$(echo unexpected)" });
    _ = builder.timeout(1000);
    var result = try builder.execute(testing.io);
    defer result.deinit(testing.allocator);
    try testing.expect(result.term.success());
    try testing.expectEqualStrings("$(echo unexpected)", result.stdout);
}
