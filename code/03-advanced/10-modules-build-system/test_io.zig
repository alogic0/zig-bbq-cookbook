const std = @import("std");

pub fn main(init: std.process.Init) !void {
    var buffer: [256]u8 = undefined;
    var out = std.Io.File.stdout().writer(init.io, &buffer);
    const stdout = &out.interface;
    defer stdout.flush() catch {};
    try stdout.print("Hello\n", .{});
}
