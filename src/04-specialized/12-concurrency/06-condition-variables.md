## Problem

Busy-waiting wastes CPU cycles. You need threads to sleep until a specific condition becomes true, then wake up efficiently when signaled.

## Solution

Use condition variables (`std.Io.Condition`) to block threads until notified.

### Basic Wait and Notify

```zig
{{#include ../../../code/04-specialized/12-concurrency/recipe_12_6.zig:basic_condition}}
```

The waiting thread sleeps until signaled, saving CPU.

## Discussion

### Blocking Queue

Condition variables enable efficient producer-consumer:

```zig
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
```

No spinning, threads sleep when waiting.

### Semaphore

Count-based synchronization:

```zig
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
```

Limits concurrent access to resources.

### Barrier

Synchronize multiple threads at a point:

```zig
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
```

All threads wait until everyone arrives.

### Latch

Count down events, wait for completion:

```zig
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
```

Useful for waiting on parallel initialization.

### Signal vs Broadcast

- **`signal()`** - Wakes one waiting thread
- **`broadcast()`** - Wakes all waiting threads

```zig
fn broadcast(self: *BroadcastSignal, io: std.Io) void {
    self.mutex.lockUncancelable(io);
    defer self.mutex.unlock(io);

    self.flag = true;
    self.condition.broadcast(); // Wake ALL waiters
}
```

Use broadcast when all waiters need to wake up.

### Event

Reusable signal:

```zig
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
```

Can be reset and reused.

### Timed Waits

Wait with a timeout to avoid blocking indefinitely:

```zig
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
```

The `timedWait` method:
- Takes timeout in nanoseconds
- Returns `error.Timeout` if timeout expires
- Can experience spurious wakeups (use while loop)
- Atomically unlocks mutex, sleeps, and re-locks on wake

Benefits over manual sleep loops:
- More precise timing
- Efficient CPU usage (proper OS-level blocking)
- Immediate wakeup on signal (no polling delay)

### Common Patterns

**Producer-Consumer**: Use two conditions (not_empty, not_full)

**Barrier**: Synchronize phase transitions

**Semaphore**: Limit resource access

**Latch**: Wait for parallel tasks to complete

**Event**: One-shot or recurring signals

### Important Rules

1. **Always use while loop** - Never `if`, always `while (condition) { wait() }`
2. **Hold mutex** - Lock before checking condition, hold during wait
3. **Signal after change** - Update state before signaling
4. **Broadcast carefully** - Only when all waiters need to wake

### Why While Not If?

```zig
// WRONG - can miss wakeups
if (!self.ready) {
    self.condition.wait(&self.mutex);
}

// CORRECT - handles spurious wakeups
while (!self.ready) {
    self.condition.wait(&self.mutex);
}
```

Spurious wakeups can occur - the thread wakes but condition isn't met.

## See Also

- [Recipe 12.2: Mutexes and basic locking](02-mutexes-locking.md)
- [Recipe 12.5: Thread-safe queues and channels](05-queues-channels.md)
- [Recipe 12.10: Wait groups for synchronization](10-wait-groups.md)

Full compilable example: [`code/04-specialized/12-concurrency/recipe_12_6.zig`](../../../code/04-specialized/12-concurrency/recipe_12_6.zig)
