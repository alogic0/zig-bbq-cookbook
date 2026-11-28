## Problem

You need to create thousands or millions of instances of a struct and want to minimize memory usage.

## Solution

Use `packed struct` to eliminate padding and control memory layout at the bit level:

```zig
{{#include ../../../code/03-advanced/08-structs-unions-objects/recipe_8_4.zig:basic_packed}}
```

## Discussion

### Understanding Packed Struct Alignment

Packed structs eliminate padding between fields, but the compiler may still align the overall struct to natural boundaries for performance. The actual size depends on the target architecture and field types.

```zig
test "packed struct alignment" {
    const Small = packed struct {
        a: bool,
        b: bool,
        c: bool,
    };

    // Might be 1 byte or padded to 2/4 bytes depending on alignment
    const size = @sizeOf(Small);
    try std.testing.expect(size >= 1);
}
```

### Normal vs Packed Structs

Compare memory layout of normal and packed structs:

```zig
const NormalFlags = struct {
    is_active: bool,
    is_visible: bool,
    is_enabled: bool,
    count: u8,
};

const PackedFlags = packed struct {
    is_active: bool,
    is_visible: bool,
    is_enabled: bool,
    count: u5,
};

test "normal vs packed" {
    const normal_size = @sizeOf(NormalFlags);
    try std.testing.expect(normal_size >= 4);

    const packed_size = @sizeOf(PackedFlags);
    try std.testing.expectEqual(@as(usize, 1), packed_size);
}
```

### Bit Field Packing

Pack multiple small values into minimal space:

```zig
const RGBColor = packed struct {
    red: u8,
    green: u8,
    blue: u8,
};

const CompactColor = packed struct {
    red: u5,
    green: u6,
    blue: u5,
};

test "color packing" {
    // RGBColor may be padded for alignment
    try std.testing.expect(@sizeOf(RGBColor) >= 3);

    // CompactColor saves space vs full u8 fields
    try std.testing.expect(@sizeOf(CompactColor) <= @sizeOf(RGBColor));

    const color = CompactColor{
        .red = 31,
        .green = 63,
        .blue = 31,
    };

    try std.testing.expectEqual(@as(u5, 31), color.red);
    try std.testing.expectEqual(@as(u6, 63), color.green);
}
```

### Network Protocol Headers

Pack protocol headers efficiently:

```zig
const PacketHeader = packed struct {
    version: u4,
    packet_type: u4,
    flags: u8,
    length: u16,
};

test "packet header" {
    try std.testing.expectEqual(@as(usize, 4), @sizeOf(PacketHeader));

    const header = PacketHeader{
        .version = 1,
        .packet_type = 5,
        .flags = 0x80,
        .length = 1024,
    };

    const bytes: *const [4]u8 = @ptrCast(&header);
    _ = bytes;
}
```

### Game Entity Flags

Optimize game entity states:

```zig
const Entity = packed struct {
    can_move: bool,
    can_jump: bool,
    can_fly: bool,
    can_swim: bool,
    is_hostile: bool,
    is_invulnerable: bool,
    can_attack: bool,
    _padding1: bool,
    is_visible: bool,
    casts_shadow: bool,
    receives_shadow: bool,
    _padding2: u5,
    health_percent: u8,
};

test "game entity" {
    // Packed struct may be padded for alignment
    try std.testing.expect(@sizeOf(Entity) <= 8);

    var entity = Entity{
        .can_move = true,
        .can_jump = true,
        .can_fly = false,
        .can_swim = false,
        .is_hostile = true,
        .is_invulnerable = false,
        .can_attack = true,
        ._padding1 = false,
        .is_visible = true,
        .casts_shadow = true,
        .receives_shadow = true,
        ._padding2 = 0,
        .health_percent = 100,
    };

    try std.testing.expect(entity.can_move);
    try std.testing.expectEqual(@as(u8, 100), entity.health_percent);

    entity.health_percent = 50;
    try std.testing.expectEqual(@as(u8, 50), entity.health_percent);
}
```

### File Format Structures

Pack file format metadata:

```zig
const FileHeader = packed struct {
    magic: u32,
    version_major: u8,
    version_minor: u8,
    flags: u16,
    entry_count: u32,
    reserved: u64,
};

test "file header" {
    // FileHeader contains u64, so may be aligned to 8 bytes
    try std.testing.expect(@sizeOf(FileHeader) >= 16);

    const header = FileHeader{
        .magic = 0x12345678,
        .version_major = 1,
        .version_minor = 0,
        .flags = 0,
        .entry_count = 42,
        .reserved = 0,
    };

    try std.testing.expectEqual(@as(u32, 0x12345678), header.magic);
}
```

### Enum-Based Bit Packing

Use enums with explicit bit widths:

```zig
const Priority = enum(u2) {
    low = 0,
    medium = 1,
    high = 2,
    critical = 3,
};

const Status = enum(u2) {
    idle = 0,
    running = 1,
    paused = 2,
    stopped = 3,
};

const Task = packed struct {
    priority: Priority,
    status: Status,
    is_async: bool,
    is_cancellable: bool,
    progress: u8,
    _padding: u4,
};

test "task packing" {
    // Packed struct may be aligned to word boundary
    try std.testing.expect(@sizeOf(Task) <= 4);

    const task = Task{
        .priority = .high,
        .status = .running,
        .is_async = true,
        .is_cancellable = true,
        .progress = 75,
        ._padding = 0,
    };

    try std.testing.expectEqual(Priority.high, task.priority);
    try std.testing.expectEqual(Status.running, task.status);
}
```

### Date/Time Packing

Pack date and time efficiently:

```zig
const CompactDateTime = packed struct {
    year: u12,
    month: u4,
    day: u5,
    hour: u5,
    minute: u6,
    second: u6,
};

test "datetime packing" {
    const dt = CompactDateTime{
        .year = 2024,
        .month = 11,
        .day = 13,
        .hour = 14,
        .minute = 30,
        .second = 45,
    };

    try std.testing.expectEqual(@as(u12, 2024), dt.year);
    try std.testing.expectEqual(@as(u4, 11), dt.month);
    try std.testing.expectEqual(@as(u5, 13), dt.day);
}
```

### Permission Bits

Pack Unix-style permissions:

```zig
const Permissions = packed struct {
    owner_read: bool,
    owner_write: bool,
    owner_execute: bool,
    group_read: bool,
    group_write: bool,
    group_execute: bool,
    others_read: bool,
    others_write: bool,
    others_execute: bool,
    setuid: bool,
    setgid: bool,
    sticky: bool,
    _padding: u4,
};

test "permissions" {
    try std.testing.expectEqual(@as(usize, 2), @sizeOf(Permissions));

    const perms = Permissions{
        .owner_read = true,
        .owner_write = true,
        .owner_execute = true,
        .group_read = true,
        .group_write = false,
        .group_execute = true,
        .others_read = true,
        .others_write = false,
        .others_execute = false,
        .setuid = false,
        .setgid = false,
        .sticky = false,
        ._padding = 0,
    };

    try std.testing.expect(perms.owner_read);
    try std.testing.expect(!perms.group_write);
}
```

### Struct Field Ordering

Optimize normal struct layout by ordering fields:

```zig
const UnoptimizedStruct = struct {
    flag1: bool,
    value1: u64,
    flag2: bool,
    value2: u64,
};

const OptimizedStruct = struct {
    value1: u64,
    value2: u64,
    flag1: bool,
    flag2: bool,
};

test "field ordering" {
    const unopt_size = @sizeOf(UnoptimizedStruct);
    const opt_size = @sizeOf(OptimizedStruct);

    try std.testing.expect(opt_size <= unopt_size);
}
```

### Array of Structs Optimization

Compare memory usage for arrays:

```zig
test "array memory comparison" {
    const NormalItem = struct {
        active: bool,
        id: u16,
        flags: u8,
    };

    const PackedItem = packed struct {
        active: bool,
        id: u16,
        flags: u8,
    };

    const count = 10000;

    const normal_total = @sizeOf(NormalItem) * count;
    const packed_total = @sizeOf(PackedItem) * count;

    try std.testing.expect(packed_total <= normal_total);
}
```

### Best Practices

**When to Use Packed Structs:**
- Large arrays of data structures
- Network protocol headers
- File format structures
- Embedded systems with limited memory
- Game entities with many boolean flags

**Trade-offs:**
```zig
// Packed struct cons:
// - Slower access (may require bit manipulation)
// - Cannot take address of fields
// - May not work with @alignOf expectations

// Good use case - millions of instances
const Good = packed struct {
    flags: u8,
    id: u16,
};

// Bad use case - single instance
const Bad = packed struct {
    single_flag: bool,
};
```

**Padding Management:**
```zig
// Explicitly pad to byte boundaries when needed
const Padded = packed struct {
    value1: u5,
    value2: u5,
    _padding: u6, // Explicitly pad to 16 bits
};
```

**Testing Memory Layout:**
```zig
test "verify size" {
    const MyStruct = packed struct {
        field1: u8,
        field2: u8,
    };

    // Always verify expected size
    try std.testing.expectEqual(@as(usize, 2), @sizeOf(MyStruct));
}
```

**Type Safety:**
```zig
// Use explicit types for bit fields
const Config = packed struct {
    mode: u2, // Better than anonymous bits
    level: u4,
    _pad: u2,
};
```

### Related Patterns

- [Recipe 8.1: String representation of instances](01-string-representation.md)
- [Recipe 8.19: Implementing state machines](19-state-machines.md)
- [Chapter 18: Explicit Memory Management Patterns](../../05-zig-paradigms/18-memory-management/index.md)
