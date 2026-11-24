const std = @import("std");
const testing = std.testing;

// ANCHOR: basic_file_logging
const TestLogger = struct {
    file: std.Io.File,
    allocator: std.mem.Allocator,

    fn init(io: std.Io, path: []const u8, allocator: std.mem.Allocator) !TestLogger {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        return .{
            .file = file,
            .allocator = allocator,
        };
    }

    fn deinit(self: *TestLogger, io: std.Io) void {
        self.file.close(io);
    }

    fn log(self: *TestLogger, io: std.Io, comptime fmt: []const u8, args: anytype) !void {
        const msg = try std.fmt.allocPrint(self.allocator, fmt ++ "\n", args);
        defer self.allocator.free(msg);
        try self.file.writeStreamingAll(io, msg);
    }
};

test "write test logs to file" {
    const io = std.testing.io;
    var logger = try TestLogger.init(io, "test_output.log", testing.allocator);
    defer logger.deinit(io);
    defer std.Io.Dir.cwd().deleteFile(io, "test_output.log") catch {};

    try logger.log(io, "Test started", .{});
    try logger.log(io, "Processing item {d}", .{42});
    try logger.log(io, "Test completed", .{});

    // Verify file was written
    const content = try std.Io.Dir.cwd().readFileAlloc(io, "test_output.log", testing.allocator, .limited(1024));
    defer testing.allocator.free(content);

    try testing.expect(std.mem.indexOf(u8, content, "Test started") != null);
    try testing.expect(std.mem.indexOf(u8, content, "Processing item 42") != null);
}
// ANCHOR_END: basic_file_logging

// ANCHOR: timestamped_logging
const TimestampedLogger = struct {
    file: std.Io.File,
    allocator: std.mem.Allocator,
    start_time: i64,

    fn init(io: std.Io, path: []const u8, allocator: std.mem.Allocator) !TimestampedLogger {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        return .{
            .file = file,
            .allocator = allocator,
            .start_time = std.Io.Clock.real.now(io).toMilliseconds(),
        };
    }

    fn deinit(self: *TimestampedLogger, io: std.Io) void {
        self.file.close(io);
    }

    fn log(self: *TimestampedLogger, io: std.Io, level: []const u8, comptime fmt: []const u8, args: anytype) !void {
        const elapsed = std.Io.Clock.real.now(io).toMilliseconds() - self.start_time;
        const msg = try std.fmt.allocPrint(self.allocator, "[{d}ms] [{s}] " ++ fmt ++ "\n", .{ elapsed, level } ++ args);
        defer self.allocator.free(msg);
        try self.file.writeStreamingAll(io, msg);
    }
};

test "timestamped test logging" {
    const io = std.testing.io;
    var logger = try TimestampedLogger.init(io, "timestamped.log", testing.allocator);
    defer logger.deinit(io);
    defer std.Io.Dir.cwd().deleteFile(io, "timestamped.log") catch {};

    try logger.log(io, "INFO", "Test initialization", .{});
    io.sleep(.fromNanoseconds(@intCast(10 * std.time.ns_per_ms)), .awake) catch {}; // Sleep 10ms
    try logger.log(io, "DEBUG", "Processing data", .{});
    try logger.log(io, "INFO", "Test complete", .{});

    const content = try std.Io.Dir.cwd().readFileAlloc(io, "timestamped.log", testing.allocator, .limited(1024));
    defer testing.allocator.free(content);

    try testing.expect(std.mem.indexOf(u8, content, "[INFO]") != null);
    try testing.expect(std.mem.indexOf(u8, content, "[DEBUG]") != null);
}
// ANCHOR_END: timestamped_logging

// ANCHOR: temp_file_logging
fn runTestWithTempLog(io: std.Io, allocator: std.mem.Allocator) ![]const u8 {
    // Create temporary file for test logs
    var tmp_dir = std.testing.tmpDir(.{});
    var dir = tmp_dir.dir;
    defer tmp_dir.cleanup();

    const log_file = try dir.createFile(io, "test.log", .{ .read = true });
    defer log_file.close(io);

    try log_file.writeStreamingAll(io, "Test execution started\n");
    try log_file.writeStreamingAll(io, "Running validation checks\n");
    try log_file.writeStreamingAll(io, "All checks passed\n");

    // Read back the log
    return (read_bytes: {
        var raw_reader = log_file.reader(io, &.{});
        break :read_bytes raw_reader.interface.allocRemaining(allocator, .limited(1024 * 1024));
    });
}

test "use temporary directory for test logs" {
    const io = std.testing.io;
    const log_content = try runTestWithTempLog(io, testing.allocator);
    defer testing.allocator.free(log_content);

    try testing.expect(std.mem.indexOf(u8, log_content, "Test execution started") != null);
    try testing.expect(std.mem.indexOf(u8, log_content, "All checks passed") != null);
}
// ANCHOR_END: temp_file_logging

// ANCHOR: structured_logging
const StructuredLogger = struct {
    file: std.Io.File,
    allocator: std.mem.Allocator,
    test_name: []const u8,

    fn init(io: std.Io, path: []const u8, test_name: []const u8, allocator: std.mem.Allocator) !StructuredLogger {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        var self = StructuredLogger{
            .file = file,
            .allocator = allocator,
            .test_name = test_name,
        };
        try self.logTestStart(io);
        return self;
    }

    fn deinit(self: *StructuredLogger, io: std.Io) void {
        self.logTestEnd(io) catch {};
        self.file.close(io);
    }

    fn logTestStart(self: *StructuredLogger, io: std.Io) !void {
        const msg = try std.fmt.allocPrint(self.allocator, "{{\"event\":\"test_start\",\"name\":\"{s}\"}}\n", .{self.test_name});
        defer self.allocator.free(msg);
        try self.file.writeStreamingAll(io, msg);
    }

    fn logTestEnd(self: *StructuredLogger, io: std.Io) !void {
        const msg = try std.fmt.allocPrint(self.allocator, "{{\"event\":\"test_end\",\"name\":\"{s}\"}}\n", .{self.test_name});
        defer self.allocator.free(msg);
        try self.file.writeStreamingAll(io, msg);
    }

    fn logAssertion(self: *StructuredLogger, io: std.Io, assertion: []const u8, passed: bool) !void {
        const msg = try std.fmt.allocPrint(self.allocator, "{{\"event\":\"assertion\",\"name\":\"{s}\",\"passed\":{}}}\n", .{ assertion, passed });
        defer self.allocator.free(msg);
        try self.file.writeStreamingAll(io, msg);
    }
};

test "structured JSON logging" {
    const io = std.testing.io;
    var logger = try StructuredLogger.init(io, "structured.log", "validation_test", testing.allocator);
    defer std.Io.Dir.cwd().deleteFile(io, "structured.log") catch {};

    try logger.logAssertion(io, "value_is_positive", true);
    try logger.logAssertion(io, "value_within_range", true);
    try logger.logAssertion(io, "value_not_zero", false);

    logger.deinit(io); // Close file before reading

    const content = try std.Io.Dir.cwd().readFileAlloc(io, "structured.log", testing.allocator, .limited(1024));
    defer testing.allocator.free(content);

    try testing.expect(std.mem.indexOf(u8, content, "test_start") != null);
    try testing.expect(std.mem.indexOf(u8, content, "assertion") != null);
    try testing.expect(std.mem.indexOf(u8, content, "test_end") != null);
}
// ANCHOR_END: structured_logging

// ANCHOR: multi_test_logging
const TestSuite = struct {
    log_file: std.Io.File,
    allocator: std.mem.Allocator,
    tests_run: usize = 0,
    tests_passed: usize = 0,

    fn init(io: std.Io, path: []const u8, allocator: std.mem.Allocator) !TestSuite {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        return .{
            .log_file = file,
            .allocator = allocator,
        };
    }

    fn deinit(self: *TestSuite, io: std.Io) void {
        self.writeSummary(io) catch {};
        self.log_file.close(io);
    }

    fn runTest(self: *TestSuite, io: std.Io, name: []const u8, passed: bool) !void {
        self.tests_run += 1;
        if (passed) self.tests_passed += 1;

        const status = if (passed) "PASS" else "FAIL";
        const msg = try std.fmt.allocPrint(self.allocator, "[{s}] {s}\n", .{ status, name });
        defer self.allocator.free(msg);
        try self.log_file.writeStreamingAll(io, msg);
    }

    fn writeSummary(self: *TestSuite, io: std.Io) !void {
        const msg = try std.fmt.allocPrint(self.allocator, "\nSummary: {d}/{d} tests passed\n", .{ self.tests_passed, self.tests_run });
        defer self.allocator.free(msg);
        try self.log_file.writeStreamingAll(io, msg);
    }
};

test "log multiple test results" {
    const io = std.testing.io;
    var suite = try TestSuite.init(io, "suite.log", testing.allocator);
    defer std.Io.Dir.cwd().deleteFile(io, "suite.log") catch {};

    try suite.runTest(io, "test_addition", true);
    try suite.runTest(io, "test_subtraction", true);
    try suite.runTest(io, "test_division", false);
    try suite.runTest(io, "test_multiplication", true);

    suite.deinit(io); // Close file before reading

    const content = try std.Io.Dir.cwd().readFileAlloc(io, "suite.log", testing.allocator, .limited(1024));
    defer testing.allocator.free(content);

    try testing.expect(std.mem.indexOf(u8, content, "[PASS] test_addition") != null);
    try testing.expect(std.mem.indexOf(u8, content, "[FAIL] test_division") != null);
    try testing.expect(std.mem.indexOf(u8, content, "Summary: 3/4 tests passed") != null);
}
// ANCHOR_END: multi_test_logging

// ANCHOR: error_logging
const ErrorLogger = struct {
    file: std.Io.File,
    allocator: std.mem.Allocator,

    fn init(io: std.Io, path: []const u8, allocator: std.mem.Allocator) !ErrorLogger {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        return .{
            .file = file,
            .allocator = allocator,
        };
    }

    fn deinit(self: *ErrorLogger, io: std.Io) void {
        self.file.close(io);
    }

    fn logError(self: *ErrorLogger, io: std.Io, err: anyerror, context: []const u8) !void {
        const msg = try std.fmt.allocPrint(self.allocator, "ERROR: {s} - {s}\n", .{ @errorName(err), context });
        defer self.allocator.free(msg);
        try self.file.writeStreamingAll(io, msg);
    }

    fn logSuccess(self: *ErrorLogger, io: std.Io, operation: []const u8) !void {
        const msg = try std.fmt.allocPrint(self.allocator, "SUCCESS: {s}\n", .{operation});
        defer self.allocator.free(msg);
        try self.file.writeStreamingAll(io, msg);
    }
};

fn riskyOperation(value: i32) !i32 {
    if (value < 0) return error.InvalidValue;
    if (value > 100) return error.OutOfRange;
    return value * 2;
}

test "log errors during testing" {
    const io = std.testing.io;
    var logger = try ErrorLogger.init(io, "errors.log", testing.allocator);
    defer logger.deinit(io);
    defer std.Io.Dir.cwd().deleteFile(io, "errors.log") catch {};

    // Test error cases
    if (riskyOperation(-5)) |_| {
        try logger.logSuccess(io, "negative value handling");
    } else |err| {
        try logger.logError(io, err, "processing negative value");
    }

    if (riskyOperation(200)) |_| {
        try logger.logSuccess(io, "large value handling");
    } else |err| {
        try logger.logError(io, err, "processing large value");
    }

    // Test success case
    if (riskyOperation(50)) |_| {
        try logger.logSuccess(io, "valid value processing");
    } else |err| {
        try logger.logError(io, err, "processing valid value");
    }

    const content = try std.Io.Dir.cwd().readFileAlloc(io, "errors.log", testing.allocator, .limited(1024));
    defer testing.allocator.free(content);

    try testing.expect(std.mem.indexOf(u8, content, "ERROR: InvalidValue") != null);
    try testing.expect(std.mem.indexOf(u8, content, "ERROR: OutOfRange") != null);
    try testing.expect(std.mem.indexOf(u8, content, "SUCCESS: valid value processing") != null);
}
// ANCHOR_END: error_logging

// ANCHOR: buffered_logging
const BufferedTestLogger = struct {
    buffer: std.ArrayList(u8),
    allocator: std.mem.Allocator,

    fn init(allocator: std.mem.Allocator) BufferedTestLogger {
        return .{
            .buffer = std.ArrayList(u8).empty,
            .allocator = allocator,
        };
    }

    fn deinit(self: *BufferedTestLogger) void {
        self.buffer.deinit(self.allocator);
    }

    fn log(self: *BufferedTestLogger, comptime fmt: []const u8, args: anytype) !void {
        try self.buffer.print(self.allocator, fmt, args);
        try self.buffer.append(self.allocator, '\n');
    }

    fn writeToFile(self: *BufferedTestLogger, io: std.Io, path: []const u8) !void {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        defer file.close(io);
        try file.writeStreamingAll(io, self.buffer.items);
    }
};

test "buffered logging with file write" {
    const io = std.testing.io;
    var logger = BufferedTestLogger.init(testing.allocator);
    defer logger.deinit();

    try logger.log("Starting test suite", .{});
    try logger.log("Test 1: {s}", .{"PASSED"});
    try logger.log("Test 2: {s}", .{"PASSED"});
    try logger.log("Test 3: {s}", .{"FAILED"});

    // Write buffer to file
    try logger.writeToFile(io, "buffered.log");
    defer std.Io.Dir.cwd().deleteFile(io, "buffered.log") catch {};

    const content = try std.Io.Dir.cwd().readFileAlloc(io, "buffered.log", testing.allocator, .limited(1024));
    defer testing.allocator.free(content);

    try testing.expect(std.mem.indexOf(u8, content, "Starting test suite") != null);
    try testing.expect(std.mem.indexOf(u8, content, "Test 3: FAILED") != null);
}
// ANCHOR_END: buffered_logging

// ANCHOR: performance_logging
const PerfLogger = struct {
    file: std.Io.File,
    allocator: std.mem.Allocator,

    fn init(io: std.Io, path: []const u8, allocator: std.mem.Allocator) !PerfLogger {
        const file = try std.Io.Dir.cwd().createFile(io, path, .{});
        return .{
            .file = file,
            .allocator = allocator,
        };
    }

    fn deinit(self: *PerfLogger, io: std.Io) void {
        self.file.close(io);
    }

    fn logTiming(self: *PerfLogger, io: std.Io, operation: []const u8, duration_ns: u64) !void {
        const duration_ms = @as(f64, @floatFromInt(duration_ns)) / @as(f64, @floatFromInt(std.time.ns_per_ms));
        const msg = try std.fmt.allocPrint(self.allocator, "{s}: {d:.3}ms\n", .{ operation, duration_ms });
        defer self.allocator.free(msg);
        try self.file.writeStreamingAll(io, msg);
    }
};

fn benchmarkOperation() void {
    var sum: u64 = 0;
    var i: u64 = 0;
    while (i < 1000000) : (i += 1) {
        sum +%= i;
    }
    std.mem.doNotOptimizeAway(sum);
}

test "log performance metrics" {
    const io = std.testing.io;
    var logger = try PerfLogger.init(io, "perf.log", testing.allocator);
    defer logger.deinit(io);
    defer std.Io.Dir.cwd().deleteFile(io, "perf.log") catch {};

    const start = std.Io.Clock.awake.now(io).toNanoseconds();
    benchmarkOperation();
    const end = std.Io.Clock.awake.now(io).toNanoseconds();

    try logger.logTiming(io, "benchmark_operation", @intCast(end - start));

    const content = try std.Io.Dir.cwd().readFileAlloc(io, "perf.log", testing.allocator, .limited(1024));
    defer testing.allocator.free(content);

    try testing.expect(std.mem.indexOf(u8, content, "benchmark_operation") != null);
    try testing.expect(std.mem.indexOf(u8, content, "ms") != null);
}
// ANCHOR_END: performance_logging
