# Variables, Constants, and Type Inference

## Problem

You need to store and manipulate data in your Zig programs. How do you declare values? What's the difference between `const` and `var`? When do you need to specify types explicitly?

## Solution

Zig has two keywords for declaring values:

- `const` - For values that never change (immutable)
- `var` - For values that can change (mutable)

Use `const` by default and switch to `var` when you need to assign a new value. In these tests, `expectEqual` compares an expected value with the actual one. `@as(i32, 42)` gives the literal `42` the type `i32`.

**This listing is an excerpt.** Choose **Copy full source** to include the imports and the rest of the tests. The line `const testing = std.testing;` in the copied file explains the short name `testing` used below.

```zig
{{#include ../../code/00-bootcamp/recipe_0_4.zig:const_vs_var}}
```

## Discussion

Why prefer `const`?
- **Clarity**: When you see `const`, you know the value won't change
- **Safety**: The compiler prevents accidental modification
- **Optimization**: The compiler can make better decisions
- **Correctness**: Most values in programs don't actually need to change

### Const Pointers vs Const Values

A pointer holds the address of another value. Read `const ptr: *i32 = &value` from right to left. `&value` takes the address of `value`, `*i32` is a pointer through which you can change an `i32`, and `const ptr` keeps that address fixed. Writing `ptr.* = 43` changes the integer at that address. The second pointer has type `*const i32`, which gives read-only access to the integer through it.

```zig
{{#include ../../code/00-bootcamp/recipe_0_4.zig:const_pointers}}
```

### Type Inference

Zig can infer a type from an initializer. In `[0]i32`, the brackets give the array length and `i32` gives the element type. In `[_]i32{}`, the underscore asks Zig to count the elements. The growable counterpart, `std.ArrayList(i32).empty`, starts with zero elements. The tests use `@as(usize, 0)` to give the expected length the same type as `.len`.

```zig
{{#include ../../code/00-bootcamp/recipe_0_4.zig:type_inference}}
```

In the final test, Zig widens an `i32` to `i64` for the addition because every `i32` fits in an `i64`.

### Type Casting and Conversion

When converting to a narrower integer type, use `@intCast`. Zig takes the destination type from the declaration.

```zig
{{#include ../../code/00-bootcamp/recipe_0_4.zig:type_casting}}
```

### Undefined and Uninitialized Values

You can delay initialization using `undefined`:

```zig
test "undefined and uninitialized values" {
    // You can declare without initializing using undefined
    var x: i32 = undefined;

    // But reading it before assignment is undefined behavior
    // try testing.expectEqual(0, x);  // DON'T DO THIS

    // Initialize before using
    x = 42;
    try testing.expectEqual(@as(i32, 42), x);
}
```

`undefined` is useful for:
- Arrays that will be filled later
- Temporary buffers
- Performance-critical code (skips initialization)

But be careful - reading `undefined` values is undefined behavior (might be any value, might crash).

### Multiple Declarations

Zig supports destructuring for multiple declarations:

```zig
test "multiple declarations" {
    // You can declare multiple values in one line with destructuring
    const a, const b, const c = .{ 1, 2, 3 };

    try testing.expectEqual(@as(i32, 1), a);
    try testing.expectEqual(@as(i32, 2), b);
    try testing.expectEqual(@as(i32, 3), c);
}
```

### Scope

Variables are scoped to their block:

```zig
test "scope and local declarations" {
    const x = 42;
    try testing.expectEqual(@as(i32, 42), x);

    {
        // Inner scope has its own declarations
        const y = 99;
        try testing.expectEqual(@as(i32, 99), y);
        // x from outer scope is also accessible here
        try testing.expectEqual(@as(i32, 42), x);
    }

    // y is not accessible here (out of scope)
    // Original x is still accessible
    try testing.expectEqual(@as(i32, 42), x);
}
```

### Common Beginner Mistakes

**Using var when const would work:**
```zig
var x = 42; // Unnecessary var
const y = 42; // Better - communicates intent
```

**Expecting an empty array to grow:** The underscore in `[_]i32{}` lets Zig count the elements when it compiles the file. The resulting `[0]i32` always has length zero.

**Narrowing an integer:** An `i64` can exceed the range of an `i32`. Use `@intCast` when you know the value fits.

```zig
fn narrow(x: i64) i32 {
    return @intCast(x);
}
```

**Reading undefined values:**
```zig
var x: i32 = undefined;
const y = x; // Undefined behavior!
```

## See Also

- [Recipe 0.5: Primitive Data and Basic Arrays](05-primitives-arrays.md) - Working with different data types
- [Recipe 0.9: Understanding Pointers and References](09-pointers.md) - More on `*const` vs `*`
- [Recipe 0.12: Understanding Allocators](12-allocators.md) - const vs var in real programs

Full compilable example: [`code/00-bootcamp/recipe_0_4.zig`](../../code/00-bootcamp/recipe_0_4.zig)
