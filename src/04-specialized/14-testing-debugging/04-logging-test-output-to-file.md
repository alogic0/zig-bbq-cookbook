# Recipe 14.4: Logging test output to a file

## Problem

You need to capture test output to files for later analysis, debugging, or record-keeping. You want structured logs that can be reviewed after tests complete, especially for long-running test suites or CI/CD pipelines.

## Solution

Create a logger that writes test output to files. Use file I/O to capture logs and verify them after tests complete:

```zig
{{#include ../../../code/04-specialized/14-testing-debugging/recipe_14_4.zig:basic_file_logging}}
```

## Discussion

File logging helps debug test failures, analyze performance, and maintain test records. Unlike console output, file logs persist and can be parsed by other tools.

### Timestamped Logging

Add timestamps to track test execution timing:

```zig
{{#include ../../../code/04-specialized/14-testing-debugging/recipe_14_4.zig:timestamped_logging}}
```

Timestamps help identify slow tests and understand execution flow.

### Using Temporary Directories

Use temporary directories for test logs to avoid cluttering your workspace:

```zig
{{#include ../../../code/04-specialized/14-testing-debugging/recipe_14_4.zig:temp_file_logging}}
```

Temporary directories are automatically cleaned up, keeping your file system clean.

### Structured JSON Logging

Log structured data for programmatic analysis:

```zig
{{#include ../../../code/04-specialized/14-testing-debugging/recipe_14_4.zig:structured_logging}}
```

JSON logs can be parsed by log aggregation tools and analyzed programmatically.

### Logging Multiple Test Results

Track results from multiple tests in a single log file:

```zig
{{#include ../../../code/04-specialized/14-testing-debugging/recipe_14_4.zig:multi_test_logging}}
```

This pattern is useful for test runners and reporting tools.

### Error Logging

Capture and log errors during testing:

```zig
{{#include ../../../code/04-specialized/14-testing-debugging/recipe_14_4.zig:error_logging}}
```

Error logs help diagnose failures and track error patterns.

### Buffered Logging

Buffer log entries in memory before writing to reduce I/O:

```zig
{{#include ../../../code/04-specialized/14-testing-debugging/recipe_14_4.zig:buffered_logging}}
```

Buffering improves performance when writing many small log entries.

### Performance Logging

Log timing information to identify slow tests:

```zig
{{#include ../../../code/04-specialized/14-testing-debugging/recipe_14_4.zig:performance_logging}}
```

Performance logs help optimize slow tests and identify regressions.

### Flushing and Ownership

The basic `TestLogger` uses `file.writeStreamingAll(io, bytes)`, so it has no separate user-space output buffer. Its completed writes can be read through another handle while the file remains open.

A buffered writer has a different contract: call `try writer.flush()` before reading the output or closing its file. `file.close(io)` does not flush a separate writer's buffer. `file.sync(io)` requests storage durability after the bytes have reached the operating system; it does not replace a writer flush.

`BufferedTestLogger` above accumulates text in an `ArrayList` and writes it with `writeToFile(io, path)`. That operation propagates write errors; `deinit()` only releases the in-memory buffer. Keep the write step explicit so failures can be reported.

### Temporary Files and Cleanup

Use `std.testing.tmpDir(.{})` and `defer tmp.cleanup()` for isolated test logs. Close files before cleaning up the directory. If you need to read through the same file handle, create it with read access:

```zig
const file = try tmp.dir.createFile(io, "log.txt", .{ .read = true });
defer file.close(io);
```

A separate `openFile` or `readFileAlloc` call does not require the writer's handle to have read access. Bound allocated reads with a limit and free the returned bytes with the allocator used to read them.

### Integration with CI

Store structured logs as CI artifacts when they are useful for diagnosing failures. Use `init.environ_map.get("CI")` in an application entry point to select a logging policy. Choose a consistent record format so local tooling can parse the results, and distinguish elapsed timing (`std.Io.Clock.awake`) from wall-clock timestamps (`std.Io.Clock.real`).

## See Also

- [Recipe 14.1: Testing program output sent to stdout](01-testing-output-to-stdout.md)
- [Recipe 13.10: Adding logging to simple scripts](../13-utility-scripting/10-adding-logging.md)
- [Recipe 13.11: Adding logging to a library](../13-utility-scripting/11-library-logging.md)
- [Recipe 14.13: Profiling and timing your program](13-profiling-and-timing.md)

Full compilable example: [`code/04-specialized/14-testing-debugging/recipe_14_4.zig`](../../../code/04-specialized/14-testing-debugging/recipe_14_4.zig)
