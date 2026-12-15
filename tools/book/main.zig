const std = @import("std");
const renderer = @import("renderer");
const core = @import("core.zig");
const Writer = core.Writer;
const Page = core.Page;
const Config = core.Config;
const Allocator = std.mem.Allocator;

pub const std_options: std.Options = .{ .log_level = .info };

pub fn main(init: std.process.Init) void {
    run(init) catch |err| {
        std.log.err("book build failed: {s}", .{@errorName(err)});
        std.process.exit(1);
    };
}

fn run(init: std.process.Init) !void {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len < 3) return error.ExpectedCommandAndRepositoryPath;
    const root = try std.Io.Dir.cwd().openDir(init.io, args[2], .{});
    defer root.close(init.io);
    if (std.mem.eql(u8, args[1], "book")) {
        return buildBook(init.gpa, init.io, root);
    } else if (std.mem.eql(u8, args[1], "check")) {
        return @import("check.zig").run(init.gpa, init.io, root);
    } else if (std.mem.eql(u8, args[1], "serve")) {
        return @import("serve.zig").run(init.gpa, init.io, root, args[3..], buildBook);
    } else if (std.mem.eql(u8, args[1], "check-tools") or std.mem.eql(u8, args[1], "check-browser")) {
        return @import("tooling.zig").run(init, args[1], args[2], args[3..]);
    }
    return error.UnknownCommand;
}

pub fn buildBook(gpa: Allocator, io: std.Io, root: std.Io.Dir) !void {
    var build_arena: std.heap.ArenaAllocator = .init(gpa);
    defer build_arena.deinit();
    const init = .{ .gpa = gpa, .io = io };
    const a = build_arena.allocator();
    const config = try Config.parse(a, try root.readFileAlloc(init.io, "book.toml", a, .limited(1024 * 1024)));
    const summary_path = try std.fmt.allocPrint(a, "{s}/SUMMARY.md", .{config.src});
    const summary_source = try root.readFileAlloc(init.io, summary_path, a, .limited(1024 * 1024));
    const summary = try core.parseSummary(a, summary_source);
    var pages: std.ArrayList(Page) = .empty;
    var paths: std.StringHashMap(void) = .init(a);
    for (summary) |entry| if (entry.path) |path| {
        try pages.append(a, .{ .title = entry.title, .path = path, .url = try core.pageUrl(a, path) });
        try paths.put(path, {});
    };
    const navigation_count = pages.items.len;
    const source_dir = try root.openDir(init.io, config.src, .{ .iterate = true });
    defer source_dir.close(init.io);
    var walker = try source_dir.walk(a);
    defer walker.deinit();
    var extra: std.ArrayList([]const u8) = .empty;
    while (try walker.next(init.io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.path, ".md") or
            std.mem.eql(u8, entry.path, "SUMMARY.md") or paths.contains(entry.path)) continue;
        try extra.append(a, try a.dupe(u8, entry.path));
    }
    std.mem.sort([]const u8, extra.items, {}, lessThan);
    for (extra.items) |path| {
        const source = try source_dir.readFileAlloc(init.io, path, a, .limited(16 * 1024 * 1024));
        var lines = std.mem.splitScalar(u8, source, '\n');
        var title = std.Io.Dir.path.stem(path);
        while (lines.next()) |line| {
            if (std.mem.startsWith(u8, line, "# ")) {
                title = core.trim(line[2..]);
                break;
            }
        }
        try pages.append(a, .{ .title = title, .path = path, .url = try core.pageUrl(a, path) });
    }
    var urls: std.StringHashMap(void) = .init(a);
    for (pages.items) |page| {
        const gop = try urls.getOrPut(page.url);
        if (gop.found_existing or std.mem.eql(u8, page.url, "print.html")) {
            core.reportError("duplicate output URL: {s}", .{page.url});
            return error.OutputCollision;
        }
    }
    // Errors during generation leave the previous book usable.
    const stage = try std.fmt.allocPrint(a, "{s}.building", .{config.output});
    const backup = try std.fmt.allocPrint(a, "{s}.previous", .{config.output});
    if (std.Io.Dir.path.dirname(stage)) |parent| try root.createDirPath(init.io, parent);
    root.createDir(init.io, stage, .default_dir) catch |err| {
        core.reportError("cannot create staging directory {s}: {s}", .{ stage, @errorName(err) });
        return err;
    };
    defer root.deleteTree(init.io, stage) catch {};
    const output = try root.openDir(init.io, stage, .{});
    defer output.close(init.io);
    try copyTree(a, init.io, root, "theme/viewer", output, "theme/viewer");
    try copyTree(a, init.io, root, "assets", output, "assets");
    try copyTree(a, init.io, root, "code", output, "code");
    try copySourceAssets(a, init.io, source_dir, output);
    try root.copyFile("theme/book.css", output, "theme/book.css", init.io, .{ .make_path = true });
    try root.copyFile("theme/book.js", output, "theme/book.js", init.io, .{ .make_path = true });
    try root.copyFile("theme/viewer/LICENSE", output, "licenses/zig-markdown-viewer.txt", init.io, .{ .make_path = true });
    const SearchPage = struct { title: []const u8, url: []const u8, text: []const u8 };
    var search: std.ArrayList(SearchPage) = .empty;
    var print: Writer.Allocating = .init(init.gpa);
    defer print.deinit();
    if (config.print) {
        try writeHeader(&print.writer, config, "Print the book", "", true);
        try writePrintContents(&print.writer, summary, pages.items);
    }
    for (pages.items, 0..) |page, i| {
        var arena: std.heap.ArenaAllocator = .init(init.gpa);
        defer arena.deinit();
        const pa = arena.allocator();
        const path = try std.fmt.allocPrint(pa, "{s}/{s}", .{ config.src, page.path });
        const source = root.readFileAlloc(init.io, path, pa, .limited(16 * 1024 * 1024)) catch |err| {
            core.reportError("{s}: {s}", .{ path, @errorName(err) });
            return err;
        };
        var copies: core.CopySources = .{ .page = i };
        const expanded = try core.expandIncludes(pa, init.io, root, path, source, 0, if (config.copy) &copies else null);
        const fragment = renderer.renderAllocOptions(pa, expanded, .{ .safe_urls = true }) catch |err| {
            core.reportError("{s}: render failed: {s}", .{ path, @errorName(err) });
            return err;
        };
        const content = try core.rewriteHtml(pa, fragment, path, i, pages.items, false);
        const prefix = try core.rootPrefix(pa, page.url);
        var html: Writer.Allocating = .init(pa);
        try writeHeader(&html.writer, config, page.title, prefix, false);
        try writeSidebar(&html.writer, config, summary, page.path, prefix, pa);
        try writeToolbar(&html.writer, config, prefix);
        try html.writer.writeAll("<div id=\"zig-md-document\" class=\"content\"><main id=\"content\" tabindex=\"-1\">");
        if (!std.mem.startsWith(u8, core.trim(expanded), "# ")) {
            try html.writer.writeAll("<h1>");
            try core.escape(&html.writer, page.title);
            try html.writer.writeAll("</h1>");
        }
        try html.writer.writeAll(content);
        try copies.writeTemplates(&html.writer);
        try html.writer.writeAll("</main>");
        if (config.search) try html.writer.writeAll("<section id=\"search-results\" hidden aria-live=\"polite\"><h1>Search results</h1><p id=\"search-status\"></p><ol></ol></section>");
        try html.writer.writeAll("<nav class=\"page-navigation\" aria-label=\"Page navigation\">");
        if (i > 0 and i < navigation_count) try writePageLink(&html.writer, pages.items[i - 1], prefix, "prev", "← ");
        if (i + 1 < navigation_count) try writePageLink(&html.writer, pages.items[i + 1], prefix, "next", "Next: ");
        try html.writer.writeAll("</nav><footer>");
        if (config.edit_url.len > 0) {
            const edit = try std.mem.replaceOwned(u8, pa, config.edit_url, "{path}", page.path);
            try html.writer.writeAll("<a href=\"");
            try core.escape(&html.writer, edit);
            try html.writer.writeAll("\">Edit this page</a>");
        }
        try html.writer.writeAll("</footer></div></div></div></body></html>\n");
        try writeFile(init.io, output, page.url, html.written());
        if (config.search) try search.append(a, .{
            .title = page.title,
            .url = page.url,
            .text = try core.plainText(a, fragment),
        });
        if (config.print) {
            try print.writer.print("<article class=\"print-chapter\" id=\"p{d}\">", .{i});
            if (!std.mem.startsWith(u8, core.trim(expanded), "# ")) {
                try print.writer.writeAll("<h1>");
                try core.escape(&print.writer, page.title);
                try print.writer.writeAll("</h1>");
            }
            try print.writer.writeAll(try core.rewriteHtml(pa, fragment, path, i, pages.items, true));
            try copies.writeTemplates(&print.writer);
            try print.writer.writeAll("</article>\n");
        }
    }
    if (urls.contains("index.html") and !urls.contains("README.html"))
        try output.copyFile("index.html", output, "README.html", init.io, .{});
    if (!urls.contains("index.html")) {
        var redirect: Writer.Allocating = .init(a);
        try redirect.writer.writeAll("<!doctype html><meta charset=\"utf-8\"><meta http-equiv=\"refresh\" content=\"0;url=");
        try core.escape(&redirect.writer, pages.items[0].url);
        try redirect.writer.writeAll("\"><a href=\"");
        try core.escape(&redirect.writer, pages.items[0].url);
        try redirect.writer.writeAll("\">Open the book</a>");
        try writeFile(init.io, output, "index.html", redirect.written());
    }
    if (config.search) {
        const json = try std.json.Stringify.valueAlloc(a, .{ .limit = config.search_limit, .teaserWords = config.teaser_words, .pages = search.items }, .{});
        try writeFile(init.io, output, "search-index.json", json);
        try writeFile(init.io, output, "search-index.js", try std.fmt.allocPrint(a, "window.BOOK_SEARCH = {s};\n", .{json}));
    }
    if (config.print) {
        try print.writer.writeAll("</main></div></div></div></body></html>\n");
        try writeFile(init.io, output, "print.html", print.written());
    }
    try writeFile(init.io, output, ".nojekyll", "");
    try writeFile(init.io, output, "build-info.json", try std.json.Stringify.valueAlloc(a, .{
        .generator = "zig-bbq-book",
        .zig_version = @import("builtin").zig_version_string,
        .renderer_version = renderer.version,
        .page_count = pages.items.len,
        .navigation_count = navigation_count,
        .pages = pages.items,
    }, .{}));
    try writeFile(init.io, output, ".zig-bbq-book", "Generated by tools/book. Safe to rebuild.\n");
    // Only replace an output we recognize, including a previous mdBook build.
    var existing = false;
    if (root.openDir(init.io, config.output, .{})) |old| {
        defer old.close(init.io);
        if (old.access(init.io, ".zig-bbq-book", .{})) |_| {} else |_| {
            old.access(init.io, "book.js", .{}) catch return error.UnrecognizedOutputDirectory;
            try old.access(init.io, "index.html", .{});
        }
        existing = true;
    } else |err| if (err != error.FileNotFound) return err;
    if (existing) try root.renamePreserve(config.output, root, backup, init.io);
    root.rename(stage, root, config.output, init.io) catch |err| {
        if (existing) root.rename(backup, root, config.output, init.io) catch {};
        return err;
    };
    if (existing) try root.deleteTree(init.io, backup);
    var message: [256]u8 = undefined;
    const text = try std.fmt.bufPrint(&message, "Built {d} pages ({d} in SUMMARY) -> {s}/\n", .{ pages.items.len, navigation_count, config.output });
    if (!@import("builtin").is_test) try std.Io.File.stdout().writeStreamingAll(init.io, text);
}

fn lessThan(_: void, lhs: []const u8, rhs: []const u8) bool {
    return std.mem.lessThan(u8, lhs, rhs);
}

fn writeFile(io: std.Io, dir: std.Io.Dir, path: []const u8, content: []const u8) !void {
    if (std.Io.Dir.path.dirname(path)) |parent| try dir.createDirPath(io, parent);
    try dir.writeFile(io, .{ .sub_path = path, .data = content });
}

fn copyTree(a: Allocator, io: std.Io, root: std.Io.Dir, path: []const u8, output: std.Io.Dir, dest: []const u8) !void {
    const dir = try root.openDir(io, path, .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(a);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind == .directory and std.mem.eql(u8, path, "code") and
            (std.mem.eql(u8, entry.basename, ".zig-cache") or std.mem.eql(u8, entry.basename, "zig-out")))
        {
            walker.leave(io);
            continue;
        }
        if (entry.kind != .file) continue;
        const target = try std.fmt.allocPrint(a, "{s}/{s}", .{ dest, entry.path });
        defer a.free(target);
        try dir.copyFile(entry.path, output, target, io, .{ .make_path = true });
    }
}

fn copySourceAssets(a: Allocator, io: std.Io, source: std.Io.Dir, output: std.Io.Dir) !void {
    var walker = try source.walk(a);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or std.mem.endsWith(u8, entry.path, ".md")) continue;
        try source.copyFile(entry.path, output, entry.path, io, .{ .make_path = true });
    }
}

fn writeHeader(w: *Writer, config: Config, title: []const u8, prefix: []const u8, print: bool) !void {
    try w.writeAll("<!doctype html>\n<html lang=\"");
    try core.escape(w, config.language);
    try w.print("\" data-zig-markdown-theme=\"{s}\" data-default-theme=\"{s}\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1,interactive-widget=resizes-content\"><title>", .{ config.theme, config.theme });
    try core.escape(w, title);
    try w.writeAll(" - ");
    try core.escape(w, config.title);
    try w.writeAll("</title><meta name=\"description\" content=\"");
    try core.escape(w, config.description);
    try w.writeAll("\">");
    inline for (.{ "theme/viewer/content.css", "theme/viewer/math.css", "theme/book.css" }) |css| {
        try w.print("<link rel=\"stylesheet\" href=\"{s}{s}\">", .{ prefix, css });
    }
    try w.print("<link rel=\"icon\" href=\"{s}assets/zero_bbq_logo_500px.png\"><script src=\"{s}theme/book.js\" defer></script></head>", .{ prefix, prefix });
    try w.print("<body data-root=\"{s}\" data-copy=\"{}\" data-line-numbers=\"{}\"", .{ prefix, config.copy, config.line_numbers });
    if (print) {
        try w.writeAll(" class=\"zig-md-page print-view\"><div id=\"zig-md-shell\" class=\"is-centered\"><div class=\"print-controls\"><a href=\"index.html\" aria-label=\"Back to book\" title=\"Back to book\">");
        try writeToolbarIcon(w, "<path d=\"m10 5-7 7 7 7M3 12h18\"/>");
        try w.writeAll("<span>← Back to book</span></a><button id=\"print-button\" type=\"button\" aria-label=\"Print / Save PDF\" title=\"Print / Save PDF\">");
        try writeToolbarIcon(w, print_icon);
        try w.writeAll("<span>Print / Save PDF</span></button>");
        try writeFontSizeControls(w);
        try w.writeAll("</div><div id=\"zig-md-main\"><div id=\"zig-md-document\" class=\"content\"><main id=\"content\">");
    } else try w.writeAll(" class=\"zig-md-page\"><a class=\"skip-link\" href=\"#content\">Skip to content</a><div id=\"zig-md-shell\" class=\"is-centered has-toc\">");
}

fn writePrintContents(w: *Writer, summary: []const core.Entry, pages: []const Page) !void {
    try w.writeAll("<nav id=\"contents\" aria-labelledby=\"contents-title\"><h1 id=\"contents-title\">Table of Contents</h1>\n");
    var page_index: usize = 0;
    var group_start: usize = 0;
    for (summary) |entry| {
        if (entry.path != null) {
            page_index += 1;
            continue;
        }
        try writePrintEntries(w, pages[group_start..page_index], group_start);
        group_start = page_index;
        const level = @min(entry.level + 1, 6);
        try w.print("<h{d}>", .{level});
        try core.escape(w, entry.title);
        try w.print("</h{d}>\n", .{level});
    }
    try writePrintEntries(w, pages[group_start..page_index], group_start);
    if (page_index < pages.len) {
        try w.writeAll("<h2>Additional pages</h2>\n");
        try writePrintEntries(w, pages[page_index..], page_index);
    }
    try w.writeAll("</nav>\n");
}

fn writePrintEntries(w: *Writer, pages: []const Page, start: usize) !void {
    if (pages.len == 0) return;
    try w.writeAll("<ul>\n");
    for (pages, start..) |page, i| {
        try w.print("<li><a href=\"#p{d}\">", .{i});
        try core.escape(w, page.title);
        try w.writeAll("</a></li>\n");
    }
    try w.writeAll("</ul>\n");
}

fn writeSidebar(w: *Writer, config: Config, entries: []const core.Entry, current: []const u8, prefix: []const u8, a: Allocator) !void {
    try w.writeAll("<aside id=\"zig-md-toc\" class=\"sidebar\" aria-label=\"Table of contents\"><a class=\"book-title\" href=\"");
    try w.print("{s}index.html\">", .{prefix});
    try core.escape(w, config.title);
    try w.writeAll("</a><p class=\"zig-md-toc-heading\">Contents</p><nav class=\"chapter\" aria-label=\"Chapters\">");
    var levels: std.ArrayList(usize) = .empty;
    defer levels.deinit(a);
    for (entries) |entry| {
        if (entry.path) |path| {
            const url = try core.pageUrl(a, path);
            try w.print("<a href=\"{s}", .{prefix});
            try core.escape(w, url);
            try w.writeAll("\"");
            if (std.mem.eql(u8, current, path)) try w.writeAll(" class=\"active is-active\" aria-current=\"page\"");
            try w.writeAll(">");
            try core.escape(w, entry.title);
            try w.writeAll("</a>\n");
        } else {
            while (levels.items.len > 0 and levels.items[levels.items.len - 1] >= entry.level) {
                _ = levels.pop();
                try w.writeAll("</div></details>");
            }
            try levels.append(a, entry.level);
            try w.writeAll("<details open><summary>");
            try core.escape(w, entry.title);
            try w.writeAll("</summary><div class=\"chapter-group\">");
        }
    }
    for (levels.items) |_| try w.writeAll("</div></details>");
    try w.writeAll("</nav></aside><button id=\"sidebar-backdrop\" aria-label=\"Close table of contents\" hidden></button><div id=\"zig-md-main\" class=\"page-wrapper\">");
}

const print_icon = "<path d=\"M6 9V3h12v6M6 17H4a2 2 0 0 1-2-2v-4a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v4a2 2 0 0 1-2 2h-2\"/><path d=\"M6 14h12v7H6zM18 12h.01\"/>";

fn writeToolbar(w: *Writer, config: Config, prefix: []const u8) !void {
    try w.writeAll("<header class=\"menu-bar\"><button id=\"sidebar-toggle\" aria-label=\"Toggle table of contents\" title=\"Toggle table of contents\" aria-controls=\"zig-md-toc\" aria-expanded=\"true\"><svg viewBox=\"0 0 24 24\" width=\"18\" height=\"18\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" aria-hidden=\"true\"><path d=\"M4 6h16M4 12h16M4 18h16\"/></svg></button>");
    try w.writeAll("<select id=\"theme-select\" aria-label=\"Theme\" title=\"Choose theme\">");
    inline for (.{
        .{ "auto", "System theme", "◐" },
        .{ "light", "Light theme", "☀︎" },
        .{ "dark", "Dark theme", "☾" },
    }) |theme| {
        try w.print("<option value=\"{s}\" aria-label=\"{s}\" title=\"{s}\"{s}>{s}</option>", .{ theme[0], theme[1], theme[1], if (std.mem.eql(u8, theme[0], config.theme)) " selected" else "", theme[2] });
    }
    try w.writeAll("</select>");
    if (config.search) try w.writeAll("<form id=\"search-form\" role=\"search\" hidden><label class=\"sr-only\" for=\"search-input\">Search the book</label><input id=\"search-input\" type=\"search\" placeholder=\"Search the book…\" autocomplete=\"off\"></form>");
    try w.writeAll("<div class=\"toolbar-actions\">");
    if (config.search) {
        try w.writeAll("<button id=\"search-toggle\" class=\"toolbar-icon\" type=\"button\" aria-label=\"Show search\" title=\"Show search\" aria-expanded=\"false\" aria-controls=\"search-form\">");
        try writeToolbarIcon(w, "<circle cx=\"10.5\" cy=\"10.5\" r=\"6.5\"/><path d=\"m16 16 4 4\"/>");
        try w.writeAll("<svg class=\"search-chevron\" viewBox=\"0 0 24 24\" width=\"12\" height=\"12\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\" focusable=\"false\"><path d=\"m6 9 6 6 6-6\"/></svg></button>");
    }
    try writeFontSizeControls(w);
    if (config.print) {
        try w.print("<a class=\"toolbar-icon\" href=\"{s}print.html\" aria-label=\"Print the book\" title=\"Print the book\">", .{prefix});
        try writeToolbarIcon(w, print_icon);
        try w.writeAll("</a>");
    }
    if (config.repository.len > 0) {
        try w.writeAll("<a class=\"toolbar-icon\" href=\"");
        try core.escape(w, config.repository);
        try w.writeAll("\" aria-label=\"GitHub repository\" title=\"GitHub repository\">");
        try writeToolbarIcon(w, "<path d=\"M8 21v-3c-4-1-5-3-5-6 0-2 1-3 2-4-.4-1-.4-3 0-4 2 0 3 1 4 2a13 13 0 0 1 6 0c1-1 2-2 4-2 .4 1 .4 3 0 4 1 1 2 2 2 4 0 3-1 5-5 6v3M8 19c-3 1-5 0-6-3\"/>");
        try w.writeAll("</a>");
    }
    try w.writeAll("</div></header>");
}

fn writeFontSizeControls(w: *Writer) !void {
    inline for (.{
        .{ "decrease", "Decrease font size", "" },
        .{ "increase", "Increase font size", "<path d=\"M19 8v6\"/>" },
    }) |control| {
        try w.print("<button id=\"font-{s}\" class=\"toolbar-icon\" type=\"button\" aria-label=\"{s}\" title=\"{s}\" hidden>", .{ control[0], control[1], control[1] });
        try writeToolbarIcon(w, "<path d=\"m2 19 5.5-14L13 19M4 14h7M16 11h6\"/>" ++ control[2]);
        try w.writeAll("</button>");
    }
}

fn writeToolbarIcon(w: *Writer, paths: []const u8) !void {
    try w.writeAll("<svg viewBox=\"0 0 24 24\" width=\"18\" height=\"18\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.75\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\" focusable=\"false\">");
    try w.writeAll(paths);
    try w.writeAll("</svg>");
}

fn writePageLink(w: *Writer, page: Page, prefix: []const u8, rel: []const u8, label: []const u8) !void {
    try w.print("<a rel=\"{s}\" href=\"{s}", .{ rel, prefix });
    try core.escape(w, page.url);
    try w.writeAll("\">");
    try w.writeAll(label);
    try core.escape(w, page.title);
    try w.writeAll("</a>");
}

test {
    _ = core;
    _ = @import("check.zig");
    _ = @import("serve.zig");
}

test "failed includes preserve the previous book and allow recovery" {
    try @import("integration.zig").failureRecovery(buildBook);
}

test "chapter and print views retain heading links, highlighting, math and diagrams" {
    try @import("integration.zig").rendererOutput(buildBook);
}

test "source-backed excerpts copy whole files in chapter and print views" {
    try @import("integration.zig").sourceCopies(buildBook);
}

test "successful publication removes stale unlisted pages" {
    try @import("integration.zig").stalePages(buildBook);
}

test "publication preserves an unrecognized output directory" {
    try @import("integration.zig").foreignOutput(buildBook);
}
