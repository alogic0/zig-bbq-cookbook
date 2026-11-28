## Problem

You need to protect shared mutable data from race conditions when multiple threads access it concurrently. Without synchronization, concurrent reads and writes can corrupt data and cause unpredictable behavior.

## Solution

Use `std.Io.Mutex` to create critical sections where only one thread can execute at a time.

### Basic Mutex Usage

```zig
{{#include ../../../code/04-specialized/12-concurrency/recipe_12_2.zig:basic_mutex}}
```

### Defer for Automatic Unlock

Always use `defer` to ensure the mutex is unlocked, even if an error occurs:

```zig
{{#include ../../../code/04-specialized/12-concurrency/recipe_12_2.zig:defer_unlock}}
```

### Protecting Shared Data

Embed the mutex with the data it protects:

```zig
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
```

This pattern ensures the mutex is always held when accessing `balance`, preventing race conditions.

## Discussion

### Critical Sections

A critical section is code that must execute atomically with respect to other threads. Keep critical sections as short as possible to minimize contention:

```zig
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
```

### Atomic Multi-Object Operations

When an operation involves multiple objects, you must lock all of them to ensure atomicity:

```zig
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
```

However, this approach can deadlock if two threads try to transfer in opposite directions simultaneously.

### Preventing Deadlock with Lock Ordering

Always acquire locks in a consistent order. One approach is to order by memory address:

```zig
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
```

This guarantees threads always lock in the same order, preventing circular wait conditions.

### Avoiding Nested Locking

Don't call a locked method from another locked method of the same object - this causes deadlock:

```zig
// WRONG: This deadlocks!
fn incrementBy(self: *Counter, io: std.Io, amount: i32) void {
    self.mutex.lockUncancelable(io);
    defer self.mutex.unlock(io);

    var i: i32 = 0;
    while (i < amount) : (i += 1) {
        self.increment(); // increment() tries to lock again!
    }
}

// RIGHT: Duplicate logic or use internal unlocked methods
fn incrementBy(self: *Counter, io: std.Io, amount: i32) void {
    self.mutex.lockUncancelable(io);
    defer self.mutex.unlock(io);
    self.value += amount;
}
```

### Granular Locking

Instead of one global lock, use multiple locks to reduce contention. A concurrent hash map can lock individual buckets:

```zig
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
```

Different buckets can be accessed concurrently, improving throughput.

### Mutex Initialization

Mutexes use default initialization with empty braces:

```zig
// Standalone mutex
var mutex = Mutex{};

// Embedded in struct with default field syntax
const Data = struct {
    value: i32,
    lock: Mutex = .{},
};
```

### Scoped Access Pattern

Encapsulate locking logic to prevent forgetting to acquire the mutex:

```zig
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
```

Users of `SafeCounter` can't accidentally access `value` without holding the lock.

### Performance Considerations

Mutex contention slows down concurrent programs. To minimize contention:

1. Keep critical sections short
2. Use granular locking (multiple locks)
3. Prefer lock-free algorithms when appropriate (see [Recipe 12.3](03-atomic-operations.md) on atomics)
4. Avoid holding locks during I/O operations

### Common Mistakes

1. **Forgetting to unlock** - Always use `defer mutex.unlock()`
2. **Locking too much** - Don't hold locks during slow operations
3. **Inconsistent lock ordering** - Always lock in the same order
4. **Reading without locking** - Even reads need synchronization
5. **Nested locking** - Don't call locked methods from locked methods

## See Also

- [Recipe 12.1: Basic threading and thread management](01-basic-threading.md)
- [Recipe 12.3: Atomic operations](03-atomic-operations.md)
- [Recipe 12.7: Read-write locks](07-read-write-locks.md)
- [Recipe 12.2: Protecting shared data](#protecting-shared-data)

Full compilable example: [`code/04-specialized/12-concurrency/recipe_12_2.zig`](../../../code/04-specialized/12-concurrency/recipe_12_2.zig)
