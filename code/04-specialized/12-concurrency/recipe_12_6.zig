const std = @import("std");
const testing = std.testing;
const Thread = std.Thread;
const Mutex = std.Io.Mutex;
const Condition = std.Io.Condition;

// ANCHOR: basic_condition
const WaitNotify = struct {
    ready: bool,
    mutex: Mutex,
    condition: Condition,

    fn init() WaitNotify {
        return .{
            .ready = false,
            .mutex = .init,
            .condition = .init,
        };
    }

    fn wait(self: *WaitNotify, io: std.Io) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        while (!self.ready) {
            self.condition.waitUncancelable(io, &self.mutex);
        }
    }

    fn notify(self: *WaitNotify, io: std.Io) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        self.ready = true;
        self.condition.signal(io);
    }
};

fn waiter(io: std.Io, wn: *WaitNotify, result: *i32) void {
    wn.wait(io);
    result.* = 42;
}

fn notifier(io: std.Io, wn: *WaitNotify) void {
    io.sleep(.fromNanoseconds(@intCast(10 * std.time.ns_per_ms)), .awake) catch {};
    wn.notify(io);
}

test "basic wait and notify" {
    const io = std.testing.io;
    var wn = WaitNotify.init();
    var result: i32 = 0;

    const wait_thread = try Thread.spawn(.{}, waiter, .{ io, &wn, &result });
    const notify_thread = try Thread.spawn(.{}, notifier, .{ io, &wn });

    wait_thread.join();
    notify_thread.join();

    try testing.expectEqual(@as(i32, 42), result);
}
// ANCHOR_END: basic_condition

// ANCHOR: blocking_queue
const BlockingQueue = struct {
    buffer: []i32,
    head: usize,
    tail: usize,
    count: usize,
    mutex: Mutex,
    not_empty: Condition,
    not_full: Condition,
    capacity: usize,

    fn init(allocator: std.mem.Allocator, capacity: usize) !BlockingQueue {
        const buffer = try allocator.alloc(i32, capacity);
        return .{
            .buffer = buffer,
            .head = 0,
            .tail = 0,
            .count = 0,
            .mutex = .init,
            .not_empty = .init,
            .not_full = .init,
            .capacity = capacity,
        };
    }

    fn deinit(self: *BlockingQueue, allocator: std.mem.Allocator) void {
        allocator.free(self.buffer);
    }

    fn push(self: *BlockingQueue, io: std.Io, item: i32) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        while (self.count >= self.capacity) {
            self.not_full.waitUncancelable(io, &self.mutex);
        }

        self.buffer[self.tail] = item;
        self.tail = (self.tail + 1) % self.capacity;
        self.count += 1;

        self.not_empty.signal(io);
    }

    fn pop(self: *BlockingQueue, io: std.Io) i32 {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        while (self.count == 0) {
            self.not_empty.waitUncancelable(io, &self.mutex);
        }

        const item = self.buffer[self.head];
        self.head = (self.head + 1) % self.capacity;
        self.count -= 1;

        self.not_full.signal(io);

        return item;
    }
};

fn blockingProducer(io: std.Io, queue: *BlockingQueue) void {
    var i: i32 = 0;
    while (i < 20) : (i += 1) {
        queue.push(io, i);
    }
}

fn blockingConsumer(io: std.Io, queue: *BlockingQueue, sum: *i32) void {
    var total: i32 = 0;
    var i: i32 = 0;
    while (i < 20) : (i += 1) {
        total += queue.pop(io);
    }
    sum.* = total;
}

test "blocking queue with conditions" {
    const io = std.testing.io;
    var queue = try BlockingQueue.init(testing.allocator, 5);
    defer queue.deinit(testing.allocator);

    var sum: i32 = 0;

    const producer_thread = try Thread.spawn(.{}, blockingProducer, .{ io, &queue });
    const consumer_thread = try Thread.spawn(.{}, blockingConsumer, .{ io, &queue, &sum });

    producer_thread.join();
    consumer_thread.join();

    // Sum of 0..19 = 190
    try testing.expectEqual(@as(i32, 190), sum);
}
// ANCHOR_END: blocking_queue

// ANCHOR: semaphore
const Semaphore = struct {
    count: usize,
    mutex: Mutex,
    condition: Condition,

    fn init(initial_count: usize) Semaphore {
        return .{
            .count = initial_count,
            .mutex = .init,
            .condition = .init,
        };
    }

    fn acquire(self: *Semaphore, io: std.Io) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        while (self.count == 0) {
            self.condition.waitUncancelable(io, &self.mutex);
        }

        self.count -= 1;
    }

    fn release(self: *Semaphore, io: std.Io) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        self.count += 1;
        self.condition.signal(io);
    }
};

fn semWorker(io: std.Io, sem: *Semaphore, counter: *std.atomic.Value(i32)) void {
    sem.acquire(io);
    defer sem.release(io);

    // Critical section
    _ = counter.fetchAdd(@as(i32, 1), .monotonic);
    io.sleep(.fromNanoseconds(@intCast(5 * std.time.ns_per_ms)), .awake) catch {};
}

test "semaphore limits concurrency" {
    const io = std.testing.io;
    var sem = Semaphore.init(2); // Max 2 concurrent
    var counter = std.atomic.Value(i32).init(0);

    var threads: [5]Thread = undefined;
    for (&threads) |*thread| {
        thread.* = try Thread.spawn(.{}, semWorker, .{ io, &sem, &counter });
    }

    for (threads) |thread| {
        thread.join();
    }

    try testing.expectEqual(@as(i32, 5), counter.load(.monotonic));
}
// ANCHOR_END: semaphore

// ANCHOR: barrier
const Barrier = struct {
    count: usize,
    waiting: usize,
    generation: usize,
    mutex: Mutex,
    condition: Condition,

    fn init(count: usize) Barrier {
        return .{
            .count = count,
            .waiting = 0,
            .generation = 0,
            .mutex = .init,
            .condition = .init,
        };
    }

    fn wait(self: *Barrier, io: std.Io) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        const gen = self.generation;
        self.waiting += 1;

        if (self.waiting >= self.count) {
            // Last thread arrives
            self.waiting = 0;
            self.generation += 1;
            self.condition.broadcast(io);
        } else {
            // Wait for others
            while (gen == self.generation) {
                self.condition.waitUncancelable(io, &self.mutex);
            }
        }
    }
};

fn barrierWorker(io: std.Io, barrier: *Barrier, id: usize, results: []usize, phase: *std.atomic.Value(usize)) void {
    // Phase 1
    results[id] = id * 2;

    barrier.wait(io); // Sync point

    // Phase 2 - all threads have completed phase 1
    _ = phase.fetchAdd(@as(usize, 1), .monotonic);
}

test "barrier synchronization" {
    const io = std.testing.io;
    var barrier = Barrier.init(4);
    var results: [4]usize = undefined;
    var phase = std.atomic.Value(usize).init(0);

    var threads: [4]Thread = undefined;
    for (&threads, 0..) |*thread, i| {
        thread.* = try Thread.spawn(.{}, barrierWorker, .{ io, &barrier, i, &results, &phase });
    }

    for (threads) |thread| {
        thread.join();
    }

    // Verify all threads completed phase 1 before phase 2
    try testing.expectEqual(@as(usize, 4), phase.load(.monotonic));

    // Verify all phase 1 results are set
    try testing.expectEqual(@as(usize, 0), results[0]);
    try testing.expectEqual(@as(usize, 2), results[1]);
    try testing.expectEqual(@as(usize, 4), results[2]);
    try testing.expectEqual(@as(usize, 6), results[3]);
}
// ANCHOR_END: barrier

// ANCHOR: latch
const Latch = struct {
    count: std.atomic.Value(usize),
    mutex: Mutex,
    condition: Condition,

    fn init(count: usize) Latch {
        return .{
            .count = std.atomic.Value(usize).init(count),
            .mutex = .init,
            .condition = .init,
        };
    }

    fn countDown(self: *Latch, io: std.Io) void {
        const old = self.count.fetchSub(@as(usize, 1), .release);
        if (old == 1) {
            self.mutex.lockUncancelable(io);
            defer self.mutex.unlock(io);
            self.condition.broadcast(io);
        }
    }

    fn wait(self: *Latch, io: std.Io) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        while (self.count.load(.acquire) > 0) {
            self.condition.waitUncancelable(io, &self.mutex);
        }
    }
};

fn latchWorker(io: std.Io, latch: *Latch) void {
    io.sleep(.fromNanoseconds(@intCast(10 * std.time.ns_per_ms)), .awake) catch {};
    latch.countDown(io);
}

test "latch waits for all events" {
    const io = std.testing.io;
    var latch = Latch.init(3);

    var threads: [3]Thread = undefined;
    for (&threads) |*thread| {
        thread.* = try Thread.spawn(.{}, latchWorker, .{ io, &latch });
    }

    latch.wait(io); // Block until all threads count down

    for (threads) |thread| {
        thread.join();
    }

    try testing.expectEqual(@as(usize, 0), latch.count.load(.monotonic));
}
// ANCHOR_END: latch

// ANCHOR: broadcast_wait
const BroadcastSignal = struct {
    flag: bool,
    mutex: Mutex,
    condition: Condition,

    fn init() BroadcastSignal {
        return .{
            .flag = false,
            .mutex = .init,
            .condition = .init,
        };
    }

    fn wait(self: *BroadcastSignal, io: std.Io) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        while (!self.flag) {
            self.condition.waitUncancelable(io, &self.mutex);
        }
    }

    fn broadcast(self: *BroadcastSignal, io: std.Io) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        self.flag = true;
        self.condition.broadcast(io); // Wake all waiters
    }
};

fn broadcastWaiter(io: std.Io, signal: *BroadcastSignal, counter: *std.atomic.Value(i32)) void {
    signal.wait(io);
    _ = counter.fetchAdd(@as(i32, 1), .monotonic);
}

test "broadcast wakes all waiters" {
    const io = std.testing.io;
    var signal = BroadcastSignal.init();
    var counter = std.atomic.Value(i32).init(0);

    var threads: [5]Thread = undefined;
    for (&threads) |*thread| {
        thread.* = try Thread.spawn(.{}, broadcastWaiter, .{ io, &signal, &counter });
    }

    io.sleep(.fromNanoseconds(@intCast(20 * std.time.ns_per_ms)), .awake) catch {};
    signal.broadcast(io);

    for (threads) |thread| {
        thread.join();
    }

    try testing.expectEqual(@as(i32, 5), counter.load(.monotonic));
}
// ANCHOR_END: broadcast_wait

// ANCHOR: timed_wait
const TimedWait = struct {
    ready: bool,
    mutex: Mutex,
    condition: Condition,

    fn init() TimedWait {
        return .{
            .ready = false,
            .mutex = .init,
            .condition = .init,
        };
    }

    fn waitFor(self: *TimedWait, io: std.Io, timeout_ms: u64) bool {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        const timeout_ns = timeout_ms * std.time.ns_per_ms;

        const timeout: std.Io.Timeout = .{ .duration = .{ .raw = .fromNanoseconds(@intCast(timeout_ns)), .clock = .awake } };
        const deadline = timeout.toDeadline(io);
        while (!self.ready) {
            // Keep one deadline across spurious wakeups.
            self.condition.waitTimeout(io, &self.mutex, deadline) catch {
                return false; // Timeout
            };
        }

        return true;
    }

    fn signal(self: *TimedWait, io: std.Io) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        self.ready = true;
        self.condition.signal(io);
    }
};

test "timed wait timeout" {
    const io = std.testing.io;
    var tw = TimedWait.init();

    const timed_out = !tw.waitFor(io, 50);
    try testing.expect(timed_out);
}

test "timed wait success" {
    const io = std.testing.io;
    var tw = TimedWait.init();

    const thread = try Thread.spawn(.{}, timedSignaler, .{ io, &tw });

    const success = tw.waitFor(io, 100);
    try testing.expect(success);

    thread.join();
}

fn timedSignaler(io: std.Io, tw: *TimedWait) void {
    io.sleep(.fromNanoseconds(@intCast(20 * std.time.ns_per_ms)), .awake) catch {};
    tw.signal(io);
}
// ANCHOR_END: timed_wait

// ANCHOR: event
const Event = struct {
    signaled: std.atomic.Value(bool),
    mutex: Mutex,
    condition: Condition,

    fn init() Event {
        return .{
            .signaled = std.atomic.Value(bool).init(false),
            .mutex = .init,
            .condition = .init,
        };
    }

    fn wait(self: *Event, io: std.Io) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        while (!self.signaled.load(.acquire)) {
            self.condition.waitUncancelable(io, &self.mutex);
        }
    }

    fn set(self: *Event, io: std.Io) void {
        self.signaled.store(true, .release);

        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        self.condition.broadcast(io);
    }

    fn reset(self: *Event) void {
        self.signaled.store(false, .release);
    }
};

fn eventWaiter(io: std.Io, event: *Event, result: *i32) void {
    event.wait(io);
    result.* = 100;
}

test "event signaling" {
    const io = std.testing.io;
    var event = Event.init();
    var result: i32 = 0;

    const thread = try Thread.spawn(.{}, eventWaiter, .{ io, &event, &result });

    io.sleep(.fromNanoseconds(@intCast(10 * std.time.ns_per_ms)), .awake) catch {};
    event.set(io);

    thread.join();

    try testing.expectEqual(@as(i32, 100), result);
}
// ANCHOR_END: event
