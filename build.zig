const std = @import("std");

pub fn build(b: *std.Build) !void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const filter = b.option([]const u8, "recipe", "Only check recipes whose path contains this text");
    const with_icu = b.option(bool, "icu", "Include the ICU normalization recipe (requires ICU development files)") orelse true;
    const test_step = b.step("test", "Compile all examples and run every recipe's tests");
    const check_step = b.step("check-recipes", "Compile every recipe's tests and executable entry point");
    const io = b.graph.io;
    b.dependOnDirectoryContents(b.path("code"));
    const code = try b.root.openDir(io, "code", .{ .iterate = true });
    defer code.close(io);
    var walker = try code.walk(b.allocator);
    defer walker.deinit();
    var paths: std.ArrayList([]const u8) = .empty;
    while (try walker.next(io)) |entry| {
        if (entry.kind == .directory) {
            b.dependOnDirectoryContents(b.path(b.fmt("code/{s}", .{entry.path})));
            // These are support modules or standalone build projects, not recipe roots.
            if (std.mem.startsWith(u8, entry.basename, "recipe_")) walker.leave(io);
            continue;
        }
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.path, ".zig")) continue;
        if (filter) |needle| if (std.mem.indexOf(u8, entry.path, needle) == null) continue;
        if (!with_icu and std.mem.endsWith(u8, entry.path, "/recipe_2_14.zig")) continue;
        try paths.append(b.allocator, try b.allocator.dupe(u8, entry.path));
    }
    std.mem.sort([]const u8, paths.items, {}, struct {
        fn less(_: void, a: []const u8, c: []const u8) bool {
            return std.mem.lessThan(u8, a, c);
        }
    }.less);
    if (paths.items.len == 0) return error.NoRecipesMatched;
    var previous_run: ?*std.Build.Step = null;
    for (paths.items) |path| {
        b.dependOnFileContents(b.path(b.fmt("code/{s}", .{path})));
        const source = try code.readFileAlloc(io, path, b.allocator, .limited(4 * 1024 * 1024));
        const module = b.createModule(.{
            .root_source_file = b.path(b.fmt("code/{s}", .{path})),
            .target = target,
            .optimize = optimize,
            .link_libc = std.mem.indexOf(u8, source, "@import(\"c\")") != null or
                std.mem.indexOf(u8, source, "std.c.") != null or
                std.mem.indexOf(u8, path, "15-c-interoperability/") != null,
        });
        const header: ?[]const u8 = if (std.mem.endsWith(u8, path, "/recipe_2_14.zig"))
            "#include <unicode/utypes.h>\n#include <unicode/unorm2.h>\n#include <unicode/ustring.h>\n"
        else if (std.mem.endsWith(u8, path, "/recipe_6_6.zig"))
            "#include <sqlite3.h>\n"
        else if (std.mem.endsWith(u8, path, "/recipe_5_18.zig"))
            "#define _DEFAULT_SOURCE 1\n#include <termios.h>\n"
        else if (std.mem.indexOf(u8, path, "15-c-interoperability/") != null)
            "#define _GNU_SOURCE 1\n#include <stdio.h>\n#include <stdlib.h>\n#include <string.h>\n#include <math.h>\n#include <time.h>\n#include <stdarg.h>\n#ifdef _WIN32\n#include <windows.h>\n#else\n#include <unistd.h>\n#endif\n"
        else
            null;
        if (header) |text| {
            const headers = b.addWriteFiles();
            const translated = b.addTranslateC(.{
                .root_source_file = headers.add("recipe.h", text),
                .target = target,
                .optimize = optimize,
            });
            if (std.mem.endsWith(u8, path, "/recipe_2_14.zig")) translated.linkSystemLibrary("icuuc", .{});
            if (std.mem.endsWith(u8, path, "/recipe_6_6.zig")) translated.linkSystemLibrary("sqlite3", .{});
            module.addImport("c", translated.createModule());
        }
        if (std.mem.endsWith(u8, path, "/recipe_2_14.zig")) {
            module.linkSystemLibrary("icuuc", .{});
            module.linkSystemLibrary("icui18n", .{});
        }
        if (std.mem.endsWith(u8, path, "/recipe_6_6.zig")) module.linkSystemLibrary("sqlite3", .{});
        const name = std.Io.Dir.path.stem(path);
        const test_module = b.createModule(.{
            .root_source_file = b.path("tools/recipe_tests.zig"),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("recipe", module);
        const api_check = b.addTest(.{ .name = b.fmt("api-{s}", .{name}), .root_module = test_module });
        check_step.dependOn(&api_check.step);
        test_step.dependOn(&api_check.step);
        const tests = b.addTest(.{ .name = b.fmt("test-{s}", .{name}), .root_module = module });
        check_step.dependOn(&tests.step);
        const run = b.addRunArtifact(tests);
        // Exercise runtime behavior on every invocation, including file and socket fixtures.
        run.has_side_effects = true;
        // A few recipes deliberately use fixed fixture names in the working directory.
        if (previous_run) |previous| run.step.dependOn(previous);
        previous_run = &run.step;
        test_step.dependOn(&run.step);
        if (std.mem.startsWith(u8, source, "pub fn main(") or std.mem.indexOf(u8, source, "\npub fn main(") != null) {
            const exe = b.addExecutable(.{ .name = name, .root_module = module });
            check_step.dependOn(&exe.step);
            test_step.dependOn(&exe.step);
        }
    }
    const projects_step = b.step("check-projects", "Build the seven standalone build-system projects");
    var previous_project: ?*std.Build.Step = null;
    for (1..8) |number| {
        const project = b.addSystemCommand(&.{ b.graph.zig_exe, "build", "--build-file", b.fmt("code/05-zig-paradigms/16-zig-build-system/recipe_16_{d}/build.zig", .{number}), "-j2", "install" });
        if (number == 4) project.addArgs(&.{ "check", "codegen", "test" });
        if (number == 7) project.addArgs(&.{ "check", "test", "test-fast", "bench" });
        if (previous_project) |previous| project.step.dependOn(previous);
        previous_project = &project.step;
        projects_step.dependOn(&project.step);
    }
    const cross = b.addSystemCommand(&.{ b.graph.zig_exe, "build", "--build-file", "code/05-zig-paradigms/16-zig-build-system/recipe_16_5/build.zig", "-j2", "all-targets" });
    b.step("check-cross", "Cross-compile the build-system example for Linux, macOS and Windows").dependOn(&cross.step);
    const wasm_step = b.step("check-wasm", "Compile the six freestanding WebAssembly modules");
    for (1..7) |number| {
        const wasm = b.addExecutable(.{
            .name = b.fmt("recipe_19_{d}", .{number}),
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("code/05-zig-paradigms/19-webassembly-freestanding/recipe_19_{d}.zig", .{number})),
                .target = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding }),
                .optimize = optimize,
            }),
        });
        wasm.entry = .disabled;
        wasm.rdynamic = true;
        wasm_step.dependOn(&wasm.step);
    }
    if (filter == null) {
        test_step.dependOn(projects_step);
        test_step.dependOn(wasm_step);
        check_step.dependOn(projects_step);
        check_step.dependOn(wasm_step);
    }
    const book = b.addSystemCommand(&.{ "./build.sh", "book" });
    b.step("book", "Build the book with the native Zig Markdown renderer").dependOn(&book.step);
}
