# Chapter 4: Iterators and Generators

Learn Zig's iterator patterns and custom iteration.

## Topics

- [Manually consuming an iterator](01-consuming-an-iterator.md) with `while (iter.next()) |item|`
- Delegating iteration
- Creating custom iterator patterns
- Implementing the iterator protocol (`.next()` interface)
- Reverse iteration
- Generators with extra state (struct-based iterators)
- Taking slices and skipping elements
- Combinations and permutations
- Index-value pairs (`for (items, 0..) |item, i|`)
- Iterating multiple sequences (zip iterators)
- Iterating separate containers (chain iterators)
- Data processing pipelines
