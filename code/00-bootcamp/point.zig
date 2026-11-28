const std = @import("std");

const Point = struct {
    x: i32,
    y: i32,
};

test "read a point's coordinates" {
    const p = Point{ .x = 10, .y = 20 };
    try std.testing.expect(p.x == 10);
    try std.testing.expect(p.y == 20);
}
