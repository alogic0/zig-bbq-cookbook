const std = @import("std");
const core = @import("core.zig");
const html = @import("html-tokenizer");
const Allocator = std.mem.Allocator;

const Page = struct {
    ids: std.StringHashMap(void),
    links: std.ArrayList([]const u8) = .empty,
    highlighted: bool = false,
};

fn fail(comptime format: []const u8, args: anytype) error{InvalidBook} {
    core.reportError(format, args);
    return error.InvalidBook;
}

pub fn decode(a: Allocator, value: []const u8) ![]u8 {
    var w: core.Writer.Allocating = .init(a);
    defer w.deinit();
    var i: usize = 0;
    while (i < value.len) : (i += 1) {
        if (value[i] == '%') {
            if (i + 2 >= value.len) return error.InvalidUrlEncoding;
            try w.writer.writeByte(try std.fmt.parseInt(u8, value[i + 1 .. i + 3], 16));
            i += 2;
        } else {
            var matched = false;
            inline for (.{ .{ "&amp;", "&" }, .{ "&quot;", "\"" }, .{ "&#39;", "'" }, .{ "&lt;", "<" }, .{ "&gt;", ">" } }) |entity| {
                if (!matched and std.mem.startsWith(u8, value[i..], entity[0])) {
                    try w.writer.writeAll(entity[1]);
                    i += entity[0].len - 1;
                    matched = true;
                }
            }
            if (!matched) try w.writer.writeByte(value[i]);
        }
    }
    return w.toOwnedSlice();
}

fn inspect(a: Allocator, path: []const u8, source: []const u8) !Page {
    var page: Page = .{ .ids = .init(a) };
    var tokenizer: html.Tokenizer = .{ .language = .html };
    while (tokenizer.next(source)) |token| {
        if (token != .tag) continue;
        const tag = token.tag;
        const name = tag.name.slice(source);
        if (tag.kind == .start and std.ascii.eqlIgnoreCase(name, "script")) tokenizer.gotoScriptData();
        if (tag.kind == .start and std.ascii.eqlIgnoreCase(name, "style")) tokenizer.gotoRawText(name);
        if (tag.kind != .start and tag.kind != .start_self) continue;
        const tag_source = tag.span.slice(source);
        var attributes: html.Tokenizer = .{ .language = .html, .return_attrs = true };
        while (attributes.next(tag_source)) |item| {
            if (item != .attr) continue;
            const attr = item.attr;
            const value = (attr.value orelse continue).span.slice(tag_source);
            const attr_name = attr.name.slice(tag_source);
            if (std.ascii.eqlIgnoreCase(attr_name, "id")) {
                const id = try decode(a, value);
                const gop = try page.ids.getOrPut(id);
                if (gop.found_existing) return fail("{s}: duplicate ID {s}", .{ path, id });
            } else if (std.ascii.eqlIgnoreCase(attr_name, "class")) {
                page.highlighted = page.highlighted or std.mem.indexOf(u8, value, "syntax-") != null;
            } else if (std.ascii.eqlIgnoreCase(attr_name, "href") or std.ascii.eqlIgnoreCase(attr_name, "src")) {
                try page.links.append(a, try a.dupe(u8, value));
            }
        }
    }
    if (std.mem.indexOf(u8, source, "{{#include ") != null)
        return fail("{s}: unexpanded include", .{path});
    return page;
}

fn targetPath(a: Allocator, current: []const u8, url: []const u8) ![]const u8 {
    if (url.len == 0) return a.dupe(u8, current);
    var depth = std.mem.count(u8, current, "/");
    var components = std.mem.splitScalar(u8, url, '/');
    while (components.next()) |component| {
        if (std.mem.eql(u8, component, "..")) {
            if (depth == 0) return error.LinkOutsideBook;
            depth -= 1;
        } else if (component.len != 0 and !std.mem.eql(u8, component, ".")) depth += 1;
    }
    const resolved = try std.Io.Dir.path.resolve(a, &.{ "/", std.Io.Dir.path.dirname(current) orelse "", url });
    if (std.mem.endsWith(u8, url, "/")) return std.fmt.allocPrint(a, "{s}/index.html", .{resolved[1..]});
    return resolved[1..];
}

fn stringField(object: std.json.Value, field: []const u8) ![]const u8 {
    if (object != .object) return error.InvalidBookMetadata;
    const value = object.object.get(field) orelse return error.InvalidBookMetadata;
    if (value != .string) return error.InvalidBookMetadata;
    return value.string;
}

pub fn run(gpa: Allocator, io: std.Io, root: std.Io.Dir) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const config = try core.Config.parse(a, try root.readFileAlloc(io, "book.toml", a, .limited(1024 * 1024)));
    const output = try root.openDir(io, config.output, .{ .iterate = true });
    defer output.close(io);
    const source_dir = try root.openDir(io, config.src, .{ .iterate = true });
    defer source_dir.close(io);
    const summary = try source_dir.readFileAlloc(io, "SUMMARY.md", a, .limited(1024 * 1024));
    var listed: std.StringHashMap(void) = .init(a);
    for (try core.parseSummary(a, summary)) |entry| {
        if (entry.path) |path| try listed.put(path, {});
    }
    var sources = try source_dir.walk(a);
    defer sources.deinit();
    var source_count: usize = 0;
    while (try sources.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.path, ".md") or std.mem.eql(u8, entry.path, "SUMMARY.md")) continue;
        const digits = std.mem.findNone(u8, entry.basename, "0123456789") orelse 0;
        if (digits > 0 and entry.basename[digits] == '-' and !listed.contains(entry.path))
            return fail("numbered recipe missing from SUMMARY.md: {s}", .{entry.path});
        const url = try core.pageUrl(a, entry.path);
        output.access(io, url, .{}) catch return fail("missing generated page: {s}", .{url});
        source_count += 1;
    }
    var pages: std.StringHashMap(Page) = .init(a);
    var files = try output.walk(a);
    defer files.deinit();
    var has_highlighting = false;
    while (try files.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.path, ".html") or std.mem.startsWith(u8, entry.path, "code/")) continue;
        const path = try a.dupe(u8, entry.path);
        const content = try output.readFileAlloc(io, path, gpa, .limited(64 * 1024 * 1024));
        defer gpa.free(content);
        const page = try inspect(a, path, content);
        has_highlighting = has_highlighting or page.highlighted;
        try pages.put(path, page);
    }
    var it = pages.iterator();
    while (it.next()) |page| {
        for (page.value_ptr.links.items) |link| {
            if (link.len == 0 or core.external(link)) continue;
            const path_end = std.mem.indexOfAny(u8, link, "?#") orelse link.len;
            const raw_path = try decode(a, link[0..path_end]);
            const target = targetPath(a, page.key_ptr.*, raw_path) catch return fail("{s}: link escapes output: {s}", .{ page.key_ptr.*, link });
            output.access(io, target, .{}) catch return fail("{s}: missing target {s}", .{ page.key_ptr.*, link });
            if (std.mem.indexOfScalar(u8, link, '#')) |hash| {
                const fragment = try decode(a, link[hash + 1 ..]);
                if (fragment.len != 0) {
                    if (pages.get(target)) |destination| {
                        if (!destination.ids.contains(fragment)) return fail("{s}: missing fragment {s}", .{ page.key_ptr.*, link });
                    }
                }
            }
        }
    }
    if (!has_highlighting) return fail("no native syntax highlighting found", .{});
    const info = try std.json.parseFromSlice(std.json.Value, a, try output.readFileAlloc(io, "build-info.json", a, .limited(16 * 1024 * 1024)), .{});
    const count = if (info.value == .object) info.value.object.get("page_count") else null;
    if (count == null or count.? != .integer or count.?.integer != source_count) return error.InvalidBookMetadata;
    if (config.search) {
        const index = try std.json.parseFromSlice(std.json.Value, a, try output.readFileAlloc(io, "search-index.json", a, .limited(64 * 1024 * 1024)), .{});
        const records = if (index.value == .object) index.value.object.get("pages") else null;
        if (records == null or records.? != .array or records.?.array.items.len != source_count) return error.InvalidSearchIndex;
        var seen: std.StringHashMap(void) = .init(a);
        for (records.?.array.items) |record| {
            const url = try stringField(record, "url");
            if (!pages.contains(url) or seen.contains(url) or
                (try stringField(record, "title")).len == 0 or (try stringField(record, "text")).len == 0) return error.InvalidSearchIndex;
            try seen.put(url, {});
        }
    }
    if (config.print) try output.access(io, "print.html", .{});
    try output.access(io, ".nojekyll", .{});
    if (!@import("builtin").is_test) {
        const message = try std.fmt.allocPrint(a, "Checked {d} HTML pages: links, fragments, IDs, includes, search and highlighting pass.\n", .{pages.count()});
        try std.Io.File.stdout().writeStreamingAll(io, message);
    }
}

test "URL decoding and relative targets preserve anchors and reject traversal" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("A & B", try decode(a, "A%20&amp;%20B"));
    try std.testing.expectEqualStrings("index.html", try targetPath(a, "chapter/recipe.html", "../index.html"));
    try std.testing.expectError(error.LinkOutsideBook, targetPath(a, "index.html", "../secret"));
    try std.testing.expectError(error.InvalidUrlEncoding, decode(a, "%"));
}

test "HTML validation rejects duplicate IDs and unresolved code includes" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectError(error.InvalidBook, inspect(arena.allocator(), "page.html", "<p id='a'></p><div id=a></div>"));
    try std.testing.expectError(error.InvalidBook, inspect(arena.allocator(), "page.html", "<pre>{{#include missing}}</pre>"));
}
