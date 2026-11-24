const std = @import("std");
const testing = std.testing;
const Thread = std.Thread;
const Mutex = std.Io.Mutex;

// ANCHOR: basic_mutex
test "basic mutex usage" {
    const io = std.testing.io;
    var mutex = Mutex.init;
    var counter: i32 = 0;

    mutex.lockUncancelable(io);
    counter += 1;
    mutex.unlock(io);

    try testing.expectEqual(@as(i32, 1), counter);
}
// ANCHOR_END: basic_mutex

// ANCHOR: defer_unlock
test "defer for automatic unlock" {
    const io = std.testing.io;
    var mutex = Mutex.init;
    var value: i32 = 0;

    {
        mutex.lockUncancelable(io);
        defer mutex.unlock(io);
        value = 42;
        // mutex automatically unlocks when scope exits
    }

    try testing.expectEqual(@as(i32, 42), value);
}
// ANCHOR_END: defer_unlock

// ANCHOR: protecting_shared_data
const BankAccount = struct {
    balance: i64,
    mutex: Mutex,

    fn init(initial_balance: i64) BankAccount {
        return .{
            .balance = initial_balance,
            .mutex = .init,
        };
    }

    fn deposit(self: *BankAccount, io: std.Io, amount: i64) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        self.balance += amount;
    }

    fn withdraw(self: *BankAccount, io: std.Io, amount: i64) bool {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        if (self.balance >= amount) {
            self.balance -= amount;
            return true;
        }
        return false;
    }

    fn getBalance(self: *BankAccount, io: std.Io) i64 {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        return self.balance;
    }
};

test "protecting shared data with mutex" {
    const io = std.testing.io;
    var account = BankAccount.init(1000);

    var threads: [10]Thread = undefined;

    // Spawn threads that deposit money
    for (&threads) |*thread| {
        thread.* = try Thread.spawn(.{}, depositWorker, .{ io, &account });
    }

    for (threads) |thread| {
        thread.join();
    }

    try testing.expectEqual(@as(i64, 1100), account.getBalance(io));
}

fn depositWorker(io: std.Io, account: *BankAccount) void {
    account.deposit(io, 10);
}
// ANCHOR_END: protecting_shared_data

// ANCHOR: multiple_operations
const TransferError = error{InsufficientFunds};

fn transfer(io: std.Io, from: *BankAccount, to: *BankAccount, amount: i64) TransferError!void {
    // Lock both accounts to ensure atomic transfer
    from.mutex.lockUncancelable(io);
    defer from.mutex.unlock(io);

    to.mutex.lockUncancelable(io);
    defer to.mutex.unlock(io);

    if (from.balance < amount) {
        return TransferError.InsufficientFunds;
    }

    from.balance -= amount;
    to.balance += amount;
}

test "atomic transfer between accounts" {
    const io = std.testing.io;
    var account1 = BankAccount.init(1000);
    var account2 = BankAccount.init(500);

    try transfer(io, &account1, &account2, 300);

    try testing.expectEqual(@as(i64, 700), account1.getBalance(io));
    try testing.expectEqual(@as(i64, 800), account2.getBalance(io));
}
// ANCHOR_END: multiple_operations

// ANCHOR: critical_section
const SharedBuffer = struct {
    data: [100]u8,
    write_index: usize,
    mutex: Mutex,

    fn init() SharedBuffer {
        return .{
            .data = @as([100]u8, @splat(0)),
            .write_index = 0,
            .mutex = .init,
        };
    }

    fn append(self: *SharedBuffer, io: std.Io, value: u8) bool {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);

        // Critical section: only one thread can execute this at a time
        if (self.write_index >= self.data.len) {
            return false;
        }

        self.data[self.write_index] = value;
        self.write_index += 1;
        return true;
    }

    fn size(self: *SharedBuffer, io: std.Io) usize {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        return self.write_index;
    }
};

test "critical section protection" {
    const io = std.testing.io;
    var buffer = SharedBuffer.init();

    var threads: [10]Thread = undefined;
    for (&threads, 0..) |*thread, i| {
        thread.* = try Thread.spawn(.{}, appendWorker, .{ io, &buffer, @as(u8, @intCast(i)) });
    }

    for (threads) |thread| {
        thread.join();
    }

    try testing.expectEqual(@as(usize, 10), buffer.size(io));
}

fn appendWorker(io: std.Io, buffer: *SharedBuffer, value: u8) void {
    _ = buffer.append(io, value);
}
// ANCHOR_END: critical_section

// ANCHOR: nested_locking_safe
const NestedCounter = struct {
    value: i32,
    mutex: Mutex,

    fn init() NestedCounter {
        return .{
            .value = 0,
            .mutex = .init,
        };
    }

    fn increment(self: *NestedCounter, io: std.Io) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        self.value += 1;
    }

    fn incrementBy(self: *NestedCounter, io: std.Io, amount: i32) void {
        // Don't call increment() here - it would try to lock again (deadlock)
        // Instead, duplicate the logic or restructure
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        self.value += amount;
    }

    fn safeIncrementBy(self: *NestedCounter, io: std.Io, amount: i32) void {
        // Safe pattern: internal method without lock
        var i: i32 = 0;
        while (i < amount) : (i += 1) {
            self.increment(io);
        }
    }
};

test "avoiding nested locking" {
    const io = std.testing.io;
    var counter = NestedCounter.init();
    counter.incrementBy(io, 5);
    try testing.expectEqual(@as(i32, 5), counter.value);
}
// ANCHOR_END: nested_locking_safe

// ANCHOR: lock_ordering
// Always lock mutexes in the same order to avoid deadlock
fn safeConcurrentTransfer(
    io: std.Io,
    account1: *BankAccount,
    account2: *BankAccount,
    amount: i64,
) TransferError!void {
    // Lock accounts in consistent order based on memory address
    const first = if (@intFromPtr(account1) < @intFromPtr(account2)) account1 else account2;
    const second = if (@intFromPtr(account1) < @intFromPtr(account2)) account2 else account1;

    first.mutex.lockUncancelable(io);
    defer first.mutex.unlock(io);

    second.mutex.lockUncancelable(io);
    defer second.mutex.unlock(io);

    if (account1.balance < amount) {
        return TransferError.InsufficientFunds;
    }

    account1.balance -= amount;
    account2.balance += amount;
}

test "lock ordering prevents deadlock" {
    const io = std.testing.io;
    var account1 = BankAccount.init(1000);
    var account2 = BankAccount.init(500);

    try safeConcurrentTransfer(io, &account1, &account2, 100);
    try safeConcurrentTransfer(io, &account2, &account1, 50);

    try testing.expectEqual(@as(i64, 950), account1.balance);
    try testing.expectEqual(@as(i64, 550), account2.balance);
}
// ANCHOR_END: lock_ordering

// ANCHOR: granular_locking
const ConcurrentHashMap = struct {
    buckets: [16]Bucket,
    allocator: std.mem.Allocator,

    const Bucket = struct {
        items: std.ArrayList(Entry),
        mutex: Mutex,
    };

    const Entry = struct {
        key: u32,
        value: i32,
    };

    fn init(allocator: std.mem.Allocator) ConcurrentHashMap {
        var map: ConcurrentHashMap = .{
            .buckets = undefined,
            .allocator = allocator,
        };
        for (&map.buckets) |*bucket| {
            bucket.* = .{
                .items = std.ArrayList(Entry).empty,
                .mutex = .init,
            };
        }
        return map;
    }

    fn deinit(self: *ConcurrentHashMap) void {
        for (&self.buckets) |*bucket| {
            bucket.items.deinit(self.allocator);
        }
    }

    fn put(self: *ConcurrentHashMap, io: std.Io, key: u32, value: i32) !void {
        const bucket_index = key % self.buckets.len;
        var bucket = &self.buckets[bucket_index];

        bucket.mutex.lockUncancelable(io);
        defer bucket.mutex.unlock(io);

        // Check if key exists
        for (bucket.items.items) |*entry| {
            if (entry.key == key) {
                entry.value = value;
                return;
            }
        }

        // Add new entry
        try bucket.items.append(self.allocator, .{ .key = key, .value = value });
    }

    fn get(self: *ConcurrentHashMap, io: std.Io, key: u32) ?i32 {
        const bucket_index = key % self.buckets.len;
        var bucket = &self.buckets[bucket_index];

        bucket.mutex.lockUncancelable(io);
        defer bucket.mutex.unlock(io);

        for (bucket.items.items) |entry| {
            if (entry.key == key) {
                return entry.value;
            }
        }
        return null;
    }
};

test "granular locking with multiple mutexes" {
    const io = std.testing.io;
    var map = ConcurrentHashMap.init(testing.allocator);
    defer map.deinit();

    try map.put(io, 1, 100);
    try map.put(io, 17, 200); // Same bucket as 1 (1 % 16 == 17 % 16)

    try testing.expectEqual(@as(i32, 100), map.get(io, 1).?);
    try testing.expectEqual(@as(i32, 200), map.get(io, 17).?);
}
// ANCHOR_END: granular_locking

// ANCHOR: mutex_initialization
test "mutex initialization patterns" {
    const io = std.testing.io;
    // Default initialization
    var mutex1 = Mutex.init;
    mutex1.lockUncancelable(io);
    mutex1.unlock(io);

    // Struct with embedded mutex
    const Data = struct {
        value: i32,
        lock: Mutex = .init,
    };

    var data = Data{ .value = 42 };
    data.lock.lockUncancelable(io);
    defer data.lock.unlock(io);
    try testing.expectEqual(@as(i32, 42), data.value);
}
// ANCHOR_END: mutex_initialization

// ANCHOR: scoped_access
const SafeCounter = struct {
    value: i32,
    mutex: Mutex,

    fn init() SafeCounter {
        return .{
            .value = 0,
            .mutex = .init,
        };
    }

    fn add(self: *SafeCounter, io: std.Io, amount: i32) void {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        self.value += amount;
    }

    fn get(self: *SafeCounter, io: std.Io) i32 {
        self.mutex.lockUncancelable(io);
        defer self.mutex.unlock(io);
        return self.value;
    }
};

test "scoped mutex access" {
    const io = std.testing.io;
    var counter = SafeCounter.init();
    counter.add(io, 10);

    const result = counter.get(io);
    try testing.expectEqual(@as(i32, 10), result);
}
// ANCHOR_END: scoped_access

// ANCHOR: benchmarking_contention
test "mutex contention stress test" {
    const io = std.testing.io;
    var counter = SafeCounter.init();
    var threads: [100]Thread = undefined;

    const start = std.Io.Clock.real.now(io).toMilliseconds();

    for (&threads) |*thread| {
        thread.* = try Thread.spawn(.{}, stressWorker, .{ io, &counter });
    }

    for (threads) |thread| {
        thread.join();
    }

    const elapsed = std.Io.Clock.real.now(io).toMilliseconds() - start;

    // Each thread increments 100 times
    try testing.expectEqual(@as(i32, 10000), counter.value);

    std.debug.print("Mutex contention test: {} threads, {}ms\n", .{ threads.len, elapsed });
}

fn stressWorker(io: std.Io, counter: *SafeCounter) void {
    var i: usize = 0;
    while (i < 100) : (i += 1) {
        counter.add(io, 1);
    }
}
// ANCHOR_END: benchmarking_contention
