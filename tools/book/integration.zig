const std = @import("std");
const testing = std.testing;
const io = testing.io;

pub fn sourceCopies(comptime build: anytype) !void {
    var tmp = try fixture();
    defer tmp.cleanup();
    const a = testing.allocator;
    const first = "```zig\n{{#include ../code/one.zig:public}}\n```\n\n";
    const second = "```zig\n{{#include ../code/two.zig}}\n```\n\n";
    try tmp.dir.writeFile(io, .{ .sub_path = "src/README.md", .data = "# Copy\n\n" ++ first ++ first ++ second ++ "```bash\nzig version\n```\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "code/one.zig", .data = "// ANCHOR: public\r\nconst visible = 1;\r\n// ANCHOR_END: public\r\n// hidden </template> & details\r\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "code/two.zig", .data = "const other = 2;\n" });
    try build(a, io, tmp.dir);
    for ([_][]const u8{ "book/index.html", "book/print.html" }) |page| {
        const html = try tmp.dir.readFileAlloc(io, page, a, .limited(1024 * 1024));
        defer a.free(html);
        try testing.expectEqual(2, std.mem.count(u8, html, "data-copy-from=\"copy-source-0-0\""));
        try testing.expectEqual(1, std.mem.count(u8, html, "data-copy-from=\"copy-source-0-1\""));
        try testing.expectEqual(1, std.mem.count(u8, html, "<template id=\"copy-source-0-0\">"));
        try testing.expectEqual(1, std.mem.count(u8, html, "hidden &lt;/template&gt; &amp; details&#13;\n</template>"));
    }
    const index = try tmp.dir.readFileAlloc(io, "book/search-index.json", a, .limited(1024 * 1024));
    defer a.free(index);
    try testing.expect(std.mem.indexOf(u8, index, "hidden") == null);
    try tmp.dir.writeFile(io, .{ .sub_path = "book.toml", .data = "[output.html.playground]\ncopyable = false\n" });
    try build(a, io, tmp.dir);
    const html = try tmp.dir.readFileAlloc(io, "book/index.html", a, .limited(1024 * 1024));
    defer a.free(html);
    try testing.expect(std.mem.indexOf(u8, html, "copy-source-") == null);
}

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
