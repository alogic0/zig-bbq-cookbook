const std = @import("std");

fn area(width: usize, height: usize) usize {
    return width * height;
}

test "compile-time area" {
    const cells = comptime area(3, 2);
    try std.testing.expect(cells == 6);
}
