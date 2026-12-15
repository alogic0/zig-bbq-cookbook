# Recipe 13.5: Executing Commands

## Problem

You need to run a program, provide arguments or input, inspect its termination status, and release its process and output resources correctly.

## Solution

Zig 0.17 provides `std.process.run` for captured output and `std.process.spawn` for explicit child-process control. Both take `std.Io`; obtain it from `std.process.Init` in an application or `std.testing.io` in a test.

### Capture Output

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_5.zig:basic_exec}}
```

`run` drains stdout and stderr concurrently. Its result owns both output slices. This helper frees stderr and transfers stdout to its caller, which must free it with the same allocator.

### Inspect Termination

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_5.zig:exec_with_status}}
```

Inspect `term.success()` for success, or switch on `term` to distinguish an `.exited` status from a signal or another termination reason. A nonzero exit status is a completed command, not automatically a Zig error. Call `CommandResult.deinit(allocator)` to release captured output.

### Send Input

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_5.zig:exec_with_input}}
```

Writing a large input before reading stdout can deadlock when both pipes fill. The helper writes stdin in a concurrent task while collecting stdout. Closing stdin signals EOF to the child. Its cleanup joins the writer task and kills/reaps an unfinished child on an error path. Stderr is inherited in this example.

### Limit Output Collection Time

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_5.zig:exec_with_timeout}}
```

Convert a duration to a deadline once so repeated I/O operations share one time budget. In Zig 0.17.1, `std.process.run` applies this timeout while collecting output. If a child closes both output pipes and then keeps running, its final wait is not covered by that timeout. Use separately supervised process execution when the entire process lifetime must have a deadline.

### Environment and Working Directory

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_5.zig:exec_with_env}}
```

Pass an explicit `std.process.Environ.Map` to replace the inherited environment. An application's `init.environ_map` supplies its startup environment; tests can construct a small map with only the variables they need.

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_5.zig:exec_in_directory}}
```

The `.cwd` option changes the child's working directory without changing the parent's directory.

### Connect Commands

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_5.zig:exec_pipeline}}
```

This example captures the first command's bounded output in memory and feeds it to the second. It is a sequential pipeline. For large or unbounded streams, connect pipes and supervise both processes concurrently instead.

### Process Lines as They Arrive

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_5.zig:exec_streaming}}
```

The callback receives a borrowed line from the reader's buffer. Copy it if it must survive the callback. The fixed buffer imposes a line-length limit; the helper also checks the child's final termination status.

### Shell Commands and Argument Lists

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_5.zig:exec_shell}}
```

Use a shell only for a trusted shell program. Pass changing values as arguments rather than inserting them into shell source. For ordinary commands, construct an argument list directly:

```zig
{{#include ../../../code/04-specialized/13-utility-scripting/recipe_13_5.zig:exec_safe}}
```

`CommandBuilder` owns the argument list storage but borrows the argument strings, environment map, and working-directory path. Keep them alive through `execute`. Its result owns stdout and stderr independently of the builder.

## Discussion

The executable and every argument are separate slices. Spaces and shell metacharacters inside an argument remain literal when no shell is involved. Children with piped output must be drained or terminated before their resources are released.

The tests use local POSIX commands to check captured output, a large stdin transfer, timeout behavior, environment and working-directory selection, line callbacks, and literal arguments. Windows callers should choose suitable programs and shell syntax for that platform.

Full compilable example: [`code/04-specialized/13-utility-scripting/recipe_13_5.zig`](../../../code/04-specialized/13-utility-scripting/recipe_13_5.zig)
