# Arrays, ArrayLists, and Slices

Choose an array when the length belongs in the type, a slice when a function needs a view of existing elements, and an `ArrayList` when a collection needs to grow.

| Type | What the value describes | Example |
|------|--------------------------|---------|
| `[N]T` | Exactly `N` elements stored together | A 64-byte buffer |
| `[]T` | A pointer and a length | The used portion of a buffer |
| `std.ArrayList(T)` | A slice of items and space reserved for growth | Lines collected while reading a file |

## Two buffers, one function

Both calls to `fill` below pass a mutable slice. The first borrows storage from a local array. The second borrows storage the test obtained from an allocator.

```zig
{{#include ../../code/00-bootcamp/recipe_0_6.zig:slice_ownership}}
```

The local array's lifetime ends when the test returns. The call to `alloc` gives the test ownership of a separate allocation, so the test frees it using the same allocator. Inside `fill`, both slices have the same type. The function may write through either slice for the duration of the call.

An array can be a local variable, a global, or a field of an allocated object. Its location follows the value that contains it. Its length is always part of its type.

## Grow a collection

Start the list with `.empty`. The first `append` asks the supplied allocator for storage. Put `defer list.deinit(testing.allocator)` next to the declaration so the same allocator releases that storage when the test ends.

```zig
{{#include ../../code/00-bootcamp/recipe_0_6.zig:list_example}}
```

`append` can allocate a larger backing buffer and move existing elements. Take a fresh `list.items` slice after an operation that can grow the list. For read-only parameters use `[]const T` to express that the function will read the elements.

See [Pointers and references](09-pointers.md) and [Understanding allocators](12-allocators.md).
