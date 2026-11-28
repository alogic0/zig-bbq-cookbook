# Understanding Zig's Philosophy

## Problem

You've programmed in Python, JavaScript, Java, or C++ before. You're comfortable with those languages. So why learn Zig? What makes it different, and why should you care about those differences?

## Solution

Zig is built on four core principles that shape everything in the language:

1. **No hidden memory allocations** - You always know where memory comes from
2. **No hidden control flow** - No exceptions, no operator overloading
3. **Edge cases matter** - Out of memory, integer overflow, and null are explicit
4. **Compilation is code execution** - The compile-time/runtime boundary is fluid

Each example below is a complete Zig file. Save it under the name shown and run the command from that directory. If you still need Zig, follow [Installing Zig](02-installing-zig.md) and come back. Each command runs one test and ends with `All 1 tests passed.`

### Principle 1: No Hidden Memory Allocations

Who owns the three bytes in this example? The test asks an *allocator* for memory and takes responsibility for releasing it. `alloc(u8, 3)` returns a slice, a view of three unsigned 8-bit integers. Its `.len` field gives the number of elements. `defer` schedules the matching `free` for the end of the block, including an early return on error.

The first line uses `@import("std")` to load the standard library and `const` to give it a name. A `test` block is an entry point for `zig test`. Here it uses the library’s test allocator and `std.testing.expect`, which reports an error if its condition is false. At either call that can fail, `try` passes the error back to the test runner.

Save as [`allocation.zig`](../../code/00-bootcamp/allocation.zig) and run `zig test allocation.zig`.

```zig
{{#include ../../code/00-bootcamp/allocation.zig}}
```

### Principle 2: No Hidden Control Flow

What should happen when you ask for the byte before zero? The function declared with `fn` takes a parameter named `value` of type `u8`. Its return type, `!u8`, allows either a byte or an error. Follow the two calls in the test. The first uses `try` because it expects a value. The second passes the result directly to `expectError` so it can check which error came back.

Save as [`errors.zig`](../../code/00-bootcamp/errors.zig) and run `zig test errors.zig`.

```zig
{{#include ../../code/00-bootcamp/errors.zig}}
```

### Principle 3: Edge Cases Matter

An empty string has no first byte. The parameter type `[]const u8` lets the function read a slice of bytes of any length. The return type `?u8` is an *optional*. It holds a byte if one exists, or `null` if the slice is empty. The test uses `orelse 0` to supply a fallback when it needs a byte to compare with the character literal `'Z'`.

Save as [`optionals.zig`](../../code/00-bootcamp/optionals.zig) and run `zig test optionals.zig`.

```zig
{{#include ../../code/00-bootcamp/optionals.zig}}
```

### Principle 4: Compilation is Code Execution

The grid dimensions use `usize`, the unsigned integer type Zig uses for sizes and indices. An ordinary function multiplies them. Putting `comptime` before the call requires Zig to calculate the result during compilation. By the time the test runs, `cells` already holds six.

Save as [`comptime_area.zig`](../../code/00-bootcamp/comptime_area.zig) and run `zig test comptime_area.zig`.

```zig
{{#include ../../code/00-bootcamp/comptime_area.zig}}
```

## Discussion

### Why These Principles Matter

These principles might feel restrictive at first, especially if you're used to garbage-collected languages. But they exist for good reasons:

**No hidden allocations** means:
- Your performance is predictable
- No garbage collection pauses
- Memory bugs are local, not global

**No hidden control flow** means:
- You can read code top to bottom
- No invisible jumps from exceptions
- The cost of operations is visible

**Edge cases matter** means:
- Bugs are found at compile time or development
- Not at 3am in production
- Systems are more reliable

**Comptime** means:
- Zero-cost abstractions are real
- Generic programming without runtime overhead
- Type safety without sacrificing performance

### The Tradeoff

Yes, Zig requires more upfront thinking than Python or Go. You'll type more. You'll think harder about memory and errors.

But here's what you get:
- **No surprises**: What you see is what you get
- **Predictable performance**: No hidden costs
- **Catch bugs early**: Compile-time errors beat runtime crashes
- **Full control**: You decide how your program behaves

### Coming from Other Languages

**From Python/JavaScript/Go:**
- You'll miss garbage collection at first
- But you'll appreciate knowing exactly when allocations happen
- And you'll love that your programs start instantly (no GC setup)

**From C/C++:**
- You'll appreciate memory safety without a runtime
- And you'll love that undefined behavior is mostly eliminated
- But you'll need to unlearn some habits (explicit allocators, no malloc/free)

**From Rust:**
- You'll find Zig simpler (no borrow checker)
- But you'll need to be more careful (less compile-time safety)
- And you'll appreciate the simplicity of manual memory management

## See Also

- [Recipe 0.12: Understanding Allocators](12-allocators.md) - Deep dive into memory management
- [Recipe 0.11: Optionals, Errors, and Resource Cleanup](11-optionals-errors-cleanup.md) - More on error handling
- [Recipe 1.1: Idiomatic Zig](../01-foundation/01-idiomatic-zig.md) - Putting these principles into practice

For longer examples of the four principles, see [`code/00-bootcamp/recipe_0_1.zig`](../../code/00-bootcamp/recipe_0_1.zig) in the repository.
