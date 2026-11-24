const std = @import("std");

pub fn main() !void {
    if (@import("builtin").os.tag != .linux) return error.LinuxRequired;
    // ANCHOR: cpu_budget
    var limits = try std.posix.getrlimit(.CPU);
    limits.cur = @min(limits.cur, 2);
    try std.posix.setrlimit(.CPU, limits);
    // ANCHOR_END: cpu_budget
    // Perform CPU-bound work here, in this process.
    const applied = try std.posix.getrlimit(.CPU);
    if (applied.cur > 2) return error.LimitNotApplied;
}
