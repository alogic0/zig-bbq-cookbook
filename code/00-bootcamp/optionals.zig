const std = @import("std");

fn first(bytes: []const u8) ?u8 {
    if (bytes.len == 0) return null;
    return bytes[0];
}

test "first byte" {
    try std.testing.expect(first("") == null);
    try std.testing.expect((first("Zig") orelse 0) == 'Z');
}
