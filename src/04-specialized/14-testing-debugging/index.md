# Chapter 14: Testing, Debugging, and Exceptions

Master testing, debugging, and error handling in Zig.

## Topics

- [Testing stdout output](01-testing-output-to-stdout.md) (capturing in tests)
- [Patching objects in unit tests](02-patching-objects-in-unit-tests.md) (dependency injection)
- [Testing exceptional conditions](03-testing-exceptional-conditions.md) (`std.testing.expectError`)
- [Logging test output to files](04-logging-test-output-to-file.md)
- [Skipping or anticipating test failures](05-skipping-anticipating-test-failures.md)
- [Handling multiple exceptions](06-handling-multiple-exceptions.md) (error sets and `switch`)
- [Catching all exceptions](07-catching-all-exceptions.md) (`catch` with generic handling)
- [Creating custom exceptions](08-creating-custom-exception-types.md) (custom error sets)
- [Raising exceptions in response to others](09-raising-exception-in-response.md)
- [Reraising exceptions](10-reraising-last-exception.md) (`errdefer` or returning errors)
- [Issuing warning messages](11-issuing-warning-messages.md) (`std.log.warn`)
- [Debugging crashes](12-debugging-basic-crashes.md) (stack traces, `gdb`/`lldb`)
- [Profiling and timing programs](13-profiling-and-timing.md)
- [Making programs faster](14-making-programs-faster.md) (release modes: `-O fast`, `-O safe`)
