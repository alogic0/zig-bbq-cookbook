const std = @import("std");

pub fn main(init: std.process.Init) !void {
    var storage: [16 * 1024]u8 = undefined;
    var body = std.Io.Writer.fixed(&storage);
    // ANCHOR: request
    var client: std.http.Client = .{ .allocator = init.gpa, .io = init.io };
    defer client.deinit();

    const result = try client.fetch(.{
        .location = .{ .url = "https://example.com/" },
        .response_writer = &body,
    });
    if (result.status != .ok) return error.UnexpectedStatus;
    // ANCHOR_END: request
    try std.Io.File.stdout().writeStreamingAll(init.io, body.buffered());
}
