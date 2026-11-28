# Recipe 12.10: Waiting for Tasks with `std.Io.Group`

## Problem

You need to submit several tasks, wait for all of them, and keep their borrowed data alive until they finish.

## Solution

Use a `std.Io.Group`. In Zig 0.17, the group owns its tasks; `await(io)` joins them and `cancel(io)` cancels and joins any remaining tasks. Install the cancellation defer before submitting work so an error during submission cannot leave a task using expired stack memory.

```zig
{{#include ../../../code/04-specialized/12-concurrency/recipe_12_10.zig:wait_group}}
```

The tests obtain `io` from `std.testing.io`. In an application, accept `init: std.process.Init` in `main` and pass `init.io` to the functions that need it.

## Discussion

### Independent Results

Give each task a separate result slot, then read the results after the group finishes:

```zig
{{#include ../../../code/04-specialized/12-concurrency/recipe_12_10.zig:parallel_tasks}}
```

A group coordinates task lifetimes. It does not protect shared mutable state. Use separate slots, atomics, or an I/O mutex when tasks access the same data.

### Dynamic Submission

Submit tasks while discovering work, then await the group after submission ends:

```zig
{{#include ../../../code/04-specialized/12-concurrency/recipe_12_10.zig:dynamic_spawning}}
```

`concurrent` can fail if the backend cannot provide concurrent progress. Handle that failure with `try`. `async` permits deferred execution and is suitable when tasks do not need to make progress at the same time. Neither operation promises a particular operating-system thread layout.

### Nested Groups

Each task can own another group. The inner group must finish before its parent returns:

```zig
{{#include ../../../code/04-specialized/12-concurrency/recipe_12_10.zig:nested_wait_groups}}
```

Group callbacks return `void` or `std.Io.Cancelable!void`. If application work can fail for other reasons, record that result explicitly and inspect it after joining, or use individual futures with result types.

## See Also

- [Recipe 12.1: Basic threading and thread management](01-basic-threading.md)
- [Recipe 12.6: Condition variables and signaling](06-condition-variables.md)

Full compilable example: [`code/04-specialized/12-concurrency/recipe_12_10.zig`](../../../code/04-specialized/12-concurrency/recipe_12_10.zig)
