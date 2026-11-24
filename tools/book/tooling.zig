const std = @import("std");
const process = @import("process");
const core = @import("core.zig");

const Runner = struct {
    init: std.process.Init,
    root: std.Io.Dir,
    arena: std.mem.Allocator,
    report: []const u8,

    fn execute(self: Runner, argv: []const []const u8, expected: u8) ![]const u8 {
        const result = try process.run(self.init.gpa, self.init.io, .{
            .spawn = .{ .argv = argv, .cwd = .{ .dir = self.root }, .search_path = true },
            .timeout_ms = 60_000,
            .stdout_limit = 64 * 1024 * 1024,
            .stderr_limit = 1024 * 1024,
        });
        defer result.deinit(self.init.gpa);
        if (result.outcome != .completed or result.term != .exited or result.term.exited != expected) {
            core.reportError("{s}: {s}, {f}\n{s}{s}", .{ argv[0], @tagName(result.outcome), result.term, result.stderr, result.stdout });
            return error.ToolCheckFailed;
        }
        return self.arena.dupe(u8, result.stdout);
    }

    fn save(self: Runner, name: []const u8, content: []const u8) ![]const u8 {
        const destination = try self.path(name);
        try self.root.writeFile(self.init.io, .{ .sub_path = destination, .data = content });
        return destination;
    }

    fn path(self: Runner, name: []const u8) ![]const u8 {
        return std.fmt.allocPrint(self.arena, "{s}/{s}", .{ self.report, name });
    }

    fn tool(self: Runner, key: []const u8, project: []const u8, binary: []const u8) ![]const u8 {
        const home = self.init.environ_map.get("HOME") orelse return error.HomeNotSet;
        const base = self.init.environ_map.get("BOOK_TOOLS_ROOT") orelse try std.fmt.allocPrint(self.arena, "{s}/prog", .{home});
        const path_value = self.init.environ_map.get(key) orelse try std.fmt.allocPrint(self.arena, "{s}/{s}/zig-out/bin/{s}", .{ base, project, binary });
        self.root.access(self.init.io, path_value, .{}) catch |err| {
            core.reportError("tool not found: {s}; build {s} or set {s}", .{ path_value, project, key });
            return err;
        };
        return path_value;
    }
};

pub fn run(init: std.process.Init, command: []const u8, root_path: []const u8, args: []const [:0]const u8) !void {
    if (args.len > 1) return error.TooManyArguments;
    const a = init.arena.allocator();
    const root = try std.Io.Dir.cwd().openDir(init.io, root_path, .{});
    defer root.close(init.io);
    var nonce: u64 = undefined;
    init.io.random(std.mem.asBytes(&nonce));
    const report = try std.fmt.allocPrint(a, ".zig-cache/{s}-{x}", .{ command, nonce });
    try root.createDirPath(init.io, report);
    const runner: Runner = .{ .init = init, .root = root, .arena = a, .report = try root.realPathFileAlloc(init.io, report, a) };
    const jqz = try runner.tool("JQZ_EXE", "zig-json-query", "jqz");
    if (std.mem.eql(u8, command, "check-tools")) {
        const zigrep = try runner.tool("ZIGREP_EXE", "zigrep", "zigrep");
        const audit = try runner.tool("ZIG_FILE_AUDIT_EXE", "zig-file-audit", "zig-file-audit");
        const config = try core.Config.parse(a, try root.readFileAlloc(init.io, "book.toml", a, .limited(1024 * 1024)));
        const output = if (args.len > 0) args[0] else config.output;
        _ = try runner.execute(&.{ zigrep, "--no-config", "--no-ignore", "--hidden", "-l", "-F", "--glob", "*.html", "{{#include ", output }, 1);
        const info = try std.fmt.allocPrint(a, "{s}/build-info.json", .{output});
        if (config.search) {
            const index = try std.fmt.allocPrint(a, "{s}/search-index.json", .{output});
            const query = "length(.[0].pages) == .[1].page_count and all(.[0].pages, length(.title) > 0 and length(.text) > 0) and length(unique(map(.[0].pages, .url))) == .[1].page_count";
            _ = try runner.save("search.json", try runner.execute(&.{ jqz, "-se", query, index, info }, 0));
        }
        const summary = try runner.execute(&.{ jqz, "{generator, zig_version, page_count, navigation_count}", info }, 0);
        try std.Io.File.stdout().writeStreamingAll(init.io, summary);
        const files = try runner.save("files.json", try runner.execute(&.{ audit, "scan", output, "--hash" }, 0));
        _ = try runner.save("verified.json", try runner.execute(&.{ audit, "verify", files }, 0));
    } else {
        try browser(runner, jqz, if (args.len > 0) args[0] else "http://127.0.0.1:3000");
    }
    try std.Io.File.stdout().writeStreamingAll(init.io, try std.fmt.allocPrint(a, "{s} passed. Reports: {s}\n", .{ command, runner.report }));
}

fn browser(runner: Runner, jqz: []const u8, origin: []const u8) !void {
    const cdp = try runner.tool("ZIG_CDP_EXE", "zig-cdp", "zig-cdp");
    const session = try runner.path("session");
    const owner_path = try runner.path("owner.jsonl");
    const owner_file = try runner.root.createFile(runner.init.io, owner_path, .{});
    defer owner_file.close(runner.init.io);
    var owner = try process.Child.spawn(runner.init.gpa, runner.init.io, .{
        .argv = &.{ cdp, "--session", session, "serve", "--allow", origin },
        .cwd = .{ .dir = runner.root },
        .stdout = .{ .file = owner_file },
        .stderr = .{ .file = owner_file },
    });
    defer owner.deinit();
    defer {
        _ = runner.execute(&.{ cdp, "--session", session, "close" }, 0) catch {};
        _ = owner.wait(5000) catch {};
    }
    var ready = false;
    for (0..100) |_| {
        const log = try runner.root.readFileAlloc(runner.init.io, owner_path, runner.init.gpa, .limited(1024 * 1024));
        defer runner.init.gpa.free(log);
        if (std.mem.indexOf(u8, log, "\"ready\":true") != null) {
            ready = true;
            break;
        }
        if (try owner.poll() != null) return error.BrowserOwnerExited;
        try runner.init.io.sleep(.fromMilliseconds(100), .awake);
    }
    if (!ready) return error.BrowserNotReady;
    const home = try std.fmt.allocPrint(runner.arena, "{s}/", .{origin});
    const opened = try runner.save("open.json", try runner.execute(&.{ cdp, "--session", session, "open", home }, 0));
    const desktop = try runner.path("desktop.json");
    _ = try runner.execute(&.{ cdp, "--session", session, "sequence", "--file", "tools/browser/desktop.json", "--emulate-viewport", "1280x720", "--timeout", "30000", "--out", desktop }, 0);
    _ = try runner.execute(&.{ cdp, "--session", session, "screenshot", try runner.path("desktop.png"), "--emulate-viewport", "1280x720" }, 0);
    const dark = try runner.path("dark.json");
    _ = try runner.execute(&.{ cdp, "--session", session, "sequence", "--file", "tools/browser/dark.json", "--out", dark }, 0);
    _ = try runner.execute(&.{ cdp, "--session", session, "screenshot", try runner.path("dark.png") }, 0);
    _ = try runner.execute(&.{ cdp, "--session", session, "select", "#theme-select", "light" }, 0);
    _ = try runner.execute(&.{ cdp, "--session", session, "open", home }, 0);
    const mobile = try runner.path("mobile.json");
    _ = try runner.execute(&.{ cdp, "--session", session, "sequence", "--file", "tools/browser/mobile.json", "--emulate-viewport", "390x844", "--timeout", "30000", "--out", mobile }, 0);
    _ = try runner.execute(&.{ cdp, "--session", session, "screenshot", try runner.path("mobile.png"), "--emulate-viewport", "390x844" }, 0);
    const printed = try runner.path("print.json");
    _ = try runner.execute(&.{ cdp, "--session", session, "sequence", "--file", "tools/browser/print.json", "--timeout", "30000", "--out", printed }, 0);
    _ = try runner.save("verified.json", try runner.execute(&.{ jqz, "-se", "all(., .ok)", opened, desktop, dark, mobile, printed }, 0));
}
