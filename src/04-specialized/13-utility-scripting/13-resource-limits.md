# Memory Budgets, Deadlines, and Process CPU Limits

Choose a limit according to what you need to measure. An allocator can bound the bytes requested through it. A deadline lets a loop stop after elapsed time. A Linux process CPU limit lets the kernel act even when a loop never checks the clock.

## Limit allocations

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_13.zig:allocation_budget_test}}
```

`MemoryLimitAllocator` wraps a parent allocator. It checks the budget before allocation and updates its count after a successful allocation, resize, or free. In this test, the first 512 bytes leave 512 bytes available. The oversized request returns `error.OutOfMemory`, and the final request consumes exactly the remaining budget. Keep the wrapper alive for as long as its allocator is in use. The count covers requested bytes and excludes allocator metadata and allocations made elsewhere.

## Check a deadline between units of work

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_13.zig:deadline_check}}
```

`CooperativeDeadline` reads the monotonic awake clock. Call `checkLimit` before each unit of work and propagate `error.DeadlineExceeded` when it expires. Time spent waiting for I/O counts toward this deadline. A single blocking operation can overrun it before the loop gets another chance to check. Use the I/O operation's own timeout or cancellation facility when it must stop while blocked.

The full source also includes `withTimeout`, which measures an operation after it returns. Its return value tells the caller the budget was exceeded. It cannot interrupt the operation.

## Limit process CPU time on Linux

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/process_cpu_limit.zig:cpu_budget}}
```

`RLIMIT_CPU` counts CPU seconds used by the process. This example lowers its own soft limit to at most two seconds, preserves the inherited hard limit, and reads back the result. At the soft limit Linux sends `SIGXCPU`, whose default action terminates the process. A sleeping process uses little CPU time while its elapsed time continues to advance.

Choose **Copy full source** on this last excerpt, save it as [`process_cpu_limit.zig`](../../../code/04-specialized/13-utility-scripting/process_cpu_limit.zig), and run it on Linux. It exits silently after verifying the limit. Your shell keeps its own limits.

```bash
zig run process_cpu_limit.zig
```

See [Making a stopwatch timer](12-stopwatch-timer.md) for more on measuring elapsed time.
