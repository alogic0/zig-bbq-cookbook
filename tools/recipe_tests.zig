const std = @import("std");
const recipe = @import("recipe");

// Taking function addresses forces analysis of non-generic API bodies without
// opening terminals, serial ports, browsers, or other interactive resources.
fn checkDeclarations(comptime T: type, comptime depth: usize) void {
    inline for (@typeInfo(T).@"struct".decl_names) |name| {
        if (@hasDecl(T, name)) {
            const value = @field(T, name);
            switch (@typeInfo(@TypeOf(value))) {
                .@"fn" => |function| {
                    if (!function.is_generic) std.mem.doNotOptimizeAway(&value);
                },
                .type => {
                    if (depth < 2 and @typeInfo(value) == .@"struct" and
                        std.mem.startsWith(u8, @typeName(value), @typeName(recipe)))
                        checkDeclarations(value, depth + 1);
                },
                else => {},
            }
        }
    }
}

test "non-generic public recipe APIs compile" {
    checkDeclarations(recipe, 0);
}
