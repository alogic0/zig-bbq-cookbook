const std = @import("std");
const Allocator = std.mem.Allocator;
const html_tokenizer = @import("html-tokenizer");
pub const Writer = std.Io.Writer;

pub fn reportError(comptime format: []const u8, args: anytype) void {
    if (!@import("builtin").is_test) std.log.err(format, args);
}

pub fn trim(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

pub fn escape(w: *Writer, s: []const u8) !void {
    for (s) |c| switch (c) {
        '&' => try w.writeAll("&amp;"),
        '<' => try w.writeAll("&lt;"),
        '>' => try w.writeAll("&gt;"),
        '"' => try w.writeAll("&quot;"),
        '\'' => try w.writeAll("&#39;"),
        else => try w.writeByte(c),
    };
}

/// Configuration intentionally covers this book's existing TOML fields.
/// Strings use JSON-compatible TOML basic strings; unrelated mdBook fields are ignored.
pub const Config = struct {
    title: []const u8 = "The Zig BBQ Cookbook",
    description: []const u8 = "",
    language: []const u8 = "en",
    src: []const u8 = "src",
    output: []const u8 = "book",
    theme: []const u8 = "auto",
    repository: []const u8 = "",
    edit_url: []const u8 = "",
    search: bool = true,
    print: bool = true,
    copy: bool = true,
    line_numbers: bool = true,
    search_limit: usize = 30,
    teaser_words: usize = 30,

    pub fn parse(a: Allocator, source: []const u8) !Config {
        var result: Config = .{};
        var section: []const u8 = "";
        var lines = std.mem.splitScalar(u8, source, '\n');
        while (lines.next()) |raw| {
            const line = trim(raw);
            if (line.len == 0 or line[0] == '#') continue;
            if (line[0] == '[') {
                const end = std.mem.indexOfScalar(u8, line, ']') orelse return error.InvalidConfiguration;
                section = line[1..end];
                continue;
            }
            const eq = std.mem.indexOfScalar(u8, line, '=') orelse return error.InvalidConfiguration;
            const key = trim(line[0..eq]);
            const value = trim(line[eq + 1 ..]);
            const full = try std.fmt.allocPrint(a, "{s}.{s}", .{ section, key });
            defer a.free(full);
            const strings = .{
                .{ "book.title", "title" },                          .{ "book.description", "description" },
                .{ "book.language", "language" },                    .{ "book.src", "src" },
                .{ "build.build-dir", "output" },                    .{ "output.html.default-theme", "theme" },
                .{ "output.html.git-repository-url", "repository" }, .{ "output.html.edit-url-template", "edit_url" },
            };
            inline for (strings) |entry| {
                if (std.mem.eql(u8, full, entry[0])) {
                    // Find the closing quote before an optional TOML comment.
                    var end: usize = 1;
                    if (value.len < 2 or value[0] != '"') return error.InvalidConfiguration;
                    while (end < value.len) : (end += 1) {
                        if (value[end] == '\\') {
                            end += 1;
                        } else if (value[end] == '"') break;
                    }
                    if (end >= value.len) return error.InvalidConfiguration;
                    const parsed = try std.json.parseFromSlice([]const u8, a, value[0 .. end + 1], .{});
                    defer parsed.deinit();
                    @field(result, entry[1]) = try a.dupe(u8, parsed.value);
                }
            }
            const bools = .{
                .{ "output.html.search.enable", "search" },     .{ "output.html.print.enable", "print" },
                .{ "output.html.playground.copyable", "copy" }, .{ "output.html.playground.line-numbers", "line_numbers" },
            };
            const scalar = trim(value[0 .. std.mem.indexOfScalar(u8, value, '#') orelse value.len]);
            inline for (bools) |entry| {
                if (std.mem.eql(u8, full, entry[0])) {
                    @field(result, entry[1]) = if (std.mem.eql(u8, scalar, "true"))
                        true
                    else if (std.mem.eql(u8, scalar, "false"))
                        false
                    else
                        return error.InvalidConfiguration;
                }
            }
            if (std.mem.eql(u8, full, "output.html.search.limit-results"))
                result.search_limit = try std.fmt.parseInt(usize, scalar, 10);
            if (std.mem.eql(u8, full, "output.html.search.teaser-word-count"))
                result.teaser_words = try std.fmt.parseInt(usize, scalar, 10);
        }
        if (!validRelativePath(result.src) or !validRelativePath(result.output)) return error.InvalidConfiguration;
        for ([_][]const u8{ result.src, "code", "theme", "assets", "tools", ".github", ".git", ".zig-cache" }) |protected| {
            if (overlap(result.output, protected)) return error.UnsafeOutputDirectory;
        }
        var valid_theme = false;
        for ([_][]const u8{ "auto", "light", "dark" }) |known| {
            valid_theme = valid_theme or std.mem.eql(u8, result.theme, known);
        }
        if (!valid_theme) return error.InvalidTheme;
        return result;
    }
};

pub fn validRelativePath(path: []const u8) bool {
    if (path.len == 0 or path[0] == '/' or std.mem.indexOfAny(u8, path, "\\:?#") != null) return false;
    var parts = std.mem.splitScalar(u8, path, '/');
    while (parts.next()) |part| {
        if (part.len == 0 or std.mem.eql(u8, part, "..") or std.mem.eql(u8, part, ".")) return false;
    }
    return true;
}

fn overlap(a: []const u8, b: []const u8) bool {
    return std.mem.eql(u8, a, b) or
        (std.mem.startsWith(u8, a, b) and a.len > b.len and a[b.len] == '/') or
        (std.mem.startsWith(u8, b, a) and b.len > a.len and b[a.len] == '/');
}

pub const Entry = struct {
    title: []const u8,
    path: ?[]const u8 = null,
    level: usize = 0,
};

pub fn parseSummary(a: Allocator, source: []const u8) ![]Entry {
    var entries: std.ArrayList(Entry) = .empty;
    errdefer entries.deinit(a);
    var paths: std.StringHashMap(void) = .init(a);
    defer paths.deinit();
    var lines = std.mem.splitScalar(u8, source, '\n');
    while (lines.next()) |raw| {
        const line = trim(raw);
        if (line.len == 0 or std.mem.eql(u8, line, "---") or std.mem.eql(u8, line, "# Summary")) continue;
        if (line[0] == '#') {
            var level: usize = 0;
            while (level < line.len and line[level] == '#') : (level += 1) {}
            try entries.append(a, .{ .title = trim(line[level..]), .level = level });
        } else {
            const start = std.mem.indexOfScalar(u8, line, '[') orelse return error.InvalidSummary;
            const middle = std.mem.indexOf(u8, line[start..], "](") orelse return error.InvalidSummary;
            const end = std.mem.lastIndexOfScalar(u8, line, ')') orelse return error.InvalidSummary;
            const path = line[start + middle + 2 .. end];
            if (!validRelativePath(path) or !std.mem.endsWith(u8, path, ".md")) return error.InvalidSummaryPath;
            const gop = try paths.getOrPut(path);
            if (gop.found_existing) return error.DuplicateSummaryPage;
            try entries.append(a, .{ .title = line[start + 1 .. start + middle], .path = path });
        }
    }
    if (paths.count() == 0) return error.EmptySummary;
    return entries.toOwnedSlice(a);
}

pub fn pageUrl(a: Allocator, path: []const u8) ![]const u8 {
    const slash = std.mem.lastIndexOfScalar(u8, path, '/');
    const basename = path[if (slash) |i| i + 1 else 0..];
    if (std.ascii.eqlIgnoreCase(basename, "README.md")) {
        return std.fmt.allocPrint(a, "{s}index.html", .{path[0..if (slash) |i| i + 1 else 0]});
    }
    if (std.mem.endsWith(u8, path, ".md")) return std.fmt.allocPrint(a, "{s}.html", .{path[0 .. path.len - 3]});
    return a.dupe(u8, path);
}

pub fn rootPrefix(a: Allocator, path: []const u8) ![]const u8 {
    var w: Writer.Allocating = .init(a);
    defer w.deinit();
    for (path) |c| if (c == '/') {
        try w.writer.writeAll("../");
    };
    return w.toOwnedSlice();
}

/// Expands named mdBook anchors, omitting all nested anchor marker lines.
pub fn extractAnchor(a: Allocator, source: []const u8, anchor: []const u8) ![]u8 {
    var w: Writer.Allocating = .init(a);
    defer w.deinit();
    var active = false;
    var found = false;
    var lines = std.mem.splitScalar(u8, source, '\n');
    while (lines.next()) |line| {
        const start = std.mem.indexOf(u8, line, "ANCHOR:");
        const end = std.mem.indexOf(u8, line, "ANCHOR_END:");
        if (start) |i| {
            if (std.mem.eql(u8, trim(line[i + 7 ..]), anchor)) {
                if (active) return error.InvalidAnchor;
                found = true;
                active = true;
            }
        } else if (end) |i| {
            if (std.mem.eql(u8, trim(line[i + 11 ..]), anchor)) {
                if (!active) return error.InvalidAnchor;
                active = false;
            }
        } else if (active) {
            try w.writer.writeAll(line);
            try w.writer.writeByte('\n');
        }
    }
    if (!found) return error.MissingAnchor;
    if (active) return error.UnclosedAnchor;
    const result = try w.toOwnedSlice();
    // An include directive's own newline terminates the selected final line.
    return result;
}

/// Page-local storage keeps repeated excerpts of one file from duplicating its source.
pub const CopySources = struct {
    page: usize,
    files: std.array_hash_map.String([]const u8) = .empty,

    pub fn writeTemplates(self: CopySources, w: *Writer) !void {
        for (self.files.values(), 0..) |content, index| {
            try w.print("<template id=\"copy-source-{d}-{d}\">", .{ self.page, index });
            // Preserve CRLF through the browser's HTML newline normalization.
            var parts = std.mem.splitScalar(u8, content, '\r');
            try escape(w, parts.first());
            while (parts.next()) |part| {
                try w.writeAll("&#13;");
                try escape(w, part);
            }
            try w.writeAll("</template>");
        }
    }
};

// A source include immediately under a Zig fence identifies the file to copy.
// Leave inline includes, shell transcripts and ordinary Markdown alone.
fn openingSourceFence(prefix: []const u8) ?usize {
    if (prefix.len == 0 or prefix[prefix.len - 1] != '\n') return null;
    const lines = prefix[0 .. prefix.len - 1];
    const start = if (std.mem.lastIndexOfScalar(u8, lines, '\n')) |i| i + 1 else 0;
    const fence = std.mem.trimEnd(u8, lines[start..], " \t\r");
    for ([_][]const u8{ "```zig", "```zon", "~~~zig", "~~~zon" }) |opening| {
        if (std.mem.eql(u8, fence, opening)) return start;
    }
    return null;
}

pub fn expandIncludes(a: Allocator, io: std.Io, root: std.Io.Dir, path: []const u8, source: []const u8, depth: usize, copies: ?*CopySources) anyerror![]u8 {
    if (depth >= 16) return error.IncludeCycle;
    var w: Writer.Allocating = .init(a);
    defer w.deinit();
    var cursor: usize = 0;
    while (std.mem.indexOfPos(u8, source, cursor, "{{#include")) |start| {
        const prefix = source[cursor..start];
        const end = std.mem.indexOfPos(u8, source, start, "}}") orelse return error.UnclosedInclude;
        const spec = trim(source[start + 10 .. end]);
        const colon = std.mem.lastIndexOfScalar(u8, spec, ':');
        const file = trim(spec[0 .. colon orelse spec.len]);
        const parent = std.Io.Dir.path.dirname(path) orelse "";
        const resolved = try std.Io.Dir.path.resolve(a, &.{ "/", parent, file });
        defer a.free(resolved);
        // Canonicalize through the filesystem too, so symlinks cannot escape the book.
        const root_path = try root.realPathFileAlloc(io, ".", a);
        defer a.free(root_path);
        const real_file = root.realPathFileAlloc(io, resolved[1..], a) catch |err| {
            reportError("{s}: cannot include {s}: {s}", .{ path, spec, @errorName(err) });
            return err;
        };
        defer a.free(real_file);
        if (!std.mem.startsWith(u8, real_file, root_path) or real_file.len <= root_path.len or real_file[root_path.len] != '/')
            return error.IncludeOutsideBook;
        const content = try root.readFileAlloc(io, resolved[1..], a, .limited(16 * 1024 * 1024));
        defer a.free(content);
        const selected = if (colon) |i| extractAnchor(a, content, spec[i + 1 ..]) catch |err| {
            reportError("{s}: include {s}: {s}", .{ path, spec, @errorName(err) });
            return err;
        } else try a.dupe(u8, content);
        defer a.free(selected);
        var prefix_start: usize = 0;
        if (copies) |catalog| {
            if (std.mem.startsWith(u8, resolved, "/code/") and
                (std.mem.endsWith(u8, file, ".zig") or std.mem.endsWith(u8, file, ".zon")))
            {
                if (openingSourceFence(prefix)) |fence| {
                    const entry = try catalog.files.getOrPut(a, resolved);
                    if (!entry.found_existing) {
                        entry.key_ptr.* = try a.dupe(u8, resolved);
                        entry.value_ptr.* = try a.dupe(u8, content);
                    }
                    try w.writer.writeAll(prefix[0..fence]);
                    try w.writer.print("<div hidden data-copy-from=\"copy-source-{d}-{d}\"></div>\n\n", .{ catalog.page, entry.index });
                    prefix_start = fence;
                }
            }
        }
        try w.writer.writeAll(prefix[prefix_start..]);
        const expanded = try expandIncludes(a, io, root, resolved[1..], selected, depth + 1, if (std.mem.endsWith(u8, file, ".md")) copies else null);
        defer a.free(expanded);
        try w.writer.writeAll(std.mem.trimEnd(u8, expanded, "\r\n"));
        cursor = end + 2;
    }
    try w.writer.writeAll(source[cursor..]);
    return w.toOwnedSlice();
}

pub fn external(url: []const u8) bool {
    return std.mem.startsWith(u8, url, "/") or std.mem.indexOfScalar(u8, url, ':') != null;
}

fn rewriteUrl(a: Allocator, url: []const u8, source_path: []const u8, page_url: []const u8) ![]const u8 {
    if (external(url) or url.len == 0 or url[0] == '#') return a.dupe(u8, url);
    const end = std.mem.indexOfAny(u8, url, "?#") orelse url.len;
    // Chapters move out of the Markdown source directory. The code tree is
    // published verbatim at the site root, including any Markdown inside it.
    if (std.mem.indexOf(u8, url[0..end], "code/") != null) {
        const dir = std.Io.Dir.path.dirname(source_path) orelse "";
        const target = try std.Io.Dir.path.resolveAllocPosix(a, &.{ dir, url[0..end] });
        defer a.free(target);
        if (std.mem.startsWith(u8, target, "code/")) {
            const prefix = try rootPrefix(a, page_url);
            defer a.free(prefix);
            return std.fmt.allocPrint(a, "{s}{s}{s}", .{ prefix, target, url[end..] });
        }
    }
    const path = try pageUrl(a, url[0..end]);
    defer a.free(path);
    return std.fmt.allocPrint(a, "{s}{s}", .{ path, url[end..] });
}

pub const Page = struct { title: []const u8, path: []const u8, url: []const u8 };

fn enterTextMode(tokenizer: *html_tokenizer.Tokenizer, tag: html_tokenizer.Tokenizer.Token.Tag, source: []const u8) void {
    if (tag.kind != .start) return;
    const name = tag.name.slice(source);
    if (std.ascii.eqlIgnoreCase(name, "script")) {
        tokenizer.gotoScriptData();
    } else if (std.ascii.eqlIgnoreCase(name, "textarea") or std.ascii.eqlIgnoreCase(name, "title")) {
        tokenizer.gotoRcData(name);
    } else {
        for ([_][]const u8{ "style", "xmp", "iframe", "noembed", "noframes", "noscript" }) |raw| {
            if (std.ascii.eqlIgnoreCase(name, raw)) {
                tokenizer.gotoRawText(name);
                break;
            }
        }
    }
}

/// Rewrites only actual HTML attributes, leaving code and external URLs intact.
/// Print mode namespaces anchors and maps book links into the combined document.
pub fn rewriteHtml(a: Allocator, html: []const u8, source_path: []const u8, current: usize, pages: []const Page, print: bool) ![]u8 {
    var w: Writer.Allocating = .init(a);
    defer w.deinit();
    var pos: usize = 0;
    var tokenizer: html_tokenizer.Tokenizer = .{ .language = .html };
    while (tokenizer.next(html)) |token| {
        if (token != .tag) continue;
        const tag = token.tag;
        enterTextMode(&tokenizer, tag, html);
        const tag_source = tag.span.slice(html);
        var attrs: html_tokenizer.Tokenizer = .{ .language = .html, .return_attrs = true };
        while (attrs.next(tag_source)) |attribute| {
            if (attribute != .attr) continue;
            const attr = attribute.attr;
            var value_span = (attr.value orelse continue).span;
            value_span.start += tag.span.start;
            value_span.end += tag.span.start;
            const name = attr.name.slice(tag_source);
            const is_id = std.ascii.eqlIgnoreCase(name, "id");
            if (!is_id and !std.ascii.eqlIgnoreCase(name, "href") and !std.ascii.eqlIgnoreCase(name, "src")) continue;
            const value = value_span.slice(html);
            try w.writer.writeAll(html[pos..value_span.start]);
            if (is_id) {
                if (print) try w.writer.print("p{d}-", .{current});
                try w.writer.writeAll(value);
            } else {
                const url = try rewriteUrl(a, value, source_path, pages[current].url);
                defer a.free(url);
                if (print and !external(url) and url.len != 0) {
                    const split = std.mem.indexOfAny(u8, url, "?#") orelse url.len;
                    const base = std.Io.Dir.path.dirname(pages[current].url) orelse "";
                    const resolved = if (split == 0)
                        try std.fmt.allocPrint(a, "/{s}", .{pages[current].url})
                    else
                        try std.Io.Dir.path.resolve(a, &.{ "/", base, url[0..split] });
                    defer a.free(resolved);
                    var target: ?usize = null;
                    for (pages, 0..) |page, n| {
                        if (std.mem.eql(u8, resolved[1..], page.url)) {
                            target = n;
                            break;
                        }
                    }
                    if (target) |n| {
                        try w.writer.print("#p{d}", .{n});
                        if (std.mem.indexOfScalar(u8, url, '#')) |hash| {
                            try w.writer.writeByte('-');
                            try w.writer.writeAll(url[hash + 1 ..]);
                        }
                    } else {
                        try w.writer.writeAll(resolved[1..]);
                        try w.writer.writeAll(url[split..]);
                    }
                } else try w.writer.writeAll(url);
            }
            pos = value_span.end;
        }
    }
    try w.writer.writeAll(html[pos..]);
    return w.toOwnedSlice();
}

pub fn plainText(a: Allocator, html: []const u8) ![]u8 {
    var raw: Writer.Allocating = .init(a);
    defer raw.deinit();
    var tokenizer: html_tokenizer.Tokenizer = .{ .language = .html };
    while (tokenizer.next(html)) |token| switch (token) {
        .text => |span| {
            // The tokenizer deliberately trims whitespace from text spans.
            var start: usize = span.start;
            var end: usize = span.end;
            while (start > 0 and std.ascii.isWhitespace(html[start - 1])) start -= 1;
            while (end < html.len and std.ascii.isWhitespace(html[end])) end += 1;
            try raw.writer.writeAll(html[start..end]);
        },
        .tag => |tag| {
            enterTextMode(&tokenizer, tag, html);
            if (tag.span.start > 0 and std.ascii.isWhitespace(html[tag.span.start - 1])) try raw.writer.writeByte(' ');
            // Inline syntax spans must not split identifiers in the search index.
            const name = tag.name.slice(html);
            for ([_][]const u8{ "p", "div", "pre", "li", "td", "th", "h1", "h2", "h3", "h4", "br" }) |block| {
                if (std.ascii.eqlIgnoreCase(name, block)) {
                    try raw.writer.writeByte(' ');
                    break;
                }
            }
        },
        else => {},
    };
    var w: Writer.Allocating = .init(a);
    defer w.deinit();
    const text = raw.written();
    var space = true;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const c = text[i];
        if (std.ascii.isWhitespace(c)) {
            if (!space) try w.writer.writeByte(' ');
            space = true;
        } else {
            var decoded = false;
            if (c == '&') {
                inline for (.{ .{ "&amp;", "&" }, .{ "&lt;", "<" }, .{ "&gt;", ">" }, .{ "&quot;", "\"" }, .{ "&#39;", "'" } }) |entity| {
                    if (!decoded and std.mem.startsWith(u8, text[i..], entity[0])) {
                        try w.writer.writeAll(entity[1]);
                        i += entity[0].len - 1;
                        decoded = true;
                    }
                }
            }
            if (!decoded) try w.writer.writeByte(c);
            space = false;
        }
    }
    return w.toOwnedSlice();
}

test "anchors omit nested markers and reject missing or unclosed regions" {
    const a = std.testing.allocator;
    const selected = try extractAnchor(a, "// ANCHOR: outer\none\n// ANCHOR: inner\ntwo\n// ANCHOR_END: inner\n// ANCHOR_END: outer\n", "outer");
    defer a.free(selected);
    try std.testing.expectEqualStrings("one\ntwo\n", selected);
    try std.testing.expectError(error.MissingAnchor, extractAnchor(a, "nothing", "missing"));
    try std.testing.expectError(error.UnclosedAnchor, extractAnchor(a, "// ANCHOR: open\ncode", "open"));
}

test "summary preserves part order and refuses duplicate and escaping paths" {
    const a = std.testing.allocator;
    const entries = try parseSummary(a, "# Summary\n[Introduction](README.md)\n---\n# Phase\n## Chapter\n- [A](a.md)\n");
    defer a.free(entries);
    try std.testing.expectEqual(@as(usize, 4), entries.len);
    try std.testing.expectEqualStrings("README.md", entries[0].path.?);
    try std.testing.expectEqual(@as(usize, 2), entries[2].level);
    try std.testing.expectError(error.DuplicateSummaryPage, parseSummary(a, "[A](a.md)\n[B](a.md)"));
    try std.testing.expectError(error.InvalidSummaryPath, parseSummary(a, "[A](../a.md)"));
}

test "links retain fragments and queries, external links, and code literals" {
    const a = std.testing.allocator;
    const pages = [_]Page{.{ .title = "Intro", .path = "README.md", .url = "index.html" }};
    const html = try rewriteHtml(a, "<a href=\"README.md?q=1#part\">home</a><img src=\"logo.png\"><a href=\"https://example.com/a.md\">web</a><code>href=&quot;a.md&quot;</code>", "src/README.md", 0, &pages, false);
    defer a.free(html);
    try std.testing.expectEqualStrings("<a href=\"index.html?q=1#part\">home</a><img src=\"logo.png\"><a href=\"https://example.com/a.md\">web</a><code>href=&quot;a.md&quot;</code>", html);
}

test "print links and duplicate heading IDs are scoped to their page" {
    const a = std.testing.allocator;
    const pages = [_]Page{
        .{ .title = "Intro", .path = "README.md", .url = "index.html" },
        .{ .title = "Recipe", .path = "chapter/recipe.md", .url = "chapter/recipe.html" },
    };
    const html = try rewriteHtml(a, "<h2 id=\"solution\">Solution</h2><a href=\"#solution\">here</a><a href=\"../README.md#about\">intro</a><img src=\"pic.png\">", "src/chapter/recipe.md", 1, &pages, true);
    defer a.free(html);
    try std.testing.expectEqualStrings("<h2 id=\"p1-solution\">Solution</h2><a href=\"#p1-solution\">here</a><a href=\"#p0-about\">intro</a><img src=\"chapter/pic.png\">", html);
}

test "repository example links stay inside the published site from chapters and print" {
    const a = std.testing.allocator;
    const pages = [_]Page{.{ .title = "Recipe", .path = "part/chapter/recipe.md", .url = "part/chapter/recipe.html" }};
    const source = "docs/src/part/chapter/recipe.md";
    const links = "<a href=\"../../../../code/example.zig\">Zig</a><a href=\"../../../../code/project/README.md?q=1#usage\">source</a>";
    const chapter = try rewriteHtml(a, links, source, 0, &pages, false);
    defer a.free(chapter);
    try std.testing.expectEqualStrings("<a href=\"../../code/example.zig\">Zig</a><a href=\"../../code/project/README.md?q=1#usage\">source</a>", chapter);
    const print = try rewriteHtml(a, links, source, 0, &pages, true);
    defer a.free(print);
    try std.testing.expectEqualStrings("<a href=\"code/example.zig\">Zig</a><a href=\"code/project/README.md?q=1#usage\">source</a>", print);
}

test "HTML tokenizer handles quoted delimiters, comments and script text" {
    const a = std.testing.allocator;
    const pages = [_]Page{.{ .title = "Intro", .path = "README.md", .url = "index.html" }};
    const source = "<!-- <a href=\"fake.md\"> --><a title='1 > 0' HREF = 'README.md#about'>intro</a><script>const x = '<a href=\"fake.md\">';</script>";
    const html = try rewriteHtml(a, source, "src/README.md", 0, &pages, false);
    defer a.free(html);
    try std.testing.expectEqualStrings("<!-- <a href=\"fake.md\"> --><a title='1 > 0' HREF = 'index.html#about'>intro</a><script>const x = '<a href=\"fake.md\">';</script>", html);
}

test "search text keeps highlighted identifiers intact" {
    const a = std.testing.allocator;
    const text = try plainText(a, "<p>Use <code><span>std</span><span>.</span><span>ArrayList</span></code> &amp; slices.</p>");
    defer a.free(text);
    try std.testing.expectEqualStrings("Use std.ArrayList & slices. ", text);
}

test "code includes resolve from the chapter directory and reject cycles" {
    const a = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "src");
    try tmp.dir.writeFile(io, .{ .sub_path = "recipe.zig", .data = "// ANCHOR: example\nconst x = 1;\n// ANCHOR_END: example\n" });
    const expanded = try expandIncludes(a, io, tmp.dir, "src/chapter.md", "Example:\n{{#include ../recipe.zig:example}}\n", 0, null);
    defer a.free(expanded);
    try std.testing.expectEqualStrings("Example:\nconst x = 1;\n", expanded);
    try tmp.dir.writeFile(io, .{ .sub_path = "src/cycle.md", .data = "{{#include cycle.md}}" });
    try std.testing.expectError(error.IncludeCycle, expandIncludes(a, io, tmp.dir, "src/chapter.md", "{{#include cycle.md}}", 0, null));
}

test "configuration rejects unsafe output paths and malformed strings" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectError(error.InvalidConfiguration, Config.parse(a, "[book]\ntitle = \"unterminated"));
    try std.testing.expectError(error.InvalidConfiguration, Config.parse(a, "[book]\ntitle = \"trailing escape\\"));
    try std.testing.expectError(error.UnsafeOutputDirectory, Config.parse(a, "[build]\nbuild-dir = \"src\""));
    try std.testing.expectError(error.InvalidConfiguration, Config.parse(a, "[build]\nbuild-dir = \"../outside\""));
    const c = try Config.parse(a, "[book]\ntitle = \"A & B\" # comment\n[output.html.search]\nenable = false\nlimit-results = 12\n");
    try std.testing.expectEqualStrings("A & B", c.title);
    try std.testing.expect(!c.search);
    try std.testing.expectEqual(@as(usize, 12), c.search_limit);
}
