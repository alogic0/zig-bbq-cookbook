# Manually Consuming an Iterator

## Problem

You want to read values one at a time and know when you have reached the end.

## Solution

An iterator remembers where to resume. In this recipe, `SliceIterator(i32).init(&items)` starts at the first element of a slice. Declare the iterator with `var` because calling `next()` changes its position. Each call returns a `?i32`, either the next number or `null` when the slice is exhausted.

Use `while (iter.next()) |item|` to consume the sequence. On a successful call, the name between the bars holds the unwrapped integer for that pass. Trace the four calls in this test. They return `10`, `20`, `30`, and finally `null`, leaving the sum at `60`.

```zig
{{#include ../../../code/02-core/04-iterators-generators/recipe_4_1.zig:consume_slice}}
```

## How the iterator advances

The iterator stores the slice and an index initially set to zero. Its `next` method checks the end before reading, then advances the index for the next call. Here `T` stands for the element type and `*Self` gives the method a pointer to the iterator it updates.

```zig
{{#include ../../../code/02-core/04-iterators-generators/recipe_4_1.zig:slice_next}}
```

You can also call `next()` just once. If you consume `10` that way and then start the loop on the same iterator, the loop starts at `20`. An empty slice returns `null` on the first call, so the body runs zero times.

Choose **Copy full source** for the iterator definition and tests. Save it as [`recipe_4_1.zig`](../../../code/02-core/04-iterators-generators/recipe_4_1.zig) and run `zig test recipe_4_1.zig`.
