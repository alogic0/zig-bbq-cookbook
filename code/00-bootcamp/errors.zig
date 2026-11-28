const std = @import("std");

fn previous(value: u8) !u8 {
    if (value == 0) return error.NoPrevious;
    return value - 1;
}

test "previous byte" {
    const value = try previous(5);
    try std.testing.expect(value == 4);
    try std.testing.expectError(error.NoPrevious, previous(0));
}
