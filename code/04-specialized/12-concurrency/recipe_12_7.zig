const std = @import("std");
const testing = std.testing;
const Thread = std.Thread;
const Mutex = std.Io.Mutex;
const RwLock = std.Io.RwLock;

// ANCHOR: basic_rwlock
const SharedData = struct {
    value: i32,
    lock: RwLock,

    fn init() SharedData {
        return .{
            .value = 0,
            .lock = .init,
        };
    }

    fn read(self: *SharedData, io: std.Io) i32 {
        self.lock.lockSharedUncancelable(io);
        defer self.lock.unlockShared(io);
        return self.value;
    }

    fn write(self: *SharedData, io: std.Io, value: i32) void {
        self.lock.lockUncancelable(io);
        defer self.lock.unlock(io);
        self.value = value;
    }
};

test "read-write lock basic usage" {
    const io = std.testing.io;
    var data = SharedData.init();

    data.write(io, 42);
    const value = data.read(io);

    try testing.expectEqual(@as(i32, 42), value);
}
// ANCHOR_END: basic_rwlock

// ANCHOR: concurrent_readers
fn reader(io: std.Io, data: *SharedData, sum: *std.atomic.Value(i32)) void {
    var total: i32 = 0;
    var i: usize = 0;
    while (i < 100) : (i += 1) {
        total += data.read(io);
        io.sleep(.fromNanoseconds(@intCast(std.time.ns_per_ms)), .awake) catch {};
    }
    _ = sum.fetchAdd(@as(i32, total), .monotonic);
}

fn writer(io: std.Io, data: *SharedData) void {
    var i: i32 = 1;
    while (i <= 10) : (i += 1) {
        data.write(io, i);
        io.sleep(.fromNanoseconds(@intCast(10 * std.time.ns_per_ms)), .awake) catch {};
    }
}

test "multiple concurrent readers" {
    const io = std.testing.io;
    var data = SharedData.init();
    data.write(io, 5);

    var sum = std.atomic.Value(i32).init(0);

    var readers: [4]Thread = undefined;
    for (&readers) |*thread| {
        thread.* = try Thread.spawn(.{}, reader, .{ io, &data, &sum });
    }

    const writer_thread = try Thread.spawn(.{}, writer, .{ io, &data });

    for (readers) |thread| {
        thread.join();
    }
    writer_thread.join();

    // Readers can proceed concurrently
    try testing.expect(sum.load(.monotonic) > 0);
}
// ANCHOR_END: concurrent_readers

// ANCHOR: cache_example
const Cache = struct {
    data: std.StringHashMap([]const u8),
    lock: RwLock,
    allocator: std.mem.Allocator,

    fn init(allocator: std.mem.Allocator) Cache {
        return .{
            .data = std.StringHashMap([]const u8).init(allocator),
            .lock = .init,
            .allocator = allocator,
        };
    }

    fn deinit(self: *Cache) void {
        self.data.deinit();
    }

    fn get(self: *Cache, io: std.Io, key: []const u8) ?[]const u8 {
        self.lock.lockSharedUncancelable(io);
        defer self.lock.unlockShared(io);
        return self.data.get(key);
    }

    fn put(self: *Cache, io: std.Io, key: []const u8, value: []const u8) !void {
        self.lock.lockUncancelable(io);
        defer self.lock.unlock(io);
        try self.data.put(key, value);
    }
};

test "cache with read-write lock" {
    const io = std.testing.io;
    var cache = Cache.init(testing.allocator);
    defer cache.deinit();

    try cache.put(io, "key1", "value1");
    try cache.put(io, "key2", "value2");

    const value1 = cache.get(io, "key1");
    try testing.expect(value1 != null);
    try testing.expectEqualStrings("value1", value1.?);
}
// ANCHOR_END: cache_example

// ANCHOR: read_write_patterns
const Counter = struct {
    value: i32,
    lock: RwLock,

    fn init() Counter {
        return .{
            .value = 0,
            .lock = .init,
        };
    }

    fn increment(self: *Counter, io: std.Io) void {
        self.lock.lockUncancelable(io);
        defer self.lock.unlock(io);
        self.value += 1;
    }

    fn decrement(self: *Counter, io: std.Io) void {
        self.lock.lockUncancelable(io);
        defer self.lock.unlock(io);
        self.value -= 1;
    }

    fn get(self: *Counter, io: std.Io) i32 {
        self.lock.lockSharedUncancelable(io);
        defer self.lock.unlockShared(io);
        return self.value;
    }
};

fn incrementWorker(io: std.Io, counter: *Counter) void {
    var i: usize = 0;
    while (i < 100) : (i += 1) {
        counter.increment(io);
    }
}

fn readWorker(io: std.Io, counter: *Counter, samples: *std.atomic.Value(i32)) void {
    var i: usize = 0;
    while (i < 100) : (i += 1) {
        const value = counter.get(io);
        if (value > 0) {
            _ = samples.fetchAdd(@as(i32, 1), .monotonic);
        }
        io.sleep(.fromNanoseconds(@intCast(std.time.ns_per_ms / 10)), .awake) catch {};
    }
}

test "read-write patterns" {
    const io = std.testing.io;
    var counter = Counter.init();
    var samples = std.atomic.Value(i32).init(0);

    var writers: [2]Thread = undefined;
    var readers: [4]Thread = undefined;

    for (&writers) |*thread| {
        thread.* = try Thread.spawn(.{}, incrementWorker, .{ io, &counter });
    }

    for (&readers) |*thread| {
        thread.* = try Thread.spawn(.{}, readWorker, .{ io, &counter, &samples });
    }

    for (writers) |thread| {
        thread.join();
    }
    for (readers) |thread| {
        thread.join();
    }

    try testing.expectEqual(@as(i32, 200), counter.get(io));
}
// ANCHOR_END: read_write_patterns
