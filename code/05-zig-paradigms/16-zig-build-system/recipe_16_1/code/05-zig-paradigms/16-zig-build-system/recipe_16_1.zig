const std = @import("std");
const testing = std.testing;

// ANCHOR: build_concepts
pub const BuildMode = enum {
    debug,
    safe,
    fast,
    small,
};

test "build modes exist" {
    const mode: BuildMode = .debug;
    try testing.expect(mode == .debug);
}
// ANCHOR_END: build_concepts
