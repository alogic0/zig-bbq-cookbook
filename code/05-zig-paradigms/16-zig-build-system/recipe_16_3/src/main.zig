const std = @import("std");
const dependency = @import("my-dependency");

pub fn main() void {
    std.debug.print("{s}\n", .{dependency.greeting});
}
