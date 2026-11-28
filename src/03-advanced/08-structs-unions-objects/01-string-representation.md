# Recipe 8.1: String Representation

## Problem

You want a readable representation of a struct or tagged union without allocating an intermediate string every time it is printed.

## Solution

Implement a `format` method that writes to a writer, and use `{f}` to select it in Zig 0.17:

```zig
{{#include ../../../code/03-advanced/08-structs-unions-objects/recipe_8_1.zig:basic_format}}
```

```zig
var buffer: [100]u8 = undefined;
const point = Point{ .x = 3, .y = 4 };
const text = try std.fmt.bufPrint(&buffer, "{f}", .{point});
try std.testing.expectEqualStrings("Point(3.00, 4.00)", text);
```

The result borrows `buffer`. `std.fmt.allocPrint` instead returns allocator-owned text that the caller must free.

## Discussion

### The Formatting Contract

A concrete signature is `pub fn format(self: T, writer: *std.Io.Writer) std.Io.Writer.Error!void`. The recipe uses `writer: anytype` with an inferred error set, which also accepts the writer supplied by `{f}`.

Write directly with `writer.print` and `writer.writeAll`, and propagate failures with `try`. A custom formatter receives the value and writer; it does not receive the old format-string and formatting-options arguments.

Use `{any}` for the standard debug representation of a struct. Use `{f}` to request its custom formatter. Plain `{}` does not select a custom formatter.

### More Than One Representation

Use an explicit method or a formatting wrapper to select another representation:

```zig
{{#include ../../../code/03-advanced/08-structs-unions-objects/recipe_8_1.zig:multiple_formats}}
```

```zig
var output = std.Io.Writer.Allocating.init(allocator);
defer output.deinit();
try user.formatDebug(&output.writer);
const debug_text = output.written();
```

`debug_text` borrows the allocating writer's storage. To transfer ownership, call `try output.toOwnedSlice()` and later free the returned allocation.

For options such as compact/pretty output or precision, give the value an explicit method or return a wrapper that stores the option. [Recipe 8.2](02-customizing-formatting.md) demonstrates this pattern. Do not invent custom format specifiers and expect them to be passed into `format`.

### Tagged Unions

Switch on the active tag and format that payload:

```zig
{{#include ../../../code/03-advanced/08-structs-unions-objects/recipe_8_1.zig:union_formatting}}
```

### Testing

Use a fixed writer or `std.fmt.bufPrint` and compare the exact initialized output. The companion source tests structs, nested values, unions, optional fields, alternate formatting methods, and precision.

When writing to a buffered file writer, flush after the formatted output. Formatting success means the bytes were accepted by the writer; they may still be in its buffer.

## See Also

- [Recipe 8.2: Customizing String Formatting](02-customizing-formatting.md)
- [Recipe 5.2: Printing to a File](../../02-core/05-files-io/02-printing-to-file.md)

Full compilable example: [`code/03-advanced/08-structs-unions-objects/recipe_8_1.zig`](../../../code/03-advanced/08-structs-unions-objects/recipe_8_1.zig)
