## Problem

Multiple threads frequently read shared data but rarely write it. Regular mutexes serialize all access, even reads. You want concurrent reads with exclusive writes.

## Solution

Use `std.Io.RwLock` to allow multiple concurrent readers or one exclusive writer.

```zig
{{#include ../../../code/04-specialized/12-concurrency/recipe_12_7.zig:basic_rwlock}}
```

## Discussion

Read-write locks excel when reads outnumber writes significantly. Multiple readers can proceed concurrently, improving throughput.

### Cache Example

```zig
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
```

Lookups don't block each other, only updates.

### When to Use

- **Read-heavy workloads** (90%+ reads)
- **Large data structures** where reads take time
- **Caches, configuration, reference data**

### When NOT to Use

- **Write-heavy** - overhead not worth it
- **Short critical sections** - regular mutex is faster
- **Frequent small reads** - atomic operations better

## See Also

- [Recipe 12.2: Mutexes and basic locking](02-mutexes-locking.md)
- [Recipe 12.3: Atomic operations](03-atomic-operations.md)

Full compilable example: [`code/04-specialized/12-concurrency/recipe_12_7.zig`](../../../code/04-specialized/12-concurrency/recipe_12_7.zig)
