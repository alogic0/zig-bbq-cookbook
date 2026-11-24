const std = @import("std");
const testing = std.testing;
const library = @import("mylib");

test "integration: basic workflow" {
    try testing.expectEqual(14, library.multiply(library.add(3, 4), 2));
}

test "integration: complex workflow" {
    try testing.expectEqual(-12, library.add(library.multiply(-4, 5), 8));
}
