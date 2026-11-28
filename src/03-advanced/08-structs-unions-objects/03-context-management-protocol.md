## Problem

You need to ensure resources are properly cleaned up when they go out of scope, similar to Python's context managers or C++'s RAII pattern.

## Solution

Use `defer` and `errdefer` statements to guarantee cleanup, and implement `init`/`deinit` patterns:

```zig
{{#include ../../../code/03-advanced/08-structs-unions-objects/recipe_8_3.zig:basic_defer}}
```

## Discussion

### Understanding defer

The `defer` statement schedules code to run when leaving the current scope:

```zig
const Database = struct {
    connection: i32,

    pub fn init() !Database {
        return Database{ .connection = 42 };
    }

    pub fn deinit(self: *Database) void {
        self.connection = 0;
    }

    pub fn query(self: *Database, sql: []const u8) !void {
        _ = sql;
        _ = self;
    }
};

test "defer execution order" {
    var db = try Database.init();
    defer db.deinit();

    try db.query("SELECT * FROM users");
}
```

### Using errdefer for Error Cleanup

The `errdefer` statement only runs if the function returns with an error:

```zig
const Resource = struct {
    data: []u8,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, size: usize) !Resource {
        const data = try allocator.alloc(u8, size);
        errdefer allocator.free(data);

        if (size > 1000) {
            return error.TooLarge;
        }

        return Resource{
            .data = data,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *Resource) void {
        self.allocator.free(self.data);
    }
};

test "errdefer on failure" {
    const allocator = std.testing.allocator;

    var res1 = try Resource.init(allocator, 100);
    defer res1.deinit();

    const res2 = Resource.init(allocator, 2000);
    try std.testing.expectError(error.TooLarge, res2);
}
```

### Multiple Resource Management

Handle multiple resources with proper cleanup order:

```zig
const Connection = struct {
    socket: i32,
    buffer: []u8,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) !Connection {
        const socket = 123;

        const buffer = try allocator.alloc(u8, 1024);
        errdefer allocator.free(buffer);

        return Connection{
            .socket = socket,
            .buffer = buffer,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *Connection) void {
        self.allocator.free(self.buffer);
    }

    pub fn send(self: *Connection, data: []const u8) !void {
        @memcpy(self.buffer[0..data.len], data);
    }
};

test "multiple resource cleanup" {
    const allocator = std.testing.allocator;

    var conn = try Connection.init(allocator);
    defer conn.deinit();

    try conn.send("Hello");
}
```

### Nested Defer Scopes

Defers execute in reverse order (LIFO):

```zig
test "defer execution order" {
    var db = try Database.init();
    defer db.deinit();

    try db.query("SELECT * FROM users");
}
```

### Scope-Based Resource Management

Create scoped wrappers for temporary resources:

```zig
const TempDir = struct {
    path: []const u8,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, name: []const u8) !TempDir {
        const path = try std.fmt.allocPrint(allocator, "/tmp/{s}", .{name});
        errdefer allocator.free(path);

        return TempDir{
            .path = path,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *TempDir) void {
        self.allocator.free(self.path);
    }

    pub fn getPath(self: *const TempDir) []const u8 {
        return self.path;
    }
};

test "scoped resource" {
    const allocator = std.testing.allocator;

    var tmpdir = try TempDir.init(allocator, "test123");
    defer tmpdir.deinit();

    const path = tmpdir.getPath();
    try std.testing.expect(std.mem.indexOf(u8, path, "test123") != null);
}
```

### Lock Guard Pattern

Implement automatic lock management:

```zig
const LockGuard = struct {
    mutex: *std.Io.Mutex,

    pub fn init(io: std.Io, mutex: *std.Io.Mutex) LockGuard {
        mutex.lockUncancelable(io);
        return LockGuard{ .mutex = mutex };
    }

    pub fn deinit(self: *LockGuard, io: std.Io) void {
        self.mutex.unlock(io);
    }
};

test "lock guard" {
    const io = std.testing.io;
    var mutex = std.Io.Mutex.init;

    {
        var guard = LockGuard.init(io, &mutex);
        defer guard.deinit(io);
    }
}
```

### Transaction-Style Operations

Implement rollback on error:

```zig
const Transaction = struct {
    committed: bool,
    value: *i32,

    pub fn init(value: *i32) Transaction {
        return Transaction{
            .committed = false,
            .value = value,
        };
    }

    pub fn commit(self: *Transaction) void {
        self.committed = true;
    }

    pub fn deinit(self: *Transaction) void {
        if (!self.committed) {
            self.value.* = 0;
        }
    }

    pub fn execute(self: *Transaction, new_value: i32) !void {
        if (new_value < 0) {
            return error.InvalidValue;
        }
        self.value.* = new_value;
    }
};

test "transaction rollback" {
    var value: i32 = 100;

    {
        var txn = Transaction.init(&value);
        defer txn.deinit();

        try txn.execute(200);
        txn.commit();
    }
    try std.testing.expectEqual(@as(i32, 200), value);

    {
        var txn = Transaction.init(&value);
        defer txn.deinit();

        const result = txn.execute(-50);
        try std.testing.expectError(error.InvalidValue, result);
    }
    try std.testing.expectEqual(@as(i32, 0), value);
}
```

### Arena Allocator Pattern

Use arena for temporary allocations:

```zig
const Parser = struct {
    arena: std.heap.ArenaAllocator,

    pub fn init(backing_allocator: std.mem.Allocator) Parser {
        return Parser{
            .arena = std.heap.ArenaAllocator.init(backing_allocator),
        };
    }

    pub fn deinit(self: *Parser) void {
        self.arena.deinit();
    }

    pub fn parseString(self: *Parser, input: []const u8) ![]u8 {
        const allocator = self.arena.allocator();
        const result = try allocator.alloc(u8, input.len);
        @memcpy(result, input);
        return result;
    }
};

test "arena allocator cleanup" {
    var parser = Parser.init(std.testing.allocator);
    defer parser.deinit();

    const str1 = try parser.parseString("hello");
    const str2 = try parser.parseString("world");

    try std.testing.expectEqualStrings("hello", str1);
    try std.testing.expectEqualStrings("world", str2);
}
```

### Builder Pattern with Cleanup

Ensure resources are freed even if build fails:

```zig
const Builder = struct {
    items: std.ArrayList([]const u8),
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) Builder {
        return Builder{
            .items = std.ArrayList([]const u8).empty,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *Builder) void {
        for (self.items.items) |item| {
            self.allocator.free(item);
        }
        self.items.deinit(self.allocator);
    }

    pub fn add(self: *Builder, item: []const u8) !void {
        const copy = try self.allocator.dupe(u8, item);
        errdefer self.allocator.free(copy);

        try self.items.append(self.allocator, copy);
    }

    pub fn build(self: *Builder) ![][]const u8 {
        return try self.items.toOwnedSlice(self.allocator);
    }
};

test "builder with cleanup" {
    var builder = Builder.init(std.testing.allocator);
    defer builder.deinit();

    try builder.add("first");
    try builder.add("second");

    const result = try builder.build();
    defer {
        for (result) |item| {
            std.testing.allocator.free(item);
        }
        std.testing.allocator.free(result);
    }

    try std.testing.expectEqual(@as(usize, 2), result.len);
}
```

### Best Practices

**Always Pair init/deinit:**
```zig
// Good: Clear lifecycle
var resource = try Resource.init(allocator);
defer resource.deinit();
```

**Use errdefer for Partial Cleanup:**
```zig
pub fn init(allocator: std.mem.Allocator) !MyStruct {
    const buffer = try allocator.alloc(u8, 1024);
    errdefer allocator.free(buffer);

    const more = try allocator.alloc(u8, 512);
    errdefer allocator.free(more);

    return MyStruct{ .buffer = buffer, .more = more };
}
```

**Defer Order Matters:**
```zig
// Defers execute in reverse order (LIFO)
var a = try initA();
defer a.deinit(); // Called last

var b = try initB();
defer b.deinit(); // Called first

```

**Document Ownership:**
```zig
/// Caller owns returned memory and must call deinit()
pub fn create(allocator: std.mem.Allocator) !*MyStruct {
    // ...
}
```

### Related Patterns

- [Recipe 7.11: Inlining callback functions](../07-functions/11-inline-callbacks.md)
- [Recipe 8.19: Implementing state machines](19-state-machines.md)
- [Chapter 18: Explicit Memory Management Patterns](../../05-zig-paradigms/18-memory-management/index.md)
