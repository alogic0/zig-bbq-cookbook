# Chapter 4: Iterators and Generators

Learn Zig's iterator patterns and custom iteration.

## Topics

- [Manually consuming an iterator](01-consuming-an-iterator.md) with `while (iter.next()) |item|`
- [Delegating iteration](../../../code/02-core/04-iterators-generators/recipe_4_2.zig) (Zig source)
- [Creating custom iterator patterns](../../../code/02-core/04-iterators-generators/recipe_4_3.zig) (Zig source)
- [Implementing the iterator protocol](../../../code/02-core/04-iterators-generators/recipe_4_4.zig) (`.next()` interface) (Zig source)
- [Reverse iteration](../../../code/02-core/04-iterators-generators/recipe_4_5.zig) (Zig source)
- [Generators with extra state](06-stateful-iterators.md) (struct-based iterators)
- [Taking slices](07-slicing-iterators.md) and [skipping elements](08-skipping-iterators.md)
- [Combinations and permutations](09-combinations-permutations.md)
- [Index-value pairs](10-enumerate-iteration.md) (`for (items, 0..) |item, i|`)
- [Iterating multiple sequences](11-zip-iterators.md) (zip iterators)
- [Iterating separate containers](12-chain-iterators.md) (chain iterators)
- [Data processing pipelines](13-data-pipelines.md)
