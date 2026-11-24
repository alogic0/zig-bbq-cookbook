const std = @import("std");
const core = @import("core.zig");
const check = @import("check.zig");
const Allocator = std.mem.Allocator;
const Builder = *const fn (Allocator, std.Io, std.Io.Dir) anyerror!void;

const State = struct {
    allocator: Allocator,
    io: std.Io,
    root: std.Io.Dir,
    build: Builder,
    output: []u8,
    stamp: u64,
    version: u64 = 1,
    mutex: std.Io.Mutex = .init,
};

fn readConfig(a: Allocator, io: std.Io, root: std.Io.Dir) !core.Config {
    return core.Config.parse(a, try root.readFileAlloc(io, "book.toml", a, .limited(1024 * 1024)));
}

fn hashFile(io: std.Io, dir: std.Io.Dir, path: []const u8) !u64 {
    const stat = try dir.statFile(io, path, .{});
    var hash = std.hash.Wyhash.init(0);
    hash.update(path);
    var buffer: [128]u8 = undefined;
    hash.update(try std.fmt.bufPrint(&buffer, "{d}:{d}:{d}", .{ stat.size, stat.mtime.toNanoseconds(), stat.ctime.toNanoseconds() }));
    return hash.final();
}

fn snapshot(gpa: Allocator, io: std.Io, root: std.Io.Dir) !u64 {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const config = try readConfig(a, io, root);
    var stamp = try hashFile(io, root, "book.toml");
    for ([_][]const u8{ config.src, "code", "theme", "assets" }) |path| {
        const dir = try root.openDir(io, path, .{ .iterate = true });
        defer dir.close(io);
        var walker = try dir.walk(a);
        defer walker.deinit();
        while (try walker.next(io)) |entry| {
            if (entry.kind == .directory) {
                const name = std.Io.Dir.path.basename(entry.path);
                if (std.mem.eql(u8, name, ".zig-cache") or std.mem.eql(u8, name, "zig-out") or std.mem.eql(u8, name, "zig-pkg")) walker.leave(io);
            } else if (entry.kind == .file) {
                stamp +%= try hashFile(io, dir, entry.path);
            }
        }
    }
    return stamp;
}

fn watch(state: *State) void {
    while (true) {
        state.io.sleep(.fromMilliseconds(1000), .awake) catch return;
        const stamp = snapshot(state.allocator, state.io, state.root) catch continue;
        if (stamp == state.stamp) continue;
        state.stamp = stamp;
        state.mutex.lock(state.io) catch return;
        defer state.mutex.unlock(state.io);
        state.build(state.allocator, state.io, state.root) catch |err| {
            std.log.warn("rebuild failed ({s}); keeping the previous book", .{@errorName(err)});
            continue;
        };
        var arena: std.heap.ArenaAllocator = .init(state.allocator);
        defer arena.deinit();
        const config = readConfig(arena.allocator(), state.io, state.root) catch continue;
        const output = state.allocator.dupe(u8, config.output) catch continue;
        state.allocator.free(state.output);
        state.output = output;
        state.version += 1;
    }
}

pub fn requestPath(a: Allocator, target: []const u8) ![]const u8 {
    if (target.len == 0 or target[0] != '/') return error.InvalidRequestPath;
    const end = std.mem.indexOfAny(u8, target, "?#") orelse target.len;
    const decoded = try check.decode(a, target[1..end]);
    defer a.free(decoded);
    if (decoded.len == 0) return a.dupe(u8, "index.html");
    const path = if (std.mem.endsWith(u8, decoded, "/"))
        try std.fmt.allocPrint(a, "{s}index.html", .{decoded})
    else
        try a.dupe(u8, decoded);
    errdefer a.free(path);
    if (!core.validRelativePath(path)) return error.InvalidRequestPath;
    for (path) |c| if (c < 32 or c == 127) return error.InvalidRequestPath;
    return path;
}

fn mime(path: []const u8) []const u8 {
    const extension = std.Io.Dir.path.extension(path);
    const types = .{
        .{ ".html", "text/html; charset=utf-8" },     .{ ".css", "text/css; charset=utf-8" },
        .{ ".js", "text/javascript; charset=utf-8" }, .{ ".json", "application/json" },
        .{ ".png", "image/png" },                     .{ ".jpg", "image/jpeg" },
        .{ ".svg", "image/svg+xml" },                 .{ ".woff2", "font/woff2" },
        .{ ".woff", "font/woff" },
    };
    inline for (types) |entry| if (std.mem.eql(u8, extension, entry[0])) return entry[1];
    return "text/plain; charset=utf-8";
}

fn respond(request: *std.http.Server.Request, status: std.http.Status, content_type: []const u8, body: []const u8) void {
    request.respond(body, .{
        .status = status,
        .keep_alive = false,
        .extra_headers = &.{
            .{ .name = "content-type", .value = content_type },
            .{ .name = "cache-control", .value = "no-store" },
        },
    }) catch {};
}

fn connection(state: *State, stream: std.Io.net.Stream) void {
    defer stream.close(state.io);
    var arena: std.heap.ArenaAllocator = .init(state.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var read_buffer: [16 * 1024]u8 = undefined;
    var write_buffer: [16 * 1024]u8 = undefined;
    var reader = stream.reader(state.io, &read_buffer);
    var writer = stream.writer(state.io, &write_buffer);
    var server = std.http.Server.init(&reader.interface, &writer.interface);
    var request = server.receiveHead() catch return;
    if (request.head.method != .GET and request.head.method != .HEAD) return respond(&request, .method_not_allowed, "text/plain", "Use GET or HEAD.");
    state.mutex.lock(state.io) catch return;
    var locked = true;
    defer if (locked) state.mutex.unlock(state.io);
    if (std.mem.eql(u8, request.head.target, "/__book_version")) {
        const version = std.fmt.allocPrint(a, "{d}", .{state.version}) catch return;
        return respond(&request, .ok, "text/plain", version);
    }
    const path = requestPath(a, request.head.target) catch return respond(&request, .bad_request, "text/plain", "Invalid path.");
    const output = state.root.openDir(state.io, state.output, .{}) catch return respond(&request, .service_unavailable, "text/plain", "Book unavailable.");
    defer output.close(state.io);
    var content = output.readFileAlloc(state.io, path, a, .limited(64 * 1024 * 1024)) catch return respond(&request, .not_found, "text/plain", "Page not found.");
    const version = state.version;
    state.mutex.unlock(state.io);
    locked = false;
    if (std.mem.endsWith(u8, path, ".html")) {
        const script = std.fmt.allocPrint(
            a,
            "<script>const bookVersion={d};{s}</script></body>",
            .{ version, "setInterval(async()=>{try{const r=await fetch('/__book_version',{cache:'no-store'});if(await r.text()!==String(bookVersion))location.reload();}catch{}},1000);" },
        ) catch return;
        content = std.mem.replaceOwned(u8, a, content, "</body>", script) catch return;
    }
    respond(&request, .ok, mime(path), content);
}

pub fn run(gpa: Allocator, io: std.Io, root: std.Io.Dir, args: []const [:0]const u8, build: Builder) !void {
    var port: u16 = 3000;
    var host: []const u8 = "127.0.0.1";
    var i: usize = 0;
    while (i < args.len) : (i += 2) {
        if (i + 1 >= args.len) return error.MissingOptionValue;
        if (std.mem.eql(u8, args[i], "--port")) {
            port = try std.fmt.parseInt(u16, args[i + 1], 10);
        } else if (std.mem.eql(u8, args[i], "--host")) {
            host = args[i + 1];
        } else return error.UnknownOption;
    }
    const stamp = try snapshot(gpa, io, root);
    try build(gpa, io, root);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const config = try readConfig(arena.allocator(), io, root);
    var state: State = .{
        .allocator = gpa,
        .io = io,
        .root = root,
        .build = build,
        .output = try gpa.dupe(u8, config.output),
        .stamp = stamp,
    };
    defer gpa.free(state.output);
    const address = try std.Io.net.IpAddress.parse(host, port);
    var listener = try address.listen(io, .{ .reuse_address = true });
    defer listener.deinit(io);
    var tasks: std.Io.Group = .init;
    defer tasks.cancel(io);
    try tasks.concurrent(io, watch, .{&state});
    const message = try std.fmt.allocPrint(arena.allocator(), "Book: http://{s}:{d}/ (watching sources)\n", .{ host, listener.socket.address.getPort() });
    try std.Io.File.stdout().writeStreamingAll(io, message);
    while (true) {
        const stream = try listener.accept(io);
        tasks.concurrent(io, connection, .{ &state, stream }) catch |err| {
            stream.close(io);
            return err;
        };
    }
}

test "preview paths decode filenames and reject traversal" {
    const a = std.testing.allocator;
    const home = try requestPath(a, "/?query=x");
    defer a.free(home);
    try std.testing.expectEqualStrings("index.html", home);
    const file = try requestPath(a, "/chapter/a%20b.html");
    defer a.free(file);
    try std.testing.expectEqualStrings("chapter/a b.html", file);
    try std.testing.expectError(error.InvalidRequestPath, requestPath(a, "/%2e%2e/book.toml"));
    try std.testing.expectError(error.InvalidRequestPath, requestPath(a, "/a%00"));
}
