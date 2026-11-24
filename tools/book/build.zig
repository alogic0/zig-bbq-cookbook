const std = @import("std");

pub fn build(b: *std.Build) !void {
    const target = b.graph.host;
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .safe });
    const syntax = b.dependency("native_syntax", .{ .target = target, .optimize = optimize });
    const renderer = b.createModule(.{
        .root_source_file = b.path("vendor/viewer/renderer.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "markdown", .module = b.dependency("markdown_parser", .{ .target = target, .optimize = optimize }).module("markdown") },
            .{ .name = "math_typesetter", .module = b.dependency("math_typesetter", .{ .target = target, .optimize = optimize }).module("math_typesetter") },
            .{ .name = "mermaid_viewer", .module = b.dependency("mermaid_viewer", .{ .target = target, .optimize = optimize }).module("mermaid_viewer") },
            .{ .name = "regex", .module = b.dependency("regex", .{ .target = target, .optimize = optimize }).module("regex") },
            .{ .name = "native_syntax", .module = syntax.module("native_syntax") },
            .{ .name = "native_syntax_registry", .module = syntax.module("native_syntax_registry") },
        },
    });
    const module = b.createModule(.{
        .root_source_file = b.path("main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "renderer", .module = renderer },
            .{ .name = "process", .module = b.dependency("process", .{ .target = target, .optimize = optimize }).module("process") },
            .{ .name = "html-tokenizer", .module = b.dependency("html_tokenizer", .{
                .target = target,
                .optimize = optimize,
            }).module("html-tokenizer") },
        },
    });
    const exe = b.addExecutable(.{ .name = "zig-bbq-book", .root_module = module });
    b.installArtifact(exe);
    const run = b.addRunArtifact(exe);
    run.has_side_effects = true;
    run.addArg("book");
    run.addArg(b.option([]const u8, "book-root", "Cookbook repository directory") orelse "../..");
    const book = b.step("book", "Build the cookbook as a static site");
    book.dependOn(&run.step);
    book.dependOn(b.getInstallStep());
    const tests = b.addTest(.{ .root_module = module });
    const run_tests = b.addRunArtifact(tests);
    const repo = b.graph.cwdRelativePath(try b.root.joinString(b.allocator, "../.."));
    run_tests.setCwd(repo);
    run_tests.setEnvironmentVariable("BOOK_TEST_ZIG", b.graph.zig_exe);
    run_tests.addFileInput(repo.path(b, "src/00-bootcamp/03-hello-world.md"));
    run_tests.addFileInput(repo.path(b, "code/00-bootcamp/recipe_0_3.zig"));
    b.step("test", "Test the book builder").dependOn(&run_tests.step);
}
