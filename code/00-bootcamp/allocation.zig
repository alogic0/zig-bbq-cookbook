const std = @import("std");

test "release allocated bytes" {
    const allocator = std.testing.allocator;
    const bytes = try allocator.alloc(u8, 3);
    defer allocator.free(bytes);

    try std.testing.expect(bytes.len == 3);
}
