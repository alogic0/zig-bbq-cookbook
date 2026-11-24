const std = @import("std");
const testing = std.testing;
const io = testing.io;

fn fixture() !testing.TmpDir {
    var tmp = testing.tmpDir(.{});
    errdefer tmp.cleanup();
    for ([_][]const u8{ "src", "code", "theme/viewer", "assets", "tools/book/vendor/viewer" }) |dir| {
        try tmp.dir.createDirPath(io, dir);
    }
    for ([_][]const u8{ "theme/book.css", "theme/book.js", "tools/book/vendor/viewer/LICENSE" }) |file| {
        try tmp.dir.writeFile(io, .{ .sub_path = file, .data = "" });
    }
    try tmp.dir.writeFile(io, .{ .sub_path = "book.toml", .data = "[book]\ntitle = \"Fixture\"\nsrc = \"src\"\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "src/SUMMARY.md", .data = "# Summary\n[Introduction](README.md)\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "src/README.md", .data = "# Fixture\n\n{{#include ../code/example.zig:example}}\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "code/example.zig", .data = "// ANCHOR: example\nOriginal content.\n// ANCHOR_END: example\n" });
    return tmp;
}

pub fn failureRecovery(comptime build: anytype) !void {
    var tmp = try fixture();
    defer tmp.cleanup();
    const a = testing.allocator;
    try build(a, io, tmp.dir);
    const before = try tmp.dir.readFileAlloc(io, "book/index.html", a, .limited(1024 * 1024));
    defer a.free(before);
    try tmp.dir.writeFile(io, .{ .sub_path = "code/example.zig", .data = "No matching anchor.\n" });
    try testing.expectError(error.MissingAnchor, build(a, io, tmp.dir));
    const after = try tmp.dir.readFileAlloc(io, "book/index.html", a, .limited(1024 * 1024));
    defer a.free(after);
    try testing.expectEqualStrings(before, after);
    try testing.expectError(error.FileNotFound, tmp.dir.access(io, "book.building", .{}));
    try tmp.dir.writeFile(io, .{ .sub_path = "code/example.zig", .data = "// ANCHOR: example\nRecovered content.\n// ANCHOR_END: example\n" });
    try build(a, io, tmp.dir);
    const recovered = try tmp.dir.readFileAlloc(io, "book/index.html", a, .limited(1024 * 1024));
    defer a.free(recovered);
    try testing.expect(std.mem.indexOf(u8, recovered, "Recovered content.") != null);
}

pub fn stalePages(comptime build: anytype) !void {
    var tmp = try fixture();
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "src/extra.md", .data = "# Extra\nAn unlisted page.\n" });
    try build(testing.allocator, io, tmp.dir);
    try tmp.dir.access(io, "book/extra.html", .{});
    try tmp.dir.deleteFile(io, "src/extra.md");
    try build(testing.allocator, io, tmp.dir);
    try testing.expectError(error.FileNotFound, tmp.dir.access(io, "book/extra.html", .{}));
    try testing.expectError(error.FileNotFound, tmp.dir.access(io, "book.previous", .{}));
}

pub fn foreignOutput(comptime build: anytype) !void {
    var tmp = try fixture();
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "book");
    try tmp.dir.writeFile(io, .{ .sub_path = "book/keep.txt", .data = "Keep this file." });
    try testing.expectError(error.UnrecognizedOutputDirectory, build(testing.allocator, io, tmp.dir));
    const content = try tmp.dir.readFileAlloc(io, "book/keep.txt", testing.allocator, .limited(1024));
    defer testing.allocator.free(content);
    try testing.expectEqualStrings("Keep this file.", content);
    try testing.expectError(error.FileNotFound, tmp.dir.access(io, "book.building", .{}));
}
